--- Demais linguagens do GrandoJ (GJ11), carregado sob demanda:
--- Go, Python, Rust, C/C++, C#, PHP, Ruby, Scala e os formatos
--- HTML/CSS/SCSS/JSON/YAML. Profundidade honesta sobre a base
--- GJ08 (servidor conhecido) e GJ09 (tarefas): detecção de
--- projeto, tarefas build/teste e health com instrução. Quem
--- conhece framework/biblioteca é o servidor da linguagem.
local M = {}

local function exists(path)
  return vim.uv.fs_stat(path) ~= nil
end

local function read_file(path)
  local f = io.open(path, 'r')
  if not f then return nil end
  local content = f:read('*a')
  f:close()
  return content
end

local function first_glob(root, pattern)
  local files = vim.fn.glob(root .. '/' .. pattern, false, true)
  table.sort(files)
  return files[1]
end

---@param root string
---@return table info por linguagem detectada
function M.detect(root)
  local info = { root = root }
  local gomod = read_file(root .. '/go.mod')
  if gomod then
    info.go = { module = gomod:match('module%s+([^%s]+)'),
      version = gomod:match('\ngo%s+([%d%.]+)') or gomod:match('^go%s+([%d%.]+)') }
  end
  if exists(root .. '/pyproject.toml') or exists(root .. '/setup.py')
      or exists(root .. '/requirements.txt') or exists(root .. '/manage.py')
      or exists(root .. '/pytest.ini') or exists(root .. '/tests')
      or exists(root .. '/test') or exists(root .. '/main.py')
      or exists(root .. '/app.py') or exists(root .. '/__main__.py') then
    local venv = exists(root .. '/.venv/bin/python') and (root .. '/.venv')
      or exists(root .. '/venv/bin/python') and (root .. '/venv') or nil
    local pyproject = read_file(root .. '/pyproject.toml') or ''
    local scripts = {}
    local section = pyproject:match('%[project%.scripts%](.-)%f[%[]')
      or pyproject:match('%[project%.scripts%](.*)$') or ''
    for name, target in section:gmatch('([%w%._%-]+)%s*=%s*"([^"]+)"') do
      scripts[#scripts + 1] = { name = name, target = target }
    end
    table.sort(scripts, function(a, b) return a.name < b.name end)
    local entry = nil
    for _, name in ipairs({ 'main.py', 'app.py', '__main__.py' }) do
      if exists(root .. '/' .. name) then entry = name break end
    end
    info.python = { venv = venv, django = exists(root .. '/manage.py'),
      entry = entry, scripts = scripts,
      pytest_config = exists(root .. '/pytest.ini')
        or pyproject:find('%[tool%.pytest') ~= nil }
  end
  local cargo = read_file(root .. '/Cargo.toml')
  if cargo then
    info.rust = { package = cargo:match('%[package%][^%[]-name%s*=%s*"([^"]+)"'),
      workspace = cargo:find('%[workspace%]') ~= nil }
  end
  if exists(root .. '/CMakeLists.txt') or exists(root .. '/compile_commands.json')
      or exists(root .. '/meson.build') then
    info.cpp = { cmake = exists(root .. '/CMakeLists.txt'),
      meson = exists(root .. '/meson.build'),
      compile_commands = exists(root .. '/compile_commands.json')
        or exists(root .. '/build/compile_commands.json') }
  end
  local sln = first_glob(root, '*.sln')
  local projects = {}
  for _, pattern in ipairs({ '*.csproj', '*/*.csproj', '*/*/*.csproj',
      '*/*/*/*.csproj' }) do
    for _, proj in ipairs(vim.fn.glob(root .. '/' .. pattern, false, true)) do
      projects[#projects + 1] = proj
      if #projects >= 50 then break end
    end
    if #projects >= 50 then break end
  end
  table.sort(projects, function(a, b)
    local at = a:lower():match('test') and 1 or 0
    local bt = b:lower():match('test') and 1 or 0
    if at ~= bt then return at < bt end
    return #a < #b
  end)
  if sln or projects[1] then
    info.csharp = { solution = sln, project = projects[1], projects = projects }
  end
  local composer = read_file(root .. '/composer.json')
  if composer or exists(root .. '/artisan')
      or exists(root .. '/public/index.php') then
    local ok, data = pcall(vim.json.decode, composer or '')
    local scripts = ok and type(data) == 'table'
      and type(data.scripts) == 'table' and data.scripts or {}
    info.php = { name = ok and type(data) == 'table' and data.name or nil,
      scripts = scripts,
      artisan = exists(root .. '/artisan'),
      public_dir = exists(root .. '/public'),
      phpunit = exists(root .. '/phpunit.xml') or exists(root .. '/phpunit.xml.dist') }
  end
  if exists(root .. '/Gemfile') or exists(root .. '/bin/rails') then
    info.ruby = { rspec = exists(root .. '/spec'),
      rake = exists(root .. '/Rakefile'),
      rails = exists(root .. '/bin/rails')
        or exists(root .. '/config/application.rb') }
  end
  local sbt = read_file(root .. '/build.sbt')
  if sbt then
    info.scala = { version = sbt:match('scalaVersion%s*:=%s*"([^"]+)"') }
  end
  return info
end

---@param root string
---@return table[] tarefas das linguagens detectadas
function M.tasks(root)
  local info = M.detect(root)
  local out = {}
  local function add(id, name, source, kind, cmd, destructive, priority)
    out[#out + 1] = { id = id, name = name, source = source, root = root,
      kind = kind, cmd = cmd, destructive = destructive == true,
      priority = priority }
  end
  if info.go then
    add('go:build', 'Go: build ./...', 'go', 'build', { 'go', 'build', './...' })
    add('go:test', 'Go: test ./...', 'go', 'test', { 'go', 'test', './...' })
    add('go:vet', 'Go: vet ./...', 'go', 'test', { 'go', 'vet', './...' })
    if exists(root .. '/main.go') then
      add('go:run', 'Go: run .', 'go', 'run', { 'go', 'run', '.' })
    end
    local mains = vim.fn.glob(root .. '/cmd/*/main.go', false, true)
    table.sort(mains)
    for _, main in ipairs(mains) do
      local name = main:match('/cmd/([^/]+)/main%.go$')
      if name then
        add('go:run:' .. name, 'Go: run ./cmd/' .. name, 'go', 'run',
          { 'go', 'run', './cmd/' .. name })
      end
    end
  end
  if info.python then
    -- venv detectado é usado para a tarefa, nunca ativado em
    -- silêncio no shell do usuário
    local python = info.python.venv and (info.python.venv .. '/bin/python') or 'python3'
    add('python:pytest', 'Python: pytest', 'python', 'test',
      { python, '-m', 'pytest' })
    if info.python.django then
      add('python:django-test', 'Django: test', 'python', 'test',
        { python, 'manage.py', 'test' })
      add('python:django-run', 'Django: runserver', 'python', 'run',
        { python, 'manage.py', 'runserver' })
    elseif info.python.entry then
      add('python:run', 'Python: ' .. info.python.entry, 'python', 'run',
        { python, info.python.entry })
    end
    for _, script in ipairs(info.python.scripts or {}) do
      local module = script.target:match('^([%w%._]+)')
      if module then
        add('python:script:' .. script.name,
          'Python: ' .. script.name .. ' ([project.scripts])',
          'python', 'run', { python, '-m', module })
      end
    end
  end
  if info.rust then
    add('cargo:build', 'Cargo: build', 'cargo', 'build', { 'cargo', 'build' })
    add('cargo:test', 'Cargo: test', 'cargo', 'test', { 'cargo', 'test' })
    add('cargo:run', 'Cargo: run', 'cargo', 'run', { 'cargo', 'run' })
    add('cargo:clean', 'Cargo: clean', 'cargo', 'clean', { 'cargo', 'clean' }, true)
  end
  if info.cpp and info.cpp.cmake then
    -- configurar antes de build: clone limpo não tem build/ ainda
    add('cmake:configure', 'CMake: configurar (build/)', 'cmake', 'build',
      { 'cmake', '-S', '.', '-B', 'build' }, false, 1)
    add('cmake:build', 'CMake: build', 'cmake', 'build',
      { 'cmake', '--build', 'build' }, false, 2)
    add('cmake:test', 'CMake: ctest', 'cmake', 'test',
      { 'ctest', '--test-dir', 'build', '--output-on-failure' })
  end
  if info.cpp and info.cpp.meson then
    local configured = exists(root .. '/build/build.ninja')
      or exists(root .. '/build/meson-info')
    add('meson:setup', 'Meson: ' .. (configured and 'reconfigurar' or 'setup')
      .. ' (build/)', 'meson', 'build',
      configured and { 'meson', 'setup', '--reconfigure', 'build' }
        or { 'meson', 'setup', 'build' }, false, 1)
    add('meson:compile', 'Meson: compile', 'meson', 'build',
      { 'meson', 'compile', '-C', 'build' }, false, 2)
    add('meson:test', 'Meson: test', 'meson', 'test',
      { 'meson', 'test', '-C', 'build' })
  end
  if info.csharp then
    local target = info.csharp.solution or info.csharp.project
    add('dotnet:build', 'dotnet: build', 'dotnet', 'build', { 'dotnet', 'build', target })
    add('dotnet:test', 'dotnet: test', 'dotnet', 'test', { 'dotnet', 'test', target })
    if info.csharp.project then
      add('dotnet:run', 'dotnet: run', 'dotnet', 'run',
        { 'dotnet', 'run', '--project', info.csharp.project })
    end
  end
  if info.php then
    if info.php.phpunit then
      local phpunit = exists(root .. '/vendor/bin/phpunit')
        and (root .. '/vendor/bin/phpunit') or 'phpunit'
      add('php:phpunit', 'PHP: phpunit', 'php', 'test', { phpunit })
    end
    if info.php.artisan then
      add('php:artisan-serve', 'PHP: artisan serve (Laravel)', 'php', 'run',
        { 'php', 'artisan', 'serve' })
    elseif info.php.public_dir then
      add('php:serve', 'PHP: servidor embutido (public/)', 'php', 'run',
        { 'php', '-S', 'localhost:8000', '-t', 'public' })
    end
    if info.php.scripts and info.php.scripts.test ~= nil then
      add('php:composer-test', 'PHP: composer test', 'php', 'test',
        { 'composer', 'test' })
    end
  end
  if info.ruby then
    if info.ruby.rspec then
      add('ruby:rspec', 'Ruby: rspec', 'ruby', 'test',
        { 'bundle', 'exec', 'rspec' })
    end
    if info.ruby.rake then
      add('ruby:rake-test', 'Ruby: rake test', 'ruby', 'test',
        { 'bundle', 'exec', 'rake', 'test' })
    end
    if info.ruby.rails then
      add('ruby:rails-server', 'Rails: bin/rails server', 'ruby', 'run',
        exists(root .. '/bin/rails')
          and { root .. '/bin/rails', 'server' }
          or { 'bundle', 'exec', 'rails', 'server' })
    end
  end
  if info.scala then
    add('scala:compile', 'Scala: sbt compile', 'scala', 'build', { 'sbt', 'compile' })
    add('scala:test', 'Scala: sbt test', 'scala', 'test', { 'sbt', 'test' })
    add('scala:run', 'Scala: sbt run', 'scala', 'run', { 'sbt', 'run' })
  end
  return out
end

local SERVERS = {
  go = { 'gopls', 'instale o gopls (go install golang.org/x/tools/gopls@latest)' },
  python = { 'pyright-langserver', 'instale o pyright (npm/pip) ou o pylsp' },
  rust = { 'rust-analyzer', 'instale o rust-analyzer (rustup component add rust-analyzer)' },
  cpp = { 'clangd', 'instale o clangd; gere compile_commands.json para precisão' },
  csharp = { 'csharp-ls', 'instale o csharp-ls (dotnet tool) ou o OmniSharp' },
  php = { 'intelephense', 'instale o intelephense (npm)' },
  ruby = { 'ruby-lsp', 'instale a gem ruby-lsp' },
  scala = { 'metals', 'instale o Metals e deixe metals no PATH' },
}

--- Info do arquivo atual (filetype e servidor) + projeto.
---@param root string|nil
---@param bufnr integer|nil
---@return string[]
function M.info_lines(root, bufnr)
  bufnr = (bufnr and bufnr ~= 0) and bufnr or vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(bufnr)
  local filetype = vim.bo[bufnr].filetype
  local lines = {
    'arquivo atual: ' .. (name ~= '' and vim.fn.fnamemodify(name, ':~:.')
      or '(sem arquivo)'),
    'filetype: ' .. (filetype ~= '' and filetype or '(nenhum)'),
  }
  local servers = {}
  local known = require('grandoj.lsp').known
  local names = vim.tbl_keys(known)
  table.sort(names)
  for _, server_name in ipairs(names) do
    local spec = known[server_name]
    if vim.tbl_contains(spec.filetypes or {}, filetype) then
      local present = spec.cmd and vim.fn.executable(spec.cmd[1]) == 1
      servers[#servers + 1] = ('%s (%s)'):format(server_name,
        present and 'presente' or 'ausente — ' .. (spec.install or 'instale e deixe no PATH'))
    end
  end
  lines[#lines + 1] = 'servidor deste arquivo: '
    .. (#servers > 0 and table.concat(servers, '; ')
      or 'nenhum servidor conhecido para este filetype')
  local dap = require('grandoj.dap')
  if dap.adapters[filetype] then
    lines[#lines + 1] = 'debug deste arquivo: adaptador '
      .. dap.adapters[filetype].name
  elseif dap.no_adapter[filetype] then
    lines[#lines + 1] = 'debug deste arquivo: ' .. dap.no_adapter[filetype]
  end
  vim.list_extend(lines, M.health_lines(root))
  return lines
end

---@param root string|nil
---@return string[]
function M.health_lines(root)
  root = root or require('grandoj.workspace.project').root()
  local info = M.detect(root)
  local lines = {}
  local labels = { go = 'go', python = 'python', rust = 'rust', cpp = 'c/c++',
    csharp = 'c#', php = 'php', ruby = 'ruby', scala = 'scala' }
  for _, lang in ipairs({ 'go', 'python', 'rust', 'cpp', 'csharp', 'php', 'ruby', 'scala' }) do
    if info[lang] then
      local server = SERVERS[lang]
      local present = vim.fn.executable(server[1]) == 1
      lines[#lines + 1] = ('%s: projeto detectado; servidor %s %s'):format(
        labels[lang], server[1],
        present and 'encontrado' or ('ausente — ' .. server[2]))
      if lang == 'python' then
        lines[#lines + 1] = '  venv: ' .. (info.python.venv
          or 'nenhum (.venv/venv); tarefas usam python3 do PATH')
      end
      if lang == 'cpp' then
        lines[#lines + 1] = '  compile_commands.json: '
          .. (info.cpp.compile_commands and 'presente'
            or 'ausente — clangd fica impreciso sem ele')
      end
    end
  end
  if #lines == 0 then
    lines[1] = 'linguagens: nenhum projeto Go/Python/Rust/C/C++/C#/PHP/Ruby/Scala aqui'
  end
  return lines
end

--- Validar JSON (decode real) ou YAML (checagem básica declarada:
--- tabs, indentação inconsistente e dois-pontos), com linha do erro.
---@param bufnr integer|nil
---@return table|nil erro { lnum, message } ou nil se válido
function M.validate(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local ft = vim.bo[bufnr].filetype
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  if ft == 'json' or ft == 'jsonc' then
    local ok, err = pcall(vim.json.decode, table.concat(lines, '\n'))
    if ok then return nil end
    local msg = tostring(err)
    local pos = tonumber(msg:match('at character (%d+)') or msg:match('position (%d+)'))
    local lnum = 1
    if pos then
      local seen = 0
      for i, line in ipairs(lines) do
        seen = seen + #line + 1
        if seen >= pos then lnum = i break end
      end
    end
    return { lnum = lnum, message = 'JSON inválido: ' .. msg }
  elseif ft:match('^yaml') then
    local prev_indent = 0
    for i, line in ipairs(lines) do
      if line:find('\t') then
        return { lnum = i, message = 'YAML inválido: tabulação na indentação' }
      end
      local indent = #(line:match('^ *') or '')
      local content = line:sub(indent + 1)
      if content ~= '' and not content:match('^#') and not content:match('^%-')
          and not content:find(':', 1, true) and indent <= prev_indent then
        return { lnum = i, message = 'YAML suspeito: linha sem dois-pontos nem item de lista' }
      end
      if content ~= '' then prev_indent = indent end
    end
    return nil
  end
  return { lnum = 1, message = 'validação conhecida só para JSON/YAML; '
    .. 'para o resto, o servidor da linguagem diagnostica' }
end

--- Formatar HTML/CSS/SCSS/JSON/YAML: prettier do projeto/PATH
--- quando existe; sem ele, erro honesto (LSP também formata).
---@param bufnr integer|nil
---@return boolean|nil, string|nil err
function M.format(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local root = require('grandoj.workspace.project').root()
  -- prettier do projeto é código do projeto: só com confiança;
  -- sem ela, apenas o prettier do PATH do usuário
  local local_prettier = root .. '/node_modules/.bin/prettier'
  local prettier = nil
  if exists(local_prettier)
      and require('grandoj.workspace.trust').is_trusted(root) then
    prettier = local_prettier
  elseif vim.fn.executable('prettier') == 1 then
    prettier = 'prettier'
  end
  if not prettier then
    if exists(local_prettier) then
      return nil, 'prettier do projeto só roda em workspace confiável '
        .. '(:GrandoJTrust allow); nenhum download é feito'
    end
    return nil, 'prettier ausente (projeto ou PATH) e nenhum download é feito; '
      .. 'Ctrl+Alt+L usa o servidor da linguagem quando presente'
  end
  local name = vim.api.nvim_buf_get_name(bufnr)
  local input = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n') .. '\n'
  local out = vim.fn.system({ prettier, '--stdin-filepath', name ~= '' and name or 'arquivo.json' }, input)
  if vim.v.shell_error ~= 0 then
    return nil, 'prettier falhou: ' .. vim.trim(out):sub(1, 200)
  end
  local view = vim.fn.winsaveview()
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, vim.split(out:gsub('\n$', ''), '\n'))
  vim.fn.winrestview(view)
  return true
end

return M
