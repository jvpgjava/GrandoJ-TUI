--- Debugger DAP do GrandoJ: cliente próprio sobre o protocolo
--- Debug Adapter Protocol, adaptadores conhecidos por linguagem
--- descobertos no PATH (nunca baixados), launch/attach explícito,
--- breakpoints persistidos como dados, stack/scopes/variables,
--- watches e console. Configuração do projeto só em workspace
--- confiável; variável sensível não vai para log nem disco.
--- Linguagem sem adaptador conhecido é declarada, não fingida.
local M = {}

local function exists(path)
  return path ~= nil and vim.uv.fs_stat(path) ~= nil
end

local function read_head(path)
  local f = io.open(path, 'r')
  if not f then return '' end
  local content = f:read(65536) or ''
  f:close()
  return content
end

local function is_executable_file(path)
  local stat = vim.uv.fs_stat(path)
  return stat ~= nil and stat.type == 'file' and vim.fn.executable(path) == 1
end

--- Binário compilado de Rust/C/C++: nunca o arquivo-fonte.
---@param filetype string
---@param file string
---@param root string
---@return string|nil program, string|nil err
local function compiled_program(filetype, file, root)
  local candidates = {}
  if filetype == 'rust' then
    local cargo = read_head(root .. '/Cargo.toml')
    local bin = cargo:match('%[%[bin%]%][^%[]-name%s*=%s*"([^"]+)"')
      or cargo:match('%[package%][^%[]-name%s*=%s*"([^"]+)"')
    if bin then
      candidates[#candidates + 1] = root .. '/target/debug/' .. bin
      candidates[#candidates + 1] = root .. '/target/release/' .. bin
    end
    local stem = vim.fn.fnamemodify(file, ':t:r')
    candidates[#candidates + 1] = root .. '/target/debug/' .. stem
  else
    local stem = vim.fn.fnamemodify(file, ':t:r')
    candidates[#candidates + 1] = root .. '/build/' .. stem
    candidates[#candidates + 1] = root .. '/build/' .. vim.fn.fnamemodify(root, ':t')
    local handle = vim.uv.fs_scandir(root .. '/build')
    if handle then
      local found = {}
      while true do
        local name, kind = vim.uv.fs_scandir_next(handle)
        if not name then break end
        if kind == 'file' and is_executable_file(root .. '/build/' .. name) then
          found[#found + 1] = root .. '/build/' .. name
        end
      end
      table.sort(found)
      vim.list_extend(candidates, found)
    end
  end
  for _, candidate in ipairs(candidates) do
    if is_executable_file(candidate) then
      return candidate
    end
  end
  local how = filetype == 'rust' and 'cargo build'
    or 'cmake -S . -B build && cmake --build build (ou meson compile -C build)'
  return nil, ('binário compilado não encontrado em %s — compile antes (%s); '
    .. 'o arquivo-fonte não é executável de debug'):format(root, how)
end

--- DLL de Debug do C# (bin/Debug), preferindo a do projeto não-teste.
---@param root string
---@return string|nil program, string|nil err
local function csharp_program(root)
  local dlls = {}
  for _, pattern in ipairs({ 'bin/Debug/*.dll', '*/bin/Debug/*.dll',
      '*/bin/Debug/*/*.dll', '*/*/bin/Debug/*/*.dll' }) do
    for _, dll in ipairs(vim.fn.glob(root .. '/' .. pattern, false, true)) do
      dlls[#dlls + 1] = dll
    end
    if #dlls >= 50 then break end
  end
  table.sort(dlls, function(a, b)
    local at = a:lower():match('test') and 1 or 0
    local bt = b:lower():match('test') and 1 or 0
    if at ~= bt then return at < bt end
    return #a < #b
  end)
  if dlls[1] then
    return dlls[1]
  end
  return nil, 'DLL de Debug não encontrada (bin/Debug) — compile antes '
    .. '(dotnet build) ou declare program em .grandoj/launch.json'
end

local function package_decl(file)
  return read_head(file):match('^%s*package%s+([%w%.]+)') 
    or read_head(file):match('\npackage%s+([%w%.]+)')
end

---@param file string
---@param root string
---@return string|nil main_class, string|nil err
local function java_main_class(file, root)
  local ok, java = pcall(require, 'grandoj.java')
  local fqcn = ok and java.fqcn_of(file) or nil
  if fqcn then
    return fqcn
  end
  local package = package_decl(file)
  local class = vim.fn.fnamemodify(file, ':t:r')
  if package and class ~= '' then
    return package .. '.' .. class
  end
  return nil, 'não consegui derivar a mainClass de ' .. file
    .. ' (fora de src/main/java e sem declaração package); '
    .. 'declare mainClass em .grandoj/launch.json'
end

---@param file string
---@param root string
---@return string|nil main_class, string|nil err
local function kotlin_main_class(file, root)
  for _, name in ipairs({ 'build.gradle.kts', 'build.gradle' }) do
    local build = read_head(root .. '/' .. name)
    local main = build:match('mainClass%s*%.?%s*set%s*%(%s*"([^"]+)"')
      or build:match('mainClass%s*=%s*"([^"]+)"')
      or build:match("mainClass%s*=%s*'([^']+)'")
    if main then
      return main
    end
  end
  local package = package_decl(file)
  local stem = vim.fn.fnamemodify(file, ':t:r')
  if stem ~= '' then
    local facade = stem:sub(1, 1):upper() .. stem:sub(2) .. 'Kt'
    return package and (package .. '.' .. facade) or facade
  end
  return nil, 'não consegui derivar a mainClass Kotlin de ' .. file
    .. '; declare mainClass no Gradle (application) ou em .grandoj/launch.json'
end

-- debugpy presente só se o interpretador importa o módulo de
-- verdade; resultado cacheado por interpretador na sessão.
local debugpy_cache = {}
local function python_imports_debugpy(python)
  if debugpy_cache[python] == nil then
    vim.fn.system({ python, '-I', '-c', 'import debugpy' })
    debugpy_cache[python] = vim.v.shell_error == 0
  end
  return debugpy_cache[python]
end

---@param root string|nil
---@return string[]|nil comando do adaptador, se presente de verdade
local function debugpy_command(root)
  if root and is_executable_file(root .. '/.venv/bin/python')
      and python_imports_debugpy(root .. '/.venv/bin/python') then
    return { root .. '/.venv/bin/python', '-I', '-m', 'debugpy.adapter' }
  end
  if vim.fn.executable('debugpy-adapter') == 1 then
    return { 'debugpy-adapter' }
  end
  if vim.fn.executable('python3') == 1 and python_imports_debugpy('python3') then
    return { 'python3', '-I', '-m', 'debugpy.adapter' }
  end
  return nil
end

--- Adaptador PHP (xdebug/vscode-php-debug): DAP em stdio via
--- php-debug-adapter no PATH ou phpDebug.js já instalado pelo
--- usuário (mason/VS Code) rodado com node. Nunca baixa nada e
--- nunca executa arquivo do projeto como adaptador.
---@return string[]|nil comando do adaptador, se presente
local function php_debug_command()
  if vim.fn.executable('php-debug-adapter') == 1 then
    return { 'php-debug-adapter' }
  end
  if vim.fn.executable('node') ~= 1 then
    return nil
  end
  local home = vim.fn.expand('~')
  local candidates = {
    home .. '/.local/share/nvim/mason/packages/php-debug-adapter'
      .. '/extension/out/phpDebug.js',
  }
  for _, pattern in ipairs({ '/.vscode/extensions/xdebug.php-debug-*/out/phpDebug.js',
      '/.vscode-oss/extensions/xdebug.php-debug-*/out/phpDebug.js' }) do
    local found = vim.fn.glob(home .. pattern, false, true)
    table.sort(found)
    if found[#found] then
      candidates[#candidates + 1] = found[#found]
    end
  end
  for _, candidate in ipairs(candidates) do
    if exists(candidate) then
      return { 'node', candidate }
    end
  end
  return nil
end

-- Xdebug de verdade no php local: launch CLI sem a extensão só
-- esperaria conexão que nunca vem; cacheado por sessão.
local xdebug_cache = nil
local function php_has_xdebug()
  if xdebug_cache == nil then
    local out = vim.fn.system({ 'php', '-m' })
    xdebug_cache = vim.v.shell_error == 0
      and out:lower():find('xdebug', 1, true) ~= nil
  end
  return xdebug_cache
end

--- mainClass Scala derivada do arquivo: @main, object extends App
--- ou object com def main, com o package declarado. Sem main
--- derivável, nil: o Metals descobre pelo caminho (runType).
---@param file string
---@return string|nil main_class
local function scala_main_class(file)
  local content = read_head(file)
  local package = content:match('^%s*package%s+([%w%.]+)')
    or content:match('\npackage%s+([%w%.]+)')
  local main = content:match('@main%s+def%s+([%w_]+)')
    or content:match('object%s+([%w_]+)%s+extends%s+App')
    or content:match('object%s+([%w_]+)[^{]*{%s*def%s+main%s*%(')
    or content:match('object%s+([%w_]+)%s*{[^}]-def%s+main%s*%(')
  if not main then
    return nil
  end
  return package and (package .. '.' .. main) or main
end

local js_adapter = {
  name = 'js-debug',
  command = function() return { 'js-debug-adapter' } end,
  install = 'instale o js-debug-adapter (Microsoft/vscode-js-debug)',
  launch = function(file, root)
    return { type = 'node', request = 'launch', program = file, cwd = root }
  end,
}

local native_adapter = {
  name = 'codelldb',
  command = function() return { 'codelldb' } end,
  install = 'instale o codelldb (vadimcn/codelldb)',
  launch = function(file, root, filetype)
    local program, err = compiled_program(filetype or 'cpp', file, root)
    if not program then
      return nil, err
    end
    return { type = 'lldb', request = 'launch', program = program, cwd = root }
  end,
}

M.adapters = {
  python = {
    name = 'debugpy',
    command = function(root) return debugpy_command(root) end,
    present = function(root) return debugpy_command(root) ~= nil end,
    install = 'pip install debugpy (no venv do projeto)',
    launch = function(file, root)
      local python = is_executable_file(root .. '/.venv/bin/python')
        and (root .. '/.venv/bin/python') or 'python3'
      return { type = 'python', request = 'launch', program = file,
        python = python, cwd = root, console = 'integratedTerminal',
        justMyCode = true }
    end,
  },
  javascript = js_adapter,
  javascriptreact = js_adapter,
  typescript = js_adapter,
  typescriptreact = js_adapter,
  go = {
    name = 'delve',
    command = function() return { 'dlv', 'dap' } end,
    install = 'go install github.com/go-delve/delve/cmd/dlv@latest',
    launch = function(file, root)
      local dir = vim.fn.fnamemodify(file, ':h')
      local program = (file:match('main%.go$') and dir ~= '') and dir or root
      return { type = 'go', request = 'launch', mode = 'debug',
        program = program, cwd = root }
    end,
  },
  rust = native_adapter,
  c = native_adapter,
  cpp = native_adapter,
  zig = native_adapter,
  nim = native_adapter,
  crystal = native_adapter,
  asm = native_adapter,
  cs = {
    name = 'netcoredbg',
    command = function() return { 'netcoredbg', '--interpreter=vscode' } end,
    install = 'instale o netcoredbg (Samsung/netcoredbg) e deixe-o no PATH',
    launch = function(_, root)
      local program, err = csharp_program(root)
      if not program then
        return nil, err
      end
      return { type = 'coreclr', request = 'launch', program = program,
        cwd = root, stopAtEntry = false }
    end,
  },
  java = {
    name = 'java-debug (via jdtls)',
    command = function() return { 'java-debug-adapter' } end,
    install = 'instale o java-debug e o jdtls; sem o bundle, '
      .. 'o debug Java fica indisponível e declarado',
    launch = function(file, root)
      local main_class, err = java_main_class(file, root)
      if not main_class then
        return nil, err
      end
      return { type = 'java', request = 'launch', cwd = root,
        mainClass = main_class,
        projectName = vim.fn.fnamemodify(root, ':t') }
    end,
  },
  kotlin = {
    name = 'kotlin-debug-adapter',
    command = function() return { 'kotlin-debug-adapter' } end,
    install = 'instale o kotlin-debug-adapter (fwcd/kotlin-debug-adapter)',
    launch = function(file, root)
      local main_class, err = kotlin_main_class(file, root)
      if not main_class then
        return nil, err
      end
      return { type = 'kotlin', request = 'launch', cwd = root,
        mainClass = main_class }
    end,
  },
}

M.adapters.fsharp = M.adapters.cs
M.adapters.dart = {
  name = 'dart debug_adapter',
  command = function() return { 'dart', 'debug_adapter' } end,
  install = 'instale o Dart/Flutter SDK (dart debug_adapter vem junto)',
  launch = function(file, root)
    return { type = 'dart', request = 'launch', program = file, cwd = root }
  end,
}
M.adapters.swift = {
  name = 'lldb-dap',
  command = function() return { 'lldb-dap' } end,
  install = 'instale o toolchain Swift/LLVM (lldb-dap no PATH)',
  launch = function(_, root)
    return nil, 'Swift: compile com swift build e aponte o programa '
      .. 'em .grandoj/launch.json (type lldb); sem binário conhecido '
      .. 'não invento caminho'
  end,
}

M.adapters.php = {
  name = 'php-debug (Xdebug)',
  command = function() return php_debug_command() end,
  present = function() return php_debug_command() ~= nil end,
  install = 'instale o adaptador xdebug/vscode-php-debug e deixe '
    .. 'php-debug-adapter no PATH (ou phpDebug.js via mason/VS Code '
    .. 'com node), e a extensão Xdebug no php.ini '
    .. '(xdebug.mode=debug, xdebug.client_port=9003); '
    .. 'o GrandoJ não baixa adaptador',
  launch = function(file, root)
    if vim.fn.executable('php') ~= 1 then
      return nil, 'php ausente no PATH: o launch PHP roda o arquivo '
        .. 'com o php local; instale o PHP com Xdebug ou declare '
        .. 'launch de escuta (type php, port 9003) em .grandoj/launch.json'
    end
    if not php_has_xdebug() then
      return nil, 'Xdebug ausente no php local (php -m não lista): '
        .. 'instale/habilite a extensão (xdebug.mode=debug) ou use '
        .. 'launch de escuta em .grandoj/launch.json para PHP em '
        .. 'container/servidor'
    end
    return { type = 'php', request = 'launch', program = file,
      cwd = root, port = 9003, stopOnEntry = false,
      runtimeExecutable = 'php' }
  end,
}
-- rdbg (gem debug) fala DAP por socket Unix/TCP, não stdio: o
-- adaptador é detectado e o launch derivado, mas a sessão só
-- abre quando o cliente DAP ganhar transporte socket; fingir
-- stdio travaria a sessão sem erro.
M.adapters.ruby = {
  name = 'rdbg (gem debug)',
  command = function() return { 'rdbg', '--open' } end,
  transport = 'socket',
  transport_note = 'rdbg detectado, mas ele fala DAP por socket '
    .. 'Unix/TCP e o cliente DAP do GrandoJ ainda é stdio: sessão '
    .. 'Ruby não iniciada (sem fingir); rode/teste pelas tarefas '
    .. 'ou depure no terminal com rdbg',
  install = 'gem install debug (traz o rdbg) e deixe-o no PATH; '
    .. 'o GrandoJ não baixa adaptador',
  launch = function(file, root)
    local config = { type = 'rdbg', request = 'launch', script = file,
      cwd = root, args = {}, useBundler = exists(root .. '/Gemfile') }
    if file:match('_spec%.rb$') and config.useBundler then
      config.command = 'bundle exec rspec'
    end
    return config
  end,
}
-- Metals expõe o DAP por TCP via comando LSP
-- metals.debug-adapter-start, não como binário stdio: idem,
-- detectado e derivado, sessão declarada até haver transporte TCP.
M.adapters.scala = {
  name = 'Metals DAP',
  command = function() return { 'metals' } end,
  transport = 'tcp',
  transport_note = 'Metals detectado, mas o DAP dele é TCP via '
    .. 'metals.debug-adapter-start (LSP) e o cliente DAP do '
    .. 'GrandoJ ainda é stdio: sessão Scala não iniciada '
    .. '(sem fingir); rode/teste pelas tarefas sbt',
  install = 'instale o Metals (ex.: cs install metals) e deixe '
    .. 'metals no PATH; o GrandoJ não baixa adaptador',
  launch = function(file, root)
    local main_class = scala_main_class(file)
    local config = { type = 'scala', request = 'launch', cwd = root,
      path = file, args = {} }
    if main_class then
      config.mainClass = main_class
      config.metals = { mainClass = main_class }
    else
      local run_type = file:find('/src/test/', 1, true)
        and 'testFile' or 'run'
      config.metals = { runType = run_type }
    end
    return config
  end,
}

--- Linguagens sem adaptador de debug conhecido: declarado no
--- diagnóstico e no erro, nunca fingido.
M.no_adapter = {
  sh = 'sem adaptador de debug conhecido para shell; execute o '
    .. 'arquivo como tarefa e use set -x no script',
  bash = 'sem adaptador de debug conhecido para shell; execute o '
    .. 'arquivo como tarefa e use set -x no script',
  zsh = 'sem adaptador de debug conhecido para shell; execute o '
    .. 'arquivo como tarefa e use set -x no script',
  julia = 'sem adaptador de debug conhecido para Julia; rode/teste '
    .. 'pelas tarefas',
  r = 'sem adaptador de debug conhecido para R; rode/teste pelas tarefas',
  perl = 'sem adaptador de debug conhecido para Perl; rode/teste '
    .. 'com prove e depure com perl -d no terminal',
  ocaml = 'sem adaptador de debug conhecido para OCaml; rode/teste '
    .. 'com dune',
  solidity = 'sem adaptador de debug conhecido para Solidity; '
    .. 'forge debug é interativo no terminal',
  prisma = 'Prisma não é executável; depure a aplicação que usa o schema',
  graphql = 'GraphQL não é executável; depure o servidor da API',
  proto = 'Protobuf não é executável; depure o serviço gerado',
  nix = 'sem adaptador de debug conhecido para Nix; use nix repl',
  helm = 'sem adaptador de debug para Helm; valide com helm template',
  groovy = 'sem adaptador de debug conhecido para Groovy; rode/teste '
    .. 'pelas tarefas Gradle',
  elixir = 'sem adaptador de debug conhecido para Elixir; rode/teste '
    .. 'com mix e depure com IEx.pry no terminal',
  erlang = 'sem adaptador de debug conhecido para Erlang; rode/teste '
    .. 'com rebar3',
  haskell = 'sem adaptador de debug conhecido para Haskell; rode/teste '
    .. 'com cabal/stack',
  lua = 'sem adaptador de debug conhecido para Lua; execute o arquivo '
    .. 'como tarefa',
  ps1 = 'sem adaptador de debug conhecido para PowerShell; execute o '
    .. 'arquivo como tarefa',
  vue = 'debug de Vue é pelo navegador (dev server + js-debug attach '
    .. 'em launch.json); sem launch direto do .vue',
  svelte = 'debug de Svelte é pelo navegador (dev server + js-debug '
    .. 'attach em launch.json); sem launch direto do .svelte',
  html = 'debug de HTML é pelo navegador (dev server + js-debug attach '
    .. 'em launch.json)',
  sql = 'sem adaptador de debug para SQL; execute pela ferramenta do banco',
  terraform = 'sem adaptador de debug para Terraform; use plan/validate',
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
  if not session then return end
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
  for _, field in ipairs({ 'name', 'program', 'cwd', 'host', 'mainClass',
      'script', 'command' }) do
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
  if cfg.mainClass ~= nil and cfg.mainClass == '' then
    return 'mainClass vazia na configuração de launch; declare a classe principal'
  end
  if cfg.request == 'launch' and cfg.program ~= nil and cfg.program == '' then
    return 'program vazio na configuração de launch'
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
    return nil, 'launch.json do projeto só roda em workspace confiável (:GrandoJTrust allow)'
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
---@param root string|nil
---@return table|nil adapter, boolean present
function M.adapter_for(filetype, root)
  local adapter = M.adapters[filetype]
  if not adapter then
    return nil, false
  end
  if adapter.present then
    return adapter, adapter.present(root) == true
  end
  local cmd = adapter.command(root)
  return adapter, cmd ~= nil and vim.fn.executable(cmd[1]) == 1
end

---@param filetype string
---@param file string
---@param root string
---@return table|nil config, string|nil err
function M.launch_config(filetype, file, root)
  local adapter = M.adapters[filetype]
  if not adapter then
    return nil, M.no_adapter[filetype]
      or ('sem adaptador de debug conhecido para ' .. filetype)
  end
  return adapter.launch(file, root, filetype)
end

-- type de launch.json -> adaptador conhecido
local config_type_adapter = {
  python = 'python', debugpy = 'python',
  node = 'javascript', javascript = 'javascript',
  typescript = 'typescript', chrome = 'javascript',
  go = 'go', delve = 'go',
  lldb = 'cpp', codelldb = 'cpp', cppdbg = 'cpp',
  coreclr = 'cs', netcoredbg = 'cs',
  java = 'java', kotlin = 'kotlin',
  php = 'php', rdbg = 'ruby', ruby = 'ruby', scala = 'scala',
}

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
  local config = opts.config and vim.deepcopy(opts.config) or nil
  if config and config_type_adapter[config.type] then
    filetype = config_type_adapter[config.type]
  end
  local adapter, present = M.adapter_for(filetype, root)
  local cmd = opts.adapter_cmd
  if not cmd then
    if not adapter then
      return false, M.no_adapter[filetype]
        or ('sem adaptador de debug conhecido para ' .. filetype)
    end
    if not present then
      return false, ('adaptador %s ausente: %s'):format(adapter.name, adapter.install)
    end
    if adapter.transport and adapter.transport ~= 'stdio' then
      return false, adapter.transport_note
        or ('adaptador %s usa transporte %s, ainda sem suporte')
          :format(adapter.name, adapter.transport)
    end
    cmd = adapter.command(root)
    if not config then
      local launch_err
      config, launch_err = adapter.launch(file, root, filetype)
      if not config then
        return false, launch_err
      end
    end
  end
  -- variáveis do launch.json viram caminho real, sem shell
  for _, field in ipairs({ 'program', 'cwd', 'python' }) do
    if type(config[field]) == 'string' then
      config[field] = config[field]
        :gsub('%${workspaceFolder}', function() return root end)
        :gsub('%${file}', function() return file end)
    end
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
  root = root or require('grandoj.workspace.project').root()
  local lines = { 'debug (DAP): adaptadores conhecidos, sem download automático' }
  local seen = {}
  local filetypes = vim.tbl_keys(M.adapters)
  table.sort(filetypes)
  for _, filetype in ipairs(filetypes) do
    local adapter = M.adapters[filetype]
    if not seen[adapter.name] then
      seen[adapter.name] = true
      local _, present = M.adapter_for(filetype, root)
      local note = present and adapter.transport_note
        and ('presente — ' .. adapter.transport_note) or nil
      lines[#lines + 1] = ('  %s (%s): %s'):format(adapter.name, filetype,
        note or (present and 'presente'
          or ('ausente — ' .. adapter.install)))
    end
  end
  for _, filetype in ipairs({ 'sh' }) do
    lines[#lines + 1] = ('  %s: %s'):format(
      filetype == 'sh' and 'shell' or filetype, M.no_adapter[filetype])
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
