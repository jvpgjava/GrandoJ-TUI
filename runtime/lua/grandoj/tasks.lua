--- Tarefas do GrandoJ: descoberta por tipo de projeto, execução com
--- argumentos em lista (nunca shell concatenado de dado do projeto),
--- confiança de workspace, cancelamento e erros navegáveis.
--- Várias tarefas rodam ao mesmo tempo (servidor + testes + build),
--- cada execução com saída, status e erros próprios, até um limite
--- simultâneo configurável (tasks_max_parallel; padrão 4, Lite 2):
--- PC fraco não vira forno por clique repetido.
--- Nada executa ao abrir o projeto: só por ação explícita.
local M = {}

local MAX_OUTPUT = 5000
local MAX_RUNS_KEPT = 20 -- execuções encerradas guardadas p/ painel
local DEFAULT_MAX_PARALLEL = 4
local LITE_MAX_PARALLEL = 2
local HARD_MAX_PARALLEL = 16

local state = {
  config = nil,
  last = nil, -- última execução iniciada (rodando ou encerrada)
  runs = {}, -- todas as execuções recentes, em ordem de início
  seq = 0,
  max_parallel_override = nil,
  listeners = {}, -- fun(run) a cada início/saída/fim
  history = {}, -- ids recentes por root, em memória
}

local function current_config()
  return state.config or require('grandoj.core').state().config or {}
end

--- Limite de tarefas simultâneas: override em tempo de execução,
--- senão config.tasks_max_parallel (1..16), senão padrão do modo.
---@return integer
function M.max_parallel()
  if state.max_parallel_override then
    return state.max_parallel_override
  end
  local config = current_config()
  local value = config.tasks_max_parallel
  if type(value) == 'number' and value == value
      and value % 1 == 0 and value >= 1 and value <= HARD_MAX_PARALLEL then
    return value
  end
  return config.mode == 'lite' and LITE_MAX_PARALLEL or DEFAULT_MAX_PARALLEL
end

--- Ajusta o limite nesta sessão (nil volta ao da configuração).
---@param value integer|nil
---@return integer|nil effective, string|nil err
function M.set_max_parallel(value)
  if value == nil then
    state.max_parallel_override = nil
    return M.max_parallel(), nil
  end
  if type(value) ~= 'number' or value ~= value or value % 1 ~= 0
      or value < 1 or value > HARD_MAX_PARALLEL then
    return nil, ('limite simultâneo deve ser inteiro entre 1 e %d')
      :format(HARD_MAX_PARALLEL)
  end
  state.max_parallel_override = value
  return value, nil
end

---@return table[] execuções recentes, em ordem de início
function M.runs()
  return vim.list_slice(state.runs)
end

