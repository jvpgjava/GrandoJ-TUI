--- Cobertura de testes do GrandoJ: importa o relatório que a
--- ferramenta do projeto já gerou — lcov (JS/TS/C/Rust), XML
--- JaCoCo (Java/Kotlin) ou Cobertura (Python/Java/Go via gocover),
--- coverage.py JSON e Go coverprofile — e mostra linha coberta/não
--- coberta na margem, com resumo % por arquivo e do projeto.
--- Nada executa teste aqui: só lê o relatório. Auto-detecção só em
--- workspace confiável; importação explícita é ação do usuário.
--- Relatório é dado do projeto: tamanho limitado, caminho fora do
--- root é descartado, nada dele vira comando.
local M = {}

local MAX_REPORT_BYTES = 16 * 1024 * 1024
local MAX_FILES = 10000
local MAX_LINE_ENTRIES = 1000000
local NS = vim.api.nvim_create_namespace('grandoj-coverage')

-- Arquivos comuns gerados pelas ferramentas, na ordem de preferência.
local COMMON_REPORTS = {
  'coverage/lcov.info', 'lcov.info', 'coverage.info',
  'coverage.xml', 'cobertura.xml', 'coverage/cobertura.xml',
  'jacoco.xml', 'target/site/jacoco/jacoco.xml',
  'build/reports/jacoco/test/jacocoTestReport.xml',
  'coverage.json', '.coverage.json', 'htmlcov/coverage.json',
  'cover.out', 'coverage.out', 'coverage.txt', 'coverprofile.out',
}

local state = {
  current = nil, -- { root, source, format, files, summary }
  hooks_ready = false,
  suppressed = {}, -- roots onde o usuário limpou: auto não reimporta
  auto_tried = {}, -- root -> caminho+mtime já tentado
}

local function exists(path)
  return vim.uv.fs_stat(path) ~= nil
end

local function root_of(opts)
  if opts and opts.root then
    return vim.fs.normalize(opts.root)
  end
  local ok, explorer = pcall(require, 'grandoj.ui.explorer')
  if ok and explorer.root then
    return vim.fs.normalize(explorer.root())
  end
  return vim.fs.normalize(vim.fn.getcwd())
end

-- Acúmulo -------------------------------------------------------------

local function new_accumulator(root)
  return { root = root, files = {}, entries = 0, skipped = 0 }
end

