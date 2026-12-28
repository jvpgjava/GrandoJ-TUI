--- Debugger DAP do GrandoJ: cliente próprio sobre o protocolo
--- Debug Adapter Protocol, adaptadores conhecidos por linguagem
--- descobertos no PATH (nunca baixados), launch/attach explícito,
--- breakpoints persistidos como dados, stack/scopes/variables,
--- watches e console. Configuração do projeto só em workspace
--- confiável; variável sensível não vai para log nem disco.
local M = {}

M.adapters = {
  python = {
    name = 'debugpy',
    command = function()
      if vim.fn.executable('debugpy-adapter') == 1 then
        return { 'debugpy-adapter' }
      end
      return { 'python3', '-I', '-m', 'debugpy.adapter' } -- -I: cwd do projeto fora do sys.path
    end,
    install = 'pip install debugpy (no venv do projeto)',
    launch = function(file, root)
      return { type = 'python', request = 'launch', program = file,
        cwd = root, console = 'integratedTerminal', justMyCode = true }
    end,
  },
  javascript = {
    name = 'js-debug',
    command = function() return { 'js-debug-adapter' } end,
    install = 'instale o js-debug-adapter (Microsoft/vscode-js-debug)',
    launch = function(file, root)
      return { type = 'node', request = 'launch', program = file, cwd = root }
    end,
  },
  typescript = {
    name = 'js-debug',
    command = function() return { 'js-debug-adapter' } end,
    install = 'instale o js-debug-adapter (Microsoft/vscode-js-debug)',
    launch = function(file, root)
      return { type = 'node', request = 'launch', program = file, cwd = root }
    end,
  },
  go = {
    name = 'delve',
    command = function() return { 'dlv', 'dap' } end,
    install = 'go install github.com/go-delve/delve/cmd/dlv@latest',
    launch = function(_, root)
      return { type = 'go', request = 'launch', mode = 'debug',
        program = root, cwd = root }
    end,
  },
  rust = {
    name = 'codelldb',
    command = function() return { 'codelldb' } end,
    install = 'instale o codelldb (vadimcn/codelldb)',
    launch = function(file, root)
      return { type = 'lldb', request = 'launch', program = file, cwd = root }
    end,
  },
  c = {
    name = 'codelldb',
    command = function() return { 'codelldb' } end,
    install = 'instale o codelldb (vadimcn/codelldb)',
    launch = function(file, root)
      return { type = 'lldb', request = 'launch', program = file, cwd = root }
    end,
  },
  cpp = {
    name = 'codelldb',
    command = function() return { 'codelldb' } end,
    install = 'instale o codelldb (vadimcn/codelldb)',
    launch = function(file, root)
      return { type = 'lldb', request = 'launch', program = file, cwd = root }
    end,
  },
  java = {
    name = 'java-debug (via jdtls)',
    command = function() return { 'java-debug-adapter' } end,
    install = 'instale o java-debug e o jdtls; sem o bundle, '
      .. 'o debug Java fica indisponível e declarado',
    launch = function(_, root)
      return { type = 'java', request = 'launch', cwd = root,
        mainClass = '', projectName = vim.fn.fnamemodify(root, ':t') }
    end,
  },
  kotlin = {
    name = 'kotlin-debug-adapter',
    command = function() return { 'kotlin-debug-adapter' } end,
    install = 'instale o kotlin-debug-adapter (fwcd/kotlin-debug-adapter)',
    launch = function(_, root)
      return { type = 'kotlin', request = 'launch', cwd = root, mainClass = '' }
    end,
  },
}

local session = nil
local breakpoints = {} -- root -> { [file] = { [line]=true } }
local watches = {}

local function state_file()
  return vim.fn.stdpath('state') .. '/grandoj-breakpoints.json'
end

local function load_breakpoints()
  local content = require('grandoj.security').read_limited(state_file())
  if not content then return end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' then
    return -- estado corrompido: começa vazio, nunca derruba
  end
  local clean = {}
  for root, files in pairs(data) do
    if type(root) == 'string' and type(files) == 'table' then
      clean[root] = {}
      for file, lines in pairs(files) do
        if type(file) == 'string' and type(lines) == 'table' then
          clean[root][file] = {}
          for line, active in pairs(lines) do
            if tonumber(line) and active == true then
              clean[root][file][tostring(math.floor(tonumber(line)))] = true
            end
          end
        end
      end
    end
  end
  breakpoints = clean
end

