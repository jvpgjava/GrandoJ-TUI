--- Painel lateral de API do GrandoJ, ao lado do editor, sem sair
--- da IDE: coleções/pastas/requisições em arquivos texto
--- versionáveis no projeto (.bru compatível, .http/.rest também
--- lidos), ambientes com variáveis mascaradas, método/URL/
--- headers/body/auth, enviar, resposta com status/tempo/tamanho/
--- headers/body formatado e histórico sem segredo. Princípios de
--- cliente de API em arquivos (como o Bruno), sem marca nem
--- assets de terceiros. Leve e preguiçoso: só carrega no primeiro
--- uso; integração com a faixa de tool windows é attach(buf, win)
--- + toggle()/open(), clique pelo click(pos).
---
--- Segredo: valor de variável secreta vive só na sessão (prompt
--- mascarado) e nunca é escrito no arquivo do projeto — no
--- ambiente .bru vai só o nome em vars:secret. Curl importado com
--- token literal é convertido para {{variável}} antes de salvar.
--- Escrita fora de localhost confirma (regra do http_client).
local M = {}

local state = {
  buf = nil,
  win = nil,
  prev_win = nil,
  root = nil,
  collection_dir = nil,
  collection = nil,
  env_name = nil,
  env_vars = {},
  session_secrets = {},
  selected = nil, -- entrada da coleção { path, index, name, method }
  request = nil,
  response = nil,
  message = nil,
  sending = false,
  show_history = false,
  show_help = false,
  closed_folders = {},
  line_action = {},
}

local ns = vim.api.nvim_create_namespace('grandoj_http_panel')

local function http()
  return require('grandoj.http_client')
end

local function security()
  return require('grandoj.security')
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'GrandoJ' })
end

local function project_root()
  local ok, root = pcall(function()
    return require('grandoj.workspace.project').root()
  end)
  if ok and type(root) == 'string' and root ~= '' then
    return root
  end
  return vim.fn.getcwd()
end

local function has_marker(dir)
  return vim.uv.fs_stat(dir .. '/bruno.json') ~= nil
end

local function find_collection_dir(root)
  local candidates = { root, root .. '/collections', root .. '/api',
    root .. '/http', root .. '/colecao-api' }
  for _, dir in ipairs(candidates) do
    if has_marker(dir) then
      return dir
    end
  end
  for _, dir in ipairs(candidates) do
    if vim.uv.fs_stat(dir) then
      local found = http().discover_collection(dir)
      if #found.requests > 0 or #found.environments > 0 then
        return dir
      end
    end
  end
  return root
end

local function load_environment()
  state.env_vars = {}
  if not state.collection then
    return
  end
  local chosen = nil
  for _, env in ipairs(state.collection.environments) do
    if env.name == state.env_name then
      chosen = env
    end
  end
  chosen = chosen or state.collection.environments[1]
  if chosen then
    state.env_name = chosen.name
    local content = security().read_limited(chosen.path, 256 * 1024)
    if content then
      state.env_vars = http().parse_bru_env(content)
    end
  else
    state.env_name = nil
  end
  for name, value in pairs(state.session_secrets) do
    state.env_vars[name] = { value = value, secret = true }
  end
end

---@return table variáveis do ambiente ativo (segredo só na sessão)
function M.vars()
  return http().merge_vars(state.env_vars, nil)
end

local function load_selected()
  state.request = nil
  if state.selected then
    local req = http().read_request_file(state.selected.path,
      state.selected.index)
    state.request = req
  end
end

function M.refresh()
  if state.collection_dir then
    state.collection = http().discover_collection(state.collection_dir)
    load_environment()
    if state.selected then
      local still = nil
      for _, entry in ipairs(state.collection.requests) do
        if entry.path == state.selected.path
            and entry.index == state.selected.index then
          still = entry
        end
      end
      state.selected = still or state.collection.requests[1]
    else
      state.selected = state.collection.requests[1]
    end
    load_selected()
  end
  M.render()
end

