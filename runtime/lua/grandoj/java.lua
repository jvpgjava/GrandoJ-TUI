--- Java e Spring Boot do GrandoJ (GJ10), carregado sob demanda:
--- nada aqui roda na abertura do editor nem em projeto não-Java.
--- Detecção lê arquivos do projeto (pom.xml, build.gradle*,
--- application*.properties/yml) sem executar código dele; a versão
--- do JDK vem do arquivo release da instalação, não de processo.
--- Endpoints e beans são reconhecimento textual honesto das
--- anotações: constantes e meta-anotações não são resolvidas —
--- quem resolve símbolo de verdade é o jdtls, quando presente.
local M = {}

local MAX_SCAN_FILES = 2000
local MAX_MODULE_TASKS = 20

local function exists(path)
  return vim.uv.fs_stat(path) ~= nil
end

local function is_dir(path)
  local stat = vim.uv.fs_stat(path)
  return stat ~= nil and stat.type == 'directory'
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

local function root_of(opts)
  if opts and opts.root then
    return opts.root
  end
  return require('grandoj.workspace.project').root()
end

local function config()
  local ok, core = pcall(require, 'grandoj.core')
  if ok then
    return core.state().config
  end
  return {}
end

-- JDK ---------------------------------------------------------------------

---@param home string|nil
---@return string|nil versão lida do arquivo release, sem executar nada
local function jdk_version_from_home(home)
  if not home or home == '' then
    return nil
  end
  local release = read_file(home .. '/release')
  if release then
    return release:match('JAVA_VERSION="([^"]+)"')
      or release:match('JAVA_VERSION=([%w%._%-]+)')
  end
  return nil
end

---@param version string|nil "21.0.3", "1.8.0_402", "17"
---@return integer|nil major
function M.java_major(version)
  if not version then
    return nil
  end
  local major = version:match('^1%.(%d+)') or version:match('^(%d+)')
  return major and tonumber(major) or nil
end

--- JDK escolhido: opção jdk_home, depois JAVA_HOME, depois o java
--- do PATH. Nenhum processo é executado para descobrir a versão.
---@return table { home?, java_bin?, version?, major?, source }
function M.jdk_info()
  local cfg = config()
  local home, source = nil, nil
  if cfg.jdk_home and cfg.jdk_home ~= '' then
    home, source = cfg.jdk_home, 'opção jdk_home'
  elseif vim.env.JAVA_HOME and vim.env.JAVA_HOME ~= '' then
    home, source = vim.env.JAVA_HOME, 'JAVA_HOME'
  end
  local java_bin = nil
  if home and exists(home .. '/bin/java') then
    java_bin = home .. '/bin/java'
  elseif vim.fn.executable('java') == 1 then
    java_bin = vim.fn.exepath('java')
    if not home and java_bin ~= '' then
      -- /usr/lib/jvm/.../bin/java -> home é dois níveis acima
      local candidate = vim.fn.fnamemodify(java_bin, ':h:h')
      if exists(candidate .. '/release') then
        home, source = candidate, 'PATH'
      else
        source = source or 'PATH'
      end
    end
  end
  local version = jdk_version_from_home(home)
  return {
    home = home,
    java_bin = java_bin,
    version = version,
    major = M.java_major(version),
    source = source,
    present = java_bin ~= nil,
  }
end

-- Detecção de projeto ------------------------------------------------------

