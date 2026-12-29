--- REPL integrado: interpretador detectado no PATH, painel de
--- terminal próprio e envio de linha, seleção ou arquivo.
--- REPL executa código do projeto (import local, arquivo enviado):
--- iniciar exige workspace confiável ou confirmação explícita,
--- e nada é iniciado sozinho na abertura. Comando em lista de
--- argumentos, nunca shell; linguagem sem interpretador no PATH
--- é declarada ausente, sem download silencioso.
local M = {}

local state = { config = nil, sessions = {} }

local function echo(msg, level)
  vim.api.nvim_echo({ { require('grandoj.security').display(msg),
    level } }, true, {})
end

--- Registro de REPLs conhecidos. candidates em ordem de
--- preferência; o primeiro executável no PATH vence.
M.registry = {
  python = { label = 'Python', filetypes = { 'python' },
    extensions = { 'py' },
    candidates = { { 'python3', '-i' }, { 'python', '-i' } } },
  node = { label = 'Node.js', filetypes = { 'javascript',
      'typescript', 'javascriptreact', 'typescriptreact' },
    extensions = { 'js', 'mjs', 'cjs', 'ts' },
    candidates = { { 'node' } } },
  ruby = { label = 'Ruby', filetypes = { 'ruby' },
    extensions = { 'rb' }, candidates = { { 'irb' } } },
  php = { label = 'PHP', filetypes = { 'php' },
    extensions = { 'php' }, candidates = { { 'php', '-a' } } },
  lua = { label = 'Lua', filetypes = { 'lua' },
    extensions = { 'lua' },
    candidates = { { 'lua' }, { 'luajit' } } },
  r = { label = 'R', filetypes = { 'r' },
    extensions = { 'r', 'R' },
    candidates = { { 'R', '--no-save', '--quiet' } } },
  julia = { label = 'Julia', filetypes = { 'julia' },
    extensions = { 'jl' }, candidates = { { 'julia' } } },
  elixir = { label = 'Elixir', filetypes = { 'elixir' },
    extensions = { 'ex', 'exs' }, candidates = { { 'iex' } } },
  haskell = { label = 'Haskell', filetypes = { 'haskell' },
    extensions = { 'hs' }, candidates = { { 'ghci' } } },
  ocaml = { label = 'OCaml', filetypes = { 'ocaml' },
    extensions = { 'ml' }, candidates = { { 'ocaml' } } },
  scala = { label = 'Scala', filetypes = { 'scala' },
    extensions = { 'scala', 'sc' },
    candidates = { { 'scala-cli', 'repl' }, { 'scala' } } },
  kotlin = { label = 'Kotlin', filetypes = { 'kotlin' },
    extensions = { 'kt', 'kts' },
    candidates = { { 'kotlin' }, { 'kotlinc' } } },
  groovy = { label = 'Groovy', filetypes = { 'groovy' },
    extensions = { 'groovy' }, candidates = { { 'groovysh' } } },
  sqlite = { label = 'SQLite', filetypes = { 'sql' },
    extensions = { 'sql' }, candidates = { { 'sqlite3' } } },
}

local by_filetype, by_extension = {}, {}
for id, def in pairs(M.registry) do
  for _, ft in ipairs(def.filetypes) do
    by_filetype[ft] = id
  end
  for _, ext in ipairs(def.extensions) do
    by_extension[ext] = id
  end
end

---@param id string
---@return string[]|nil cmd comando detectado no PATH
function M.command_for(id)
  local def = M.registry[id]
  if not def then
    return nil
  end
  for _, candidate in ipairs(def.candidates) do
    if vim.fn.executable(candidate[1]) == 1 then
      return vim.deepcopy(candidate)
    end
  end
  return nil
end

---@return table[] linguagens { id, label, cmd|nil, available }
function M.detect()
  local out = {}
  for id, def in pairs(M.registry) do
    local cmd = M.command_for(id)
    out[#out + 1] = { id = id, label = def.label, cmd = cmd,
      available = cmd ~= nil }
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

---@param filetype string|nil
---@param path string|nil
---@return string|nil id da linguagem
function M.for_buffer(filetype, path)
  if filetype and by_filetype[filetype] then
    return by_filetype[filetype]
  end
  local ext = path and path:match('%.([%w]+)$')
  return ext and by_extension[ext] or nil
end

local function project_root()
  local ok, project = pcall(require, 'grandoj.workspace.project')
  return ok and project.root() or vim.fn.getcwd()
end

local function is_running(session)
  return session and session.job_id
    and vim.fn.jobwait({ session.job_id }, 0)[1] == -1
end

---@param id string
---@return table|nil session viva da linguagem
function M.session(id)
  local session = state.sessions[id]
  if session and is_running(session)
      and vim.api.nvim_buf_is_valid(session.buf) then
    return session
  end
  return nil
end

