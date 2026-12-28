--- Tarefas do GrandoJ: descoberta por tipo de projeto, execução com
--- argumentos em lista (nunca shell concatenado de dado do projeto),
--- confiança de workspace, cancelamento e erros navegáveis.
--- Nada executa ao abrir o projeto: só por ação explícita.
local M = {}

local MAX_OUTPUT = 5000

local state = {
  config = nil,
  last = nil, -- última execução (rodando ou encerrada)
  history = {}, -- ids recentes por root, em memória
}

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
  if n:match('test') or n:match('spec') or n:match('verify') or n:match('check') then
    return 'test'
  elseif n:match('clean') or n:match('down') then
    return 'clean'
  elseif n:match('build') or n:match('compile') or n:match('package') or n:match('install') then
    return 'build'
  elseif n:match('run') or n:match('start') or n:match('dev') or n:match('serve') or n:match('up') then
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

local function discover_maven(root, list)
  if not exists(root .. '/pom.xml') then
    return
  end
  local mvn = exists(root .. '/mvnw') and (root .. '/mvnw') or 'mvn'
  local pom = read_file(root .. '/pom.xml') or ''
  add(list, { id = 'maven:build', name = 'Maven: package', source = 'maven', root = root,
    kind = 'build', cmd = { mvn, '-B', 'package', '-DskipTests' } })
  add(list, { id = 'maven:test', name = 'Maven: test', source = 'maven', root = root,
    kind = 'test', cmd = { mvn, '-B', 'test' } })
  add(list, { id = 'maven:verify', name = 'Maven: verify', source = 'maven', root = root,
    kind = 'test', cmd = { mvn, '-B', 'verify' } })
  add(list, { id = 'maven:clean', name = 'Maven: clean', source = 'maven', root = root,
    kind = 'clean', destructive = true, cmd = { mvn, '-B', 'clean' } })
  if pom:match('spring%-boot') then
    add(list, { id = 'maven:run', name = 'Maven: spring-boot:run', source = 'maven',
      root = root, kind = 'run', cmd = { mvn, '-B', 'spring-boot:run' } })
  end
end

local function discover_gradle(root, list)
  local build = exists(root .. '/build.gradle') and root .. '/build.gradle'
    or exists(root .. '/build.gradle.kts') and root .. '/build.gradle.kts'
    or nil
  if not build and not exists(root .. '/settings.gradle')
      and not exists(root .. '/settings.gradle.kts') then
    return
  end
  local gradle = exists(root .. '/gradlew') and (root .. '/gradlew') or 'gradle'
  local content = build and read_file(build) or ''
  add(list, { id = 'gradle:build', name = 'Gradle: build', source = 'gradle', root = root,
    kind = 'build', cmd = { gradle, 'build', '-x', 'test' } })
  add(list, { id = 'gradle:test', name = 'Gradle: test', source = 'gradle', root = root,
    kind = 'test', cmd = { gradle, 'test' } })
  add(list, { id = 'gradle:clean', name = 'Gradle: clean', source = 'gradle', root = root,
    kind = 'clean', destructive = true, cmd = { gradle, 'clean' } })
  if content:match('springframework%.boot') or content:match('spring%-boot') then
    add(list, { id = 'gradle:run', name = 'Gradle: bootRun', source = 'gradle', root = root,
      kind = 'run', cmd = { gradle, 'bootRun' } })
  elseif content:match('application') then
    add(list, { id = 'gradle:run', name = 'Gradle: run', source = 'gradle', root = root,
      kind = 'run', cmd = { gradle, 'run' } })
  end
end

local function discover_node(root, list)
  local pkg_path = root .. '/package.json'
  local content = read_file(pkg_path)
  if not content then
    return
  end
  local ok, pkg = pcall(vim.json.decode, content)
  if not ok or type(pkg) ~= 'table' or type(pkg.scripts) ~= 'table' then
    return
  end
  local manager = 'npm'
  if exists(root .. '/pnpm-lock.yaml') then
    manager = 'pnpm'
  elseif exists(root .. '/yarn.lock') then
    manager = 'yarn'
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