local function save_breakpoints()
  local ok, encoded = pcall(vim.json.encode, breakpoints)
  if ok then
    require('grandoj.security').write_private(state_file(), encoded)
  end
end

local function root_of(file)
  return require('grandoj.workspace.project').find_root(file)
end

---@param file string|nil
---@param line integer|nil
---@return boolean active
function M.toggle_breakpoint(file, line)
  file = file or vim.api.nvim_buf_get_name(0)
  line = line or vim.api.nvim_win_get_cursor(0)[1]
  if file == '' then
    return false
  end
  load_breakpoints()
  local root = root_of(file)
  breakpoints[root] = breakpoints[root] or {}
  breakpoints[root][file] = breakpoints[root][file] or {}
  local key = tostring(line)
  local active = not breakpoints[root][file][key]
  breakpoints[root][file][key] = active or nil
  save_breakpoints()
  M.refresh_signs(file)
  if session and session.root == root then
    M.send_breakpoints(file)
  end
  return active
end

---@param root string
---@return table[] { file, line }
function M.list_breakpoints(root)
  load_breakpoints()
  local out = {}
  for file, lines in pairs(breakpoints[root] or {}) do
    for line in pairs(lines) do
      out[#out + 1] = { file = file, line = tonumber(line) }
    end
  end
  table.sort(out, function(a, b)
    return a.file == b.file and a.line < b.line or a.file < b.file
  end)
  return out
end

local function ensure_sign()
  -- setup não é mais eager: o sinal nasce no primeiro uso
  vim.fn.sign_define('GrandoJBreakpoint',
    { text = '●', texthl = 'DiagnosticError', linehl = '' })
end

function M.refresh_signs(file)
  ensure_sign()
  local bufs = file and { vim.fn.bufnr(file) } or vim.api.nvim_list_bufs()
  for _, buf in ipairs(bufs) do
    if buf > 0 and vim.api.nvim_buf_is_valid(buf) then
      vim.fn.sign_unplace('grandoj-breakpoints', { buffer = buf })
      local name = vim.api.nvim_buf_get_name(buf)
      if name ~= '' then
        local root = root_of(name)
        load_breakpoints()
        for line in pairs((breakpoints[root] or {})[name] or {}) do
          vim.fn.sign_place(0, 'grandoj-breakpoints', 'GrandoJBreakpoint',
            buf, { lnum = tonumber(line), priority = 20 })
        end
      end
    end
  end
end

function M.setup()
  ensure_sign()
  load_breakpoints()
end

-- Transporte DAP -----------------------------------------------------------

local function send(msg)
  if not session or not session.stdin then
    return false
  end
  local body = vim.json.encode(msg)
  session.stdin:write(('Content-Length: %d\r\n\r\n%s'):format(#body, body))
  return true
end

local seq = 0
local function request(command, arguments, callback)
  if not session then
    if callback then callback(false, 'sem sessão de debug') end
    return false
  end
  seq = seq + 1
  session.pending[seq] = callback
  return send({ seq = seq, type = 'request', command = command,
    arguments = arguments or vim.empty_dict() })
end
M.request = request

local function console(line)
  line = require('grandoj.security').display(line)
  if session then
    session.console[#session.console + 1] = line
    while #session.console > 500 do
      table.remove(session.console, 1)
    end
  end
  pcall(function()
    require('grandoj.ui.debug').refresh()
  end)
end

local function on_event(msg)
  local event, body = msg.event, msg.body or {}
  if event == 'initialized' then
    for _, bp in ipairs(M.list_breakpoints(session.root)) do
      M.send_breakpoints(bp.file)
    end
    request('configurationDone', {}, function() end)
  elseif event == 'stopped' then
    session.state = 'parado'
    session.thread_id = body.threadId
    session.stop_reason = body.reason
    M.refresh_stack()
  elseif event == 'continued' then
    session.state = 'rodando'
  elseif event == 'output' then
    for line in ((body.output or '') .. '\n'):gmatch('([^\n]*)\n') do
      if line ~= '' then console(line) end
    end
  elseif event == 'terminated' or event == 'exited' then
    session.state = 'encerrado'
    console('sessão de debug encerrada'
      .. (body.exitCode and (' (código ' .. body.exitCode .. ')') or ''))
    M.disconnect(true)
  end
  pcall(function()
    require('grandoj.ui.debug').refresh()
  end)
end

local function on_message(msg)
  if msg.type == 'response' then
    local callback = session and session.pending[msg.request_seq]
    if session then
      session.pending[msg.request_seq] = nil
    end
    if callback then
      callback(msg.success, msg.success and msg.body or msg.message)
    end
  elseif msg.type == 'event' then
    on_event(msg)
  end
end

local function feed_data(chunk)
  session.buffer = session.buffer .. chunk
  if #session.buffer > 16 * 1024 * 1024 then
    -- adaptador quebrado/hostil não enche a memória do editor
    session.buffer = ''
    console('adaptador enviou mensagem grande demais; sessão encerrada')
    M.disconnect(true)
    return
  end
  while true do
    local header_end = session.buffer:find('\r\n\r\n', 1, true)
    if not header_end then return end
    local header = session.buffer:sub(1, header_end)
    local length = tonumber(header:match('Content%-Length: (%d+)'))
    if not length or length > 16 * 1024 * 1024 then
      session.buffer = ''
      return
    end
    local body_start = header_end + 4
    if #session.buffer < body_start + length - 1 then
      return
    end
    local body = session.buffer:sub(body_start, body_start + length - 1)
    session.buffer = session.buffer:sub(body_start + length)
    local ok, msg = pcall(vim.json.decode, body)
    if ok and type(msg) == 'table' then
      vim.schedule(function() on_message(msg) end)
    end
  end
end

function M.send_breakpoints(file)
  if not session then return false end
  local root = session.root
  load_breakpoints()
  local lines = {}
  for line in pairs((breakpoints[root] or {})[file] or {}) do
    lines[#lines + 1] = { line = tonumber(line) }
  end
  table.sort(lines, function(a, b) return a.line < b.line end)
  return request('setBreakpoints', {
    source = { path = file, name = vim.fn.fnamemodify(file, ':t') },
    breakpoints = lines,
  }, function() end)
end

---@param root string
---@return table[]|nil configs, string|nil err
--- Valida uma configuração de launch/attach vinda de dados.
---@param root string
---@param cfg table
---@return string|nil err
local function validate_config(root, cfg)
  if type(cfg) ~= 'table' or type(cfg.type) ~= 'string' or cfg.type == ''
      or (cfg.request ~= 'launch' and cfg.request ~= 'attach') then
    return 'configuração de launch inválida (type/request)'
  end
  for _, field in ipairs({ 'name', 'program', 'cwd', 'host', 'mainClass' }) do
    if cfg[field] ~= nil and type(cfg[field]) ~= 'string' then
      return 'campo ' .. field .. ' deve ser texto na configuração de launch'
    end
  end
  if cfg.port ~= nil and (type(cfg.port) ~= 'number'
      or cfg.port % 1 ~= 0 or cfg.port < 1 or cfg.port > 65535) then
    return 'porta inválida na configuração de launch'
  end
  if cfg.args ~= nil then
    if type(cfg.args) ~= 'table' then
      return 'args deve ser lista de textos na configuração de launch'
    end
    for _, arg in ipairs(cfg.args) do
      if type(arg) ~= 'string' then
        return 'args deve ser lista de textos na configuração de launch'
      end
    end
  end
  if cfg.env ~= nil then
    if type(cfg.env) ~= 'table' then
      return 'env deve ser tabela texto=texto na configuração de launch'
    end
    for key, value in pairs(cfg.env) do
      if type(key) ~= 'string' or type(value) ~= 'string' then
        return 'env deve ser tabela texto=texto na configuração de launch'
      end
    end
  end
  if cfg.cwd and cfg.cwd ~= '' then
    local cwd = cfg.cwd:sub(1, 1) == '/' and cfg.cwd
      or (root .. '/' .. cfg.cwd)
    if not require('grandoj.security').inside_root(root, cwd) then
      return 'cwd fora do projeto na configuração de launch'
    end
    cfg.cwd = vim.fs.normalize(cwd)
  end
  if cfg.request == 'attach' and cfg.host
      and cfg.host ~= '127.0.0.1' and cfg.host ~= 'localhost'
      and cfg.host ~= '::1' then
    return 'attach remoto negado: só localhost'
  end
  return nil
end

function M.launch_configs(root)
  local file = root .. '/.grandoj/launch.json'
  if not vim.uv.fs_stat(file) then
    return {}
  end
  if not require('grandoj.workspace.trust').is_trusted(root) then
    return nil, 'launch.json do projeto só roda em workspace confiável'
  end
  local content, read_err = require('grandoj.security').read_limited(file)
  if not content then
    return nil, read_err
  end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' then
    return nil, 'launch.json inválido'
  end
  local configs = data.configurations or data
  if type(configs) ~= 'table' then
    return nil, 'launch.json sem configurations'
  end
  if #configs > 100 then
    return nil, 'launch.json com configurações demais'
  end
  for _, cfg in ipairs(configs) do
    local err = validate_config(root, cfg)
    if err then
      return nil, err
    end
  end
  return configs
end

---@param filetype string
---@return table|nil adapter, boolean present
function M.adapter_for(filetype)
  local adapter = M.adapters[filetype]
  if not adapter then
    return nil, false
  end
  local cmd = adapter.command()
  return adapter, vim.fn.executable(cmd[1]) == 1
end

--- Inicia sessão. opts: { file, root, config, adapter_cmd (teste) }
---@return boolean ok, string|nil err
function M.start(opts)
  opts = opts or {}
  if session then
    return false, 'já há uma sessão de debug ativa'
  end
  local file = opts.file or vim.api.nvim_buf_get_name(0)
  local root = opts.root or root_of(file)
  local filetype = opts.filetype or vim.bo.filetype
  local adapter, present = M.adapter_for(filetype)
  local cmd = opts.adapter_cmd
  local config = opts.config
  if not cmd then
    if not adapter then
      return false, 'sem adaptador de debug conhecido para ' .. filetype
    end
    if not present then
      return false, ('adaptador %s ausente: %s'):format(adapter.name, adapter.install)
    end
    cmd = adapter.command()
    config = config or adapter.launch(file, root)
  end
  config = config or {}
  if config.type == nil then
    config.type = filetype
  end
  if config.request == nil then
    config.request = 'launch'
  end
  -- preview validado: cwd dentro do projeto, attach só localhost
  local cfg_err = validate_config(root, config)
  if cfg_err then
    return false, cfg_err
  end
  -- depurar executa o programa do projeto: mesma confiança das
  -- tarefas, com consentimento explícito e revogável
  local trust = require('grandoj.workspace.trust')
  if not trust.is_trusted(root) then
    local display = require('grandoj.security').display
    local allowed
    if opts.confirm then
      allowed = opts.confirm(('Workspace não confiável: %s\n'
        .. 'Depurar executa o programa do projeto. Confiar e depurar?')
        :format(display(root))) == true
      if allowed then
        trust.allow(root)
      end
    else
      allowed = trust.confirm_and_run(root, function() return true end,
        'a depuração (executa o programa do projeto)')
    end
    if not allowed then
      return false, 'depuração não iniciada: workspace não confiável'
    end
  end
  local stdin = vim.uv.new_pipe(false)
  local stdout = vim.uv.new_pipe(false)
  local stderr = vim.uv.new_pipe(false)
  session = {
    root = root, file = file, config = config, adapter = adapter,
    state = 'iniciando', buffer = '', pending = {}, console = {},
    stack = {}, variables = {}, stdin = stdin,
  }
  local handle
  handle = vim.uv.spawn(cmd[1], {
    args = vim.list_slice(cmd, 2),
    cwd = root,
    stdio = { stdin, stdout, stderr },
    env = vim.fn.environ(),
  }, function(code)
    vim.schedule(function()
      if session and session.handle == handle then
        session.state = 'encerrado'
        console('adaptador encerrado (código ' .. code .. ')')
        session = nil
        pcall(function() require('grandoj.ui.debug').refresh() end)
      end
    end)
  end)
  if not handle then
    session = nil
    return false, 'não consegui iniciar o adaptador: ' .. cmd[1]
  end
  session.handle = handle
  stdout:read_start(function(_, data)
    if data then feed_data(data) end
  end)
  stderr:read_start(function(_, data)
    if data then
      for line in (data .. '\n'):gmatch('([^\n]*)\n') do
        if line ~= '' then console('[adaptador] ' .. line) end
      end
    end
  end)
  request('initialize', {
    adapterID = config.type or filetype,
    pathFormat = 'path',
    linesStartAt1 = true,
    columnsStartAt1 = true,
  }, function(ok, body)
    if not ok then
      console('initialize falhou: ' .. tostring(body))
      M.disconnect(true)
      return
    end
    session.capabilities = body
    request(config.request or 'launch', config, function(ok2, body2)
      if not ok2 then
        console('launch falhou: ' .. tostring(body2))
        M.disconnect(true)
      else
        session.state = 'rodando'
        pcall(function() require('grandoj.ui.debug').refresh() end)
      end
    end)
  end)
  return true
end

function M.disconnect(force)
  if not session then
    return false
  end
  local current = session
  if not force then
    request('disconnect', { terminateDebuggee = true }, function() end)
  end
  vim.defer_fn(function()
    if current.handle and not current.handle:is_closing() then
      current.handle:kill('sigterm')
      vim.defer_fn(function()
        if current.handle and not current.handle:is_closing() then
          current.handle:kill('sigkill')
        end
      end, 1000)
    end
  end, force and 0 or 300)
  session = nil
  return true
end

local function thread_id()
  return session and session.thread_id or 1
end

function M.continue()
  if not session then return false end
  session.state = 'rodando'
  return request('continue', { threadId = thread_id() }, function() end)
end

function M.pause()
  if not session then return false end
  return request('pause', { threadId = thread_id() }, function() end)
end

function M.step_over()
  if not session then return false end
  return request('next', { threadId = thread_id() }, function() end)
end

function M.step_into()
  if not session then return false end
  return request('stepIn', { threadId = thread_id() }, function() end)
end

function M.step_out()
  if not session then return false end
  return request('stepOut', { threadId = thread_id() }, function() end)
end

function M.refresh_stack()
  if not session then return end
  request('threads', {}, function(ok, body)
    if ok and body and body.threads then
      session.threads = body.threads
      if not session.thread_id and body.threads[1] then
        session.thread_id = body.threads[1].id
      end
    end
    request('stackTrace', { threadId = thread_id(), levels = 30 },
      function(ok2, body2)
        if ok2 and body2 and body2.stackFrames then
          session.stack = body2.stackFrames
          local frame = session.stack[1]
          if frame and frame.source and frame.source.path then
            session.current = { file = frame.source.path, line = frame.line }
          end
          if frame then
            M.refresh_variables(frame.id)
          end
        end
        pcall(function() require('grandoj.ui.debug').refresh() end)
      end)
  end)
end

function M.refresh_variables(frame_id)
  request('scopes', { frameId = frame_id }, function(ok, body)
    if not ok or not body or not body.scopes then return end
    session.variables = {}
    for _, scope in ipairs(body.scopes) do
      request('variables', { variablesReference = scope.variablesReference },
        function(ok2, body2)
          if ok2 and body2 and body2.variables then
            for _, var in ipairs(body2.variables) do
              session.variables[#session.variables + 1] = {
                scope = scope.name, name = var.name, value = var.value,
                type = var.type,
              }
            end
          end
          M.refresh_watches(frame_id)
          pcall(function() require('grandoj.ui.debug').refresh() end)
        end)
    end
  end)
end

function M.add_watch(expr)
  watches[#watches + 1] = expr
  return #watches
end

function M.list_watches()
  return watches
end

function M.refresh_watches(frame_id)
  if not session then return end
  session.watch_values = {}
  for _, expr in ipairs(watches) do
    request('evaluate', { expression = expr, frameId = frame_id,
      context = 'watch' }, function(ok, body)
      session.watch_values[expr] = ok and body and body.result
        or ('erro: ' .. tostring(body))
      pcall(function() require('grandoj.ui.debug').refresh() end)
    end)
  end
end

---@param expr string
---@param callback function
function M.evaluate(expr, callback)
  local frame = session and session.stack and session.stack[1]
  return request('evaluate', {
    expression = expr, frameId = frame and frame.id, context = 'repl',
  }, callback or function(ok, body)
    console(expr .. ' = ' .. tostring(ok and body and body.result or body))
  end)
end

---@return table|nil
function M.session()
  return session
end

---@param root string|nil
---@return string[]
function M.health_lines(root)
  local lines = { 'debug (DAP): adaptadores conhecidos, sem download automático' }
  local seen = {}
  for filetype, adapter in pairs(M.adapters) do
    if not seen[adapter.name] then
      seen[adapter.name] = true
      local cmd = adapter.command()
      local present = vim.fn.executable(cmd[1]) == 1
      lines[#lines + 1] = ('  %s (%s): %s'):format(adapter.name, filetype,
        present and 'presente' or ('ausente — ' .. adapter.install))
    end
  end
  if session then
    lines[#lines + 1] = 'sessão ativa: ' .. session.state
  end
  return lines
end

function M.teardown()
  M.disconnect(true)
end

return M