---@return table[] só as que estão rodando agora
function M.running()
  local out = {}
  for _, run in ipairs(state.runs) do
    if run.status == 'running' then
      out[#out + 1] = run
    end
  end
  return out
end

---@return integer
function M.running_count()
  local count = 0
  for _, run in ipairs(state.runs) do
    if run.status == 'running' then
      count = count + 1
    end
  end
  return count
end

---@param id integer
---@return table|nil run
function M.get_run(id)
  for _, run in ipairs(state.runs) do
    if run.id == id then
      return run
    end
  end
  return nil
end

--- Observa início/saída/fim de qualquer execução (painel ao vivo
--- mesmo quando a tarefa nasceu fora dele). Retorna o cancelamento
--- da observação.
---@param fn fun(run: table)
---@return fun() unsubscribe
function M.on_change(fn)
  state.listeners[#state.listeners + 1] = fn
  return function()
    for i, listener in ipairs(state.listeners) do
      if listener == fn then
        table.remove(state.listeners, i)
        break
      end
    end
  end
end

local function notify_change(run)
  for _, fn in ipairs(vim.list_slice(state.listeners)) do
    pcall(fn, run)
  end
  if run.on_update then
    pcall(run.on_update, run)
  end
end

local function prune_runs()
  local finished = 0
  for _, run in ipairs(state.runs) do
    if run.status ~= 'running' then
      finished = finished + 1
    end
  end
  local i = 1
  while finished > MAX_RUNS_KEPT and i <= #state.runs do
    if state.runs[i].status ~= 'running' then
      table.remove(state.runs, i)
      finished = finished - 1
    else
      i = i + 1
    end
  end
end

local function root_of(opts)
  if opts and opts.root then
    return opts.root
  end
  return require('grandoj.ui.explorer').root()
end

local function exists(path)
  return vim.uv.fs_stat(path) ~= nil
end

local function read_file(path)
  local f = io.open(path, 'r')
  if not f then
    return nil
  end
  local content = f:read('*a')
  f:close()
  return content
end

local function classify(name)
  local n = name:lower()
  if n:match('test') or n:match('spec') or n:match('verify') or n:match('check') or n:match('lint') then
    return 'test'
  elseif n:match('clean') or n:match('down') then
    return 'clean'
  elseif n:match('build') or n:match('compile') or n:match('package') or n:match('install') then
    return 'build'
  elseif n:match('run') or n:match('start') or n:match('dev') or n:match('serve') or n:match('preview') or n:match('up') then
    return 'run'
  end
  return 'other'
end

local function add(list, task)
  task.kind = task.kind or classify(task.name)
  task.cwd = task.cwd or task.root
  task.env = task.env or {}
  task.destructive = task.destructive == true
  task.readonly = task.readonly == true
  if task.cmd and task.cmd[1] then
    local exe = task.cmd[1]
    if exe:find('/', 1, true) then
      task.available = exists(exe)
      task.missing = not task.available and exe or nil
    else
      task.available = vim.fn.executable(exe) == 1
      task.missing = not task.available and exe or nil
    end
  else
    task.available = false
  end
  list[#list + 1] = task
  return task
end

-- Descoberta --------------------------------------------------------------

--- Maven/Gradle/Spring moram em grandoj.java (GJ10), carregado só
--- quando há descoberta de tarefas: abrir texto não paga Java.
local function discover_java(root, list)
  if not exists(root .. '/pom.xml') and not exists(root .. '/build.gradle')
      and not exists(root .. '/build.gradle.kts')
      and not exists(root .. '/settings.gradle')
      and not exists(root .. '/settings.gradle.kts') then
    return
  end
  -- Gradle só-Kotlin não carrega o módulo Java (GJ11 lazy)
  if not exists(root .. '/pom.xml') then
    local build = read_file(root .. '/build.gradle.kts')
      or read_file(root .. '/build.gradle') or ''
    if build == '' then
      for _, sub in ipairs(vim.fn.glob(root .. '/*/build.gradle*', false, true)) do
        build = build .. (read_file(sub) or '')
      end
    end
    if build:find('kotlin', 1, true) and not build:find('spring', 1, true)
        and not build:find('com.android', 1, true)
        and not build:match('plugins%s*{[^}]*%f[%w]java%f[%W]') then
      return
    end
  end
  for _, task in ipairs(require('grandoj.java').tasks(root)) do
    add(list, task)
  end
end

local function discover_node(root, list, errors)
  -- Deno: tarefas declaradas em deno.json/deno.jsonc
  for _, name in ipairs({ 'deno.json', 'deno.jsonc' }) do
    local content = read_file(root .. '/' .. name)
    if content then
      local clean = content:gsub('//[^\n]*', ''):gsub(',%s*([}%]])', '%1')
      local ok, data = pcall(vim.json.decode, clean)
      if ok and type(data) == 'table' and type(data.tasks) == 'table' then
        local names = vim.tbl_keys(data.tasks)
        table.sort(names)
        for _, task_name in ipairs(names) do
          local spec = data.tasks[task_name]
          if type(spec) == 'string'
              or (type(spec) == 'table' and type(spec.command) == 'string') then
            add(list, {
              id = 'deno:' .. task_name,
              name = 'Deno: ' .. task_name,
              source = 'deno', root = root,
              cmd = { 'deno', 'task', task_name },
            })
          end
        end
      end
      break
    end
  end
  local pkg_path = root .. '/package.json'
  local content = read_file(pkg_path)
  if not content then
    return
  end
  local ok, pkg = pcall(vim.json.decode, content)
  if not ok or type(pkg) ~= 'table' then
    if errors then
      errors[#errors + 1] = 'package.json inválido; scripts Node ignorados'
    end
    return
  end
  local manager = 'npm'
  if type(pkg.packageManager) == 'string' then
    local declared = pkg.packageManager:match('^([%w%-]+)@')
    if declared and ({ npm = true, pnpm = true, yarn = true, bun = true })[declared] then
      manager = declared
    end
  end
  if manager == 'npm' then
    if exists(root .. '/bun.lockb') or exists(root .. '/bun.lock') then
      manager = 'bun'
    elseif exists(root .. '/pnpm-lock.yaml') then
      manager = 'pnpm'
    elseif exists(root .. '/yarn.lock') then
      manager = 'yarn'
    end
  end
  if type(pkg.main) == 'string' and pkg.main ~= ''
      and exists(root .. '/' .. pkg.main) then
    add(list, {
      id = 'node:main',
      name = (manager == 'bun' and 'Bun: ' or 'Node: ') .. pkg.main,
      source = 'node', root = root, kind = 'run',
      cmd = { manager == 'bun' and 'bun' or 'node', pkg.main },
    })
  end
  if type(pkg.scripts) ~= 'table' then
    return
  end
  local names = vim.tbl_keys(pkg.scripts)
  table.sort(names)
  for _, script in ipairs(names) do
    if type(pkg.scripts[script]) == 'string' then
      add(list, {
        id = 'node:' .. script,
        name = ('%s: %s'):format(manager, script),
        source = 'node',
        root = root,
        -- o script é dado do projeto: vai como um argumento só,
        -- nunca concatenado em shell; quem interpreta é o gerenciador
        cmd = { manager, 'run', script },
      })
    end
  end
end

local function discover_make(root, list)
  local path = exists(root .. '/Makefile') and root .. '/Makefile'
    or exists(root .. '/makefile') and root .. '/makefile'
    or exists(root .. '/GNUmakefile') and root .. '/GNUmakefile'
    or nil
  local content = path and read_file(path)
  if not content then
    return
  end
  local seen = {}
  for line in content:gmatch('[^\n]+') do
    local target, rest = line:match('^([A-Za-z0-9][A-Za-z0-9_%.%-]*):(.*)$')
    if target and rest:sub(1, 1) == '=' then
      target = nil -- atribuição de variável, não alvo
    end
    if target and not seen[target] and not target:match('^%.') then
      seen[target] = true
      add(list, { id = 'make:' .. target, name = 'Make: ' .. target, source = 'make',
        root = root, destructive = classify(target) == 'clean',
        cmd = { 'make', target } })
    end
  end
end

--- pytest como módulo, checado isolado (-I não lê o cwd do projeto)
--- e uma vez por sessão: descoberta não vira custo repetido.
---@return boolean
function M.pytest_available(python)
  python = python or 'python3'
  state.pytest_cache = state.pytest_cache or {}
  if state.pytest_cache[python] == nil then
    if vim.fn.executable(python) == 1 or exists(python) then
      vim.fn.system({ python, '-I', '-c', 'import pytest' })
      state.pytest_cache[python] = vim.v.shell_error == 0
    else
      state.pytest_cache[python] = false
    end
  end
  return state.pytest_cache[python]
end

local function discover_docker_jenkins(root, list)
  local compose = nil
  for _, name in ipairs({ 'docker-compose.yml', 'docker-compose.yaml', 'compose.yml', 'compose.yaml' }) do
    if exists(root .. '/' .. name) then
      compose = name
      break
    end
  end
  if compose then
    add(list, { id = 'docker:compose-config', name = 'Docker Compose: config (validar)',
      source = 'docker', root = root, kind = 'other',
      cmd = { 'docker', 'compose', '-f', compose, 'config' } })
    add(list, { id = 'docker:compose-build', name = 'Docker Compose: build',
      source = 'docker', root = root, kind = 'build',
      cmd = { 'docker', 'compose', '-f', compose, 'build' } })
    add(list, { id = 'docker:compose-up', name = 'Docker Compose: up',
      source = 'docker', root = root, kind = 'run',
      cmd = { 'docker', 'compose', '-f', compose, 'up' } })
    add(list, { id = 'docker:compose-down', name = 'Docker Compose: down',
      source = 'docker', root = root, kind = 'clean', destructive = true,
      cmd = { 'docker', 'compose', '-f', compose, 'down' } })
  end
  if exists(root .. '/Dockerfile') or exists(root .. '/Containerfile') then
    local image = (vim.fn.fnamemodify(root, ':t'):lower():gsub('[^a-z0-9_.-]', '-')) .. ':dev'
    add(list, { id = 'docker:build', name = 'Docker: build ' .. image, source = 'docker',
      root = root, kind = 'build', cmd = { 'docker', 'build', '-t', image, '.' } })
  end
  local jenkins = read_file(root .. '/Jenkinsfile')
  if jenkins then
    -- Pipeline do Jenkins é somente leitura aqui: listar os stages
    -- para enxergar o fluxo, nunca executar pipeline localmente.
    for stage in jenkins:gmatch('stage%s*%(%s*[\'"]([^\'"]+)[\'"]') do
      add(list, { id = 'jenkins:stage:' .. stage, name = 'Jenkins stage: ' .. stage,
        source = 'jenkins', root = root, kind = 'other', readonly = true, cmd = nil })
    end
  end
end

--- Variáveis substituídas dentro de cada argumento, sem shell:
--- o valor entra como parte do argumento, nunca como comando novo.
---@param arg string
---@param vars table<string,string>
---@return string|nil, string|nil err
function M.substitute(arg, vars)
  local failed = nil
  local out = arg:gsub('%${([%w_:]+)}', function(name)
    if vars[name] ~= nil then
      return vars[name]
    end
    local env_name = name:match('^env:([%w_]+)$')
    if env_name then
      local value = vim.fn.getenv(env_name)
      return type(value) == 'string' and value or ''
    end
    failed = 'variável desconhecida na tarefa: ${' .. name .. '}'
    return ''
  end)
  if failed then
    return nil, failed
  end
  return out, nil
end

local function user_task(raw, root, source, errors)
  if type(raw) ~= 'table' or type(raw.name) ~= 'string' or raw.name == ''
      or raw.name:find('%c') or #raw.name > 200 then
    errors[#errors + 1] = 'tarefa sem nome ignorada (' .. source .. ')'
    return nil
  end
  if type(raw.cmd) ~= 'table' or #raw.cmd == 0 then
    errors[#errors + 1] = ('tarefa "%s" sem cmd em lista de argumentos; ignorada'):format(raw.name)
    return nil
  end
  local cmd = {}
  for _, part in ipairs(raw.cmd) do
    if type(part) ~= 'string' or part:find('%z') then
      errors[#errors + 1] = ('tarefa "%s" com argumento inválido; ignorada'):format(raw.name)
      return nil
    end
    cmd[#cmd + 1] = part
  end
  local env = {}
  if type(raw.env) == 'table' then
    for key, value in pairs(raw.env) do
      if type(key) == 'string' and key:match('^[%a_][%w_]*$')
          and type(value) == 'string' and not value:find('%z') then
        env[key] = value
      end
    end
  end
  local cwd = root
  if type(raw.cwd) == 'string' and raw.cwd ~= '' then
    cwd = raw.cwd:sub(1, 1) == '/' and raw.cwd or (root .. '/' .. raw.cwd)
    cwd = vim.fs.normalize(cwd)
    -- tarefa definida pelo projeto não sai do projeto nem por
    -- symlink; tarefa da configuração do usuário é decisão dele
    if source == 'projeto'
        and not require('grandoj.security').inside_root(root, cwd) then
      errors[#errors + 1] = ('tarefa "%s" com cwd fora do projeto; ignorada')
        :format(raw.name)
      return nil
    end
  end
  local timeout = nil
  if type(raw.timeout_ms) == 'number' and raw.timeout_ms == raw.timeout_ms
      and raw.timeout_ms >= 0 and raw.timeout_ms <= 3600000 then
    timeout = math.floor(raw.timeout_ms)
  end
  return {
    id = source .. ':' .. raw.name,
    name = raw.name,
    source = source,
    root = root,
    kind = ({ run = true, build = true, test = true, clean = true,
      other = true })[raw.kind] and raw.kind or nil,
    cmd = cmd,
    cwd = vim.fs.normalize(cwd),
    env = env,
    destructive = raw.destructive == true,
    timeout_ms = timeout,
  }
end

local function discover_user(root, list, errors)
  local content = require('grandoj.security')
    .read_limited(root .. '/.grandoj/tasks.json')
  if content then
    local ok, data = pcall(vim.json.decode, content)
    if not ok or type(data) ~= 'table' then
      errors[#errors + 1] = '.grandoj/tasks.json inválido; tarefas do projeto ignoradas'
    else
      local items = data.tasks or data
      if type(items) == 'table' then
        for index, raw in ipairs(items) do
          if index > 200 then
            errors[#errors + 1] = '.grandoj/tasks.json com tarefas demais; excedente ignorado'
            break
          end
          local task = user_task(raw, root, 'projeto', errors)
          if task then
            add(list, task)
          end
        end
      end
    end
  end
  local config = state.config or require('grandoj.core').state().config
  if type(config.tasks) == 'table' then
    for _, raw in ipairs(config.tasks) do
      local task = user_task(raw, root, 'usuario', errors)
      if task then
        add(list, task)
      end
    end
  end
end

---@param opts table|nil { root?: string }
---@return table[] tasks, string[] errors, string root
function M.discover(opts)
  local root = root_of(opts)
  local list, errors = {}, {}
  discover_java(root, list)
  discover_node(root, list, errors)
  discover_make(root, list)
  -- GJ11 lazy: módulo de linguagem só carrega com marcador dela
  if exists(root .. '/angular.json') then
    for _, task in ipairs(require('grandoj.angular').tasks(root)) do add(list, task) end
  end
  local gradle_build = read_file(root .. '/build.gradle') or ''
  if exists(root .. '/build.gradle.kts') or exists(root .. '/settings.gradle.kts')
      or exists(root .. '/src/commonMain')
      or exists(root .. '/src/jvmMain')
      or gradle_build:find('kotlin', 1, true) then
    for _, task in ipairs(require('grandoj.kotlin').tasks(root)) do add(list, task) end
  end
  local lang_markers = { 'go.mod', 'go.work', 'Cargo.toml', 'pyproject.toml',
    'setup.py', 'requirements.txt', 'Pipfile', 'manage.py', 'pytest.ini',
    'main.py', 'app.py', '__main__.py',
    'CMakeLists.txt', 'meson.build', 'composer.json', 'artisan',
    'Gemfile', 'Gemfile.lock', 'bin/rails', 'build.sbt', 'build.sc',
    'public/index.php', 'index.php', 'mix.exs', 'rebar.config',
    'stack.yaml', 'cabal.project', 'pubspec.yaml', 'Package.swift',
    'build.zig', 'shard.yml', 'Project.toml', 'DESCRIPTION',
    'cpanfile', 'Makefile.PL', 'dune-project', 'foundry.toml',
    'Chart.yaml', 'kustomization.yaml', 'kustomization.yml',
    'ansible.cfg', 'playbook.yml', 'playbook.yaml', 'WORKSPACE',
    'WORKSPACE.bazel', 'MODULE.bazel', 'BUILD.bazel', 'flake.nix',
    'default.nix', 'buf.yaml', 'buf.yml', 'schema.prisma',
    'prisma/schema.prisma', 'graphql.config.yml' }
  local has_lang = false
  for _, marker in ipairs(lang_markers) do
    if exists(root .. '/' .. marker) then has_lang = true break end
  end
  if not has_lang and (#vim.fn.glob(root .. '/tests/test_*.py', false, true) > 0
      or #vim.fn.glob(root .. '/*.tf', false, true) > 0
      or #vim.fn.glob(root .. '/*.cabal', false, true) > 0
      or #vim.fn.glob(root .. '*/manage.py', false, true) > 0
      or #vim.fn.glob(root .. '/*.sln', false, true) > 0
      or #vim.fn.glob(root .. '/*.slnx', false, true) > 0
      or #vim.fn.glob(root .. '/*.csproj', false, true) > 0
      or #vim.fn.glob(root .. '*/*.csproj', false, true) > 0
      or #vim.fn.glob(root .. '*/*/*.csproj', false, true) > 0
      or #vim.fn.glob(root .. '/*.fsproj', false, true) > 0
      or #vim.fn.glob(root .. '*/*.fsproj', false, true) > 0
      or #vim.fn.glob(root .. '/*.nimble', false, true) > 0
      or #vim.fn.glob(root .. '/hardhat.config.*', false, true) > 0
      or #vim.fn.glob(root .. '/cypress.config.*', false, true) > 0) then
    has_lang = true
  end
  if has_lang then
    for _, task in ipairs(require('grandoj.langs').tasks(root)) do
      add(list, task)
      if task.id == 'python:pytest' and task.available
          and not M.pytest_available(task.cmd[1]) then
        task.available = false
        task.missing = 'pytest (módulo)'
      end
    end
  end
  discover_docker_jenkins(root, list)
  discover_user(root, list, errors)
  local current = M.current_file_task({ root = root })
  if current then
    -- prioridade baixa: tarefa do projeto continua sendo a principal
    current.priority = 90
    list[#list + 1] = current
  end
  -- dedupe: ng serve == npm start (angular), kotlin test == gradle test
  local has_angular = exists(root .. '/angular.json')
  local deduped, seen_cmd = {}, {}
  for _, task in ipairs(list) do
    local drop = false
    if has_angular and task.source == 'node' then
      local script = task.id:match('^node:(.+)$')
      if script and ({ start = true, build = true, test = true,
          lint = true, serve = true })[script] then
        for _, other in ipairs(list) do
          if other.source == 'angular' then drop = true break end
        end
      end
    end
    if task.cmd then
      local key = table.concat(task.cmd, '\0')
      local prev = seen_cmd[key]
      if prev then
        -- Kotlin/Angular nomeiam melhor que Gradle/Node genérico
        if task.source == 'angular' and prev.source == 'node' then
          for i, kept in ipairs(deduped) do
            if kept == prev then deduped[i] = task break end
          end
          seen_cmd[key] = task
        end
        drop = true
      else
        seen_cmd[key] = task
      end
    end
    if not drop then deduped[#deduped + 1] = task end
  end
  list = deduped
  local kind_order = { run = 1, build = 2, test = 3, clean = 4, other = 5 }
  table.sort(list, function(a, b)
    local ka, kb = kind_order[a.kind] or 5, kind_order[b.kind] or 5
    if ka ~= kb then
      return ka < kb
    end
    local pa, pb = a.priority or 50, b.priority or 50
    if pa ~= pb then
      return pa < pb
    end
    return a.name < b.name
  end)
  return list, errors, root
end

---@param id_or_name string
---@param opts table|nil
---@return table|nil task
function M.find(id_or_name, opts)
  local list = M.discover(opts)
  for _, task in ipairs(list) do
    if task.id == id_or_name or task.name == id_or_name then
      return task
    end
  end
  local needle = id_or_name:lower()
  for _, task in ipairs(list) do
    if task.name:lower():find(needle, 1, true) then
      return task
    end
  end
  return nil
end

-- Configurações de execução salvas (somente dados, sem segredo) -----------

local function configs_path()
  return vim.fn.stdpath('state') .. '/grandoj-run-configs.json'
end

local function read_configs()
  local content = require('grandoj.security').read_limited(configs_path())
  if not content then
    return {}
  end
  local ok, data = pcall(vim.json.decode, content)
  return ok and type(data) == 'table' and data or {}
end

local function write_configs(data)
  local ok, encoded = pcall(vim.json.encode, data)
  if ok then
    require('grandoj.security').write_private(configs_path(), encoded)
  end
end

---@param root string
---@return table { selected?: string, recents?: string[] }
function M.run_config(root)
  local key = vim.fn.sha256(root):sub(1, 16)
  local entry = read_configs()[key]
  return type(entry) == 'table' and entry or {}
end

local function save_run_config(root, task_id)
  local configs = read_configs()
  local key = vim.fn.sha256(root):sub(1, 16)
  local entry = type(configs[key]) == 'table' and configs[key] or {}
  entry.selected = task_id
  local recents = { task_id }
  for _, id in ipairs(type(entry.recents) == 'table' and entry.recents or {}) do
    if id ~= task_id and #recents < 10 then
      recents[#recents + 1] = id
    end
  end
  entry.recents = recents
  configs[key] = entry
  write_configs(configs)
  state.history[root] = recents
end

--- Perfis Spring da configuração de execução (só o nome do perfil,
--- nunca segredo): lidos por grandoj.java ao descobrir tarefas.
---@param root string
---@param profiles string
function M.save_profiles(root, profiles)
  local configs = read_configs()
  local key = vim.fn.sha256(root):sub(1, 16)
  local entry = type(configs[key]) == 'table' and configs[key] or {}
  entry.profiles = profiles
  configs[key] = entry
  write_configs(configs)
end

-- Parse de erros e resumo de testes ---------------------------------------

local error_patterns = {
  { '^%[ERROR%] (.-%.java):%[(%d+),(%d+)%]', 'maven' },
  { '^(.-%.java):(%d+):(%d+): error:', 'javac' },
  { '^(.-%.java):(%d+): error:', 'javac' },
  { '^(.-%.[tj]sx?)%((%d+),(%d+)%): error', 'tsc' },
  { '^(.-%.[tj]sx?):(%d+),(%d+) %- error', 'tsc' },
  { '^(.-%.cs)%((%d+),(%d+)%): error', 'msbuild' },
  { '^(.-%.cs)%((%d+),(%d+)%): warning', 'msbuild' },
  { '^(.-%.fs)%((%d+),(%d+)%): error', 'msbuild' },
  { '^%s*File "(.-%.py)", line (%d+)', 'python' },
  { '^FAILED (.-%.py)::', 'pytest' },
  { '^(.-%.go):(%d+):(%d+):', 'go' },
  { '^(.-%.go):(%d+):', 'go' },
  { '^%s*%-%->%s+(.-):(%d+):(%d+)', 'rust' },
  { '^(.-%.php):(%d+):', 'php' },
  { 'in (.-%.php) on line (%d+)', 'php' },
  { '^(.-%.rb):(%d+):in', 'ruby' },
  { '^(.-%.exs?):(%d+):', 'elixir' },
  { '^(.-%.erl):(%d+):(%d+):', 'erlang' },
  { '^(.-%.erl):(%d+):', 'erlang' },
  { '^(.-%.lua):(%d+):', 'lua' },
  { '^(.-%.sh): line (%d+):', 'shell' },
  { '^(.-%.hs):(%d+):(%d+): error', 'ghc' },
  { '^CMake Error at (.-):(%d+)', 'cmake' },
  { '^(.-meson%.build):(%d+):(%d+): ERROR', 'meson' },
  { '^(.-%.py):(%d+):', 'pytest' },
  { '^(.-):(%d+):(%d+): fatal error:', 'gcc' },
  { '^(.-):(%d+):(%d+): error:', 'gcc' },
  { '^(.-):(%d+):(%d+): warning:', 'gcc' },
  { '^(.-%.nim)%((%d+),%s*(%d+)%) Error:', 'nim' },
  { '^In (.-%.cr):(%d+):(%d+)', 'crystal' },
  { 'starting at (.-%.jl):(%d+)', 'julia' },
  { '@ (.-%.jl):(%d+)', 'julia' },
  { '^(.-%.[Rr]):(%d+):(%d+):', 'r' },
  { 'at (.-%.p[lm]) line (%d+)', 'perl' },
  { '^File "(.-%.ml)", line (%d+), characters (%d+)', 'ocaml' },
  { '^(.-%.sol):(%d+):(%d+): ParserError:', 'hardhat' },
  { '^(.-%.asm):(%d+): error:', 'nasm' },
  { '^(.-%.[sS]):(%d+): Error:', 'gas' },
  { '^(.-%.zig):(%d+):(%d+): error:', 'zig' },
}

---@param lines string[]
---@param root string
---@return table[] errors { file, lnum, col, text, tool }
function M.parse_errors(lines, root)
  local errors, seen = {}, {}
  for _, line in ipairs(lines) do
    for _, spec in ipairs(error_patterns) do
      local file, lnum, col = line:match(spec[1])
      if file and not lnum then lnum = '1' end
      if file and lnum then
        if type(col) == 'string' and not col:match('^%d+$') then
          col = nil
        end
        local path = file
        if path:sub(1, 1) ~= '/' then
          path = root .. '/' .. path
        end
        path = vim.fs.normalize(path)
        if not exists(path) and file:sub(1, 1) ~= '/' then
          local alt = vim.fs.normalize(root .. '/build/' .. file)
          if exists(alt) then path = alt end
        end
        if exists(path) then
          local key = path .. ':' .. lnum .. ':' .. tostring(col)
          if not seen[key] then
            seen[key] = true
            errors[#errors + 1] = {
              file = path,
              lnum = tonumber(lnum),
              col = tonumber(col) or 1,
              text = vim.trim(line),
              tool = spec[2],
            }
          end
        end
        break
      end
    end
  end
  return errors
end

---@param lines string[]
---@return string|nil resumo honesto a partir da saída real
function M.test_summary(lines)
  for i = #lines, 1, -1 do
    local line = lines[i]
    local run, failures, errors = line:match('Tests run:%s*(%d+),%s*Failures:%s*(%d+),%s*Errors:%s*(%d+)')
    if run then
      return ('Maven: %s teste(s), %s falha(s), %s erro(s)'):format(run, failures, errors)
    end
    local passed, failed = line:match('test result:%s*%w+%.%s*(%d+) passed;%s*(%d+) failed')
    if passed then
      return ('Cargo: %s passaram, %s falharam'):format(passed, failed)
    end
    local jfailed, jpassed = line:match('Tests:%s*(%d+) failed,%s*(%d+) passed')
    if jfailed then
      return ('Jest/Vitest: %s passaram, %s falharam'):format(jpassed, jfailed)
    end
    local vfailed, vpassed = line:match('Tests%s+(%d+) failed%s*|%s*(%d+) passed')
    if vfailed then
      return ('Vitest: %s passaram, %s falharam'):format(vpassed, vfailed)
    end
    local vpassed2 = line:match('Tests%s+(%d+) passed%s*%(')
    if vpassed2 then
      return ('Vitest: %s passaram, 0 falharam'):format(vpassed2)
    end
    local rex, rfail = line:match('(%d+) examples?,%s*(%d+) failures?')
    if rex then
      return ('RSpec: %s exemplo(s), %s falha(s)'):format(rex, rfail)
    end
    local ptests, pass = line:match('OK %((%d+) tests?, (%d+) assertions?%)')
    if ptests then
      return ('PHPUnit: %s teste(s), %s asserções, 0 falhas'):format(ptests, pass)
    end
    local pf, pp = line:match('Tests: (%d+), Assertions: %d+, Failures: (%d+)')
    if pf then
      return ('PHPUnit: %s teste(s), %s falha(s)'):format(pf, pp)
    end
    local df, dp = line:match('Failed:%s*(%d+), Passed:%s*(%d+)')
    if df then
      return ('dotnet: %s passaram, %s falharam'):format(dp, df)
    end
    local exf, ext = line:match('(%d+) doctests?, (%d+) tests?, (%d+) failures?')
    if exf then
      return ('ExUnit: %s teste(s), %s falha(s)'):format(ext, exf)
    end
    local bunp, bunf = line:match('^%s*(%d+) pass$'), nil
    if bunp then
      for _, other in ipairs(lines) do
        bunf = other:match('^%s*(%d+) fail$') or bunf
      end
      return ('bun test: %s passaram, %s falharam'):format(bunp, bunf or '0')
    end
    local gtotal, gfailed = line:match('(%d+) tests completed,%s*(%d+) failed')
    if gtotal then
      return ('Gradle: %s teste(s), %s falha(s)'):format(gtotal, gfailed)
    end
    if line:match('^=+.*%d+ passed') or line:match('%d+ passed in [%d%.]+s')
        or line:match('%d+ failed') and line:match('in [%d%.]+s') then
      return 'pytest: ' .. vim.trim(line:gsub('^=+', ''):gsub('=+$', ''))
    end
  end
  local npass, nfail = nil, nil
  for _, line in ipairs(lines) do
    npass = line:match('^# pass (%d+)') or npass
    nfail = line:match('^# fail (%d+)') or nfail
  end
  if npass then
    return ('node:test: %s passaram, %s falharam'):format(npass, nfail or '0')
  end
  local ok_count, fail_count = 0, 0
  for _, line in ipairs(lines) do
    if line:match('^ok%s+') then
      ok_count = ok_count + 1
    elseif line:match('^FAIL%s+') or line:match('^--- FAIL') then
      fail_count = fail_count + 1
    end
  end
  if ok_count + fail_count > 0 then
    return ('Go: %d pacote(s) ok, %d com falha'):format(ok_count, fail_count)
  end
  return nil
end

--- Comando exibível sem vazar valor de env (só os nomes das chaves).
---@param task table
---@return string
function M.display_cmd(task)
  if task.readonly then
    return '(somente leitura: pipeline do Jenkins não executa aqui)'
  end
  local parts = {}
  local keys = vim.tbl_keys(task.env or {})
  table.sort(keys)
  for _, key in ipairs(keys) do
    parts[#parts + 1] = key .. '=•••'
  end
  local shown = require('grandoj.security').display_cmd(task.cmd or {})
  if shown ~= '' then
    parts[#parts + 1] = shown
  end
  return table.concat(parts, ' ')
end

-- Execução ------------------------------------------------------------------

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'GrandoJ' })
end

local function append_output(run, data)
  if not data then
    return
  end
  for _, chunk in ipairs(data) do
    -- saída de processo é dado não confiável: ANSI/controle fora
    -- antes de painel, parse de erro e resumo
    local line = require('grandoj.security')
      .display((run.partial or '') .. chunk)
    run.partial = nil
    -- jobstart entrega '' no fim de cada linha completa; a última
    -- entrada pode ser parcial e continua na próxima chamada
    run.lines[#run.lines + 1] = line
  end
  if data[#data] ~= '' then
    run.partial = table.remove(run.lines)
  elseif run.lines[#run.lines] == '' then
    table.remove(run.lines)
  end
  while #run.lines > MAX_OUTPUT do
    table.remove(run.lines, 1)
    run.truncated = (run.truncated or 0) + 1
  end
  notify_change(run)
end

---@return table|nil última execução iniciada
function M.last_run()
  return state.last
end

---@return boolean alguma tarefa rodando agora
function M.is_running()
  return M.running_count() > 0
end

--- Executa uma tarefa, em paralelo com as que já rodam até o
--- limite simultâneo. Workspace não confiável não executa tarefa do
--- projeto: sem confirmação explícita (opts.confirm ou prompt de
--- confiança), nada roda. Tarefa destrutiva pede confirmação própria.
---@param task table
---@param opts table|nil { confirm?: fun(msg): boolean, on_update?: fun(run), on_exit?: fun(run), confirmed_destructive?: boolean }
---@return table|nil run, string|nil err
function M.run(task, opts)
  opts = opts or {}
  if task.readonly then
    local msg = ('%s é somente leitura: pipeline do Jenkins não executa no editor'):format(task.name)
    notify(msg, vim.log.levels.WARN)
    return nil, msg
  end
  if not task.available then
    local msg = ('ferramenta ausente para %s: %s (veja :GrandoJHealth)')
      :format(task.name, tostring(task.missing))
    notify(msg, vim.log.levels.WARN)
    return nil, msg
  end
  local limit = M.max_parallel()
  if M.running_count() >= limit then
    local msg = ('limite de %d tarefa(s) simultânea(s) atingido: '
      .. 'cancele uma no painel (c sobre ela) ou ajuste tasks_max_parallel')
      :format(limit)
    notify(msg, vim.log.levels.WARN)
    return nil, msg
  end

  local trust = require('grandoj.workspace.trust')
  local status = trust.status(task.root)
  if status ~= 'trusted' then
    local allowed = false
    if opts.confirm then
      local display = require('grandoj.security').display
      allowed = opts.confirm(('Workspace %s: %s\nExecutar a tarefa "%s"?')
        :format(trust.status_label(status), display(task.root), display(task.name))) == true
      if allowed then
        trust.allow(task.root)
      end
    elseif current_config().trust_prompt then
      local ok = trust.confirm_and_run(task.root, function()
        return true
      end, ('a tarefa "%s"'):format(task.name))
      allowed = ok
    end
    if not allowed then
      local msg = ('tarefa não executada: workspace %s')
        :format(trust.status_label(status))
      notify(msg, vim.log.levels.WARN)
      return nil, msg
    end
  end

  if task.destructive and not opts.confirmed_destructive then
    local allowed
    if opts.confirm then
      allowed = opts.confirm(('Tarefa destrutiva: %s\n%s\nExecutar?')
        :format(task.name, M.display_cmd(task))) == true
    else
      allowed = vim.fn.confirm(
        ('Tarefa destrutiva: %s\n%s'):format(task.name, M.display_cmd(task)),
        '&Executar\n&Cancelar', 2) == 1
    end
    if not allowed then
      return nil, 'cancelado pelo usuário'
    end
  end

  local file = vim.api.nvim_buf_get_name(0)
  local vars = {
    workspaceFolder = task.root,
    file = file,
    fileBasename = file ~= '' and vim.fn.fnamemodify(file, ':t') or '',
    fileDirname = file ~= '' and vim.fn.fnamemodify(file, ':h') or task.root,
  }
  local cmd = {}
  for _, arg in ipairs(task.cmd) do
    local substituted, err = M.substitute(arg, vars)
    if not substituted then
      notify(err, vim.log.levels.ERROR)
      return nil, err
    end
    cmd[#cmd + 1] = substituted
  end
  local env = {}
  for key, value in pairs(task.env or {}) do
    local substituted, err = M.substitute(value, vars)
    if not substituted then
      notify(err, vim.log.levels.ERROR)
      return nil, err
    end
    env[key] = substituted
  end

  state.seq = state.seq + 1
  local run = {
    id = state.seq,
    task = task,
    cmd = cmd,
    status = 'running',
    exit_code = nil,
    lines = {},
    errors = {},
    started = vim.uv.hrtime(),
    on_update = opts.on_update,
  }
  state.last = run
  state.runs[#state.runs + 1] = run
  prune_runs()
  save_run_config(task.root, task.id)

  local timeout = task.timeout_ms
    or current_config().tasks_timeout_ms
    or 0
  local timer = nil
  local function finish(code)
    if run.status ~= 'running' then
      return
    end
    if timer then
      timer:stop()
      timer:close()
      timer = nil
    end
    if run.partial and run.partial ~= '' then
      run.lines[#run.lines + 1] = run.partial
      run.partial = nil
    end
    run.exit_code = code
    run.duration_ms = math.floor((vim.uv.hrtime() - run.started) / 1e6)
    if run.cancelled then
      run.status = 'cancelled'
    elseif run.timed_out then
      run.status = 'timeout'
    else
      run.status = code == 0 and 'success' or 'failed'
    end
    run.errors = M.parse_errors(run.lines, task.root)
    run.summary = M.test_summary(run.lines)
    local label = ({ success = 'concluída', failed = 'falhou', cancelled = 'cancelada',
      timeout = 'tempo esgotado' })[run.status]
    notify(('Tarefa %s %s (código %s)%s'):format(task.name, label, tostring(code),
      run.summary and (' — ' .. run.summary) or ''),
      run.status == 'success' and vim.log.levels.INFO or vim.log.levels.WARN)
    prune_runs()
    notify_change(run)
    if opts.on_exit then
      opts.on_exit(run)
    end
  end

  local job = vim.fn.jobstart(cmd, {
    cwd = task.cwd,
    env = next(env) ~= nil and env or vim.empty_dict(),
    stdout_buffered = false,
    stderr_buffered = false,
    on_stdout = function(_, data)
      append_output(run, data)
    end,
    on_stderr = function(_, data)
      append_output(run, data)
    end,
    on_exit = function(_, code)
      vim.schedule(function()
        finish(code)
      end)
    end,
  })
  if job <= 0 then
    run.status = 'failed'
    run.exit_code = -1
    local msg = 'não foi possível iniciar: ' .. table.concat(cmd, ' ')
    notify(msg, vim.log.levels.ERROR)
    notify_change(run)
    return run, msg
  end
  run.job_id = job
  if timeout and timeout > 0 then
    timer = vim.uv.new_timer()
    timer:start(timeout, 0, vim.schedule_wrap(function()
      if run.status == 'running' then
        run.timed_out = true
        vim.fn.jobstop(job)
      end
    end))
  end
  notify_change(run)
  return run, nil
end

---@param run_or_id table|integer|nil execução (nil: a mais recente rodando)
---@return table|nil run
local function resolve_run(run_or_id)
  if type(run_or_id) == 'table' then
    return run_or_id
  end
  if type(run_or_id) == 'number' then
    return M.get_run(run_or_id)
  end
  for i = #state.runs, 1, -1 do
    if state.runs[i].status == 'running' then
      return state.runs[i]
    end
  end
  return nil
end

--- Cancela uma execução só; as outras simultâneas seguem rodando.
---@param run_or_id table|integer|nil nil cancela a mais recente rodando
---@return boolean
function M.cancel(run_or_id)
  local run = resolve_run(run_or_id)
  if not run or run.status ~= 'running' or not run.job_id then
    return false
  end
  run.cancelled = true
  -- jobstop encerra o grupo de processos do job no Unix
  vim.fn.jobstop(run.job_id)
  return true
end

---@return integer quantas foram canceladas
function M.cancel_all()
  local count = 0
  for _, run in ipairs(M.running()) do
    if M.cancel(run) then
      count = count + 1
    end
  end
  return count
end

--- Repete uma execução (a tarefa dela, como nova execução em
--- paralelo com o que estiver rodando). Sem argumento, a última.
---@param run_or_id table|integer|nil
---@param opts table|nil mesmas opções de M.run
---@return table|nil run, string|nil err
function M.repeat_run(run_or_id, opts)
  local run = type(run_or_id) == 'table' and run_or_id
    or type(run_or_id) == 'number' and M.get_run(run_or_id)
    or state.last
  if not run then
    return nil, 'nenhuma tarefa executada ainda'
  end
  return M.run(run.task, opts)
end

--- Tarefa principal: configuração salva, senão run > build > test.
---@param opts table|nil
---@return table|nil task
function M.main_task(opts)
  local list, _, root = M.discover(opts)
  local selected = M.run_config(root).selected
  if selected then
    for _, task in ipairs(list) do
      if task.id == selected and not task.readonly then
        return task
      end
    end
  end
  for _, kind in ipairs({ 'run', 'build', 'test', 'other' }) do
    for _, task in ipairs(list) do
      if task.kind == kind and not task.readonly and task.available then
        return task
      end
    end
  end
  return nil
end

---@param kind string run|build|test|clean
---@param opts table|nil
---@return table|nil task
function M.first_of_kind(kind, opts)
  local list = M.discover(opts)
  for _, task in ipairs(list) do
    if task.kind == kind and not task.readonly then
      return task
    end
  end
  return nil
end

--- Executar o arquivo atual (py/js/rb/php/sh/lua) como tarefa:
--- aparece no painel e passa pela mesma confiança das demais.
---@param opts table|nil { root?: string, file?: string }
---@return table|nil task, string|nil err
function M.current_file_task(opts)
  opts = opts or {}
  local root = root_of(opts)
  local file = opts.file or vim.api.nvim_buf_get_name(0)
  if file == '' or not exists(file) then
    return nil, 'buffer sem arquivo'
  end
  if not require('grandoj.security').inside_root(root, file) then
    return nil, 'arquivo fora do projeto'
  end
  local ext = file:match('%.([%w]+)$') or ''
  local function js_runtime()
    if exists(root .. '/deno.json') or exists(root .. '/deno.jsonc') then
      return { 'deno', 'run', '--allow-all', file }
    end
    if exists(root .. '/bun.lock') or exists(root .. '/bun.lockb')
        or exists(root .. '/bunfig.toml') then
      return { 'bun', file }
    end
    return nil
  end
  local runners = {
    py = function()
      return { exists(root .. '/.venv/bin/python')
        and (root .. '/.venv/bin/python') or 'python3', file }
    end,
    js = function() return js_runtime() or { 'node', file } end,
    mjs = function() return { 'node', file } end,
    cjs = function() return { 'node', file } end,
    ts = function() return js_runtime() end,
    tsx = function() return js_runtime() end,
    mts = function() return js_runtime() end,
    rb = function() return { 'ruby', file } end,
    php = function() return { 'php', file } end,
    sh = function() return { 'sh', file } end,
    bash = function() return { 'bash', file } end,
    zsh = function() return { 'zsh', file } end,
    fish = function() return { 'fish', file } end,
    ps1 = function() return { 'pwsh', '-File', file } end,
    lua = function() return { 'lua', file } end,
    go = function() return { 'go', 'run', file } end,
    exs = function() return { 'elixir', file } end,
    hs = function() return { 'runhaskell', file } end,
    dart = function() return { 'dart', 'run', file } end,
    swift = function() return { 'swift', file } end,
    pl = function() return { 'perl', file } end,
    pm = function() return { 'perl', '-c', file } end,
    jl = function() return { 'julia', file } end,
    R = function() return { 'Rscript', file } end,
    r = function() return { 'Rscript', file } end,
    cr = function() return { 'crystal', 'run', file } end,
    nim = function() return { 'nim', 'c', '-r', file } end,
    zig = function() return { 'zig', 'run', file } end,
    ml = function() return { 'ocaml', file } end,
  }
  if vim.fn.fnamemodify(file, ':t'):match('%.config%.[%w]+$') then
    return nil, 'arquivo de configuração não é executável direto'
  end
  local make = runners[ext]
  local cmd = make and make() or nil
  if not cmd then
    if ext == 'ts' or ext == 'tsx' or ext == 'mts' then
      return nil, 'TypeScript direto precisa de Bun ou Deno no projeto '
        .. '(lockfile/marcador); senão rode o script do package.json'
    end
    return nil, 'sem executor conhecido para .' .. ext
  end
  local task = { id = 'arquivo:executar',
    name = 'Executar arquivo atual: ' .. vim.fn.fnamemodify(file, ':t'),
    source = 'arquivo', root = root, kind = 'run', cmd = cmd }
  return add({}, task)
end

--- Teste do arquivo atual com filtro conhecido da ferramenta.
---@param opts table|nil
---@return table|nil task, string|nil err
function M.test_file_task(opts)
  local root = root_of(opts)
  local file = vim.api.nvim_buf_get_name(0)
  if file == '' then
    return nil, 'buffer sem arquivo'
  end
  local ext = file:match('%.([%w]+)$') or ''
  local base = vim.fn.fnamemodify(file, ':t:r')
  local function make(id, name, cmd)
    local task = { id = id, name = name, source = 'arquivo', root = root,
      kind = 'test', cmd = cmd }
    return add({}, task)
  end
  if ext == 'py' then
    local python = exists(root .. '/.venv/bin/python')
      and (root .. '/.venv/bin/python') or 'python3'
    return make('python:pytest-file', 'pytest: ' .. vim.fn.fnamemodify(file, ':t'),
      { python, '-m', 'pytest', file })
  elseif ext == 'go' then
    local dir = vim.fn.fnamemodify(file, ':h')
    local rel = dir:sub(#root + 2)
    return make('go:test-file', 'Go: test ' .. (rel ~= '' and rel or '.'),
      { 'go', 'test', rel ~= '' and ('./' .. rel) or '.' })
  elseif ext == 'java' then
    local task, err = require('grandoj.java').test_filter_task(root, file)
    if not task then
      return nil, err
    end
    return add({}, task)
  elseif ext == 'kt' then
    if exists(root .. '/pom.xml') then
      local mvn = exists(root .. '/mvnw') and (root .. '/mvnw') or 'mvn'
      return make('maven:test-file', 'Maven: -Dtest=' .. base,
        { mvn, '-B', 'test', '-Dtest=' .. base })
    end
    local gradle = exists(root .. '/gradlew') and (root .. '/gradlew') or 'gradle'
    return make('gradle:test-file', 'Gradle: --tests ' .. base,
      { gradle, 'test', '--tests', base })
  elseif ext == 'ts' or ext == 'tsx' or ext == 'js' or ext == 'jsx'
      or ext == 'mjs' then
    if file:match('%.cy%.[%w]+$') or file:find('/cypress/', 1, true) then
      return make('cypress:test-file',
        'Cypress: run ' .. vim.fn.fnamemodify(file, ':t'),
        { 'npx', 'cypress', 'run', '--spec', file })
    end
    if exists(root .. '/deno.json') or exists(root .. '/deno.jsonc') then
      return make('deno:test-file', 'Deno: test ' .. vim.fn.fnamemodify(file, ':t'),
        { 'deno', 'test', '--allow-all', file })
    end
    if exists(root .. '/bun.lock') or exists(root .. '/bun.lockb') then
      return make('bun:test-file', 'Bun: test ' .. vim.fn.fnamemodify(file, ':t'),
        { 'bun', 'test', file })
    end
    local manager = exists(root .. '/pnpm-lock.yaml') and 'pnpm'
      or exists(root .. '/yarn.lock') and 'yarn' or 'npm'
    return make('node:test-file', manager .. ': test ' .. vim.fn.fnamemodify(file, ':t'),
      { manager, 'test', '--', file })
  elseif ext == 'dart' then
    local tool = exists(root .. '/pubspec.yaml')
      and (read_file(root .. '/pubspec.yaml') or ''):find('flutter', 1, true)
      and 'flutter' or 'dart'
    return make('dart:test-file', tool .. ': test ' .. vim.fn.fnamemodify(file, ':t'),
      { tool, 'test', file })
  elseif ext == 'swift' then
    return make('swift:test-file', 'Swift: test --filter ' .. base,
      { 'swift', 'test', '--filter', base })
  elseif ext == 'scala' or ext == 'sc' then
    if exists(root .. '/build.sc') then
      return make('mill:test-file', 'Mill: test ' .. base,
        { 'mill', '__.test', '--', base })
    end
    return make('sbt:test-file', 'sbt: testOnly *' .. base,
      { 'sbt', 'testOnly *' .. base })
  elseif ext == 'groovy' then
    local gradle = exists(root .. '/gradlew') and (root .. '/gradlew') or 'gradle'
    return make('gradle:test-file', 'Gradle: --tests ' .. base,
      { gradle, 'test', '--tests', base })
  elseif ext == 'rb' then
    return make('ruby:test-file', 'RSpec: ' .. vim.fn.fnamemodify(file, ':t'),
      { 'bundle', 'exec', 'rspec', file })
  elseif ext == 'php' then
    local phpunit = exists(root .. '/vendor/bin/phpunit')
      and (root .. '/vendor/bin/phpunit') or 'phpunit'
    return make('php:test-file', 'PHPUnit: ' .. vim.fn.fnamemodify(file, ':t'),
      { phpunit, file })
  elseif ext == 'exs' or ext == 'ex' then
    return make('elixir:test-file', 'mix test ' .. vim.fn.fnamemodify(file, ':t'),
      { 'mix', 'test', file })
  elseif ext == 'cs' then
    return make('dotnet:test-file', 'dotnet: test --filter ' .. base,
      { 'dotnet', 'test', '--filter', base })
  elseif ext == 'rs' then
    return make('cargo:test-file', 'Cargo: test ' .. base, { 'cargo', 'test', base })
  end
  return nil, 'sem filtro de teste conhecido para .' .. ext
end

local tool_hints = {
  mvn = 'instale o Maven (ou use o mvnw do projeto)',
  gradle = 'instale o Gradle (ou use o gradlew do projeto)',
  npm = 'instale o Node.js (traz npm)',
  pnpm = 'instale o pnpm (corepack enable)',
  yarn = 'instale o Yarn (corepack enable)',
  make = 'instale o GNU Make',
  cargo = 'instale o Rust (rustup)',
  go = 'instale o Go',
  python3 = 'instale o Python 3',
  docker = 'instale o Docker',
  bun = 'instale o Bun',
  deno = 'instale o Deno',
  meson = 'instale o Meson',
  cmake = 'instale o CMake',
  php = 'instale o PHP',
  ruby = 'instale o Ruby',
  dotnet = 'instale o .NET SDK', composer = 'instale o Composer',
  bundle = 'instale o Bundler (gem install bundler)',
  sbt = 'instale o sbt', mill = 'instale o Mill',
  mix = 'instale o Elixir (traz mix)', rebar3 = 'instale o rebar3',
  cabal = 'instale via ghcup', stack = 'instale via ghcup',
  dart = 'instale o Dart SDK', flutter = 'instale o Flutter SDK',
  swift = 'instale o toolchain Swift',
  terraform = 'instale o Terraform', pwsh = 'instale o PowerShell',
  lua = 'instale o Lua',
}

---@return string[]
function M.health_lines()
  local lines = { 'tarefas e ferramentas de build/teste:' }
  for _, tool in ipairs({ 'mvn', 'gradle', 'npm', 'pnpm', 'yarn', 'bun',
      'deno', 'make', 'cmake', 'meson', 'cargo', 'go', 'python3', 'php',
      'ruby', 'docker', 'dotnet', 'composer', 'bundle', 'sbt', 'mill',
      'mix', 'rebar3', 'cabal', 'stack', 'dart', 'flutter', 'swift',
      'terraform', 'pwsh', 'lua' }) do
    if vim.fn.executable(tool) == 1 then
      lines[#lines + 1] = ('  %s: encontrada'):format(tool)
    else
      lines[#lines + 1] = ('  %s: ausente — %s'):format(tool, tool_hints[tool])
    end
  end
  lines[#lines + 1] = '  pytest: ' .. (M.pytest_available()
    and 'encontrado' or 'ausente — pip install pytest (a tarefa usa python3 -m pytest)')
  local ok, list, errors, root = pcall(M.discover)
  if ok then
    lines[#lines + 1] = ('  tarefas descobertas em %s: %d'):format(root, #list)
    for _, err in ipairs(errors) do
      lines[#lines + 1] = '  - ' .. err
    end
  end
  lines[#lines + 1] = ('  simultâneas: %d rodando de no máximo %d '
    .. '(tasks_max_parallel)'):format(M.running_count(), M.max_parallel())
  for _, run in ipairs(M.running()) do
    lines[#lines + 1] = ('  - rodando #%d: %s'):format(run.id, run.task.name)
  end
  if state.last then
    lines[#lines + 1] = ('  última tarefa: %s (%s)'):format(
      state.last.task.name, state.last.status)
  end
  return lines
end

---@param config table
function M.setup(config)
  state.config = config
end

function M.teardown()
  M.cancel_all()
  state.last = nil
  state.runs = {}
  state.listeners = {}
  state.max_parallel_override = nil
end

return M
