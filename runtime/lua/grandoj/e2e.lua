--- E2E de browser nativo: usa o Chromium/Chrome/Edge já instalado
--- (nunca baixa nada), tira print PNG de cada página e gera
--- evidência em HTML, PDF e JSON na máquina da pessoa, na
--- pasta que ela escolher (padrão: .grandoj/evidence do projeto).
--- Nada é enviado para servidor.
--- Cenário do projeto (.grandoj/e2e.json) só roda com workspace
--- confiável; URL passada na mão pelo usuário roda direto.
local M = {}

local function executable(path)
  return path and path ~= '' and vim.fn.executable(path) == 1
end

--- Navegador headless disponível, ou nil. Ordem: configuração,
--- GRANDOJ_BROWSER, PATH, instalações conhecidas (inclusive o
--- cache do Playwright, se a pessoa já tiver).
---@param config table|nil
---@return string|nil
function M.browser(config)
  local configured = config and config.e2e_browser or ''
  if executable(configured) then return configured end
  if executable(vim.env.GRANDOJ_BROWSER) then
    return vim.env.GRANDOJ_BROWSER
  end
  for _, name in ipairs({ 'chromium', 'chromium-browser',
      'google-chrome', 'google-chrome-stable', 'chrome',
      'microsoft-edge', 'msedge', 'brave' }) do
    local found = vim.fn.exepath(name)
    if found ~= '' then return found end
  end
  local home = vim.fn.expand('~')
  local known = {
    home .. '/.cache/ms-playwright/*/chrome-linux64/chrome',
    home .. '/.cache/ms-playwright/*/chrome-headless-shell-linux64/chrome-headless-shell',
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium',
    '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
    'C:/Program Files/Google/Chrome/Application/chrome.exe',
    'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
  }
  for _, pattern in ipairs(known) do
    for _, path in ipairs(vim.fn.glob(pattern, false, true)) do
      if executable(path) then return path end
    end
  end
  return nil
end


local function security()
  return require('grandoj.security')
end

---@param root string
---@return string pasta padrão local do projeto
function M.default_output(root)
  return security().normalize(root) .. '/.grandoj/evidence'
end

local function state_path(opts)
  return (opts and opts.state_path)
    or (vim.fn.stdpath('state') .. '/grandoj-e2e-output.json')
end

local function read_choices(opts)
  local content = security().read_limited(state_path(opts))
  if not content then return {} end
  local ok, data = pcall(vim.json.decode, content)
  return ok and type(data) == 'table' and data or {}
end

--- Última pasta escolhida para este projeto, nesta máquina.
---@param root string
---@param opts table|nil {state_path?}
---@return string|nil
function M.remembered_output(root, opts)
  local value = read_choices(opts)[security().normalize(root)]
  return type(value) == 'string' and value ~= '' and value or nil
end

---@param root string
---@param output string
---@param opts table|nil {state_path?}
---@return boolean
function M.remember_output(root, output, opts)
  local choices = read_choices(opts)
  choices[security().normalize(root)] = output
  local ok, encoded = pcall(vim.json.encode, choices)
  return ok and security().write_private(state_path(opts), encoded)
    or false
end

--- Resolve caminho digitado: ~, relativo ao projeto ou absoluto.
--- Devolve também o caminho com symlink do ancestral resolvido.
---@param root string
---@param input string
---@return string|nil resolved, boolean inside, string|nil err
function M.resolve_output(root, input)
  if type(input) ~= 'string' or vim.trim(input) == '' then
    return nil, false, 'caminho vazio'
  end
  local expanded = vim.fn.expand(vim.trim(input))
  if expanded:sub(1, 1) ~= '/'
      and not expanded:match('^%a:[/\\]') then
    expanded = security().normalize(root) .. '/' .. expanded
  end
  local inside, resolved = security().inside_root(root, expanded)
  local stat = vim.uv.fs_stat(resolved)
  if stat and stat.type ~= 'directory' then
    return nil, inside, 'já existe um arquivo neste caminho: '
      .. resolved
  end
  return resolved, inside, nil
end