local function maven_modules(pom)
  local modules = {}
  for module in pom:gmatch('<module>%s*([^<]+)%s*</module>') do
    modules[#modules + 1] = vim.trim(module)
  end
  return modules
end

local function gradle_modules(settings)
  local modules = {}
  if not settings then
    return modules
  end
  for line in settings:gmatch('[^\n]+') do
    if line:match('^%s*include[%s%(]') then
      for name in line:gmatch('[\'"]([^\'"]+)[\'"]') do
        modules[#modules + 1] = (name:gsub('^:', ''))
      end
    end
  end
  return modules
end

local function spring_in_maven(pom)
  local version = pom:match(
    '<artifactId>spring%-boot%-starter%-parent</artifactId>%s*<version>([^<]+)</version>')
  if version then
    return true, vim.trim(version), 'spring-boot-starter-parent no pom.xml'
  end
  if pom:match('spring%-boot%-maven%-plugin') then
    return true, nil, 'spring-boot-maven-plugin no pom.xml'
  end
  if pom:match('<artifactId>spring%-boot%-starter') then
    return true, nil, 'dependência spring-boot-starter no pom.xml'
  end
  return false, nil, nil
end

local function spring_in_gradle(content)
  if not content then
    return false, nil, nil
  end
  local version = content:match('org%.springframework%.boot[\'"]?%s*version%s*[\'"]([^\'"]+)')
    or content:match('id%s*%(?%s*[\'"]org%.springframework%.boot[\'"]%s*%)?%s*version%s*[\'"]([^\'"]+)')
  if content:match('org%.springframework%.boot') then
    return true, version, 'plugin org.springframework.boot no Gradle'
  end
  if content:match('spring%-boot%-starter') then
    return true, nil, 'dependência spring-boot-starter no Gradle'
  end
  if content:match('libs%.plugins%.spring%.boot')
      or content:match('alias%s*%(%s*libs%.plugins%.spring') then
    return true, nil, 'plugin Spring Boot via version catalog'
  end
  return false, nil, nil
end

local function declared_java_version(build_tool, content)
  if not content then
    return nil
  end
  if build_tool == 'maven' then
    return content:match('<java%.version>%s*([^<]+)%s*</java%.version>')
      or content:match('<maven%.compiler%.release>%s*([^<]+)%s*</maven%.compiler%.release>')
      or content:match('<maven%.compiler%.source>%s*([^<]+)%s*</maven%.compiler%.source>')
  end
  return content:match('JavaLanguageVersion%.of%((%d+)%)')
    or content:match('sourceCompatibility%s*=%s*[\'"]?([%w%.]+)')
    or content:match('targetCompatibility%s*=%s*[\'"]?([%w%.]+)')
end

--- Arquivos application*.properties/yml/yaml em src/main/resources
--- do root e dos módulos, com o perfil de cada um ('' = padrão).
local function config_files(root, modules)
  local files = {}
  local bases = { root }
  for _, module in ipairs(modules) do
    bases[#bases + 1] = root .. '/' .. (module:gsub(':', '/'))
  end
  for _, base in ipairs(bases) do
    local dir = base .. '/src/main/resources'
    if is_dir(dir) then
      local handle = vim.uv.fs_scandir(dir)
      while handle do
        local name = vim.uv.fs_scandir_next(handle)
        if not name then
          break
        end
        local profile = name:match('^application%-([%w%-]+)%.properties$')
          or name:match('^application%-([%w%-]+)%.ya?ml$')
        local is_default = name:match('^application%.properties$')
          or name:match('^application%.ya?ml$')
        if profile or is_default then
          files[#files + 1] = {
            profile = profile or '',
            file = dir .. '/' .. name,
            name = name,
          }
        end
      end
    end
  end
  table.sort(files, function(a, b)
    if a.profile ~= b.profile then
      return a.profile < b.profile
    end
    return a.file < b.file
  end)
  return files
end

---@param root string|nil
---@return table info do projeto Java (is_java=false fora de Java)
function M.detect(root)
  root = root or root_of()
  local info = { root = root, is_java = false, modules = {}, spring = { detected = false } }
  local pom_path = root .. '/pom.xml'
  local gradle_build = exists(root .. '/build.gradle') and root .. '/build.gradle'
    or exists(root .. '/build.gradle.kts') and root .. '/build.gradle.kts' or nil
  local gradle_settings = exists(root .. '/settings.gradle') and root .. '/settings.gradle'
    or exists(root .. '/settings.gradle.kts') and root .. '/settings.gradle.kts' or nil

  if exists(pom_path) then
    local pom = read_file(pom_path) or ''
    info.is_java = true
    info.build_tool = 'maven'
    info.build_file = pom_path
    info.wrapper = exists(root .. '/mvnw') and (root .. '/mvnw') or nil
    info.command = info.wrapper or 'mvn'
    info.modules = maven_modules(pom)
    local detected, version, evidence = spring_in_maven(pom)
    info.spring = { detected = detected, version = version, evidence = evidence }
    info.declared_java = declared_java_version('maven', pom)
  elseif gradle_build or gradle_settings then
    local content = gradle_build and read_file(gradle_build) or ''
    local settings = gradle_settings and read_file(gradle_settings) or nil
    info.is_java = true
    info.build_tool = 'gradle'
    info.build_file = gradle_build or gradle_settings
    info.gradle_dsl = gradle_build and gradle_build:match('%.kts$') and 'kotlin' or 'groovy'
    info.wrapper = exists(root .. '/gradlew') and (root .. '/gradlew') or nil
    info.command = info.wrapper or 'gradle'
    info.modules = gradle_modules(settings)
    local detected, version, evidence = spring_in_gradle(content)
    if not detected then
      -- Spring pode estar só no build de um módulo
      for _, module in ipairs(info.modules) do
        local dir = root .. '/' .. (module:gsub(':', '/'))
        local sub = read_file(dir .. '/build.gradle') or read_file(dir .. '/build.gradle.kts')
        detected, version, evidence = spring_in_gradle(sub)
        if detected then
          break
        end
      end
    end
    info.spring = { detected = detected, version = version, evidence = evidence }
    info.groovy = content:match('id%s*%(?%s*[\'"]groovy[\'"]') ~= nil
      or is_dir(root .. '/src/main/groovy')
    info.declared_java = declared_java_version('gradle', content)
  else
    -- sem build conhecido: ainda é Java se houver fontes no layout padrão
    if is_dir(root .. '/src/main/java') then
      info.is_java = true
    end
  end

  if info.is_java then
    info.config_files = config_files(root, info.modules)
    local profiles, seen = {}, {}
    for _, entry in ipairs(info.config_files) do
      if entry.profile ~= '' and not seen[entry.profile] then
        seen[entry.profile] = true
        profiles[#profiles + 1] = entry.profile
      end
    end
    info.profiles = profiles
    info.jdk = M.jdk_info()
  end
  return info
end

-- Perfis Spring da configuração de execução --------------------------------

---@param root string
---@return string perfis ativos escolhidos ('' = nenhum)
function M.active_profiles(root)
  local saved = require('grandoj.tasks').run_config(root).profiles
  if type(saved) == 'string' then
    return saved
  end
  local cfg = config()
  return cfg.java_profiles or ''
end

---@param root string
---@param profiles string ex.: 'dev' ou 'dev,local' ('' limpa)
function M.set_profiles(root, profiles)
  profiles = vim.trim(profiles or '')
  if profiles ~= '' and not profiles:match('^[%w%-,_]+$') then
    return nil, 'perfil inválido: use nomes separados por vírgula'
  end
  require('grandoj.tasks').save_profiles(root, profiles)
  return profiles
end

-- Tarefas Java/Spring (executadas pela infra da GJ09) -----------------------

---@param root string
---@param opts table|nil { profiles?: string }
---@return table[] tarefas cruas para grandoj.tasks descobrir
function M.tasks(root, opts)
  opts = opts or {}
  local info = M.detect(root)
  local list = {}
  if not info.build_tool then
    return list
  end
  local profiles = opts.profiles
  if profiles == nil then
    profiles = M.active_profiles(root)
  end
  local run_env = {}
  local profile_suffix = ''
  if profiles ~= '' then
    run_env.SPRING_PROFILES_ACTIVE = profiles
    profile_suffix = (' (perfil %s)'):format(profiles)
  end
  local cmd = info.command
  local function add(task)
    task.root = root
    list[#list + 1] = task
  end

  if info.build_tool == 'maven' then
    add({ id = 'maven:compile', name = 'Maven: compile', source = 'maven',
      kind = 'build', cmd = { cmd, '-B', 'compile' } })
    add({ id = 'maven:build', name = 'Maven: package', source = 'maven',
      kind = 'build', cmd = { cmd, '-B', 'package', '-DskipTests' } })
    add({ id = 'maven:test', name = 'Maven: test', source = 'maven',
      kind = 'test', cmd = { cmd, '-B', 'test' } })
    add({ id = 'maven:verify', name = 'Maven: verify', source = 'maven',
      kind = 'test', cmd = { cmd, '-B', 'verify' } })
    add({ id = 'maven:clean', name = 'Maven: clean', source = 'maven',
      kind = 'clean', destructive = true, cmd = { cmd, '-B', 'clean' } })
    if info.spring.detected then
      local run_cmd = { cmd, '-B', 'spring-boot:run' }
      local pom = read_file(root .. '/pom.xml') or ''
      if pom:match('<packaging>%s*pom%s*</packaging>') and #info.modules > 0 then
        for _, module in ipairs(info.modules) do
          local sub = read_file(root .. '/' .. module .. '/pom.xml') or ''
          if sub:match('spring%-boot') then
            run_cmd = { cmd, '-B', '-pl', module, '-am', 'spring-boot:run' }
            break
          end
        end
      end
      add({ id = 'maven:run', name = 'Maven: spring-boot:run' .. profile_suffix,
        source = 'maven', kind = 'run', env = run_env, cmd = run_cmd })
    end
    for i, module in ipairs(info.modules) do
      if i > MAX_MODULE_TASKS then
        break
      end
      add({ id = 'maven:compile:' .. module, name = 'Maven: compile ' .. module,
        source = 'maven', kind = 'build',
        cmd = { cmd, '-B', '-pl', module, '-am', 'compile' } })
      add({ id = 'maven:test:' .. module, name = 'Maven: test ' .. module,
        source = 'maven', kind = 'test',
        cmd = { cmd, '-B', '-pl', module, 'test' } })
    end
  else
    if info.groovy then
      add({ id = 'gradle:compile', name = 'Gradle: compileGroovy', source = 'gradle',
        kind = 'build', cmd = { cmd, 'compileGroovy', 'compileTestGroovy' } })
    else
      add({ id = 'gradle:compile', name = 'Gradle: compileJava', source = 'gradle',
        kind = 'build', cmd = { cmd, 'compileJava', 'compileTestJava' } })
    end
    add({ id = 'gradle:build', name = 'Gradle: build', source = 'gradle',
      kind = 'build', cmd = { cmd, 'build', '-x', 'test' } })
    add({ id = 'gradle:test', name = 'Gradle: test', source = 'gradle',
      kind = 'test', cmd = { cmd, 'test' } })
    add({ id = 'gradle:check', name = 'Gradle: check', source = 'gradle',
      kind = 'test', cmd = { cmd, 'check' } })
    add({ id = 'gradle:clean', name = 'Gradle: clean', source = 'gradle',
      kind = 'clean', destructive = true, cmd = { cmd, 'clean' } })
    local content = info.build_file and read_file(info.build_file) or ''
    if info.spring.detected then
      add({ id = 'gradle:run', name = 'Gradle: bootRun' .. profile_suffix,
        source = 'gradle', kind = 'run', env = run_env, cmd = { cmd, 'bootRun' } })
    elseif content:match('application') then
      add({ id = 'gradle:run', name = 'Gradle: run', source = 'gradle',
        kind = 'run', cmd = { cmd, 'run' } })
    end
    for i, module in ipairs(info.modules) do
      if i > MAX_MODULE_TASKS then
        break
      end
      local path = ':' .. module:gsub('/', ':')
      add({ id = 'gradle:compile:' .. module, name = 'Gradle: ' .. path .. ':compileJava',
        source = 'gradle', kind = 'build', cmd = { cmd, path .. ':compileJava' } })
      add({ id = 'gradle:test:' .. module, name = 'Gradle: ' .. path .. ':test',
        source = 'gradle', kind = 'test', cmd = { cmd, path .. ':test' } })
    end
  end
  return list
end

-- Pacote, classe e contrapartida teste <-> produção -------------------------

---@param path string
---@return string|nil pacote a partir de src/main|test/java, ou nil
function M.package_of(path)
  local dir = vim.fn.fnamemodify(path, ':h')
  local rel = dir:match('/src/[^/]+/java/(.+)$') or dir:match('/src/[^/]+/kotlin/(.+)$')
  if rel then
    return (rel:gsub('/', '.'))
  end
  if dir:match('/src/[^/]+/java$') or dir:match('/src/[^/]+/kotlin$') then
    return ''
  end
  return nil
end

---@param path string
---@return string nome simples da classe (sem extensão)
function M.class_name_of(path)
  return vim.fn.fnamemodify(path, ':t:r')
end

---@param path string
---@return string|nil fqcn quando o caminho segue o layout padrão
function M.fqcn_of(path)
  local package = M.package_of(path)
  if package == nil then
    return nil
  end
  local class = M.class_name_of(path)
  return package ~= '' and (package .. '.' .. class) or class
end

---@param path string arquivo .java
---@return string|nil counterpart, boolean exists, string|nil kind teste|producao
function M.counterpart(path)
  local main_dir, rest = path:match('^(.-/src/)main(/java/.+)$')
  if main_dir then
    local class = M.class_name_of(path)
    local dir = vim.fn.fnamemodify(path, ':h')
    local test_dir = dir:gsub('/src/main/java', '/src/test/java')
    for _, suffix in ipairs({ 'Test', 'Tests' }) do
      local candidate = test_dir .. '/' .. class .. suffix .. '.java'
      if exists(candidate) then
        return candidate, true, 'teste'
      end
    end
    return test_dir .. '/' .. class .. 'Test.java', false, 'teste'
  end
  local test_dir = path:match('^(.-/src/)test(/java/.+)$')
  if test_dir then
    local class = M.class_name_of(path):gsub('Tests?$', '')
    local dir = vim.fn.fnamemodify(path, ':h'):gsub('/src/test/java', '/src/main/java')
    local candidate = dir .. '/' .. class .. '.java'
    return candidate, exists(candidate), 'producao'
  end
  return nil, false, nil
end

local templates = {
  class = function(package, name)
    return {
      package ~= '' and ('package ' .. package .. ';') or nil,
      package ~= '' and '' or nil,
      'public class ' .. name .. ' {',
      '}',
    }
  end,
  interface = function(package, name)
    return {
      package ~= '' and ('package ' .. package .. ';') or nil,
      package ~= '' and '' or nil,
      'public interface ' .. name .. ' {',
      '}',
    }
  end,
  record = function(package, name)
    return {
      package ~= '' and ('package ' .. package .. ';') or nil,
      package ~= '' and '' or nil,
      'public record ' .. name .. '() {',
      '}',
    }
  end,
  enum = function(package, name)
    return {
      package ~= '' and ('package ' .. package .. ';') or nil,
      package ~= '' and '' or nil,
      'public enum ' .. name .. ' {',
      '}',
    }
  end,
  test = function(package, name)
    return {
      package ~= '' and ('package ' .. package .. ';') or nil,
      package ~= '' and '' or nil,
      'import org.junit.jupiter.api.Test;',
      '',
      'import static org.junit.jupiter.api.Assertions.assertTrue;',
      '',
      'class ' .. name .. ' {',
      '',
      '    @Test',
      '    void exemplo() {',
      '        assertTrue(true);',
      '    }',
      '}',
    }
  end,
}

local kind_labels = {
  class = 'classe', interface = 'interface', record = 'record',
  enum = 'enum', test = 'teste',
}

---@param name string
---@return boolean
local function valid_identifier(name)
  return name:match('^[%a_$][%w_$]*$') ~= nil
end

--- Cria classe/interface/record/enum/teste com pacote derivado do
--- caminho. Nome pode ser qualificado (com.exemplo.Foo). Nunca
--- sobrescreve arquivo existente; pede confirmação antes de criar.
---@param kind string class|interface|record|enum|test
---@param name string nome simples ou qualificado
---@param opts table|nil { root?, base_dir?, package?, confirm?, open? }
---@return string|nil path, string|nil err
function M.create_type(kind, name, opts)
  opts = opts or {}
  if not templates[kind] then
    return nil, 'tipo desconhecido: ' .. tostring(kind)
      .. ' (use class, interface, record, enum ou test)'
  end
  name = vim.trim(name or '')
  local package = opts.package
  local simple = name
  local qualified_package, qualified_name = name:match('^([%w_%.]+)%.([%a_$][%w_$]*)$')
  if qualified_package then
    package = package or qualified_package
    simple = qualified_name
  end
  if not valid_identifier(simple) then
    return nil, 'nome inválido para ' .. (kind_labels[kind] or kind) .. ': ' .. name
  end
  if package then
    for part in package:gmatch('[^%.]+') do
      if not valid_identifier(part) then
        return nil, 'pacote inválido: ' .. package
      end
    end
  end

  local root = opts.root or root_of()
  local base_dir = opts.base_dir
  if not base_dir then
    local current = vim.api.nvim_buf_get_name(0)
    local current_dir = current ~= '' and vim.fn.fnamemodify(current, ':h') or ''
    if kind == 'test' then
      if current_dir:match('/src/test/java') then
        base_dir = current_dir
      elseif current_dir:match('/src/main/java') then
        base_dir = current_dir:gsub('/src/main/java', '/src/test/java')
      else
        base_dir = root .. '/src/test/java'
      end
    elseif current_dir:match('/src/main/java') then
      base_dir = current_dir
    else
      base_dir = root .. '/src/main/java'
    end
  end
  -- com pacote explícito, a pasta é a raiz de fontes + pacote;
  -- sem pacote, a pasta atual manda e o pacote sai do caminho
  local dir = base_dir
  if package then
    local source_root = base_dir:match('^(.-/src/[^/]+/java)') or base_dir
    dir = source_root .. '/' .. (package:gsub('%.', '/'))
  else
    package = M.package_of(base_dir .. '/' .. simple .. '.java') or ''
  end
  local path = dir .. '/' .. simple .. '.java'
  if exists(path) then
    return nil, 'já existe, não sobrescrevo: ' .. path
  end
  local confirm = opts.confirm
  if confirm then
    if not confirm(('Criar %s %s em %s?'):format(
        kind_labels[kind], package ~= '' and (package .. '.' .. simple) or simple, path)) then
      return nil, 'cancelado pelo usuário'
    end
  elseif opts.confirmed ~= true then
    local choice = vim.fn.confirm(
      ('Criar %s %s?\n%s'):format(kind_labels[kind], simple, path),
      '&Criar\n&Cancelar', 2)
    if choice ~= 1 then
      return nil, 'cancelado pelo usuário'
    end
  end
  vim.fn.mkdir(dir, 'p')
  local lines = {}
  for _, line in ipairs(templates[kind](package, simple)) do
    if line ~= nil then
      lines[#lines + 1] = line
    end
  end
  if vim.fn.writefile(lines, path) ~= 0 then
    return nil, 'não foi possível escrever ' .. path
  end
  if opts.open ~= false then
    vim.cmd('edit ' .. vim.fn.fnameescape(path))
  end
  return path, nil
end

--- Alterna entre classe e teste correspondente. Se a contrapartida
--- não existe, oferece criar com o esqueleto certo (com confirmação).
---@param opts table|nil { confirm?, create? }
---@return string|nil path, string|nil err
function M.goto_counterpart(opts)
  opts = opts or {}
  local current = vim.api.nvim_buf_get_name(0)
  if not current:match('%.java$') then
    return nil, 'o arquivo atual não é .java'
  end
  local target, found, kind = M.counterpart(current)
  if not target then
    return nil, 'fora do layout src/main/java <-> src/test/java: sem contrapartida conhecida'
  end
  if found then
    vim.cmd('edit ' .. vim.fn.fnameescape(target))
    return target, nil
  end
  if opts.create == false then
    return nil, 'contrapartida não existe: ' .. target
  end
  local name = M.class_name_of(target)
  local package = M.package_of(target) or ''
  return M.create_type(kind == 'teste' and 'test' or 'class', name, {
    package = package,
    base_dir = vim.fn.fnamemodify(target, ':h'),
    confirm = opts.confirm,
    confirmed = opts.confirmed,
  })
end

-- Método sob o cursor (textual, para filtro de teste) ------------------------

---@param bufnr integer|nil
---@return string|nil nome do método que contém o cursor
function M.current_method(bufnr)
  bufnr = bufnr or 0
  local cursor = vim.api.nvim_win_get_cursor(0)[1]
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, cursor, false)
  for i = #lines, 1, -1 do
    local line = lines[i]
    if line:match('^%s*@') then
      line = ''
    end
    -- assinatura: modificadores/tipo nome(...) { ou nome(...) throws
    local name = line:match('^[%s%w%<%>%[%]%.]+%s([%a_$][%w_$]*)%s*%b()%s*[%w%s]*{?%s*$')
      or line:match('^%s*[%w]+%s+([%a_$][%w_$]*)%s*%b()')
    if name and not ({ if_ = true })[name]
        and name ~= 'if' and name ~= 'for' and name ~= 'while'
        and name ~= 'switch' and name ~= 'catch' and name ~= 'return'
        and name ~= 'new' then
      return name
    end
    if line:match('^%s*[%w@]') and line:match('%b()%s*{') then
      local candidate = line:match('([%a_$][%w_$]*)%s*%b()%s*{')
      if candidate and candidate ~= 'if' and candidate ~= 'for'
          and candidate ~= 'while' and candidate ~= 'switch'
          and candidate ~= 'catch' then
        return candidate
      end
    end
  end
  return nil
end

--- Tarefa de teste da classe/método do arquivo atual, com o filtro
--- que a ferramenta suporta: Maven -Dtest=Classe#metodo, Gradle
--- --tests "pacote.Classe.metodo". De classe de produção, mira o
--- teste correspondente.
---@param root string
---@param file string
---@param opts table|nil { method?: string|false }
---@return table|nil task crua, string|nil err
function M.test_filter_task(root, file, opts)
  opts = opts or {}
  local info = M.detect(root)
  if not info.build_tool then
    return nil, 'sem Maven/Gradle neste projeto para filtrar teste'
  end
  local target = file
  if file:match('/src/main/java/') then
    local counterpart = M.counterpart(file)
    if counterpart then
      target = counterpart
    end
  end
  local class = M.class_name_of(target)
  local fqcn = M.fqcn_of(target) or class
  local method = opts.method
  if method == nil and target == file then
    method = M.current_method(0)
  end
  if method == false then
    method = nil
  end
  if info.build_tool == 'maven' then
    local filter = method and (class .. '#' .. method) or class
    local module_args = {}
    for _, module in ipairs(info.modules) do
      if target:sub(1, #root + #module + 2) == root .. '/' .. module .. '/' then
        module_args = { '-pl', module, '-am',
          '-Dsurefire.failIfNoSpecifiedTests=false' }
        break
      end
    end
    local cmd = { info.command, '-B' }
    vim.list_extend(cmd, module_args)
    vim.list_extend(cmd, { 'test', '-Dtest=' .. filter })
    return {
      id = 'maven:test-file', name = 'Maven: -Dtest=' .. filter,
      cmd = cmd,
      source = 'maven', root = root, kind = 'test',
    }
  end
  local filter = method and (fqcn .. '.' .. method) or fqcn
  return {
    id = 'gradle:test-file', name = 'Gradle: --tests ' .. filter,
    source = 'gradle', root = root, kind = 'test',
    cmd = { info.command, 'test', '--tests', filter },
  }
end

--- Executar a classe com main do arquivo atual: Gradle application
--- (run) ou Maven exec plugin quando o pom o declara. Sem plugin
--- conhecido, diz isso em vez de inventar comando.
---@param root string
---@param file string
---@return table|nil task, string|nil err
function M.run_main_task(root, file)
  local info = M.detect(root)
  local content = table.concat(vim.fn.readfile(file), '\n')
  if not content:match('public%s+static%s+void%s+main%s*%(') then
    return nil, 'este arquivo não declara public static void main'
  end
  local fqcn = M.fqcn_of(file)
  if info.build_tool == 'gradle' then
    local build = info.build_file and read_file(info.build_file) or ''
    if info.spring.detected then
      return { id = 'gradle:run', name = 'Gradle: bootRun', source = 'gradle',
        root = root, kind = 'run', cmd = { info.command, 'bootRun' } }
    elseif build:match('application') then
      return { id = 'gradle:run', name = 'Gradle: run', source = 'gradle',
        root = root, kind = 'run', cmd = { info.command, 'run' } }
    end
    return nil, 'Gradle sem plugin application/Spring Boot: sem tarefa de execução conhecida'
  elseif info.build_tool == 'maven' then
    if info.spring.detected then
      return { id = 'maven:run', name = 'Maven: spring-boot:run', source = 'maven',
        root = root, kind = 'run', cmd = { info.command, '-B', 'spring-boot:run' } }
    end
    local pom = read_file(root .. '/pom.xml') or ''
    if pom:match('exec%-maven%-plugin') and fqcn then
      return { id = 'maven:exec-main', name = 'Maven: exec:java ' .. fqcn,
        source = 'maven', root = root, kind = 'run',
        cmd = { info.command, '-B', 'exec:java', '-Dexec.mainClass=' .. fqcn } }
    end
    return nil, 'Maven sem Spring Boot nem exec-maven-plugin: sem tarefa de execução conhecida'
  end
  return nil, 'sem Maven/Gradle neste projeto para executar o main'
end

-- Organizar imports sem LSP (limite declarado) -------------------------------

--- Ordena, remove duplicados e imports simples cujo nome não
--- aparece no resto do arquivo. Wildcard e static ficam (não dá
--- para saber sem o servidor). É o básico honesto sem LSP; com
--- jdtls, a code action dele é a completa.
---@param bufnr integer|nil
---@return table|nil resumo { before, after, removed }, string|nil err
function M.organize_imports(bufnr)
  bufnr = bufnr or 0
  if vim.bo[bufnr].filetype ~= 'java' then
    return nil, 'organizar imports é para buffer Java'
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local first, last = nil, nil
  for i, line in ipairs(lines) do
    if line:match('^import%s+') then
      first = first or i
      last = i
    elseif first and line ~= '' then
      break
    end
  end
  if not first then
    return { before = 0, after = 0, removed = {} }, nil
  end
  local body = {}
  for i, line in ipairs(lines) do
    if i < first or i > last then
      body[#body + 1] = line
    end
  end
  local body_text = table.concat(body, '\n')
  local seen, kept, removed = {}, {}, {}
  local before = 0
  for i = first, last do
    local line = vim.trim(lines[i])
    if line:match('^import%s+') then
      before = before + 1
      local fqcn = line:match('^import%s+static%s+([%w_%.%*]+)%s*;')
        or line:match('^import%s+([%w_%.%*]+)%s*;')
      local is_static = line:match('^import%s+static%s+') ~= nil
      local simple = fqcn and fqcn:match('([%a_$][%w_$]*)$')
      local wildcard = fqcn and fqcn:match('%*$') ~= nil
      if seen[line] then
        removed[#removed + 1] = line
      elseif not is_static and not wildcard and simple
          and not body_text:match('%f[%w_$]' .. simple .. '%f[^%w_$]') then
        removed[#removed + 1] = line
      else
        seen[line] = true
        kept[#kept + 1] = line
      end
    end
  end
  table.sort(kept, function(a, b)
    local sa = a:match('^import%s+static%s+') and 1 or 0
    local sb = b:match('^import%s+static%s+') and 1 or 0
    if sa ~= sb then
      return sa < sb
    end
    return a < b
  end)
  vim.api.nvim_buf_set_lines(bufnr, first - 1, last, false, kept)
  return { before = before, after = #kept, removed = removed }, nil
end

-- Varredura de endpoints e beans (textual) -----------------------------------

local bean_annotations = {
  SpringBootApplication = 'aplicação Spring Boot',
  RestController = 'controller REST',
  Controller = 'controller',
  Service = 'service',
  Repository = 'repository',
  Entity = 'entidade JPA',
  Component = 'componente',
  Configuration = 'configuração',
}

local mapping_verbs = {
  GetMapping = 'GET', PostMapping = 'POST', PutMapping = 'PUT',
  DeleteMapping = 'DELETE', PatchMapping = 'PATCH',
}

local function java_files(root, modules)
  local files, truncated = {}, false
  local bases = { root }
  for _, module in ipairs(modules or {}) do
    bases[#bases + 1] = root .. '/' .. (module:gsub(':', '/'))
  end
  local skip = { target = true, build = true, ['.git'] = true, node_modules = true }
  local function walk(dir)
    if truncated or not is_dir(dir) then
      return
    end
    local handle = vim.uv.fs_scandir(dir)
    while handle do
      local name, kind = vim.uv.fs_scandir_next(handle)
      if not name then
        break
      end
      local path = dir .. '/' .. name
      if kind == 'directory' and not skip[name] then
        walk(path)
      elseif kind == 'file' and name:match('%.java$') then
        files[#files + 1] = path
        if #files >= MAX_SCAN_FILES then
          truncated = true
          return
        end
      end
    end
  end
  for _, base in ipairs(bases) do
    walk(base .. '/src/main/java')
  end
  table.sort(files)
  return files, truncated
end

local function annotation_path(args)
  if not args then
    return ''
  end
  return args:match('value%s*=%s*"([^"]*)"')
    or args:match('path%s*=%s*"([^"]*)"')
    or args:match('^%s*"?{?%s*"([^"]*)"')
    or ''
end

local function join_paths(base, path)
  local joined = (base or '') .. '/' .. (path or '')
  joined = joined:gsub('/+', '/')
  if #joined > 1 then
    joined = joined:gsub('/$', '')
  end
  return joined
end

---@param root string|nil
---@return table { endpoints, beans, files_scanned, truncated }
function M.scan(root)
  root = root or root_of()
  local info = M.detect(root)
  local files, truncated = java_files(root, info.modules)
  local endpoints, beans = {}, {}
  for _, file in ipairs(files) do
    local lines = vim.fn.readfile(file)
    local class_name, class_base = nil, ''
    local pending = {} -- anotações aguardando classe/método
    for lnum, line in ipairs(lines) do
      local annotation, args = line:match('@([%a][%w]*)%s*(%b())')
      if not annotation then
        annotation = line:match('@([%a][%w]*)%s*$') or line:match('@([%a][%w]*)%s+')
      end
      if annotation then
        pending[#pending + 1] = { name = annotation, args = args, lnum = lnum }
      end
      local declared = line:match('^%s*[%w%s]*%f[%w]class%f[^%w]%s+([%a_$][%w_$]*)')
        or line:match('^%s*[%w%s]*%f[%w]record%f[^%w]%s+([%a_$][%w_$]*)')
        or line:match('^%s*[%w%s]*%f[%w]interface%f[^%w]%s+([%a_$][%w_$]*)')
      if declared then
        class_name = declared
        class_base = ''
        for _, item in ipairs(pending) do
          if bean_annotations[item.name] then
            beans[#beans + 1] = {
              kind = bean_annotations[item.name],
              annotation = '@' .. item.name,
              class = declared,
              fqcn = (function()
                local pkg = M.package_of(file)
                return pkg and pkg ~= '' and (pkg .. '.' .. declared) or declared
              end)(),
              file = file,
              lnum = item.lnum,
            }
          elseif item.name == 'RequestMapping' then
            class_base = annotation_path(item.args and item.args:sub(2, -2))
          end
        end
        pending = {}
      elseif class_name and #pending > 0 and not line:match('^%s*@') then
        local method = line:match('([%a_$][%w_$]*)%s*%b()%s*[%w%s]*{?%s*$')
          or line:match('([%a_$][%w_$]*)%s*%b()%s+throws')
        if method and method ~= 'if' and method ~= 'for' and method ~= 'while' then
          for _, item in ipairs(pending) do
            local verb = mapping_verbs[item.name]
            local path_args = item.args and item.args:sub(2, -2) or nil
            if verb then
              endpoints[#endpoints + 1] = {
                method = verb,
                path = join_paths(class_base, annotation_path(path_args)),
                class = class_name,
                handler = method,
                file = file,
                lnum = item.lnum,
              }
            elseif item.name == 'RequestMapping' then
              local http = path_args and path_args:match('RequestMethod%.(%u+)') or 'ANY'
              endpoints[#endpoints + 1] = {
                method = http,
                path = join_paths(class_base, annotation_path(path_args)),
                class = class_name,
                handler = method,
                file = file,
                lnum = item.lnum,
              }
            end
          end
          pending = {}
        end
      end
      if line:match('^%s*$') then
        -- linha em branco não cancela anotação pendente
      elseif not annotation and not declared and #pending > 0
          and not line:match('^%s*@') and not line:match('%b()') then
        -- declaração sem parênteses (campo etc.): limpa pendentes
        -- só se não for continuação de assinatura
        if line:match(';%s*$') then
          pending = {}
        end
      end
    end
  end
  table.sort(endpoints, function(a, b)
    if a.path ~= b.path then
      return a.path < b.path
    end
    return a.method < b.method
  end)
  table.sort(beans, function(a, b)
    return a.fqcn < b.fqcn
  end)
  return {
    endpoints = endpoints,
    beans = beans,
    files_scanned = #files,
    truncated = truncated,
  }
end

-- application.properties/yml: chaves conhecidas ------------------------------

local spring_keys = {
  { 'spring.application.name', 'nome da aplicação' },
  { 'spring.profiles.active', 'perfis ativos' },
  { 'spring.profiles.default', 'perfil padrão' },
  { 'server.port', 'porta do servidor embutido' },
  { 'server.servlet.context-path', 'context path da aplicação' },
  { 'server.error.include-message', 'incluir mensagem de erro na resposta' },
  { 'spring.datasource.url', 'URL JDBC do banco' },
  { 'spring.datasource.username', 'usuário do banco' },
  { 'spring.datasource.password', 'senha do banco (prefira variável de ambiente)' },
  { 'spring.datasource.driver-class-name', 'driver JDBC' },
  { 'spring.jpa.hibernate.ddl-auto', 'DDL do Hibernate: none, validate, update, create' },
  { 'spring.jpa.show-sql', 'mostrar SQL gerado' },
  { 'spring.jpa.properties.hibernate.format_sql', 'formatar SQL no log' },
  { 'spring.sql.init.mode', 'inicialização de scripts SQL' },
  { 'spring.flyway.enabled', 'migrações Flyway' },
  { 'spring.liquibase.enabled', 'migrações Liquibase' },
  { 'spring.data.redis.host', 'host do Redis' },
  { 'spring.data.redis.port', 'porta do Redis' },
  { 'spring.kafka.bootstrap-servers', 'brokers do Kafka' },
  { 'spring.kafka.consumer.group-id', 'grupo do consumidor Kafka' },
  { 'spring.rabbitmq.host', 'host do RabbitMQ' },
  { 'spring.mail.host', 'host SMTP' },
  { 'spring.mail.port', 'porta SMTP' },
  { 'spring.security.user.name', 'usuário padrão de segurança' },
  { 'management.endpoints.web.exposure.include', 'endpoints do Actuator expostos' },
  { 'management.endpoint.health.show-details', 'detalhes do health do Actuator' },
  { 'logging.level.root', 'nível de log raiz' },
  { 'logging.level.org.springframework.web', 'nível de log do Spring Web' },
  { 'logging.file.name', 'arquivo de log' },
  { 'spring.servlet.multipart.max-file-size', 'tamanho máximo de upload' },
  { 'spring.servlet.multipart.max-request-size', 'tamanho máximo da requisição multipart' },
  { 'spring.jackson.date-format', 'formato de data do Jackson' },
  { 'spring.jackson.time-zone', 'fuso do Jackson' },
  { 'spring.mvc.pathmatch.matching-strategy', 'estratégia de casamento de rotas' },
  { 'spring.web.resources.static-locations', 'locais de recursos estáticos' },
  { 'spring.thymeleaf.cache', 'cache de templates Thymeleaf' },
  { 'spring.cache.type', 'tipo de cache' },
  { 'spring.task.execution.pool.core-size', 'threads do executor de tarefas' },
  { 'springdoc.api-docs.path', 'caminho do OpenAPI (springdoc)' },
  { 'springdoc.swagger-ui.path', 'caminho do Swagger UI (springdoc)' },
}

---@return table[] { key, description }
function M.spring_keys()
  local out = {}
  for _, item in ipairs(spring_keys) do
    out[#out + 1] = { key = item[1], description = item[2] }
  end
  return out
end

--- omnifunc para application*.properties/yml: completa chaves
--- conhecidas do Spring pelo prefixo digitado (Ctrl+X Ctrl+O).
function M.complete_properties(findstart, base)
  if findstart == 1 then
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2]
    local start = col
    while start > 0 and line:sub(start, start):match('[%w%.%-]') do
      start = start - 1
    end
    return start
  end
  local items = {}
  for _, item in ipairs(spring_keys) do
    if item[1]:sub(1, #base) == base then
      items[#items + 1] = {
        word = item[1],
        menu = item[2],
        info = item[1] .. ' — ' .. item[2],
      }
    end
  end
  return items
end

---@param path string
---@return table[] chaves presentes no arquivo (sem valores: podem ser segredo)
function M.properties_keys_in_file(path)
  local keys = {}
  local content = read_file(path)
  if not content then
    return keys
  end
  local is_yaml = path:match('%.ya?ml$') ~= nil
  local stack = {}
  for lnum, line in ipairs(vim.split(content, '\n')) do
    if is_yaml then
      local indent, key = line:match('^(%s*)([%w%-]+)%s*:')
      if key then
        local level = math.floor(#indent / 2) + 1
        stack[level] = key
        for i = #stack, level + 1, -1 do
          stack[i] = nil
        end
        keys[#keys + 1] = { key = table.concat(stack, '.'), lnum = lnum, file = path }
      end
    else
      local key = line:match('^%s*([%w%.%-]+)%s*[=:]')
      if key and not line:match('^%s*#') then
        keys[#keys + 1] = { key = key, lnum = lnum, file = path }
      end
    end
  end
  return keys
end

-- jdtls ---------------------------------------------------------------------

---@param root string
---@return string diretório de workspace do jdtls, por projeto, no state
function M.jdtls_workspace(root)
  return vim.fn.stdpath('state') .. '/grandoj-jdtls/'
    .. vim.fn.sha256(root):sub(1, 16)
end

--- Configuração conhecida completa do jdtls sobre o registro da
--- GJ08. Só é usada se o binário já estiver no PATH e o workspace
--- for confiável (o jdtls importa e constrói o projeto).
---@param root string
---@return table { cmd, settings, init_options, cmd_env? }
function M.jdtls_config(root)
  local jdk = M.jdk_info()
  local java_settings = {
    import = {
      maven = { enabled = true },
      gradle = { enabled = true },
    },
    autobuild = { enabled = true },
    completion = {
      favoriteStaticMembers = {
        'org.junit.jupiter.api.Assertions.*',
        'org.mockito.Mockito.*',
      },
      importOrder = { 'java', 'javax', 'org', 'com', '' },
    },
    signatureHelp = { enabled = true },
    referencesCodeLens = { enabled = false },
    implementationsCodeLens = { enabled = false },
    format = { enabled = true },
    saveActions = { organizeImports = false },
    configuration = {
      updateBuildConfiguration = 'interactive',
    },
  }
  if jdk.home then
    java_settings.home = jdk.home
    if jdk.major then
      java_settings.configuration.runtimes = {
        { name = 'JavaSE-' .. jdk.major, path = jdk.home, default = true },
      }
    end
  end
  local cmd_env = nil
  if jdk.home then
    cmd_env = { JAVA_HOME = jdk.home }
  end
  return {
    cmd = { 'jdtls', '-data', M.jdtls_workspace(root) },
    settings = { java = java_settings },
    init_options = { bundles = {} },
    cmd_env = cmd_env,
  }
end

-- Health --------------------------------------------------------------------

---@param root string|nil
---@return string[] linhas do :GrandoJHealth para projeto Java
function M.health_lines(root)
  root = root or root_of()
  local info = M.detect(root)
  if not info.is_java then
    return {}
  end
  local lines = { 'Java/Spring Boot:' }
  if info.build_tool then
    lines[#lines + 1] = ('  projeto: %s%s%s'):format(
      info.build_tool == 'maven' and 'Maven' or 'Gradle',
      info.gradle_dsl and (' (' .. info.gradle_dsl .. ' DSL)') or '',
      info.wrapper and ', wrapper do projeto' or ', sem wrapper')
    if #info.modules > 0 then
      lines[#lines + 1] = '  módulos: ' .. table.concat(info.modules, ', ')
    end
  else
    lines[#lines + 1] = '  projeto: fontes Java sem pom.xml/build.gradle conhecido'
  end
  if info.spring.detected then
    lines[#lines + 1] = ('  Spring Boot: detectado (%s%s)'):format(
      info.spring.evidence or 'dependências',
      info.spring.version and (', versão ' .. info.spring.version) or '')
  else
    lines[#lines + 1] = '  Spring Boot: não detectado nas dependências'
  end
  if #info.profiles > 0 then
    lines[#lines + 1] = '  perfis com application-<perfil>: '
      .. table.concat(info.profiles, ', ')
  end
  local active = M.active_profiles(root)
  lines[#lines + 1] = '  perfil ativo na execução: '
    .. (active ~= '' and active or '(nenhum; :GrandoJJava profile <nome>)')

  local jdk = info.jdk
  if jdk.present then
    lines[#lines + 1] = ('  JDK: %s%s (%s)'):format(
      jdk.version and ('versão ' .. jdk.version) or 'presente, versão não lida',
      jdk.home and (' em ' .. jdk.home) or '',
      jdk.source or 'PATH')
  else
    lines[#lines + 1] = '  JDK: ausente — instale um JDK (17 ou mais novo para'
      .. ' Spring Boot atual) e aponte JAVA_HOME ou a opção jdk_home;'
      .. ' sem JDK não há compilar, testar nem jdtls, mas editar e navegar funciona'
  end
  if info.declared_java then
    lines[#lines + 1] = '  Java declarado no projeto: ' .. info.declared_java
    local declared_major = M.java_major(info.declared_java)
    if declared_major and jdk.major and jdk.major < declared_major then
      lines[#lines + 1] = ('  atenção: JDK %d é mais antigo que o Java %d do projeto')
        :format(jdk.major, declared_major)
    end
  end
  if info.build_tool == 'maven' then
    lines[#lines + 1] = info.wrapper
      and ('  Maven: wrapper do projeto (%s)'):format(info.wrapper)
      or (vim.fn.executable('mvn') == 1 and '  Maven: mvn no PATH'
        or '  Maven: ausente e sem mvnw — instale o Maven ou versione o wrapper')
  elseif info.build_tool == 'gradle' then
    lines[#lines + 1] = info.wrapper
      and ('  Gradle: wrapper do projeto (%s)'):format(info.wrapper)
      or (vim.fn.executable('gradle') == 1 and '  Gradle: gradle no PATH'
        or '  Gradle: ausente e sem gradlew — instale o Gradle ou versione o wrapper')
  end
  if vim.fn.executable('jdtls') == 1 then
    local trusted = require('grandoj.workspace.trust').is_trusted(root)
    lines[#lines + 1] = '  jdtls: encontrado no PATH'
      .. (trusted and ' (workspace confiável: ativa ao abrir .java)'
        or ' (workspace não confiável: não inicia até :GrandoJTrust allow)')
  else
    lines[#lines + 1] = '  jdtls: ausente — instale o Eclipse JDT LS e deixe o'
      .. ' comando jdtls no PATH para declaração, referências, rename e'
      .. ' diagnósticos completos; nada é baixado automaticamente'
  end
  return lines
end

return M