local function env_summary()
  local names = vim.tbl_keys(state.env_vars)
  table.sort(names)
  local parts = {}
  for _, name in ipairs(names) do
    local entry = state.env_vars[name]
    parts[#parts + 1] = name .. (entry.secret and '•••' or '')
  end
  return #parts > 0 and table.concat(parts, ', ') or 'sem variáveis'
end

function M.render()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local collection = state.collection
    or { name = 'API', requests = {}, environments = {}, errors = {} }
  local lines = {}
  state.line_action = {}
  local function push(line, action)
    lines[#lines + 1] = line
    if action then
      state.line_action[#lines] = action
    end
    return #lines
  end
  push('API — ' .. collection.name)
  push(security().display(state.collection_dir or ''))
  push(('Ambiente: %s (E troca · v variável)'):format(
    state.env_name or 'nenhum'))
  push('  ' .. env_summary())
  if state.message then
    push('— ' .. state.message)
  end
  push('')
  push('Coleção (Enter abre · n nova · i curl · o OpenAPI)')
  if #collection.requests == 0 then
    push('  nenhuma requisição: aperte n para criar a primeira')
    push('  (vira arquivo .bru versionável no projeto)')
  end
  local last_folder = nil
  for _, entry in ipairs(collection.requests) do
    if entry.folder ~= last_folder then
      last_folder = entry.folder
      if entry.folder ~= '' then
        local closed = state.closed_folders[entry.folder]
        push(('  %s %s/'):format(closed and '▸' or '▾', entry.folder),
          { kind = 'folder', folder = entry.folder })
      end
    end
    if not state.closed_folders[entry.folder] then
      local selected = state.selected
        and state.selected.path == entry.path
        and state.selected.index == entry.index
      push(('  %s %-6s %s'):format(selected and '●' or '○',
        entry.method, entry.name),
        { kind = 'request', entry = entry })
    end
  end
  for _, err in ipairs(collection.errors or {}) do
    push('  ! ' .. err)
  end
  push('')
  if state.request then
    push('Requisição (e edita o arquivo · c copia curl mascarado)')
    for _, line in ipairs(vim.split(
        http().display_request(state.request, M.vars()), '\n',
        { plain = true })) do
      push('  ' .. line:sub(1, 200))
    end
    push(state.sending and '  [ enviando… ]' or '  [ Enviar ]  (s)',
      { kind = 'send' })
  else
    push('Requisição: selecione uma na coleção')
  end
  push('')
  if state.response then
    local response = state.response
    push(('Resposta: HTTP %s %s · %d ms · %d bytes (f completa)')
      :format(tostring(response.status), response.status_text or '',
        response.duration_ms or 0, response.size_bytes or 0))
    for idx, header in ipairs(response.headers or {}) do
      if idx > 12 then
        push('  …')
        break
      end
      local value = http().is_secret_name(header.name) and '•••'
        or header.value
      push('  ' .. header.name .. ': ' .. tostring(value):sub(1, 160))
    end
    push('  — corpo —')
    local body = response.body_display or response.body or ''
    local ok, decoded = pcall(vim.json.decode, body)
    if ok and type(decoded) == 'table' then
      body = http().pretty_json(decoded)
    end
    local body_lines = vim.split(body, '\n', { plain = true })
    for idx = 1, math.min(#body_lines, 40) do
      push('  ' .. body_lines[idx]:sub(1, 200))
    end
    if #body_lines > 40 then
      push(('  … (%d linhas; f abre a resposta completa)')
        :format(#body_lines - 40))
    end
  else
    push('Resposta: nada enviado ainda nesta sessão')
  end
  if state.show_history then
    push('')
    push('Histórico (sem segredo)')
    local entries = http().history()
    if #entries == 0 then
      push('  nenhum envio')
    end
    for idx = 1, math.min(#entries, 8) do
      local entry = entries[idx]
      push(('  %s %s → %s · %d ms'):format(entry.method or '',
        entry.url or '', tostring(entry.status),
        entry.duration_ms or 0))
    end
  end
  push('')
  if state.show_help then
    push('Enter abre/envia · s envia · e edita arquivo · n nova')
    push('d apaga · E ambiente · v variável · c curl mascarado')
    push('i importa curl do registro · o importa OpenAPI JSON')
    push('X exporta coleção · h histórico · f resposta · R atualiza')
    push('q fecha · ? ajuda')
  else
    push('s envia · e edita · n nova · E ambiente · h histórico · ? ajuda · q fecha')
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, security().lines(lines))
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  pcall(vim.api.nvim_buf_add_highlight, buf, ns, 'GrandoJAccent',
    0, 0, -1)
  for line, action in pairs(state.line_action) do
    if action.kind == 'request' and state.selected
        and action.entry.path == state.selected.path
        and action.entry.index == state.selected.index then
      pcall(vim.api.nvim_buf_add_highlight, buf, ns,
        'GrandoJToolWindowActive', line - 1, 0, -1)
    end
  end
end

-- Seleção, ambiente, variáveis ------------------------------------------------

---@param path string
---@param index integer|nil
---@return boolean
function M.select(path, index)
  if not state.collection then
    return false
  end
  for _, entry in ipairs(state.collection.requests) do
    if entry.path == path and entry.index == (index or 1) then
      state.selected = entry
      load_selected()
      M.render()
      return true
    end
  end
  return false
end

---@param name string
---@return boolean ok, string|nil err
function M.set_environment(name)
  if not state.collection then
    return false, 'painel de API ainda não aberto'
  end
  for _, env in ipairs(state.collection.environments) do
    if env.name == name then
      state.env_name = name
      load_environment()
      state.message = 'ambiente: ' .. name
      M.render()
      return true, nil
    end
  end
  return false, 'ambiente não encontrado: ' .. tostring(name)
end

function M.cycle_environment()
  local envs = state.collection and state.collection.environments or {}
  if #envs == 0 then
    state.message = 'nenhum ambiente: v cria a primeira variável'
    M.render()
    return nil
  end
  local next_index = 1
  for idx, env in ipairs(envs) do
    if env.name == state.env_name then
      next_index = idx % #envs + 1
    end
  end
  M.set_environment(envs[next_index].name)
  return state.env_name
end

--- Define variável do ambiente. Secreta: valor só na sessão, no
--- arquivo vai só o nome. Comum: escrita no environments/<env>.bru.
---@param name string
---@param value string
---@param opts table|nil { secret: boolean }
---@return boolean ok, string|nil err
function M.set_var(name, value, opts)
  opts = opts or {}
  if type(name) ~= 'string' or not name:match('^[%w_][%w_.-]*$') then
    return false, 'nome de variável inválido: ' .. vim.inspect(name)
  end
  local secret = opts.secret == true or http().is_secret_name(name)
  if secret then
    state.session_secrets[name] = value
  end
  state.env_vars[name] = { value = value, secret = secret }
  if not state.collection_dir then
    return true, nil
  end
  local env_name = state.env_name or 'local'
  local dir = state.collection_dir .. '/environments'
  vim.fn.mkdir(dir, 'p')
  local path = dir .. '/' .. http().sanitize_filename(env_name) .. '.bru'
  local file = io.open(path, 'w')
  if not file then
    return false, 'não consegui gravar ' .. path
  end
  file:write(http().to_bru_env(state.env_vars))
  file:close()
  state.env_name = env_name
  state.message = ('variável %s %s'):format(name,
    secret and 'guardada só nesta sessão (nome no arquivo)'
      or 'salva em environments/' .. env_name .. '.bru')
  M.refresh()
  return true, nil
end

local function prompt_var()
  vim.ui.input({ prompt = 'Variável do ambiente: ' }, function(name)
    if not name or vim.trim(name) == '' then
      return
    end
    name = vim.trim(name)
    if http().is_secret_name(name) then
      local value = vim.fn.inputsecret(
        'Valor de ' .. name .. ' (só nesta sessão): ')
      if value ~= '' then
        local ok, err = M.set_var(name, value, { secret = true })
        if not ok then
          notify(err, vim.log.levels.ERROR)
        end
      end
    else
      vim.ui.input({ prompt = 'Valor de ' .. name .. ': ' },
        function(value)
          if value ~= nil then
            local ok, err = M.set_var(name, value)
            if not ok then
              notify(err, vim.log.levels.ERROR)
            end
          end
        end)
    end
  end)
end

-- Enviar ------------------------------------------------------------------------

local function referenced_vars(req)
  local names, seen = {}, {}
  local function scan(text)
    for name in tostring(text or ''):gmatch('{{%s*([^{}]+)%s*}}') do
      name = vim.trim(name)
      if not seen[name] and not name:match('^%$env%.')
          and not name:match('^process%.env%.') then
        seen[name] = true
        names[#names + 1] = name
      end
    end
  end
  scan(req.url)
  scan(req.body)
  for _, header in ipairs(req.headers or {}) do
    scan(header.value)
  end
  local auth = req.auth or {}
  scan(auth.token)
  scan(auth.password)
  scan(auth.value)
  scan(auth.username)
  return names
end

--- Pede segredo faltante com prompt mascarado (só sessão).
local function ensure_secrets(req, opts)
  if opts.no_prompt then
    return
  end
  local vars = M.vars()
  for _, name in ipairs(referenced_vars(req)) do
    local entry = vars[name]
    local empty_secret = entry and entry.secret and entry.value == ''
    local missing_secret = not entry and http().is_secret_name(name)
    if empty_secret or missing_secret then
      local value = vim.fn.inputsecret(
        'Valor de ' .. name .. ' (só nesta sessão): ')
      if value ~= '' then
        state.session_secrets[name] = value
        state.env_vars[name] = { value = value, secret = true }
      end
    end
  end
end

---@param opts table|nil { sync, confirmed, confirm, vars, no_prompt, timeout_ms }
---@return table|nil response, string|nil err (nil no envio assíncrono)
function M.send_current(opts)
  opts = opts or {}
  if not state.request then
    state.message = 'selecione uma requisição primeiro'
    M.render()
    return nil, state.message
  end
  ensure_secrets(state.request, opts)
  local send_opts = vim.tbl_extend('force', {}, opts,
    { vars = http().merge_vars(M.vars(), opts.vars) })
  if opts.sync then
    local response, err = http().send(state.request, send_opts)
    state.response = response
    state.message = response
      and ('HTTP %s em %d ms'):format(tostring(response.status),
        response.duration_ms)
      or err
    M.render()
    return response, err
  end
  state.sending = true
  M.render()
  http().send_async(state.request, send_opts, function(response, err)
    state.sending = false
    state.response = response
    state.message = response
      and ('HTTP %s em %d ms'):format(tostring(response.status),
        response.duration_ms)
      or err
    M.render()
  end)
  return nil, nil
end

-- Criar, importar, exportar, apagar --------------------------------------------

local function ensure_collection_dir()
  if not state.collection_dir then
    state.root = state.root or project_root()
    state.collection_dir = find_collection_dir(state.root)
  end
  local collection = http().discover_collection(state.collection_dir)
  if #collection.requests == 0 and not has_marker(state.collection_dir)
      and state.collection_dir == state.root then
    state.collection_dir = state.root .. '/colecao-api'
  end
  vim.fn.mkdir(state.collection_dir, 'p')
  return state.collection_dir
end

--- Troca segredo literal por {{variável}} e guarda o valor na sessão.
local function sanitize_secrets(req)
  local function placeholder(field, value)
    if type(value) == 'string' and value ~= ''
        and not value:match('^{{') then
      state.session_secrets[field] = value
      state.env_vars[field] = { value = value, secret = true }
      return '{{' .. field .. '}}'
    end
    return value
  end
  local auth = req.auth or {}
  if auth.type == 'bearer' then
    auth.token = placeholder('token', auth.token)
  elseif auth.type == 'basic' then
    auth.password = placeholder('password', auth.password)
  elseif auth.type == 'apikey' then
    auth.value = placeholder('apiKey', auth.value)
  end
  for _, header in ipairs(req.headers or {}) do
    if http().is_secret_name(header.name)
        or header.name:lower() == 'authorization'
        or header.name:lower() == 'cookie' then
      local name = header.name:lower():gsub('[^%w]', '_')
      header.value = placeholder(name, header.value)
    end
  end
  return req
end

---@param name string
---@param method string|nil
---@param url string|nil
---@param folder string|nil subpasta da coleção
---@return string|nil path, string|nil err
function M.new_request(name, method, url, folder)
  local dir = ensure_collection_dir()
  if folder and folder ~= '' then
    dir = dir .. '/' .. http().sanitize_filename(folder)
  end
  local req = sanitize_secrets({
    name = name, method = (method or 'GET'):upper(),
    url = url or '{{baseUrl}}/', headers = {}, body = '',
    auth = { type = 'none' },
  })
  local written, errors = http().write_collection(dir, { req })
  local path = written[#written]
  if not path or not path:match('%.bru$') then
    return nil, errors[1] or 'não consegui criar a requisição'
  end
  state.message = 'criada: ' .. path:sub(#state.collection_dir + 2)
  M.refresh()
  M.select(path, 1)
  return path, nil
end

local function prompt_new()
  vim.ui.input({ prompt = 'Nome da requisição: ' }, function(name)
    if not name or vim.trim(name) == '' then
      return
    end
    vim.ui.select({ 'GET', 'POST', 'PUT', 'PATCH', 'DELETE' },
      { prompt = 'Método:' }, function(method)
        if not method then
          return
        end
        vim.ui.input({ prompt = 'URL: ', default = '{{baseUrl}}/' },
          function(url)
            if url == nil then
              return
            end
            local folder = state.selected and state.selected.folder
              or nil
            local path, err = M.new_request(vim.trim(name), method,
              vim.trim(url), folder ~= '' and folder or nil)
            if not path then
              notify(err, vim.log.levels.ERROR)
            end
          end)
      end)
  end)
end

---@param text string|nil nil usa o registro sem nome
---@return string|nil path, string[] errors
function M.import_curl(text)
  local req, errors = http().parse_curl(text or vim.fn.getreg('"'))
  if not req then
    state.message = errors[1] or 'curl inválido'
    M.render()
    return nil, errors
  end
  sanitize_secrets(req)
  local dir = ensure_collection_dir()
  local written, write_errors = http().write_collection(dir, { req })
  vim.list_extend(errors, write_errors)
  local path = written[#written]
  if path and path:match('%.bru$') then
    state.message = 'curl importado: '
      .. path:sub(#state.collection_dir + 2)
      .. ' (segredo virou {{variável}})'
    M.refresh()
    M.select(path, 1)
    return path, errors
  end
  state.message = errors[#errors] or 'não consegui importar o curl'
  M.render()
  return nil, errors
end

---@param path string arquivo OpenAPI JSON
---@return integer escritas, string[] errors
function M.import_openapi(path)
  local content, err = security().read_limited(
    vim.fn.expand(path), 4 * 1024 * 1024)
  if not content then
    state.message = err
    M.render()
    return 0, { err }
  end
  local requests, errors = http().parse_openapi(content)
  if #requests == 0 then
    state.message = errors[1] or 'OpenAPI sem operações'
    M.render()
    return 0, errors
  end
  local dir = ensure_collection_dir()
  local written, write_errors = http().write_collection(dir, requests)
  vim.list_extend(errors, write_errors)
  local count = 0
  for _, file in ipairs(written) do
    if file:match('%.bru$') then
      count = count + 1
    end
  end
  state.message = ('OpenAPI importado: %d requisição(ões) .bru')
    :format(count)
  M.refresh()
  return count, errors
end

---@param dir string destino
---@return integer escritas, string[] errors
function M.export_collection(dir)
  if not state.collection then
    return 0, { 'painel de API ainda não aberto' }
  end
  local requests = {}
  for _, entry in ipairs(state.collection.requests) do
    local req = http().read_request_file(entry.path, entry.index)
    if req then
      requests[#requests + 1] = sanitize_secrets(req)
    end
  end
  local written, errors = http().write_collection(
    vim.fn.expand(dir), requests,
    { name = state.collection.name })
  local count = 0
  for _, file in ipairs(written) do
    if file:match('%.bru$') then
      count = count + 1
    end
  end
  state.message = ('coleção exportada: %d requisição(ões) para %s')
    :format(count, dir)
  M.render()
  return count, errors
end

---@param path string destino .json
---@return boolean ok, string|nil err
function M.export_openapi(path)
  if not state.collection then
    return false, 'painel de API ainda não aberto'
  end
  local requests = {}
  for _, entry in ipairs(state.collection.requests) do
    local req = http().read_request_file(entry.path, entry.index)
    if req then
      requests[#requests + 1] = sanitize_secrets(req)
    end
  end
  local target = vim.fn.expand(path)
  local ok = vim.fn.writefile(vim.split(http().to_openapi(requests,
    { title = state.collection.name }), '\n'), target) == 0
  state.message = ok and ('OpenAPI exportado: ' .. target)
    or ('não consegui escrever ' .. target)
  M.render()
  return ok, ok and nil or state.message
end

---@param opts table|nil { confirm: fun(msg): boolean }
---@return boolean ok, string|nil err
function M.delete_selected(opts)
  opts = opts or {}
  if not state.selected then
    return false, 'nenhuma requisição selecionada'
  end
  local entry = state.selected
  local msg = 'Apagar o arquivo ' .. entry.rel .. '?'
  local allowed
  if type(opts.confirm) == 'function' then
    allowed = opts.confirm(msg) == true
  else
    allowed = vim.fn.confirm(msg, '&Apagar\n&Cancelar', 2) == 1
  end
  if not allowed then
    return false, 'cancelado'
  end
  if not vim.uv.fs_unlink(entry.path) then
    return false, 'não consegui apagar ' .. entry.path
  end
  state.selected = nil
  state.message = 'apagada: ' .. entry.rel
  M.refresh()
  return true, nil
end

local function edit_selected()
  if not state.selected then
    return
  end
  local entry = state.selected
  local target = state.prev_win
  if not target or not vim.api.nvim_win_is_valid(target)
      or target == state.win then
    vim.cmd('botright vertical split')
    target = vim.api.nvim_get_current_win()
  else
    vim.api.nvim_set_current_win(target)
  end
  vim.cmd('edit ' .. vim.fn.fnameescape(entry.path))
  if state.request and state.request._line_start then
    pcall(vim.api.nvim_win_set_cursor, target,
      { state.request._line_start, 0 })
  end
end

local function activate(line)
  local action = state.line_action[line]
  if not action then
    return
  end
  if action.kind == 'request' then
    state.selected = action.entry
    load_selected()
    M.render()
  elseif action.kind == 'folder' then
    state.closed_folders[action.folder] =
      not state.closed_folders[action.folder]
    M.render()
  elseif action.kind == 'send' then
    M.send_current()
  end
end

---@param pos table getmousepos()
function M.click(pos)
  if pos.line > 0 and state.buf
      and vim.api.nvim_buf_is_valid(state.buf)
      and pos.line <= vim.api.nvim_buf_line_count(state.buf) then
    if vim.api.nvim_win_is_valid(pos.winid) then
      vim.api.nvim_set_current_win(pos.winid)
      vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
    end
    activate(pos.line)
  end
end

--- Liga o painel a um buffer/janela existentes (tool window).
---@param buf integer
---@param win integer|nil
function M.attach(buf, win)
  state.buf = buf
  state.win = win or state.win
  vim.bo[buf].filetype = 'grandoj-http'
  local opts = { buffer = buf, silent = true, nowait = true }
  local function map(key, fn, desc)
    vim.keymap.set('n', key, fn,
      vim.tbl_extend('force', opts, { desc = desc }))
  end
  map('<CR>', function()
    activate(vim.api.nvim_win_get_cursor(0)[1])
  end, 'GrandoJ API: abrir/enviar')
  map('s', function() M.send_current() end, 'GrandoJ API: enviar')
  map('e', edit_selected, 'GrandoJ API: editar arquivo')
  map('n', prompt_new, 'GrandoJ API: nova requisição')
  map('d', function()
    local ok, err = M.delete_selected()
    if not ok and err ~= 'cancelado' then
      notify(err, vim.log.levels.ERROR)
    end
  end, 'GrandoJ API: apagar requisição')
  map('E', function() M.cycle_environment() end,
    'GrandoJ API: trocar ambiente')
  map('v', prompt_var, 'GrandoJ API: variável do ambiente')
  map('c', function()
    if state.request then
      local command = http().to_curl(state.request, { vars = M.vars() })
      vim.fn.setreg('"', command)
      state.message = 'curl mascarado copiado para o registro'
      M.render()
    end
  end, 'GrandoJ API: copiar curl mascarado')
  map('i', function()
    local _, errors = M.import_curl()
    for _, warning in ipairs(errors) do
      notify(warning, vim.log.levels.WARN)
    end
  end, 'GrandoJ API: importar curl do registro')
  map('o', function()
    vim.ui.input({ prompt = 'Arquivo OpenAPI JSON: ' }, function(path)
      if path and vim.trim(path) ~= '' then
        M.import_openapi(vim.trim(path))
      end
    end)
  end, 'GrandoJ API: importar OpenAPI')
  map('X', function()
    vim.ui.input({ prompt = 'Exportar coleção para a pasta: ' },
      function(dir)
        if dir and vim.trim(dir) ~= '' then
          M.export_collection(vim.trim(dir))
        end
      end)
  end, 'GrandoJ API: exportar coleção')
  map('h', function()
    state.show_history = not state.show_history
    M.render()
  end, 'GrandoJ API: histórico')
  map('f', function()
    if state.response then
      http().show_response(state.response)
    end
  end, 'GrandoJ API: resposta completa')
  map('R', function() M.refresh() end, 'GrandoJ API: atualizar')
  map('?', function()
    state.show_help = not state.show_help
    M.render()
  end, 'GrandoJ API: ajuda')
  map('q', function() M.close() end, 'GrandoJ API: fechar')
  M.render()
end

---@param root string|nil projeto ou pasta da coleção
---@return integer win
function M.open(root)
  state.root = root and vim.fn.fnamemodify(root, ':p'):gsub('/+$', '')
    or state.root or project_root()
  if root or not state.collection_dir then
    state.collection_dir = find_collection_dir(state.root)
  end
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_set_current_win(state.win)
    M.refresh()
    return state.win
  end
  state.prev_win = vim.api.nvim_get_current_win()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    state.buf = vim.api.nvim_create_buf(false, true)
    vim.bo[state.buf].buftype = 'nofile'
    vim.bo[state.buf].bufhidden = 'hide'
    vim.bo[state.buf].swapfile = false
    pcall(vim.api.nvim_buf_set_name, state.buf, 'grandoj://api')
  end
  local width = math.max(36, math.min(52,
    math.floor(vim.o.columns * 0.42)))
  vim.cmd('topleft vertical ' .. width .. 'split')
  state.win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(state.win, state.buf)
  vim.wo[state.win].number = false
  vim.wo[state.win].relativenumber = false
  vim.wo[state.win].signcolumn = 'no'
  vim.wo[state.win].winfixwidth = true
  vim.wo[state.win].wrap = false
  vim.wo[state.win].winhighlight =
    'Normal:GrandoJPanel,NormalNC:GrandoJPanel,EndOfBuffer:GrandoJPanel'
  vim.wo[state.win].winbar = '%#GrandoJPanelTitle# API %*%=%940005@v:lua.grandoj_close_click@%#GrandoJTabClose# [×] %*%X'
  M.attach(state.buf, state.win)
  M.refresh()
  return state.win
end

function M.close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, false)
  end
  state.win = nil
  if state.prev_win and vim.api.nvim_win_is_valid(state.prev_win) then
    vim.api.nvim_set_current_win(state.prev_win)
  end
end

---@param root string|nil
---@return boolean aberto
function M.toggle(root)
  if state.win and vim.api.nvim_win_is_valid(state.win) and not root then
    M.close()
    return false
  end
  M.open(root)
  return true
end

---@return boolean
function M.is_open()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

---@return table estado para integração/testes (sem valor de segredo)
function M.state()
  local lines = {}
  if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    lines = vim.api.nvim_buf_get_lines(state.buf, 0, -1, false)
  end
  local env_names = {}
  if state.collection then
    for _, env in ipairs(state.collection.environments) do
      env_names[#env_names + 1] = env.name
    end
  end
  return {
    open = M.is_open(),
    buf = state.buf,
    win = state.win,
    root = state.root,
    collection_dir = state.collection_dir,
    collection_name = state.collection and state.collection.name,
    request_count = state.collection
      and #state.collection.requests or 0,
    environments = env_names,
    env_name = state.env_name,
    selected = state.selected and state.selected.name or nil,
    selected_path = state.selected and state.selected.path or nil,
    method = state.request and state.request.method or nil,
    response_status = state.response and state.response.status or nil,
    message = state.message,
    lines = lines,
  }
end

function M.teardown()
  M.close()
  state.session_secrets = {}
  state.response = nil
end

return M