--- Pergunta onde salvar ANTES de gerar qualquer evidência.
--- Cancelar chama callback(nil) e nada é criado. Pasta fora do
--- projeto exige confirmação com o caminho resolvido. A escolha
--- fica lembrada por projeto no estado local da IDE.
---@param opts table {root, state_path?, select?, input?,
--- confirm?, picker?}
---@param callback fun(output: string|nil, err: string|nil)
function M.choose_output(opts, callback)
  local root = security().normalize(opts.root or vim.fn.getcwd())
  local initial = M.remembered_output(root, opts)
    or M.default_output(root)
  local select = opts.select or vim.ui.select
  local input = opts.input or vim.ui.input
  local confirm = opts.confirm or function(message)
    return vim.fn.confirm(message,
      '&Salvar aqui\n&Cancelar', 2) == 1
  end

  local function finish(candidate)
    local resolved, inside, err = M.resolve_output(root, candidate)
    if not resolved then
      callback(nil, err)
      return
    end
    if not inside and not confirm(
        'Salvar as evidências fora do projeto, nesta máquina?\n'
        .. resolved .. '\n\n'
        .. 'Será criada uma subpasta com data e hora. '
        .. 'Nada é enviado para servidor.') then
      callback(nil, nil)
      return
    end
    M.remember_output(root, resolved, opts)
    callback(resolved, nil)
  end

  local choices = {
    { label = 'Salvar em ' .. initial, action = 'use' },
    { label = 'Escolher outra pasta…', action = 'picker' },
    { label = 'Digitar caminho…', action = 'input' },
    { label = 'Cancelar', action = 'cancel' },
  }
  select(choices, {
    prompt = 'Onde salvar as evidências do e2e nesta máquina?',
    format_item = function(item) return item.label end,
  }, function(choice)
    if not choice or choice.action == 'cancel' then
      callback(nil, nil)
    elseif choice.action == 'use' then
      finish(initial)
    elseif choice.action == 'input' then
      input({
        prompt = 'Pasta para salvar as evidências: ',
        default = initial,
        completion = 'dir',
      }, function(value)
        if not value or vim.trim(value) == '' then
          callback(nil, nil)
        else
          finish(value)
        end
      end)
    else
      local picker = opts.picker
        or require('grandoj.ui.file_picker').open
      local start = vim.uv.fs_stat(initial)
          and initial or root
      picker({
        title = 'Onde salvar as evidências do e2e',
        directories_only = true,
        start_dir = start,
        project = root,
        on_pick = finish,
        on_cancel = function() callback(nil, nil) end,
      })
    end
  end)
end

local function run(argv, timeout_ms)
  local ok, result = pcall(function()
    return vim.system(argv, { text = true }):wait(timeout_ms or 30000)
  end)
  if not ok then return nil, tostring(result) end
  return result
end

local function base_args(browser, profile)
  return { browser, '--headless=new', '--disable-gpu',
    '--no-sandbox', '--hide-scrollbars',
    '--user-data-dir=' .. profile }
end

local function slug(text, fallback)
  local cleaned = tostring(text or ''):lower()
    :gsub('[^%w]+', '-'):gsub('^-+', ''):gsub('-+$', '')
  if cleaned == '' then return fallback end
  return cleaned:sub(1, 48)
end

local function escape_html(text)
  return (tostring(text):gsub('&', '&amp;'):gsub('<', '&lt;')
    :gsub('>', '&gt;'):gsub('"', '&quot;'))
end

