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
  if not gomod and exists(root .. '/go.work') then
    info.go = { workspace = true }
  end
  if gomod then
    info.go = { module = gomod:match('module%s+([^%s]+)'),
      version = gomod:match('\ngo%s+([%d%.]+)') or gomod:match('^go%s+([%d%.]+)') }
  end
  local manage = exists(root .. '/manage.py') and 'manage.py'
    or first_glob(root, '*/manage.py')
  if manage then manage = manage:sub(#root + 2) end
  if exists(root .. '/pyproject.toml') or exists(root .. '/setup.py')
      or exists(root .. '/requirements.txt') or exists(root .. '/Pipfile')
      or manage or exists(root .. '/pytest.ini')
      or first_glob(root, 'tests/test_*.py') or first_glob(root, 'test_*.py')
      or exists(root .. '/main.py')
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
    info.python = { venv = venv, django = manage ~= nil, manage = manage,
      entry = entry, scripts = scripts,
      pytest_config = exists(root .. '/pytest.ini')
        or pyproject:find('%[tool%.pytest') ~= nil,
      fastapi = (pyproject .. (read_file(root .. '/requirements.txt') or ''))
        :lower():find('fastapi', 1, true) ~= nil }
  end
  local cargo = read_file(root .. '/Cargo.toml')
  if cargo then
    info.rust = { package = cargo:match('%[package%][^%[]-name%s*=%s*"([^"]+)"'),
      workspace = cargo:find('%[workspace%]') ~= nil,
      virtual = cargo:find('%[workspace%]') ~= nil and cargo:find('%[package%]') == nil }
  end
  if exists(root .. '/CMakeLists.txt') or exists(root .. '/compile_commands.json')
      or exists(root .. '/meson.build') then
    info.cpp = { cmake = exists(root .. '/CMakeLists.txt'),
      meson = exists(root .. '/meson.build'),
      compile_commands = exists(root .. '/compile_commands.json')
        or exists(root .. '/build/compile_commands.json') }
  end
  local sln = first_glob(root, '*.sln') or first_glob(root, '*.slnx')
  local projects = {}
  for _, pattern in ipairs({ '*.csproj', '*/*.csproj', '*/*/*.csproj',
      '*/*/*/*.csproj', '*.fsproj', '*/*.fsproj', '*.vbproj', '*/*.vbproj' }) do
    for _, proj in ipairs(vim.fn.glob(root .. '/' .. pattern, false, true)) do
      projects[#projects + 1] = proj
      if #projects >= 50 then break end
    end
    if #projects >= 50 then break end
  end
  local function is_exe(proj)
    local content = read_file(proj) or ''
    return content:find('<OutputType>Exe</OutputType>', 1, true) ~= nil
      or content:find('Microsoft.NET.Sdk.Web', 1, true) ~= nil
  end
  table.sort(projects, function(a, b)
    local at = a:lower():match('test') and 1 or 0
    local bt = b:lower():match('test') and 1 or 0
    if at ~= bt then return at < bt end
    local ae, be = is_exe(a) and 0 or 1, is_exe(b) and 0 or 1
    if ae ~= be then return ae < be end
    return #a < #b
  end)
  if sln or projects[1] then
    info.csharp = { solution = sln, project = projects[1], projects = projects }
  end
  local composer = read_file(root .. '/composer.json')
  if composer or exists(root .. '/artisan')
      or exists(root .. '/public/index.php')
      or exists(root .. '/index.php') then
    local ok, data = pcall(vim.json.decode, composer or '')
    local scripts = ok and type(data) == 'table'
      and type(data.scripts) == 'table' and data.scripts or {}
    info.php = { name = ok and type(data) == 'table' and data.name or nil,
      scripts = scripts,
      artisan = exists(root .. '/artisan'),
      public_dir = exists(root .. '/public'),
      phpunit = exists(root .. '/phpunit.xml') or exists(root .. '/phpunit.xml.dist')
        or exists(root .. '/vendor/bin/phpunit') }
  end
  if exists(root .. '/Gemfile') or exists(root .. '/Gemfile.lock') or exists(root .. '/bin/rails') then
    info.ruby = { rspec = exists(root .. '/spec'),
      rake = exists(root .. '/Rakefile'),
      rails = exists(root .. '/bin/rails')
        or exists(root .. '/config/application.rb') }
  end
  local sbt = read_file(root .. '/build.sbt')
  if sbt then
    info.scala = { version = sbt:match('scalaVersion%s*:=%s*"([^"]+)"') }
  elseif exists(root .. '/build.sc') then
    info.scala = { mill = true }
  end
  if exists(root .. '/mix.exs') then
    info.elixir = { phoenix = (read_file(root .. '/mix.exs') or '')
      :find('phoenix', 1, true) ~= nil }
  end
  if exists(root .. '/rebar.config') then info.erlang = {} end
  if exists(root .. '/stack.yaml') or exists(root .. '/cabal.project')
      or first_glob(root, '*.cabal') then
    info.haskell = { stack = exists(root .. '/stack.yaml') }
  end
  local pubspec = read_file(root .. '/pubspec.yaml')
  if pubspec then
    info.dart = { flutter = pubspec:find('flutter:', 1, true) ~= nil
      or exists(root .. '/lib/main.dart') and pubspec:find('sdk: flutter', 1, true) ~= nil }
  end
  if exists(root .. '/Package.swift') then info.swift = {} end
  if first_glob(root, '*.tf') then info.terraform = {} end
  if exists(root .. '/build.zig') or exists(root .. '/build.zig.zon') then
    info.zig = {}
  end
  if first_glob(root, '*.nimble') then info.nim = {} end
  if exists(root .. '/shard.yml') then info.crystal = {} end
  if exists(root .. '/Project.toml') then info.julia = {} end
  if exists(root .. '/DESCRIPTION') or first_glob(root, '*.Rproj') then
    info.r = {}
  end
  if exists(root .. '/cpanfile') or exists(root .. '/Makefile.PL') then
    info.perl = { makefile_pl = exists(root .. '/Makefile.PL') }
  end
  if exists(root .. '/dune-project') then info.ocaml = {} end
  if first_glob(root, '*.fsproj') or first_glob(root, '*/*.fsproj') then
    info.fsharp = {}
  end
  if exists(root .. '/foundry.toml') then
    info.solidity = { foundry = true }
  elseif first_glob(root, 'hardhat.config.*') then
    info.solidity = { hardhat = true }
  end
  if exists(root .. '/schema.prisma')
      or exists(root .. '/prisma/schema.prisma') then
    info.prisma = { schema = exists(root .. '/prisma/schema.prisma')
      and 'prisma/schema.prisma' or 'schema.prisma' }
  end
  if exists(root .. '/buf.yaml') or exists(root .. '/buf.yml') then
    info.proto = {}
  end
  if exists(root .. '/Chart.yaml') then info.helm = {} end
  if exists(root .. '/kustomization.yaml')
      or exists(root .. '/kustomization.yml') then
    info.kubernetes = {}
  end
  if exists(root .. '/ansible.cfg') or exists(root .. '/playbook.yml')
      or exists(root .. '/playbook.yaml') then
    info.ansible = { playbook = exists(root .. '/playbook.yml')
      and 'playbook.yml' or 'playbook.yaml' }
  end
  if exists(root .. '/WORKSPACE') or exists(root .. '/WORKSPACE.bazel')
      or exists(root .. '/MODULE.bazel') or exists(root .. '/BUILD.bazel') then
    info.bazel = {}
  end
  if exists(root .. '/flake.nix') or exists(root .. '/default.nix') then
    info.nix = { flake = exists(root .. '/flake.nix') }
  end
  if first_glob(root, 'cypress.config.*') then info.cypress = {} end
  if first_glob(root, 'graphql.config.*') then info.graphql = {} end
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
    if info.python.pytest_config or exists(root .. '/tests')
        or exists(root .. '/test') or first_glob(root, 'test_*.py')
        or first_glob(root, '*_test.py') then
      add('python:pytest', 'Python: pytest', 'python', 'test',
        { python, '-m', 'pytest' })
    end
    if info.python.django then
      local manage = info.python.manage or 'manage.py'
      add('python:django-test', 'Django: test', 'python', 'test',
        { python, manage, 'test' })
      add('python:django-run', 'Django: runserver', 'python', 'run',
        { python, manage, 'runserver' })
      add('python:django-migrate', 'Django: migrate', 'python', 'other',
        { python, manage, 'migrate' })
      add('python:django-check', 'Django: check', 'python', 'test',
        { python, manage, 'check' })
    elseif info.python.fastapi then
      local entry = info.python.entry or 'main.py'
      local mod = entry:gsub('%.py$', ''):gsub('/', '.')
      add('python:fastapi', 'FastAPI: uvicorn ' .. mod .. ':app',
        'python', 'run', { python, '-m', 'uvicorn', mod .. ':app',
          '--reload' })
    elseif info.python.entry then
      add('python:run', 'Python: ' .. info.python.entry, 'python', 'run',
        { python, info.python.entry })
    end
    for _, script in ipairs(info.python.scripts or {}) do
      local module, fn = script.target:match('^([%w%._]+):([%w%._]+)')
      if module and fn then
        add('python:script:' .. script.name,
          'Python: ' .. script.name .. ' ([project.scripts])',
          'python', 'run', { python, '-c',
            ('from %s import %s; %s()'):format(module, fn, fn) })
      end
    end
  end
  if info.rust then
    add('cargo:build', 'Cargo: build', 'cargo', 'build', { 'cargo', 'build' })
    add('cargo:test', 'Cargo: test', 'cargo', 'test', { 'cargo', 'test' })
    if not info.rust.virtual then
      add('cargo:run', 'Cargo: run', 'cargo', 'run', { 'cargo', 'run' })
    end
    add('cargo:clean', 'Cargo: clean', 'cargo', 'clean', { 'cargo', 'clean' }, true)
  end
  if info.cpp and info.cpp.cmake then
    -- configurar antes de build: clone limpo não tem build/ ainda
    add('cmake:configure', 'CMake: configurar (build/)', 'cmake', 'build',
      { 'cmake', '-S', '.', '-B', 'build',
        '-DCMAKE_EXPORT_COMPILE_COMMANDS=ON' }, false, 1)
    add('cmake:build', 'CMake: build', 'cmake', 'build',
      { 'cmake', '--build', 'build' }, false, 2)
    add('cmake:test', 'CMake: ctest', 'cmake', 'test',
      { 'ctest', '--test-dir', 'build', '--output-on-failure' })
  end
  if info.cpp and info.cpp.meson then
    local dir = info.cpp.cmake and 'build-meson' or 'build'
    local configured = exists(root .. '/' .. dir .. '/build.ninja')
      or exists(root .. '/' .. dir .. '/meson-info')
    add('meson:setup', 'Meson: ' .. (configured and 'reconfigurar' or 'setup')
      .. ' (' .. dir .. '/)', 'meson', 'build',
      configured and { 'meson', 'setup', '--reconfigure', dir }
        or { 'meson', 'setup', dir }, false, 1)
    add('meson:compile', 'Meson: compile', 'meson', 'build',
      { 'meson', 'compile', '-C', dir }, false, 2)
    add('meson:test', 'Meson: test', 'meson', 'test',
      { 'meson', 'test', '-C', dir })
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
    elseif exists(root .. '/index.php') then
      add('php:run', 'PHP: index.php', 'php', 'run',
        { 'php', 'index.php' })
    elseif info.php.public_dir then
      add('php:serve', 'PHP: servidor embutido (public/)', 'php', 'run',
        { 'php', '-S', 'localhost:8000', '-t', 'public' })
    end
    if type(info.php.scripts) == 'table' then
      local names = vim.tbl_keys(info.php.scripts)
      table.sort(names)
      for _, name in ipairs(names) do
        add('php:composer-' .. name, 'PHP: composer ' .. name, 'php',
          name == 'test' and 'test' or 'other', { 'composer', name })
      end
    end
  end
  if info.ruby then
    if info.ruby.rspec then
      add('ruby:rspec', 'Ruby: rspec', 'ruby', 'test',
        { 'bundle', 'exec', 'rspec' })
    end
    if info.ruby.rake then
      local lock = read_file(root .. '/Gemfile.lock') or ''
      local cmd = lock:find('rake %(', 1, false)
        and { 'bundle', 'exec', 'rake', 'test' }
        or { 'rake', 'test' }
      add('ruby:rake-test', 'Ruby: rake test', 'ruby', 'test', cmd)
    end
    if exists(root .. '/main.rb') then
      add('ruby:run', 'Ruby: main.rb', 'ruby', 'run',
        { 'ruby', 'main.rb' })
    end
    if info.ruby.rails then
      add('ruby:rails-server', 'Rails: bin/rails server', 'ruby', 'run',
        exists(root .. '/bin/rails')
          and { root .. '/bin/rails', 'server' }
          or { 'bundle', 'exec', 'rails', 'server' })
    end
  end
  if info.scala and info.scala.mill then
    add('scala:compile', 'Scala: mill compile', 'scala', 'build', { 'mill', '__.compile' })
    add('scala:test', 'Scala: mill test', 'scala', 'test', { 'mill', '__.test' })
  elseif info.scala then
    add('scala:compile', 'Scala: sbt compile', 'scala', 'build', { 'sbt', 'compile' })
    add('scala:test', 'Scala: sbt test', 'scala', 'test', { 'sbt', 'test' })
    add('scala:run', 'Scala: sbt run', 'scala', 'run', { 'sbt', 'run' })
  end
  if info.elixir then
    add('elixir:compile', 'Elixir: mix compile', 'elixir', 'build', { 'mix', 'compile' })
    add('elixir:test', 'Elixir: mix test', 'elixir', 'test', { 'mix', 'test' })
    add('elixir:format', 'Elixir: mix format --check-formatted', 'elixir', 'test',
      { 'mix', 'format', '--check-formatted' })
    if info.elixir.phoenix then
      add('elixir:phx-server', 'Phoenix: mix phx.server', 'elixir', 'run',
        { 'mix', 'phx.server' })
    end
  end
  if info.erlang then
    add('erlang:compile', 'Erlang: rebar3 compile', 'erlang', 'build', { 'rebar3', 'compile' })
    add('erlang:eunit', 'Erlang: rebar3 eunit', 'erlang', 'test', { 'rebar3', 'eunit' })
    add('erlang:ct', 'Erlang: rebar3 ct', 'erlang', 'test', { 'rebar3', 'ct' })
  end
  if info.haskell then
    local tool = info.haskell.stack and 'stack' or 'cabal'
    add('haskell:build', 'Haskell: ' .. tool .. ' build', 'haskell', 'build', { tool, 'build' })
    add('haskell:test', 'Haskell: ' .. tool .. ' test', 'haskell', 'test', { tool, 'test' })
    add('haskell:run', 'Haskell: ' .. tool .. ' run', 'haskell', 'run', { tool, 'run' })
  end
  if info.dart then
    local tool = info.dart.flutter and 'flutter' or 'dart'
    add('dart:analyze', tool .. ': analyze', 'dart', 'test', { tool, 'analyze' })
    add('dart:test', tool .. ': test', 'dart', 'test', { tool, 'test' })
    add('dart:run', tool .. ': run', 'dart', 'run', { tool, 'run' })
    if info.dart.flutter then
      add('flutter:build', 'flutter: build', 'dart', 'build', { 'flutter', 'build' })
    end
  end
  if info.swift then
    add('swift:build', 'Swift: swift build', 'swift', 'build', { 'swift', 'build' })
    add('swift:test', 'Swift: swift test', 'swift', 'test', { 'swift', 'test' })
    add('swift:run', 'Swift: swift run', 'swift', 'run', { 'swift', 'run' })
  end
  if info.terraform then
    add('terraform:fmt', 'Terraform: fmt -check', 'terraform', 'test',
      { 'terraform', 'fmt', '-check', '-diff' })
    add('terraform:validate', 'Terraform: validate', 'terraform', 'test',
      { 'terraform', 'validate' })
    add('terraform:plan', 'Terraform: plan', 'terraform', 'other',
      { 'terraform', 'plan' })
  end
  if info.zig then
    add('zig:build', 'Zig: build', 'zig', 'build', { 'zig', 'build' })
    add('zig:test', 'Zig: build test', 'zig', 'test',
      { 'zig', 'build', 'test' })
    add('zig:run', 'Zig: build run', 'zig', 'run',
      { 'zig', 'build', 'run' })
    add('zig:fmt', 'Zig: fmt --check', 'zig', 'test',
      { 'zig', 'fmt', '--check', '.' })
  end
  if info.nim then
    add('nim:build', 'Nim: nimble build', 'nim', 'build',
      { 'nimble', 'build' })
    add('nim:test', 'Nim: nimble test', 'nim', 'test',
      { 'nimble', 'test' })
  end
  if info.crystal then
    add('crystal:build', 'Crystal: shards build', 'crystal', 'build',
      { 'shards', 'build' })
    add('crystal:test', 'Crystal: crystal spec', 'crystal', 'test',
      { 'crystal', 'spec' })
    if exists(root .. '/src/main.cr') then
      add('crystal:run', 'Crystal: run src/main.cr', 'crystal', 'run',
        { 'crystal', 'run', 'src/main.cr' })
    end
  end
  if info.julia then
    add('julia:test', 'Julia: Pkg.test', 'julia', 'test',
      { 'julia', '--project=.', '-e', 'using Pkg; Pkg.test()' })
    if exists(root .. '/src/main.jl') then
      add('julia:run', 'Julia: src/main.jl', 'julia', 'run',
        { 'julia', '--project=.', 'src/main.jl' })
    end
  end
  if info.r then
    add('r:check', 'R: R CMD check', 'r', 'test',
      { 'R', 'CMD', 'check', '--no-manual', '.' })
    add('r:test', 'R: testthat', 'r', 'test',
      { 'Rscript', '-e', 'testthat::test_dir("tests/testthat")' })
  end
  if info.perl then
    add('perl:test', 'Perl: prove -l t', 'perl', 'test',
      { 'prove', '-l', 't' })
    if info.perl.makefile_pl then
      add('perl:make-test', 'Perl: Makefile.PL + make test', 'perl',
        'test', { 'perl', 'Makefile.PL' })
    end
    if exists(root .. '/main.pl') then
      add('perl:run', 'Perl: main.pl', 'perl', 'run',
        { 'perl', 'main.pl' })
    end
  end
  if info.ocaml then
    add('ocaml:build', 'OCaml: dune build', 'ocaml', 'build',
      { 'dune', 'build' })
    add('ocaml:test', 'OCaml: dune runtest', 'ocaml', 'test',
      { 'dune', 'runtest' })
  end
  if info.solidity and info.solidity.foundry then
    add('solidity:build', 'Solidity: forge build', 'solidity', 'build',
      { 'forge', 'build' })
    add('solidity:test', 'Solidity: forge test', 'solidity', 'test',
      { 'forge', 'test' })
    add('solidity:fmt', 'Solidity: forge fmt --check', 'solidity',
      'test', { 'forge', 'fmt', '--check' })
  elseif info.solidity and info.solidity.hardhat then
    add('solidity:test', 'Solidity: hardhat test', 'solidity', 'test',
      { 'npx', 'hardhat', 'test' })
    add('solidity:build', 'Solidity: hardhat compile', 'solidity',
      'build', { 'npx', 'hardhat', 'compile' })
  end
  if info.prisma then
    add('prisma:generate', 'Prisma: generate', 'prisma', 'build',
      { 'npx', 'prisma', 'generate', '--schema', info.prisma.schema })
    add('prisma:validate', 'Prisma: validate', 'prisma', 'test',
      { 'npx', 'prisma', 'validate', '--schema', info.prisma.schema })
    add('prisma:studio', 'Prisma: studio', 'prisma', 'run',
      { 'npx', 'prisma', 'studio', '--schema', info.prisma.schema })
  end
  if info.proto then
    add('proto:lint', 'Protobuf: buf lint', 'proto', 'test',
      { 'buf', 'lint' })
    add('proto:generate', 'Protobuf: buf generate', 'proto', 'build',
      { 'buf', 'generate' })
    add('proto:format', 'Protobuf: buf format --diff', 'proto', 'test',
      { 'buf', 'format', '--diff' })
  end
  if info.helm then
    add('helm:lint', 'Helm: lint', 'helm', 'test', { 'helm', 'lint', '.' })
    add('helm:template', 'Helm: template', 'helm', 'other',
      { 'helm', 'template', '.' })
  end
  if info.kubernetes then
    add('k8s:kustomize', 'Kubernetes: kustomize build', 'kubernetes',
      'test', { 'kubectl', 'kustomize', '.' })
    add('k8s:dry-run', 'Kubernetes: apply --dry-run=client',
      'kubernetes', 'test',
      { 'kubectl', 'apply', '--dry-run=client', '-k', '.' })
  end
  if info.ansible then
    add('ansible:syntax', 'Ansible: --syntax-check', 'ansible', 'test',
      { 'ansible-playbook', info.ansible.playbook, '--syntax-check' })
    add('ansible:lint', 'Ansible: ansible-lint', 'ansible', 'test',
      { 'ansible-lint' })
  end
  if info.bazel then
    add('bazel:build', 'Bazel: build //...', 'bazel', 'build',
      { 'bazel', 'build', '//...' })
    add('bazel:test', 'Bazel: test //...', 'bazel', 'test',
      { 'bazel', 'test', '//...' })
  end
  if info.nix then
    if info.nix.flake then
      add('nix:check', 'Nix: flake check', 'nix', 'test',
        { 'nix', 'flake', 'check' })
      add('nix:build', 'Nix: build', 'nix', 'build', { 'nix', 'build' })
    else
      add('nix:build', 'Nix: nix-build', 'nix', 'build',
        { 'nix-build' })
    end
  end
  if info.cypress then
    add('cypress:run', 'Cypress: run', 'cypress', 'test',
      { 'npx', 'cypress', 'run' })
    add('cypress:open', 'Cypress: open', 'cypress', 'run',
      { 'npx', 'cypress', 'open' })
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
  elixir = { 'elixir-ls', 'instale o ElixirLS e deixe elixir-ls no PATH' },
  erlang = { 'erlang_ls', 'instale o erlang_ls e deixe-o no PATH' },
  haskell = { 'haskell-language-server-wrapper', 'instale via ghcup' },
  dart = { 'dart', 'instale o Dart/Flutter SDK (dart language-server)' },
  swift = { 'sourcekit-lsp', 'instale o toolchain Swift (sourcekit-lsp)' },
  terraform = { 'terraform-ls', 'instale o terraform-ls e deixe-o no PATH' },
  zig = { 'zls', 'instale o zls' }, nim = { 'nimlangserver', 'instale o nimlangserver' },
  crystal = { 'crystalline', 'instale o crystalline' },
  julia = { 'julia', 'instale Julia + LanguageServer.jl' },
  r = { 'R', 'instale R + pacote languageserver' },
  perl = { 'perlnavigator', 'instale o perlnavigator (npm)' },
  ocaml = { 'ocamllsp', 'instale o ocaml-lsp-server (opam)' },
  fsharp = { 'fsautocomplete', 'instale o FsAutoComplete' },
  solidity = { 'solidity-language-server', 'instale o servidor Solidity (npm)' },
  prisma = { 'prisma-language-server', 'instale @prisma/language-server' },
  proto = { 'protols', 'instale o protols' },
  helm = { 'helm_ls', 'instale o helm-ls' },
  kubernetes = { 'yaml-language-server', 'instale o yaml-language-server' },
  ansible = { 'ansible-language-server', 'instale o servidor Ansible' },
  bazel = { 'starlark-language-server', 'instale um servidor Starlark' },
  nix = { 'nil', 'instale o nil' },
  cypress = { 'typescript-language-server', 'instale o servidor TypeScript' },
  graphql = { 'graphql-ls', 'instale graphql-language-service-cli' },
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
    csharp = 'c#', php = 'php', ruby = 'ruby', scala = 'scala',
    elixir = 'elixir', erlang = 'erlang', haskell = 'haskell',
    dart = 'dart/flutter', swift = 'swift', terraform = 'terraform',
    zig = 'zig', nim = 'nim', crystal = 'crystal', julia = 'julia',
    r = 'r', perl = 'perl', ocaml = 'ocaml', fsharp = 'f#',
    solidity = 'solidity', prisma = 'prisma', proto = 'protobuf',
    helm = 'helm', kubernetes = 'kubernetes', ansible = 'ansible',
    bazel = 'bazel', nix = 'nix', cypress = 'cypress',
    graphql = 'graphql' }
  for _, lang in ipairs({ 'go', 'python', 'rust', 'cpp', 'csharp', 'php',
      'ruby', 'scala', 'elixir', 'erlang', 'haskell', 'dart', 'swift',
      'terraform', 'zig', 'nim', 'crystal', 'julia', 'r', 'perl',
      'ocaml', 'fsharp', 'solidity', 'prisma', 'proto', 'helm',
      'kubernetes', 'ansible', 'bazel', 'nix', 'cypress',
      'graphql' }) do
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
    lines[1] = 'linguagens: nenhum projeto conhecido aqui; '
      .. 'qualquer linguagem com servidor LSP entra pelo caminho universal'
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
    local text = table.concat(lines, '\n')
    if ft == 'jsonc' then
      text = text:gsub('/%*.-%*/', ''):gsub('//[^\n]*', '')
        :gsub(',%s*([}%]])', '%1')
    end
    local ok, err = pcall(vim.json.decode, text)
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
    local prev_indent, block_indent = 0, nil
    for i, line in ipairs(lines) do
      local indent = #(line:match('^ *') or '')
      local content = line:sub(indent + 1)
      if line:sub(1, indent + 1):find('\t') then
        return { lnum = i, message = 'YAML inválido: tabulação na indentação' }
      end
      if block_indent and content ~= '' and indent > block_indent then
        -- dentro de block scalar (| ou >): texto livre, não acusa
      else
        block_indent = nil
        if content:match(':%s*[>|][%+%-]?%s*$')
            or content:match('^%-%s*[>|][%+%-]?%s*$') then
          block_indent = indent
        end
        local opens = select(2, content:gsub('[%[%{]', ''))
        local closes = select(2, content:gsub('[%]%}]', ''))
        if opens > closes and content:find(':', 1, true)
            and not content:match(':%s*$') then
          return { lnum = i, message = 'YAML suspeito: flow [ ]/{ } não fechado na linha' }
        end
        if content ~= '' and not content:match('^#') and not content:match('^%-')
            and not content:find(':', 1, true) and indent <= prev_indent
            and prev_indent > 0 then
          return { lnum = i, message = 'YAML suspeito: linha sem dois-pontos nem item de lista' }
        end
      end
      if content ~= '' then prev_indent = indent end
    end
    return nil
  end
  return { lnum = 1, message = 'validação conhecida só para JSON/YAML; '
    .. 'para o resto, o servidor da linguagem diagnostica' }
end

--- Formatadores externos conhecidos por filetype (PATH do usuário,
--- sem download, stdin->stdout). Prettier cobre web/formatos.
local FORMATTERS = {
  go = { 'gofmt' }, rust = { 'rustfmt', '--edition', '2021' },
  python = { 'ruff', 'format', '-' },
  c = { 'clang-format' }, cpp = { 'clang-format' },
  dart = { 'dart', 'format' }, swift = { 'swift-format' },
  terraform = { 'terraform', 'fmt', '-' }, sh = { 'shfmt' },
  bash = { 'shfmt' }, zsh = { 'shfmt' },
  elixir = { 'mix', 'format', '-' }, lua = { 'stylua', '-' },
  java = { 'google-java-format', '-' }, kotlin = { 'ktlint', '--format', '--stdin' },
  scala = { 'scalafmt', '--stdin' }, ruby = { 'rubocop', '--auto-correct', '--stdin', 'arquivo.rb' },
  haskell = { 'ormolu' }, sql = { 'sqlformat', '-' },
  zig = { 'zig', 'fmt', '--stdin' },
  crystal = { 'crystal', 'tool', 'format', '-' },
  perl = { 'perltidy', '-st' },
  ocaml = { 'ocamlformat', '--name', 'arquivo.ml', '-' },
  fsharp = { 'fantomas', '--stdin' },
  nix = { 'nixfmt' }, bzl = { 'buildifier', '--type=build' },
  proto = { 'buf', 'format', '-' },
  solidity = { 'forge', 'fmt', '--stdin' },
}
local PRETTIER_FT = { html = true, htmlangular = true, css = true,
  scss = true, less = true, json = true, jsonc = true, yaml = true,
  ['yaml.docker-compose'] = true, ['yaml.github'] = true,
  ['yaml.gitlab'] = true, javascript = true, javascriptreact = true,
  typescript = true, typescriptreact = true, vue = true, svelte = true,
  markdown = true, graphql = true }

---@param bufnr integer|nil
---@return boolean|nil, string|nil err
function M.format(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local ft = vim.bo[bufnr].filetype
  if ft == '' then
    ft = vim.filetype.match({ buf = bufnr }) or ''
  end
  local root = require('grandoj.workspace.project').root()
  local name = vim.api.nvim_buf_get_name(bufnr)
  local input = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n') .. '\n'
  local cmd, label
  local native = FORMATTERS[ft]
  if native and vim.fn.executable(native[1]) == 1 then
    cmd, label = native, native[1]
  elseif PRETTIER_FT[ft] then
    -- prettier do projeto é código do projeto: só com confiança
    local local_prettier = root .. '/node_modules/.bin/prettier'
    if exists(local_prettier)
        and require('grandoj.workspace.trust').is_trusted(root) then
      cmd = { local_prettier, '--stdin-filepath', name ~= '' and name or 'arquivo.json' }
    elseif vim.fn.executable('prettier') == 1 then
      cmd = { 'prettier', '--stdin-filepath', name ~= '' and name or 'arquivo.json' }
    elseif exists(local_prettier) then
      return nil, 'prettier do projeto só roda em workspace confiável '
        .. '(:GrandoJTrust allow); nenhum download é feito'
    end
    label = 'prettier'
  end
  if ft == 'helm' then
    return nil, 'template Helm não é formatado automaticamente '
      .. '(Go template pode quebrar); valide com helm template'
  end
  if not cmd then
    local known = FORMATTERS[ft] and FORMATTERS[ft][1]
      or (PRETTIER_FT[ft] and 'prettier' or nil)
    return nil, (known
      and ('formatador %s ausente para %s; nenhum download é feito')
        :format(known, ft)
      or ('nenhum formatador conhecido para %s; Ctrl+Alt+L usa o '
        .. 'servidor da linguagem quando presente'):format(ft))
  end
  local result = vim.system(cmd, { stdin = input, text = true }):wait()
  if result.code ~= 0 then
    return nil, label .. ' falhou: '
      .. vim.trim(result.stderr or ''):sub(1, 200)
  end
  local out = result.stdout or ''
  if out == '' then return nil, label .. ' não retornou texto' end
  local view = vim.fn.winsaveview()
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, vim.split(out:gsub('\n$', ''), '\n'))
  vim.fn.winrestview(view)
  return true
end

return M