--- Resolve o caminho do relatório para dentro do root. Relatório
--- usa caminho relativo, de módulo (Go) ou de pacote (JaCoCo):
--- tenta os sufixos até achar arquivo real; fora do root, descarta.
---@param acc table
---@param raw string caminho como veio no relatório
---@param extra_dirs string[]|nil prefixos candidatos (fontes)
---@return string|nil caminho absoluto dentro do root
local function resolve_path(acc, raw, extra_dirs)
  if type(raw) ~= 'string' or raw == '' or raw:find('%z') then
    return nil
  end
  raw = raw:gsub('\\', '/')
  local candidates = {}
  if raw:sub(1, 1) == '/' then
    candidates[#candidates + 1] = raw
  else
    for _, dir in ipairs(extra_dirs or {}) do
      candidates[#candidates + 1] = dir .. '/' .. raw
    end
    candidates[#candidates + 1] = acc.root .. '/' .. raw
    -- Go: example.com/mod/pkg/arquivo.go -> pkg/arquivo.go etc.
    local rest = raw
    while true do
      local slash = rest:find('/', 1, true)
      if not slash then
        break
      end
      rest = rest:sub(slash + 1)
      candidates[#candidates + 1] = acc.root .. '/' .. rest
    end
  end
  local security = require('grandoj.security')
  for _, candidate in ipairs(candidates) do
    local normalized = vim.fs.normalize(candidate)
    if exists(normalized) then
      local inside, resolved = security.inside_root(acc.root, normalized)
      if inside then
        return resolved
      end
      return nil -- existe mas é fora do projeto: não mostra
    end
  end
  -- Arquivo não existe mais (relatório velho): mantém o caminho
  -- relativo ao root se ele fica dentro, para o resumo ser honesto;
  -- sinal só aparece se o buffer abrir esse caminho.
  if raw:sub(1, 1) ~= '/' then
    local normalized = vim.fs.normalize(acc.root .. '/' .. raw)
    local inside, resolved = security.inside_root(acc.root, normalized)
    if inside then
      return resolved
    end
  end
  return nil
end

---@param acc table
---@param path string|nil já resolvido
---@param lnum integer
---@param hits number
local function add_line(acc, path, lnum, hits)
  if not path then
    acc.skipped = acc.skipped + 1
    return
  end
  if type(lnum) ~= 'number' or lnum < 1 or lnum > 10000000 then
    return
  end
  local file = acc.files[path]
  if not file then
    if vim.tbl_count(acc.files) >= MAX_FILES then
      acc.skipped = acc.skipped + 1
      return
    end
    file = { path = path, lines = {} }
    acc.files[path] = file
  end
  if file.lines[lnum] == nil then
    acc.entries = acc.entries + 1
    if acc.entries > MAX_LINE_ENTRIES then
      return
    end
  end
  -- mesmo arquivo em dois relatórios/blocos: vale o maior hits
  file.lines[lnum] = math.max(file.lines[lnum] or 0, hits or 0)
end

local function finish(acc, format)
  local covered, total, file_count = 0, 0, 0
  for _, file in pairs(acc.files) do
    local f_covered, f_total = 0, 0
    for _, hits in pairs(file.lines) do
      f_total = f_total + 1
      if hits > 0 then
        f_covered = f_covered + 1
      end
    end
    file.covered, file.total = f_covered, f_total
    file.percent = f_total > 0 and (100 * f_covered / f_total) or 100
    covered, total = covered + f_covered, total + f_total
    file_count = file_count + 1
  end
  return {
    format = format,
    root = acc.root,
    files = acc.files,
    skipped = acc.skipped,
    summary = {
      files = file_count,
      covered = covered,
      total = total,
      percent = total > 0 and (100 * covered / total) or 0,
    },
  }
end

-- Parsers (puros: conteúdo + root -> resultado) ------------------------

---@param content string
---@param root string
---@return table resultado de finish()
function M.parse_lcov(content, root)
  local acc = new_accumulator(root)
  local current = nil
  for line in (content .. '\n'):gmatch('([^\n]*)\n') do
    line = line:gsub('\r$', '')
    local sf = line:match('^SF:(.+)$')
    if sf then
      current = resolve_path(acc, vim.trim(sf))
    elseif line == 'end_of_record' then
      current = nil
    else
      local lnum, hits = line:match('^DA:(%d+),(%d+)')
      if lnum then
        add_line(acc, current, tonumber(lnum), tonumber(hits))
      end
    end
  end
  return finish(acc, 'lcov')
end

local function xml_unescape(text)
  return (text:gsub('&lt;', '<'):gsub('&gt;', '>'):gsub('&quot;', '"')
    :gsub('&apos;', "'"):gsub('&#(%d+);', function(code)
      return string.char(tonumber(code) % 256)
    end):gsub('&amp;', '&'))
end

local function xml_attrs(tag)
  local attrs = {}
  for key, value in tag:gmatch('([%w_%-%.:]+)%s*=%s*"([^"]*)"') do
    attrs[key] = xml_unescape(value)
  end
  for key, value in tag:gmatch("([%w_%-%.:]+)%s*=%s*'([^']*)'") do
    if attrs[key] == nil then
      attrs[key] = xml_unescape(value)
    end
  end
  return attrs
end

local JACOCO_SOURCE_DIRS = {
  'src/main/java', 'src/test/java', 'src/main/kotlin', 'src/test/kotlin',
  'src/main/scala', 'src/main/groovy', 'src',
}

local function parse_jacoco(content, acc)
  local found = false
  for pkg_attrs, pkg_body in content:gmatch('<package%s+([^>]*)>(.-)</package>') do
    local package = xml_attrs(pkg_attrs).name or ''
    for sf_attrs, sf_body in pkg_body:gmatch('<sourcefile%s+([^>]*)>(.-)</sourcefile>') do
      local name = xml_attrs(sf_attrs).name
      if name then
        found = true
        local relative = package ~= '' and (package .. '/' .. name) or name
        local dirs = {}
        for _, dir in ipairs(JACOCO_SOURCE_DIRS) do
          dirs[#dirs + 1] = acc.root .. '/' .. dir
        end
        local path = resolve_path(acc, relative, dirs)
        for line_attrs in sf_body:gmatch('<line%s+([^>]*)/?>') do
          local attrs = xml_attrs(line_attrs)
          local nr, ci = tonumber(attrs.nr), tonumber(attrs.ci) or 0
          local mi = tonumber(attrs.mi) or 0
          if nr and (ci > 0 or mi > 0) then
            add_line(acc, path, nr, ci)
          end
        end
      end
    end
  end
  return found
end

local function parse_cobertura(content, acc)
  local sources = {}
  for source in content:gmatch('<source>([^<]*)</source>') do
    source = vim.trim(xml_unescape(source))
    if source ~= '' then
      sources[#sources + 1] = source:sub(1, 1) == '/'
        and source or (acc.root .. '/' .. source)
    end
  end
  local found = false
  for class_attrs, class_body in content:gmatch('<class%s+([^>]*)>(.-)</class>') do
    local filename = xml_attrs(class_attrs).filename
    if filename then
      found = true
      local path = resolve_path(acc, filename, sources)
      for line_attrs in class_body:gmatch('<line%s+([^>]*)/?>') do
        local attrs = xml_attrs(line_attrs)
        local number, hits = tonumber(attrs.number), tonumber(attrs.hits)
        if number and hits then
          add_line(acc, path, number, hits)
        end
      end
    end
  end
  return found
end

--- XML JaCoCo ou Cobertura (detectado pelo conteúdo).
---@param content string
---@param root string
---@return table|nil resultado, string|nil err
function M.parse_xml(content, root)
  local acc = new_accumulator(root)
  if content:find('<sourcefile', 1, true) or content:find('jacoco', 1, true) then
    if parse_jacoco(content, acc) then
      return finish(acc, 'jacoco'), nil
    end
  end
  if parse_cobertura(content, acc) then
    return finish(acc, 'cobertura'), nil
  end
  if parse_jacoco(content, acc) then
    return finish(acc, 'jacoco'), nil
  end
  return nil, 'XML sem cobertura reconhecida (esperado JaCoCo ou Cobertura)'
end

--- coverage.py JSON (coverage json): files[].executed/missing_lines.
---@param content string
---@param root string
---@return table|nil resultado, string|nil err
function M.parse_coverage_py(content, root)
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' or type(data.files) ~= 'table' then
    return nil, 'JSON sem "files" do coverage.py (coverage json)'
  end
  local acc = new_accumulator(root)
  for name, info in pairs(data.files) do
    if type(info) == 'table' then
      local path = resolve_path(acc, name)
      for _, lnum in ipairs(type(info.executed_lines) == 'table'
          and info.executed_lines or {}) do
        add_line(acc, path, tonumber(lnum), 1)
      end
      for _, lnum in ipairs(type(info.missing_lines) == 'table'
          and info.missing_lines or {}) do
        add_line(acc, path, tonumber(lnum), 0)
      end
    end
  end
  return finish(acc, 'coverage.py'), nil
end

--- Go coverprofile: mode: set|count|atomic + blocos arquivo:início,fim.
---@param content string
---@param root string
---@return table|nil resultado, string|nil err
function M.parse_go_coverprofile(content, root)
  local acc = new_accumulator(root)
  local found = false
  for line in (content .. '\n'):gmatch('([^\n]*)\n') do
    local file, start_line, _, end_line, end_col, count = line:match(
      '^(.+%.go):(%d+)%.(%d+),(%d+)%.(%d+)%s+%d+%s+(%d+)%s*$')
    if file then
      found = true
      local path = resolve_path(acc, file)
      local first, last = tonumber(start_line), tonumber(end_line)
      -- bloco que termina na coluna 1 não cobre aquela linha
      if last > first and tonumber(end_col) <= 1 then
        last = last - 1
      end
      for lnum = first, math.min(last, first + 100000) do
        add_line(acc, path, lnum, tonumber(count))
      end
    end
  end
  if not found then
    return nil, 'coverprofile do Go sem blocos reconhecidos'
  end
  return finish(acc, 'go-coverprofile'), nil
end

---@param content string
---@param path string|nil para dica de formato pela extensão
---@return string|nil formato
function M.detect_format(content, path)
  local head = content:sub(1, 4096)
  if head:match('^mode:%s*%w+') or content:match('\n[^%s]+%.go:%d+%.%d+,%d+%.%d+%s') then
    return 'go'
  end
  if head:find('SF:', 1, true) or content:find('\nSF:', 1, true)
      or content:find('\nDA:%d+,%d+') then
    return 'lcov'
  end
  local trimmed = head:match('^%s*(.*)$') or ''
  if trimmed:sub(1, 1) == '<' then
    return 'xml'
  end
  if trimmed:sub(1, 1) == '{' then
    return 'coverage.py'
  end
  local name = (path or ''):lower()
  if name:match('%.info$') then
    return 'lcov'
  elseif name:match('%.xml$') then
    return 'xml'
  elseif name:match('%.json$') then
    return 'coverage.py'
  elseif name:match('%.out$') or name:match('%.txt$') then
    return 'go'
  end
  return nil
end

---@param content string
---@param opts table|nil { root?: string, format?: string, path?: string }
---@return table|nil resultado, string|nil err
function M.parse(content, opts)
  opts = opts or {}
  local root = root_of(opts)
  local format = opts.format or M.detect_format(content, opts.path)
  if format == 'lcov' then
    local result = M.parse_lcov(content, root)
    if result.summary.total == 0 then
      return nil, 'lcov sem linhas DA: reconhecidas'
    end
    return result, nil
  elseif format == 'xml' or format == 'jacoco' or format == 'cobertura' then
    return M.parse_xml(content, root)
  elseif format == 'coverage.py' or format == 'json' then
    return M.parse_coverage_py(content, root)
  elseif format == 'go' or format == 'go-coverprofile' then
    return M.parse_go_coverprofile(content, root)
  end
  return nil, 'formato de cobertura não reconhecido '
    .. '(lcov, JaCoCo/Cobertura XML, coverage.py JSON ou Go coverprofile)'
end

-- Sinais na margem ------------------------------------------------------

local function ensure_highlights()
  vim.api.nvim_set_hl(0, 'GrandoJCoverageCovered',
    { fg = '#3fb950', default = true })
  vim.api.nvim_set_hl(0, 'GrandoJCoverageUncovered',
    { fg = '#f85149', default = true })
end

---@param buf integer
---@return integer sinais colocados
function M.apply_to_buffer(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return 0
  end
  vim.api.nvim_buf_clear_namespace(buf, NS, 0, -1)
  local current = state.current
  if not current then
    return 0
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == '' then
    return 0
  end
  local file = current.files[vim.fs.normalize(name)]
  if not file then
    -- buffer aberto por symlink/alias do mesmo arquivo
    local real = vim.uv.fs_realpath(name)
    if real then
      file = current.files[vim.fs.normalize(real)]
    end
  end
  if not file then
    return 0
  end
  ensure_highlights()
  local line_count = vim.api.nvim_buf_line_count(buf)
  local placed = 0
  for lnum, hits in pairs(file.lines) do
    if lnum >= 1 and lnum <= line_count then
      local covered = hits > 0
      local ok = pcall(vim.api.nvim_buf_set_extmark, buf, NS, lnum - 1, 0, {
        sign_text = '▍',
        sign_hl_group = covered and 'GrandoJCoverageCovered'
          or 'GrandoJCoverageUncovered',
        priority = 8, -- abaixo de breakpoint/diagnóstico
      })
      if ok then
        placed = placed + 1
      end
    end
  end
  return placed
end

function M.refresh_signs()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      M.apply_to_buffer(buf)
    end
  end
end

local function ensure_hooks()
  if state.hooks_ready then
    return
  end
  state.hooks_ready = true
  local group = vim.api.nvim_create_augroup('grandoj-coverage', { clear = true })
  vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufEnter' }, {
    group = group,
    callback = function(args)
      if state.current then
        M.apply_to_buffer(args.buf)
      end
    end,
  })
  vim.api.nvim_create_user_command('GrandoJCoverage', function(cmd)
    M.command(cmd.fargs)
  end, {
    nargs = '*',
    complete = function()
      return { 'import', 'auto', 'clear', 'summary' }
    end,
    desc = 'Cobertura: importar relatório, limpar ou resumo',
  })
end

-- Importação ------------------------------------------------------------

local function merge_into(current, result)
  local acc = new_accumulator(result.root)
  acc.files = current.files
  acc.skipped = current.skipped or 0
  for path, file in pairs(result.files) do
    for lnum, hits in pairs(file.lines) do
      add_line(acc, path, lnum, hits)
    end
  end
  local merged = finish(acc, current.format .. '+' .. result.format)
  merged.source = result.source
  return merged
end

---@param path string relatório (relativo ao root ou absoluto)
---@param opts table|nil { root?: string, format?: string, merge?: boolean }
---@return table|nil resumo, string|nil err
function M.import(path, opts)
  opts = opts or {}
  local root = root_of(opts)
  if type(path) ~= 'string' or path == '' then
    return nil, 'informe o arquivo de cobertura'
  end
  local full = path:sub(1, 1) == '/' and vim.fs.normalize(path)
    or vim.fs.normalize(root .. '/' .. path)
  local content, read_err = require('grandoj.security')
    .read_limited(full, MAX_REPORT_BYTES)
  if not content then
    return nil, 'não foi possível ler cobertura: ' .. tostring(read_err)
  end
  local result, err = M.parse(content,
    { root = root, format = opts.format, path = full })
  if not result then
    return nil, err
  end
  result.source = full
  if opts.merge and state.current and state.current.root == root then
    result = merge_into(state.current, result)
  end
  state.current = result
  state.suppressed[root] = nil
  ensure_hooks()
  M.refresh_signs()
  return result.summary, nil
end

---@param root string|nil
---@return string|nil caminho do relatório comum encontrado
function M.autodetect(root)
  root = root_of({ root = root })
  for _, relative in ipairs(COMMON_REPORTS) do
    local candidate = root .. '/' .. relative
    local stat = vim.uv.fs_stat(candidate)
    if stat and stat.type == 'file' and stat.size > 0
        and stat.size <= MAX_REPORT_BYTES then
      return candidate
    end
  end
  return nil
end

--- Auto-importa o relatório comum do root, só se confiável e só
--- uma vez por versão do arquivo (painel pode chamar a cada abertura).
---@param root string|nil
---@return table|nil resumo, string|nil err
function M.auto_import(root)
  root = root_of({ root = root })
  if state.suppressed[root] then
    return nil, 'cobertura limpa pelo usuário neste projeto'
  end
  local trust = require('grandoj.workspace.trust')
  if trust.status(root) ~= 'trusted' then
    return nil, ('workspace %s: cobertura não importada automaticamente')
      :format(trust.status_label(trust.status(root)))
  end
  local path = M.autodetect(root)
  if not path then
    return nil, 'nenhum relatório de cobertura comum no projeto '
      .. '(lcov.info, coverage.xml, jacoco.xml, coverage.json, cover.out...)'
  end
  local stat = vim.uv.fs_stat(path)
  local stamp = path .. '@' .. tostring(stat and stat.mtime.sec or 0)
    .. ':' .. tostring(stat and stat.size or 0)
  local tried = state.auto_tried[root]
  if tried and tried.stamp == stamp then
    if state.current and state.current.root == root then
      return state.current.summary, nil
    end
    return nil, tried.err -- mesma versão já falhou: não relê à toa
  end
  local summary, err = M.import(path, { root = root })
  state.auto_tried[root] = { stamp = stamp, err = err }
  return summary, err
end

function M.clear()
  if state.current then
    state.suppressed[state.current.root] = true
  end
  state.current = nil
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.api.nvim_buf_clear_namespace, buf, NS, 0, -1)
    end
  end
end

---@return table|nil cobertura atual { root, source, format, files, summary }
function M.current()
  return state.current
end

---@param path string|nil arquivo (padrão: buffer atual)
---@return table|nil { covered, total, percent }
function M.file_summary(path)
  if not state.current then
    return nil
  end
  path = path or vim.api.nvim_buf_get_name(0)
  local file = state.current.files[vim.fs.normalize(path)]
  if not file then
    local real = vim.uv.fs_realpath(path)
    file = real and state.current.files[vim.fs.normalize(real)] or nil
  end
  if not file then
    return nil
  end
  return { covered = file.covered, total = file.total, percent = file.percent }
end

---@return string[] resumo legível: projeto + pior arquivo primeiro
function M.summary_lines()
  local current = state.current
  if not current then
    return { 'cobertura: nenhum relatório importado '
      .. '(:GrandoJCoverage import <arquivo> ou :GrandoJCoverage auto)' }
  end
  local summary = current.summary
  local lines = { ('cobertura %s: %.1f%% (%d/%d linhas, %d arquivo(s)) de %s')
    :format(current.format, summary.percent, summary.covered, summary.total,
      summary.files, vim.fn.fnamemodify(current.source or '', ':~:.')) }
  local files = vim.tbl_values(current.files)
  table.sort(files, function(a, b)
    if a.percent ~= b.percent then
      return a.percent < b.percent
    end
    return a.path < b.path
  end)
  for i, file in ipairs(files) do
    if i > 20 then
      lines[#lines + 1] = ('  … e mais %d arquivo(s)'):format(#files - 20)
      break
    end
    lines[#lines + 1] = ('  %5.1f%% %s (%d/%d)'):format(file.percent,
      vim.fn.fnamemodify(file.path, ':~:.'), file.covered, file.total)
  end
  if current.skipped and current.skipped > 0 then
    lines[#lines + 1] = ('  (%d linha(s) fora do projeto descartadas)')
      :format(current.skipped)
  end
  return lines
end

--- :GrandoJCoverage [import <arquivo>|auto|clear|summary]
--- Sem argumento: auto-detecta no root confiável.
---@param fargs string[]
function M.command(fargs)
  local sub = fargs[1] or 'auto'
  local function echo(lines, level)
    local chunks = {}
    for _, line in ipairs(lines) do
      chunks[#chunks + 1] = { line .. '\n', level }
    end
    vim.api.nvim_echo(chunks, true, {})
  end
  if sub == 'clear' or sub == 'limpar' then
    M.clear()
    echo({ 'cobertura limpa (sinais removidos)' })
  elseif sub == 'summary' or sub == 'resumo' then
    echo(M.summary_lines())
  elseif sub == 'import' or sub == 'importar' then
    local path = table.concat(vim.list_slice(fargs, 2), ' ')
    if path == '' then
      echo({ 'Uso: :GrandoJCoverage import <arquivo>' }, 'ErrorMsg')
      return
    end
    local summary, err = M.import(path)
    if not summary then
      echo({ tostring(err) }, 'ErrorMsg')
    else
      echo(M.summary_lines())
    end
  elseif sub == 'auto' then
    local summary, err = M.auto_import()
    if not summary then
      echo({ tostring(err) }, 'WarningMsg')
    else
      echo(M.summary_lines())
    end
  else
    -- caminho direto: :GrandoJCoverage coverage/lcov.info
    local summary, err = M.import(table.concat(fargs, ' '))
    if not summary then
      echo({ tostring(err) }, 'ErrorMsg')
    else
      echo(M.summary_lines())
    end
  end
end

--- Registra comando e sinais (idempotente; import também chama).
function M.setup()
  ensure_hooks()
  ensure_highlights()
end

function M.teardown()
  M.clear()
  state.auto_tried = {}
  state.suppressed = {}
end

return M
