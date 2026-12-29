--- Motor de pesquisa universal: arquivos fuzzy, conteúdo no projeto,
--- ações, buffers e recentes. Ripgrep quando presente (argumentos em
--- lista, nunca shell); fallback interno limitado quando ausente.
--- Entrada do usuário nunca vira comando: consulta vai após `--`.
local M = {}

local MAX_FILE_BYTES = 2 * 1024 * 1024
local MAX_FILES_SCAN = 20000

local function project()
  return require('grandoj.workspace.project')
end

---@param query string
---@param text string
---@return number|nil score maior é melhor; nil não casa
function M.fuzzy_score(query, text)
  if query == '' then
    return 0
  end
  local q, t = query:lower(), text:lower()
  local score, ti, prev = 0, 1, 0
  for qi = 1, #q do
    local found = t:find(q:sub(qi, qi), ti, true)
    if not found then
      return nil
    end
    score = score + 1
    if found == prev + 1 then
      score = score + 4 -- sequência contínua
    end
    local before = found > 1 and text:sub(found - 1, found - 1) or '/'
    if before:match('[/_%-%.]') then
      score = score + 3 -- início de segmento de caminho
    elseif before == ' ' then
      score = score + 1
    end
    if text:sub(found, found):match('%u') and before:match('%l') then
      score = score + 2 -- transição camelCase
    end
    score = score - math.min(found - ti, 5) * 0.1
    prev, ti = found, found + 1
  end
  local base = text:match('[^/]+$') or text
  if base:lower():find(q, 1, true) then
    score = score + 10
  end
  return score - #text * 0.01
end