---@return table[] sessões { id, label, running, buf }
function M.list()
  local out = {}
  for id, session in pairs(state.sessions) do
    out[#out + 1] = { id = id, label = session.label,
      running = is_running(session), buf = session.buf,
      cmd = session.cmd, cwd = session.cwd }
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

local function show(session)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_buf(win) == session.buf then
      vim.api.nvim_set_current_win(win)
      return session
    end
  end
  vim.cmd('botright 12split')
  vim.api.nvim_win_set_buf(0, session.buf)
  return session
end

--- Inicia (ou reusa) o REPL da linguagem num painel de terminal.
---@param id string|nil padrão: linguagem do buffer atual
---@param opts table|nil { root=string, confirm=boolean|function,
---   show=boolean }
---@return table|nil session, string|nil err
function M.start(id, opts)
  opts = opts or {}
  id = id or M.for_buffer(vim.bo.filetype,
    vim.api.nvim_buf_get_name(0))
  if not id or not M.registry[id] then
    return nil, 'linguagem de REPL desconhecida: ' .. tostring(id)
      .. ' (conhecidas: ' .. table.concat(
        vim.tbl_keys(M.registry), ', ') .. ')'
  end
  local existing = M.session(id)
  if existing then
    if opts.show ~= false then show(existing) end
    return existing
  end
  local cmd = M.command_for(id)
  if not cmd then
    local names = {}
    for _, candidate in ipairs(M.registry[id].candidates) do
      names[#names + 1] = candidate[1]
    end
    return nil, ('REPL %s ausente no PATH (procurei: %s);'
      .. ' instale o interpretador — nada é baixado sozinho')
      :format(M.registry[id].label, table.concat(names, ', '))
  end
  local root = opts.root or project_root()
  if not require('grandoj.workspace.trust').is_trusted(root) then
    local allowed = opts.confirm == true
      or (type(opts.confirm) == 'function'
        and opts.confirm(root) == true)
      or (opts.confirm == nil and vim.fn.confirm(
        ('Workspace não confiável: iniciar o REPL %s pode'
          .. ' executar código do projeto. Continuar?')
          :format(M.registry[id].label),
        '&Sim\n&Não', 2) == 1)
    if not allowed then
      return nil, 'REPL não iniciado: workspace não confiável'
        .. ' (confie com :GrandoJTrust ou confirme)'
    end
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'hide'
  vim.bo[buf].swapfile = false
  local session = { id = id, label = M.registry[id].label,
    buf = buf, cmd = cmd, cwd = root }
  local job, term_buf
  vim.api.nvim_buf_call(buf, function()
    job = vim.fn.termopen(cmd, { cwd = root,
      on_exit = function(_, code)
        session.exit_code = code
      end })
    term_buf = vim.api.nvim_get_current_buf()
  end)
  if not job or job <= 0 then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    return nil, 'não consegui iniciar ' .. table.concat(cmd, ' ')
  end
  session.job_id = job
  if term_buf and term_buf ~= buf
      and vim.api.nvim_buf_is_valid(term_buf) then
    session.buf = term_buf
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    vim.bo[session.buf].bufhidden = 'hide'
    vim.bo[session.buf].swapfile = false
  end
  pcall(vim.api.nvim_buf_set_name, session.buf,
    'grandoj://repl/' .. id)
  state.sessions[id] = session
  if opts.show ~= false then
    show(session)
  end
  return session
end

---@param id string|nil padrão: linguagem do buffer atual
---@return boolean stopped, string|nil err
function M.stop(id)
  id = id or M.for_buffer(vim.bo.filetype,
    vim.api.nvim_buf_get_name(0))
  local session = id and state.sessions[id]
  if not session then
    return false, 'nenhum REPL ' .. tostring(id) .. ' iniciado'
  end
  if is_running(session) then
    vim.fn.jobstop(session.job_id)
  end
  state.sessions[id] = nil
  return true
end

--- Envia texto ao REPL (inicia se preciso, com a mesma regra de
--- confiança). O texto vai como está, com newline final: quem
--- interpreta é o interpretador, no painel visível.
---@param text string
---@param opts table|nil { id=string, root=string, confirm=any }
---@return boolean ok, string|nil err
function M.send(text, opts)
  opts = opts or {}
  if not text or vim.trim(text) == '' then
    return false, 'nada para enviar ao REPL'
  end
  local id = opts.id or M.for_buffer(vim.bo.filetype,
    vim.api.nvim_buf_get_name(0))
  local session, err = M.start(id,
    { root = opts.root, confirm = opts.confirm,
      show = opts.show })
  if not session then
    return false, err
  end
  vim.api.nvim_chan_send(session.job_id,
    text:gsub('\r\n', '\n'):gsub('\n*$', '') .. '\n')
  return true
end

---@param opts table|nil
---@return boolean ok, string|nil err
function M.send_line(opts)
  return M.send(vim.api.nvim_get_current_line(), opts)
end

--- Seleção visual (marcas '< e '>) ou intervalo dado.
---@param opts table|nil { first=integer, last=integer }
---@return boolean ok, string|nil err
function M.send_selection(opts)
  opts = opts or {}
  local first = opts.first or vim.fn.line("'<")
  local last = opts.last or vim.fn.line("'>")
  if first < 1 or last < first then
    return false, 'nenhuma seleção para enviar'
  end
  local lines = vim.api.nvim_buf_get_lines(
    0, first - 1, last, false)
  return M.send(table.concat(lines, '\n'), opts)
end

--- Arquivo inteiro do buffer, com teto declarado. Vai o conteúdo,
--- não um comando de carga: funciona em qualquer REPL, mas bloco
--- indentado pode precisar de linha em branco no interpretador —
--- o painel mostra exatamente o que aconteceu.
---@param opts table|nil { max_lines=integer }
---@return boolean ok, string|nil err
function M.send_file(opts)
  opts = opts or {}
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local max_lines = opts.max_lines or 2000
  if #lines > max_lines then
    return false, ('arquivo com %d linhas passa do teto de envio'
      .. ' (%d); envie a seleção'):format(#lines, max_lines)
  end
  return M.send(table.concat(lines, '\n'), opts)
end

---@return string[]
function M.health_lines()
  local available, missing = {}, {}
  for _, lang in ipairs(M.detect()) do
    if lang.available then
      available[#available + 1] = lang.id
    else
      missing[#missing + 1] = lang.id
    end
  end
  local lines = { 'repl disponíveis: '
    .. (#available > 0 and table.concat(available, ', ')
      or 'nenhum') }
  if #missing > 0 then
    lines[#lines + 1] = 'repl ausentes no PATH: '
      .. table.concat(missing, ', ')
  end
  lines[#lines + 1] = 'repl só inicia por ação explícita e exige'
    .. ' workspace confiável ou confirmação'
  return lines
end

M.actions = {
  { id = 'grandoj.repl.start',
    description = 'REPL: iniciar o da linguagem atual',
    callback = function()
      local session, err = M.start()
      if not session then echo(tostring(err), 'WarningMsg') end
    end },
  { id = 'grandoj.repl.send-line',
    description = 'REPL: enviar linha atual',
    callback = function()
      local ok, err = M.send_line()
      if not ok then echo(tostring(err), 'WarningMsg') end
    end },
  { id = 'grandoj.repl.send-selection',
    description = 'REPL: enviar seleção',
    callback = function()
      local ok, err = M.send_selection()
      if not ok then echo(tostring(err), 'WarningMsg') end
    end },
  { id = 'grandoj.repl.send-file',
    description = 'REPL: enviar arquivo inteiro',
    callback = function()
      local ok, err = M.send_file()
      if not ok then echo(tostring(err), 'WarningMsg') end
    end },
  { id = 'grandoj.repl.stop',
    description = 'REPL: parar o da linguagem atual',
    callback = function()
      local ok, err = M.stop()
      echo(ok and 'REPL parado' or tostring(err),
        ok and nil or 'WarningMsg')
    end },
}

---@param config table|nil
function M.setup(config)
  state.config = config
  vim.api.nvim_create_user_command('GrandoJREPL', function(cmd)
    local sub = cmd.fargs[1]
    if sub == 'line' then
      local ok, err = M.send_line()
      if not ok then echo(tostring(err), 'WarningMsg') end
    elseif sub == 'selection' then
      local ok, err = M.send_selection(
        { first = cmd.line1, last = cmd.line2 })
      if not ok then echo(tostring(err), 'WarningMsg') end
    elseif sub == 'file' then
      local ok, err = M.send_file()
      if not ok then echo(tostring(err), 'WarningMsg') end
    elseif sub == 'stop' then
      local ok, err = M.stop(cmd.fargs[2])
      echo(ok and 'REPL parado' or tostring(err),
        ok and nil or 'WarningMsg')
    elseif sub == 'list' then
      local lines = {}
      for _, lang in ipairs(M.detect()) do
        lines[#lines + 1] = ('%s %s%s'):format(
          lang.available and '✓' or '–', lang.label,
          lang.cmd and (' · ' .. table.concat(lang.cmd, ' '))
            or ' · ausente no PATH')
      end
      require('grandoj.ui.float').open('REPLs', lines)
    else
      local session, err = M.start(sub)
      if not session then echo(tostring(err), 'WarningMsg') end
    end
  end, { nargs = '*', range = true,
    desc = 'REPL integrado do GrandoJ',
    complete = function()
      local out = { 'line', 'selection', 'file', 'stop', 'list' }
      vim.list_extend(out, vim.tbl_keys(M.registry))
      table.sort(out)
      return out
    end })
  local ok, registry = pcall(require, 'grandoj.core.actions')
  if ok then
    for _, action in ipairs(M.actions) do
      registry.register(action)
    end
  end
  return M
end

return M