--- Executa os passos e grava a evidência.
--- Passos: {action='goto',url=...}, {action='assert_text',text=...},
--- {action='assert_not_text',text=...}, {action='screenshot',name=...},
--- {action='wait_ms',ms=...}. Clique/digitar exigem a CLI local
--- creatingj; aqui o passo falha declarado, nunca finge.
---@param opts table {steps, root, config, name, output_dir?}
---@return table|nil result, string|nil err
function M.run(opts)
  local browser = M.browser(opts.config)
  if not browser then
    return nil, 'nenhum Chromium/Chrome/Edge instalado foi '
      .. 'encontrado; instale um ou aponte e2e_browser na '
      .. 'configuração (nada é baixado automaticamente)'
  end
  local root = opts.root or vim.fn.getcwd()
  local output = opts.output_dir or M.default_output(root)
  local resolved, _, resolve_err = M.resolve_output(root, output)
  if not resolved then return nil, resolve_err end
  output = resolved
  local stamp = os.date('%Y%m%d-%H%M%S')
  local dir = output .. '/' .. stamp
  local suffix = 2
  while vim.uv.fs_stat(dir) do
    dir = output .. '/' .. stamp .. '-' .. suffix
    suffix = suffix + 1
  end
  vim.fn.mkdir(dir, 'p')
  local profile = dir .. '/.profile'
  local viewport = (opts.config and opts.config.e2e_viewport)
    or '1280,800'
  local results, dom, current_url = {}, '', nil
  local shot_count = 0

  local function screenshot(name)
    if not current_url then
      return nil, 'print sem página aberta (goto antes)'
    end
    shot_count = shot_count + 1
    local file = ('%02d-%s.png'):format(shot_count,
      slug(name, 'pagina'))
    local argv = base_args(browser, profile)
    vim.list_extend(argv, { '--window-size=' .. viewport,
      '--screenshot=' .. dir .. '/' .. file, current_url })
    local result, err = run(argv)
    if not result or result.code ~= 0
        or vim.fn.filereadable(dir .. '/' .. file) ~= 1 then
      return nil, err or ('print falhou: '
        .. (result and result.stderr or ''):sub(1, 200))
    end
    return file
  end

  for index, step in ipairs(opts.steps or {}) do
    local entry = { step = index, action = step.action,
      ok = false, detail = '' }
    local started = vim.uv.hrtime()
    if step.action == 'goto' then
      current_url = step.url
      local argv = base_args(browser, profile)
      vim.list_extend(argv, { '--dump-dom', current_url })
      local result, err = run(argv)
      if result and result.code == 0 and result.stdout ~= '' then
        dom = result.stdout
        entry.ok = true
        entry.detail = current_url
        local file, shot_err = screenshot(step.name or 'pagina')
        if file then
          entry.screenshot = file
        else
          entry.ok = false
          entry.detail = tostring(shot_err)
        end
      else
        entry.detail = err or ('página não respondeu: '
          .. tostring(current_url))
      end
    elseif step.action == 'assert_text'
        or step.action == 'assert_not_text' then
      local found = dom:find(step.text or '', 1, true) ~= nil
      if step.action == 'assert_text' then
        entry.ok = found
      else
        entry.ok = not found
      end
      entry.detail = ('%s "%s"'):format(
        entry.ok and 'presente' or 'ausente', step.text or '')
      if step.action == 'assert_not_text' then
        entry.detail = ('%s "%s"'):format(
          entry.ok and 'ausente como esperado' or 'presente',
          step.text or '')
      end
    elseif step.action == 'screenshot' then
      local file, err = screenshot(step.name)
      entry.ok = file ~= nil
      entry.screenshot = file
      entry.detail = file or tostring(err)
    elseif step.action == 'wait_ms' then
      vim.wait(math.min(tonumber(step.ms) or 0, 10000))
      entry.ok = true
      entry.detail = tostring(step.ms) .. ' ms'
    else
      entry.detail = ('passo "%s" não suportado no e2e nativo; '
        .. 'clique/digitar é pela CLI local creatingj')
        :format(tostring(step.action))
    end
    entry.ms = math.floor((vim.uv.hrtime() - started) / 1e6)
    results[#results + 1] = entry
    if not entry.ok and step.action == 'goto' then break end
  end

  local passed = 0
  for _, entry in ipairs(results) do
    if entry.ok then passed = passed + 1 end
  end
  local summary = { name = opts.name or 'e2e', browser = browser,
    at = os.date('%Y-%m-%dT%H:%M:%S'), passed = passed,
    total = #results, steps = results, dir = dir,
    output_dir = output }
  vim.fn.writefile({ vim.json.encode(summary) },
    dir .. '/results.json')

  local rows = {}
  for _, entry in ipairs(results) do
    local img = ''
    if entry.screenshot then
      local data = vim.fn.readblob(dir .. '/' .. entry.screenshot)
      img = ('<img alt="print do passo %d" src="data:image/png;'
        .. 'base64,%s">'):format(entry.step,
        vim.base64.encode(data))
    end
    rows[#rows + 1] = ('<section class="%s"><h2>%s %d. %s</h2>'
      .. '<p>%s · %d ms</p>%s</section>'):format(
      entry.ok and 'ok' or 'fail', entry.ok and '✓' or '✗',
      entry.step, escape_html(entry.action),
      escape_html(entry.detail), entry.ms, img)
  end
  local html = table.concat({
    '<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">',
    '<title>Evidência e2e — ' .. escape_html(summary.name)
      .. '</title><style>body{font-family:system-ui,sans-serif;'
      .. 'margin:2rem;color:#14201a}section{border:1px solid #cbd5d1;'
      .. 'border-radius:8px;padding:1rem;margin:1rem 0}'
      .. '.ok{border-left:6px solid #16a34a}'
      .. '.fail{border-left:6px solid #dc2626}'
      .. 'img{max-width:100%;border:1px solid #e5e7eb}</style></head>',
    '<body><h1>Evidência e2e — ' .. escape_html(summary.name)
      .. '</h1><p>' .. passed .. '/' .. #results
      .. ' passos · ' .. escape_html(summary.at) .. '</p>',
    table.concat(rows, '\n'), '</body></html>',
  }, '\n')
  vim.fn.writefile(vim.split(html, '\n'), dir .. '/report.html')
  local argv = base_args(browser, profile)
  vim.list_extend(argv, { '--print-to-pdf=' .. dir .. '/report.pdf',
    '--no-pdf-header-footer', 'file://' .. dir .. '/report.html' })
  local pdf = run(argv)
  summary.pdf = pdf and pdf.code == 0
    and vim.fn.filereadable(dir .. '/report.pdf') == 1
    and (dir .. '/report.pdf') or nil
  vim.fn.delete(profile, 'rf')
  return summary
end

--- Lê .grandoj/e2e.json do projeto: {name, steps:[...]} ou lista.
---@param root string
---@return table|nil scenario, string|nil err
function M.scenario(root)
  local path = root .. '/.grandoj/e2e.json'
  if vim.fn.filereadable(path) ~= 1 then return nil, nil end
  local ok, decoded = pcall(vim.json.decode,
    table.concat(vim.fn.readfile(path), '\n'))
  if not ok or type(decoded) ~= 'table' then
    return nil, 'cenário inválido em ' .. path
  end
  if vim.islist(decoded) then
    return { name = 'e2e', steps = decoded }
  end
  return decoded
end

function M.health_lines(config)
  local browser = M.browser(config)
  return { 'E2E browser: ' .. (browser
    and ('pronto (' .. browser .. '), print PNG + relatório '
      .. 'HTML/PDF/JSON em .grandoj/evidence/')
    or 'sem Chromium/Chrome/Edge instalado (nada é baixado)') }
end

return M