local function inside(root, path)
  return path == root or path:sub(1, #root + 1) == root .. '/'
end

--- Lista arquivos do projeto respeitando gitignore e ocultos.
--- Symlink para fora do root não é seguido nem listado.
---@param root string
---@param opts table|nil { show_hidden, limit }
---@return table { files: string[] relativos, truncated, skipped_symlinks }
function M.list_files(root, opts)
  opts = opts or {}
  root = project().normalize(root)
  local rules = project().gitignore_rules(root)
  local files, skipped, truncated = {}, 0, false
  local cap = (opts.limit or MAX_FILES_SCAN) + 1 -- +1 prova o corte
  local queue, qhead = { '' }, 1
  while qhead <= #queue do
    local rel_dir = queue[qhead]
    qhead = qhead + 1
    local abs_dir = rel_dir == '' and root or (root .. '/' .. rel_dir)
    local handle = vim.uv.fs_scandir(abs_dir)
    if handle then
      local entries = {}
      while true do
        local name, kind = vim.uv.fs_scandir_next(handle)
        if not name then
          break
        end
        entries[#entries + 1] = { name = name, kind = kind }
      end
      table.sort(entries, function(a, b)
        return a.name < b.name
      end)
      for _, entry in ipairs(entries) do
        local rel = rel_dir == '' and entry.name or (rel_dir .. '/' .. entry.name)
        local abs = root .. '/' .. rel
        local hidden = entry.name:sub(1, 1) == '.'
        if entry.name == '.git' and rel_dir == '' then
          -- nunca entra no .git
        elseif hidden and not opts.show_hidden then
          -- oculto só com opção explícita
        elseif entry.kind == 'link' then
          local real = vim.uv.fs_realpath(abs)
          local stat = real and vim.uv.fs_stat(real) or nil
          if not real or not inside(root, real) or not stat then
            skipped = skipped + 1
          elseif stat.type == 'file'
            and not project().is_ignored(rules, rel, false)
          then
            files[#files + 1] = rel
          else
            skipped = skipped + 1 -- diretório via symlink não é descido
          end
        elseif entry.kind == 'directory' then
          if not project().is_ignored(rules, rel, true) then
            queue[#queue + 1] = rel
          end
        elseif entry.kind == 'file' then
          if not project().is_ignored(rules, rel, false) then
            files[#files + 1] = rel
          end
        end
        if #files >= cap then
          truncated = true
          qhead = #queue + 1
          break
        end
      end
    end
  end
  if #files > cap - 1 then
    truncated = true
    while #files > cap - 1 do
      table.remove(files)
    end
  end
  return { files = files, truncated = truncated, skipped_symlinks = skipped }
end

local function rank(items, query, limit, text_of)
  local scored = {}
  for _, item in ipairs(items) do
    local text = text_of and text_of(item) or (item.label .. ' ' .. (item.detail or ''))
    local score = M.fuzzy_score(query, text)
    if score and #query >= 3 and not text:lower():find(query:lower(), 1, true)
      and score < #query * 2.5 then
      score = nil -- subsequência fraca demais vira ruído
    end
    if score then
      item.score = score
      scored[#scored + 1] = item
    end
  end
  table.sort(scored, function(a, b)
    if a.score ~= b.score then
      return a.score > b.score
    end
    return a.label < b.label
  end)
  while #scored > limit do
    table.remove(scored)
  end
  return scored
end

function M.file_items(root, query, opts)
  opts = opts or {}
  local listed = M.list_files(root, { show_hidden = opts.show_hidden })
  local items = {}
  for _, rel in ipairs(listed.files) do
    items[#items + 1] = {
      kind = 'file',
      label = rel:match('[^/]+$') or rel,
      detail = rel,
      path = root .. '/' .. rel,
      rel = rel,
    }
  end
  return rank(items, query, opts.limit or 50), listed
end

function M.action_items(query, opts)
  opts = opts or {}
  local actions = require('grandoj.core.actions')
  local optional = require('grandoj.core').state().config.optional_features
  local items = {}
  for _, action in ipairs(actions.list()) do
    if actions.is_enabled(action, optional) then
      items[#items + 1] = {
        kind = 'action',
        label = action.description,
        detail = action.id,
        action_id = action.id,
      }
    end
  end
  if query ~= '' then
    local filtered = {}
    for _, item in ipairs(items) do
      local ok = true
      for token in query:lower():gmatch('%S+') do
        if not item.label:lower():find(token, 1, true) then
          ok = false
        end
      end
      if ok then
        filtered[#filtered + 1] = item
      end
    end
    items = filtered
  end
  return rank(items, query, opts.limit or 30, function(item)
    return item.label
  end)
end

function M.buffer_items(query, opts)
  opts = opts or {}
  local items = {}
  for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
    if info.name ~= '' and vim.bo[info.bufnr].buftype == '' then
      items[#items + 1] = {
        kind = 'buffer',
        label = vim.fn.fnamemodify(info.name, ':t'),
        detail = vim.fn.fnamemodify(info.name, ':~:.'),
        path = info.name,
        bufnr = info.bufnr,
      }
    end
  end
  return rank(items, query, opts.limit or 30)
end

function M.recent_items(query, opts)
  opts = opts or {}
  local seen, items = {}, {}
  local files = project().recents()
  local sources = {}
  vim.list_extend(sources, files)
  vim.list_extend(sources, vim.v.oldfiles or {})
  for _, path in ipairs(sources) do
    if not seen[path] and vim.fn.filereadable(path) == 1 then
      seen[path] = true
      items[#items + 1] = {
        kind = 'recent',
        label = vim.fn.fnamemodify(path, ':t'),
        detail = vim.fn.fnamemodify(path, ':~:.'),
        path = path,
      }
    end
    if #items >= 50 then
      break
    end
  end
  if query == '' then
    while #items > (opts.limit or 30) do
      table.remove(items)
    end
    return items
  end
  return rank(items, query, opts.limit or 30)
end

-- Conteúdo ---------------------------------------------------------------

function M.has_ripgrep()
  return vim.fn.executable('rg') == 1
end

local function rg_args(root, query, opts)
  local args = {
    'rg', '--line-number', '--column', '--no-heading', '--color=never',
    '--max-count=50', '--max-filesize=2M', '--no-require-git', '--no-ignore-parent', '--glob', '!.git',
  }
  if not opts.regex then
    args[#args + 1] = '--fixed-strings'
  end
  if opts.show_hidden then
    args[#args + 1] = '--hidden'
  end
  if opts.case_sensitive then
    args[#args + 1] = '--case-sensitive'
  else
    args[#args + 1] = '--ignore-case'
  end
  args[#args + 1] = '--'
  args[#args + 1] = query
  args[#args + 1] = root
  return args
end

local function short_detail(text, rel)
  -- valor de .env nunca aparece em resultado/preview de busca
  if rel and (require('grandoj.security').is_env_file(rel)
      or require('grandoj.ai_attach').is_secret_path(rel)) then
    text = require('grandoj.security').mask_env_line(vim.trim(text))
  end
  text = require('grandoj.security').display(vim.trim(text))
  if #text > 300 then
    text = text:sub(1, 300) .. '…'
  end
  return text
end

local function parse_rg(root, stdout, limit)
  local items, truncated = {}, false
  for line in (stdout or ''):gmatch('[^\n]+') do
    local rel, lnum, col, text
    if line:sub(1, #root + 1) == root .. '/' then
      rel, lnum, col, text = line:sub(#root + 2):match('^(.-):(%d+):(%d+):(.*)$')
    end
    if rel then
      if #items >= limit then
        truncated = true
        break
      end
      items[#items + 1] = {
        kind = 'content',
        label = ('%s:%s'):format(rel, lnum),
        detail = short_detail(text, rel),
        path = root .. '/' .. rel,
        rel = rel,
        lnum = tonumber(lnum),
        col = tonumber(col),
      }
    end
  end
  return items, truncated
end

local function vim_regex(query, opts)
  local prefix = opts.case_sensitive and '' or '\\c'
  if not query:match('^\\[vmVM]') then
    prefix = prefix .. '\\v'
  end
  return prefix .. query
end

local function line_matches(line, query, opts)
  if opts.regex then
    local ok, pos = pcall(vim.fn.match, line, vim_regex(query, opts))
    return ok and pos >= 0 and pos + 1 or nil
  end
  local hay = opts.case_sensitive and line or line:lower()
  local needle = opts.case_sensitive and query or query:lower()
  return hay:find(needle, 1, true)
end

--- Fallback interno: varre a lista de arquivos em fatias, respeitando
--- gitignore, limite, prazo e cancelamento. Binário é ignorado e contado.
local function fallback_scan(root, query, opts, on_done)
  local listed = M.list_files(root, { show_hidden = opts.show_hidden })
  local items, skipped_binary = {}, 0
  local limit = opts.limit or 200
  local deadline = vim.uv.now() + (opts.timeout_ms or 10000)
  local index, truncated = 1, listed.truncated
  local function finish(cancelled, timed_out)
    on_done({
      items = items,
      truncated = truncated or timed_out or false,
      engine = 'interno (sem ripgrep)',
      skipped_binary = skipped_binary,
      skipped_symlinks = listed.skipped_symlinks,
      cancelled = cancelled or false,
      timed_out = timed_out or false,
    })
  end
  local function slice()
    if opts.cancel and opts.cancel.cancelled then
      return finish(true, false)
    end
    if vim.uv.now() > deadline then
      return finish(false, true)
    end
    local slice_deadline = vim.uv.now() + 25
    while index <= #listed.files and vim.uv.now() <= slice_deadline do
      local rel = listed.files[index]
      index = index + 1
      local abs = root .. '/' .. rel
      local stat = vim.uv.fs_stat(abs)
      if stat and stat.size <= MAX_FILE_BYTES then
        local f = io.open(abs, 'rb')
        if f then
          local content = f:read('*a')
          f:close()
          if content:sub(1, 8192):find('\0', 1, true) then
            skipped_binary = skipped_binary + 1
          else
            local lnum = 0
            for line in (content .. '\n'):gmatch('([^\n]*)\n') do
              lnum = lnum + 1
              local col = line_matches(line, query, opts)
              if col then
                if #items >= limit then
                  truncated = true
                  return finish(false, false)
                end
                items[#items + 1] = {
                  kind = 'content',
                  label = ('%s:%d'):format(rel, lnum),
                  detail = short_detail(line, rel),
                  path = abs,
                  rel = rel,
                  lnum = lnum,
                  col = col,
                }
              end
            end
          end
        end
      end
    end
    if index > #listed.files then
      return finish(false, false)
    end
    vim.schedule(slice)
  end
  vim.schedule(slice) -- primeira fatia também assíncrona: cancelar vale
end

--- Busca de conteúdo assíncrona e cancelável.
---@return table handle com cancel()
function M.content_search_async(root, query, opts, on_done)
  opts = opts or {}
  root = project().normalize(root)
  local handle = { cancelled = false }
  if query == '' then
    vim.schedule(function()
      on_done({ items = {}, engine = M.has_ripgrep() and 'ripgrep' or 'interno (sem ripgrep)' })
    end)
    handle.cancel = function() end
    return handle
  end
  if M.has_ripgrep() and not opts.force_fallback then
    local done = false
    local limit = opts.limit or 200
    local chunks, bytes, line_count, capped = {}, 0, 0, false
    local proc
    proc = vim.system(rg_args(root, query, opts), {
      text = true,
      stdout = function(_, data)
        if not data or capped then
          return
        end
        bytes = bytes + #data
        local _, newlines = data:gsub('\n', '')
        line_count = line_count + newlines
        chunks[#chunks + 1] = data
        if line_count > limit or bytes > 4 * 1024 * 1024 then
          capped = true -- já há resultado bastante: para o processo
          pcall(function()
            proc:kill('sigterm')
          end)
        end
      end,
    }, function(result)
      if done then
        return
      end
      done = true
      vim.schedule(function()
        if handle.cancelled then
          return on_done({ items = {}, engine = 'ripgrep', cancelled = true })
        end
        local items, truncated = parse_rg(root, table.concat(chunks), limit)
        on_done({
          items = items,
          truncated = truncated or capped,
          engine = 'ripgrep',
          timed_out = handle.timed_out or false,
        })
      end)
    end)
    local timer = vim.defer_fn(function()
      if not done then
        handle.timed_out = true
        pcall(function()
          proc:kill('sigterm')
        end)
      end
    end, opts.timeout_ms or 10000)
    handle.cancel = function()
      handle.cancelled = true
      timer:stop()
      pcall(function()
        proc:kill('sigterm')
      end)
    end
    return handle
  end
  opts.cancel = handle
  fallback_scan(root, query, opts, on_done)
  handle.cancel = function()
    handle.cancelled = true
  end
  return handle
end

--- Versão síncrona (testes e substituição), mesmo motor e limites.
function M.content_search_sync(root, query, opts)
  opts = opts or {}
  local result
  local handle = M.content_search_async(root, query, opts, function(r)
    result = r
  end)
  local waited = vim.wait((opts.timeout_ms or 10000) + 5000, function()
    return result ~= nil
  end, 10)
  if not waited then
    handle.cancel()
    return { items = {}, engine = 'ripgrep', timed_out = true, truncated = true }
  end
  return result
end

-- Histórico (somente dados) ----------------------------------------------

local function history_file()
  return vim.fn.stdpath('state') .. '/grandoj-search-history.json'
end

function M.history()
  local content = require('grandoj.security').read_limited(history_file())
  if not content then
    return {}
  end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' then
    return {}
  end
  local clean = {}
  for _, item in ipairs(data) do
    if type(item) == 'table' and type(item.query) == 'string'
        and #clean < 20 then
      clean[#clean + 1] = { query = item.query,
        scope = type(item.scope) == 'string' and item.scope or 'everywhere' }
    end
  end
  return clean
end

function M.record_history(query, scope)
  if not query or query == '' then
    return
  end
  local out = { { query = query, scope = scope or 'everywhere' } }
  for _, item in ipairs(M.history()) do
    if item.query ~= query and #out < 20 then
      out[#out + 1] = item
    end
  end
  -- consulta pode ser o próprio segredo procurado: estado privado
  require('grandoj.security').write_private(history_file(),
    vim.json.encode(out))
end

-- Substituir no projeto ---------------------------------------------------

local function count_occurrences(line, query, opts)
  if opts.regex then
    local count, start = 0, 0
    while true do
      local ok, pos = pcall(vim.fn.match, line, vim_regex(query, opts), start)
      if not ok or pos < 0 then
        break
      end
      count = count + 1
      start = pos + 1
      if count > 1000 then
        break
      end
    end
    return count
  end
  local hay = opts.case_sensitive and line or line:lower()
  local needle = opts.case_sensitive and query or query:lower()
  local count, pos = 0, 1
  while true do
    local found = hay:find(needle, pos, true)
    if not found then
      break
    end
    count = count + 1
    pos = found + #needle
  end
  return count
end

local function replace_line(line, query, replacement, opts)
  if opts.regex then
    local ok, out = pcall(
      vim.fn.substitute,
      line,
      vim_regex(query, opts),
      replacement,
      'g'
    )
    return ok and out or line
  end
  if opts.case_sensitive then
    return (line:gsub(vim.pesc(query), (replacement:gsub('%%', '%%%%'))))
  end
  -- insensível a caixa preservando o restante da linha
  local lower, needle = line:lower(), query:lower()
  local out, pos = {}, 1
  while true do
    local found = lower:find(needle, pos, true)
    if not found then
      out[#out + 1] = line:sub(pos)
      break
    end
    out[#out + 1] = line:sub(pos, found - 1)
    out[#out + 1] = replacement
    pos = found + #needle
  end
  return table.concat(out)
end

--- Substitui com confirmação por arquivo. Nunca em massa silencioso:
--- sem opts.confirm nada é alterado. Buffer modificado é pulado.
---@param opts table { regex, case_sensitive, show_hidden, limit,
---  confirm: fun(rel, count, preview: string[]): boolean }
---@return table summary
function M.replace_in_project(root, query, replacement, opts)
  opts = opts or {}
  root = project().normalize(root)
  local summary = { files_changed = 0, replacements = 0, skipped_modified = {}, cancelled = false }
  if query == '' or type(opts.confirm) ~= 'function' then
    summary.cancelled = true
    return summary
  end
  local found = M.content_search_sync(root, query, {
    regex = opts.regex,
    case_sensitive = opts.case_sensitive,
    show_hidden = opts.show_hidden,
    force_fallback = opts.force_fallback,
    limit = opts.limit or 5000,
    timeout_ms = opts.timeout_ms or 30000,
  })
  local by_file, order = {}, {}
  for _, item in ipairs(found.items) do
    if not by_file[item.path] then
      by_file[item.path] = { rel = item.rel, preview = {} }
      order[#order + 1] = item.path
    end
    local preview = by_file[item.path].preview
    if #preview < 5 then
      preview[#preview + 1] = ('%d: %s'):format(item.lnum, item.detail)
    end
  end
  -- Buffer modificado cujo conteúdo casa é pulado mesmo que o
  -- arquivo em disco ainda não tenha a ocorrência.
  for _, info in ipairs(vim.fn.getbufinfo({ bufloaded = 1 })) do
    if info.name ~= '' and vim.bo[info.bufnr].modified and inside(root, info.name) then
      local rel = info.name:sub(#root + 2)
      local already = false
      for _, skipped in ipairs(summary.skipped_modified) do
        already = already or skipped == rel
      end
      if not already then
        for _, line in ipairs(vim.api.nvim_buf_get_lines(info.bufnr, 0, -1, false)) do
          if count_occurrences(line, query, opts) > 0 then
            summary.skipped_modified[#summary.skipped_modified + 1] = rel
            break
          end
        end
      end
    end
  end
  table.sort(order)
  for _, path in ipairs(order) do
    local bufnr = vim.fn.bufnr(path)
    if bufnr > 0 and vim.bo[bufnr].modified then
      summary.skipped_modified[#summary.skipped_modified + 1] = by_file[path].rel
    else
      local lines = vim.fn.readfile(path)
      local count = 0
      for _, line in ipairs(lines) do
        count = count + count_occurrences(line, query, opts)
      end
      if not require('grandoj.security').inside_root(root, path) then
        -- symlink trocado entre busca e escrita não sai do projeto
        summary.skipped_modified[#summary.skipped_modified + 1] =
          by_file[path].rel .. ' (fora do projeto)'
        goto next_file
      end
      local decision = count > 0 and opts.confirm(by_file[path].rel, count, by_file[path].preview)
      if decision == 'cancel' then
        summary.cancelled = true
        break
      end
      if decision then
        local new_lines = {}
        for _, line in ipairs(lines) do
          new_lines[#new_lines + 1] = replace_line(line, query, replacement, opts)
        end
        if bufnr > 0 and vim.api.nvim_buf_is_loaded(bufnr) then
          vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, new_lines)
          vim.api.nvim_buf_call(bufnr, function()
            vim.cmd('write')
          end)
        else
          vim.fn.writefile(new_lines, path)
        end
        summary.files_changed = summary.files_changed + 1
        summary.replacements = summary.replacements + count
      end
    end
    ::next_file::
  end
  return summary
end

return M