local function discover_cargo_go(root, list)
  if exists(root .. '/Cargo.toml') then
    add(list, { id = 'cargo:build', name = 'Cargo: build', source = 'cargo', root = root,
      kind = 'build', cmd = { 'cargo', 'build' } })
    add(list, { id = 'cargo:test', name = 'Cargo: test', source = 'cargo', root = root,
      kind = 'test', cmd = { 'cargo', 'test' } })
    add(list, { id = 'cargo:run', name = 'Cargo: run', source = 'cargo', root = root,
      kind = 'run', cmd = { 'cargo', 'run' } })
    add(list, { id = 'cargo:clean', name = 'Cargo: clean', source = 'cargo', root = root,
      kind = 'clean', destructive = true, cmd = { 'cargo', 'clean' } })
  end
  if exists(root .. '/go.mod') then
    add(list, { id = 'go:build', name = 'Go: build ./...', source = 'go', root = root,
      kind = 'build', cmd = { 'go', 'build', './...' } })
    add(list, { id = 'go:test', name = 'Go: test ./...', source = 'go', root = root,
      kind = 'test', cmd = { 'go', 'test', './...' } })
    add(list, { id = 'go:vet', name = 'Go: vet ./...', source = 'go', root = root,
      kind = 'test', cmd = { 'go', 'vet', './...' } })
    if exists(root .. '/main.go') then
      add(list, { id = 'go:run', name = 'Go: run .', source = 'go', root = root,
        kind = 'run', cmd = { 'go', 'run', '.' } })
    end
  end
end

--- pytest como módulo, checado isolado (-I não lê o cwd do projeto)
--- e uma vez por sessão: descoberta não vira custo repetido.
---@return boolean
function M.pytest_available()
  if state.pytest_available == nil then
    if vim.fn.executable('pytest') == 1 then
      state.pytest_available = true
    elseif vim.fn.executable('python3') == 1 then
      vim.fn.system({ 'python3', '-I', '-c', 'import pytest' })
      state.pytest_available = vim.v.shell_error == 0
    else
      state.pytest_available = false
    end
  end
  return state.pytest_available
end

local function discover_python(root, list)
  local has_pytest_config = exists(root .. '/pytest.ini') or exists(root .. '/pyproject.toml')
    or exists(root .. '/setup.cfg') or exists(root .. '/tox.ini')
    or exists(root .. '/tests') or exists(root .. '/test')
  if has_pytest_config then
    local task = add(list, { id = 'python:pytest', name = 'Python: pytest', source = 'python',
      root = root, kind = 'test', cmd = { 'python3', '-m', 'pytest' } })
    if task.available and not M.pytest_available() then
      task.available = false
      task.missing = 'pytest (módulo)'
    end
  end
  if exists(root .. '/manage.py') then
    add(list, { id = 'python:django-test', name = 'Django: test', source = 'python',
      root = root, kind = 'test', cmd = { 'python3', 'manage.py', 'test' } })
    add(list, { id = 'python:django-run', name = 'Django: runserver', source = 'python',
      root = root, kind = 'run', cmd = { 'python3', 'manage.py', 'runserver' } })
  end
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
  if type(raw) ~= 'table' or type(raw.name) ~= 'string' or raw.name == '' then
    errors[#errors + 1] = 'tarefa sem nome ignorada (' .. source .. ')'
    return nil
  end
  if type(raw.cmd) ~= 'table' or #raw.cmd == 0 then
    errors[#errors + 1] = ('tarefa "%s" sem cmd em lista de argumentos; ignorada'):format(raw.name)
    return nil
  end
  local cmd = {}
  for _, part in ipairs(raw.cmd) do
    if type(part) ~= 'string' then
      errors[#errors + 1] = ('tarefa "%s" com argumento não textual; ignorada'):format(raw.name)
      return nil
    end
    cmd[#cmd + 1] = part
  end
  local env = {}
  if type(raw.env) == 'table' then
    for key, value in pairs(raw.env) do
      if type(key) == 'string' and type(value) == 'string' then
        env[key] = value
      end
    end
  end
  local cwd = root
  if type(raw.cwd) == 'string' and raw.cwd ~= '' then
    cwd = raw.cwd:sub(1, 1) == '/' and raw.cwd or (root .. '/' .. raw.cwd)
  end
  return {
    id = source .. ':' .. raw.name,
    name = raw.name,
    source = source,
    root = root,
    kind = type(raw.kind) == 'string' and raw.kind or nil,
    cmd = cmd,
    cwd = vim.fs.normalize(cwd),
    env = env,
    destructive = raw.destructive == true,
    timeout_ms = type(raw.timeout_ms) == 'number' and raw.timeout_ms or nil,
  }
end

local function discover_user(root, list, errors)
  local content = read_file(root .. '/.grandoj/tasks.json')
  if content then
    local ok, data = pcall(vim.json.decode, content)
    if not ok or type(data) ~= 'table' then
      errors[#errors + 1] = '.grandoj/tasks.json inválido; tarefas do projeto ignoradas'
    else
      local items = data.tasks or data
      if type(items) == 'table' then
        for _, raw in ipairs(items) do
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
  discover_maven(root, list)
  discover_gradle(root, list)
  discover_node(root, list)
  discover_make(root, list)
  discover_cargo_go(root, list)
  discover_python(root, list)
  discover_docker_jenkins(root, list)
  discover_user(root, list, errors)
  local kind_order = { run = 1, build = 2, test = 3, clean = 4, other = 5 }
  table.sort(list, function(a, b)
    local ka, kb = kind_order[a.kind] or 5, kind_order[b.kind] or 5
    if ka ~= kb then
      return ka < kb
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
  local content = read_file(configs_path())
  if not content then
    return {}
  end
  local ok, data = pcall(vim.json.decode, content)
  return ok and type(data) == 'table' and data or {}
end

local function write_configs(data)
  vim.fn.mkdir(vim.fn.stdpath('state'), 'p')
  local f = io.open(configs_path(), 'w')
  if f then
    f:write(vim.json.encode(data))
    f:close()
  end
end

---@param root string
---@return table { selected?: string, recents?: string[] }
function M.run_config(root)
  local key = vim.fn.sha256(root):sub(1, 16)
  return read_configs()[key] or {}
end

local function save_run_config(root, task_id)
  local configs = read_configs()
  local key = vim.fn.sha256(root):sub(1, 16)
  local entry = configs[key] or {}
  entry.selected = task_id
  local recents = { task_id }
  for _, id in ipairs(entry.recents or {}) do
    if id ~= task_id and #recents < 10 then
      recents[#recents + 1] = id
    end
  end
  entry.recents = recents
  configs[key] = entry
  write_configs(configs)
  state.history[root] = recents
end

-- Parse de erros e resumo de testes ---------------------------------------

local error_patterns = {
  { '^(.-%.java):(%d+): error:', 'javac' },
  { '^(.-%.tsx?):(%d+),(%d+) %- error', 'tsc' },
  { '^(.-%.go):(%d+):(%d+):', 'go' },
  { '^(.-%.go):(%d+):', 'go' },
  { '^%s*%-%->%s+(.-):(%d+):(%d+)', 'rust' },
  { '^(.-%.py):(%d+):', 'pytest' },
  { '^(.-):(%d+):(%d+): fatal error:', 'gcc' },
  { '^(.-):(%d+):(%d+): error:', 'gcc' },
}

---@param lines string[]
---@param root string
---@return table[] errors { file, lnum, col, text, tool }
function M.parse_errors(lines, root)
  local errors, seen = {}, {}
  for _, line in ipairs(lines) do
    for _, spec in ipairs(error_patterns) do
      local file, lnum, col = line:match(spec[1])
      if file and lnum then
        if type(col) == 'string' and not col:match('^%d+$') then
          col = nil
        end
        local path = file
        if path:sub(1, 1) ~= '/' then
          path = root .. '/' .. path
        end
        path = vim.fs.normalize(path)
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
    local gtotal, gfailed = line:match('(%d+) tests completed,%s*(%d+) failed')
    if gtotal then
      return ('Gradle: %s teste(s), %s falha(s)'):format(gtotal, gfailed)
    end
    if line:match('^=+.*%d+ passed') or line:match('%d+ passed in [%d%.]+s')
        or line:match('%d+ failed') and line:match('in [%d%.]+s') then
      return 'pytest: ' .. vim.trim(line:gsub('^=+', ''):gsub('=+$', ''))
    end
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
  for _, arg in ipairs(task.cmd or {}) do
    parts[#parts + 1] = arg:match('%s') and ('"' .. arg .. '"') or arg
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
    local line = (run.partial or '') .. chunk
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
  if run.on_update then
    run.on_update(run)
  end
end

---@return table|nil última execução
function M.last_run()
  return state.last
end

---@return boolean
function M.is_running()
  return state.last ~= nil and state.last.status == 'running'
end

--- Executa uma tarefa. Workspace não confiável não executa tarefa do
--- projeto: sem confirmação explícita (opts.confirm ou prompt de
--- confiança), nada roda. Tarefa destrutiva pede confirmação própria.
---@param task table
---@param opts table|nil { confirm?: fun(msg): boolean, on_update?: fun(run), on_exit?: fun(run) }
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
  if M.is_running() then
    local msg = 'já existe uma tarefa rodando: cancele antes de iniciar outra'
    notify(msg, vim.log.levels.WARN)
    return nil, msg
  end

  local trust = require('grandoj.workspace.trust')
  local status = trust.status(task.root)
  if status ~= 'trusted' then
    local allowed = false
    if opts.confirm then
      allowed = opts.confirm(('Workspace não confiável (%s): %s\nExecutar a tarefa "%s"?')
        :format(status, task.root, task.name)) == true
      if allowed then
        trust.allow(task.root)
      end
    elseif state.config and state.config.trust_prompt then
      local ok = trust.confirm_and_run(task.root, function()
        return true
      end, ('a tarefa "%s"'):format(task.name))
      allowed = ok
    end
    if not allowed then
      local msg = ('tarefa não executada: workspace não confiável (%s)'):format(status)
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

  local run = {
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
  save_run_config(task.root, task.id)

  local timeout = task.timeout_ms
    or (state.config and state.config.tasks_timeout_ms)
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
    if run.on_update then
      run.on_update(run)
    end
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
  if run.on_update then
    run.on_update(run)
  end
  return run, nil
end

---@return boolean
function M.cancel()
  local run = state.last
  if not run or run.status ~= 'running' or not run.job_id then
    return false
  end
  run.cancelled = true
  -- jobstop encerra o grupo de processos do job no Unix
  vim.fn.jobstop(run.job_id)
  return true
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
    return make('python:pytest-file', 'pytest: ' .. vim.fn.fnamemodify(file, ':t'),
      { 'python3', '-m', 'pytest', file })
  elseif ext == 'go' then
    local dir = vim.fn.fnamemodify(file, ':h')
    local rel = dir:sub(#root + 2)
    return make('go:test-file', 'Go: test ' .. (rel ~= '' and rel or '.'),
      { 'go', 'test', rel ~= '' and ('./' .. rel) or '.' })
  elseif ext == 'java' or ext == 'kt' then
    if exists(root .. '/pom.xml') then
      local mvn = exists(root .. '/mvnw') and (root .. '/mvnw') or 'mvn'
      return make('maven:test-file', 'Maven: -Dtest=' .. base,
        { mvn, '-B', 'test', '-Dtest=' .. base })
    end
    local gradle = exists(root .. '/gradlew') and (root .. '/gradlew') or 'gradle'
    return make('gradle:test-file', 'Gradle: --tests ' .. base,
      { gradle, 'test', '--tests', base })
  elseif ext == 'ts' or ext == 'tsx' or ext == 'js' or ext == 'jsx' then
    local manager = exists(root .. '/pnpm-lock.yaml') and 'pnpm'
      or exists(root .. '/yarn.lock') and 'yarn' or 'npm'
    return make('node:test-file', manager .. ': test ' .. vim.fn.fnamemodify(file, ':t'),
      { manager, 'test', '--', file })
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
}

---@return string[]
function M.health_lines()
  local lines = { 'tarefas e ferramentas de build/teste:' }
  for _, tool in ipairs({ 'mvn', 'gradle', 'npm', 'pnpm', 'yarn', 'make',
      'cargo', 'go', 'python3', 'docker' }) do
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
  M.cancel()
  state.last = nil
end

return M
