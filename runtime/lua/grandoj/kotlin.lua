--- Kotlin/KMP do GrandoJ (GJ11), carregado sob demanda: projeto
--- sem Kotlin não carrega este módulo nem varre nada. Detecção lê
--- arquivos do projeto; compilação iOS sem macOS/Xcode não é
--- prometida, e nenhum servidor é baixado automaticamente.
local M = {}

local SOURCE_SETS = {
  'commonMain', 'androidMain', 'iosMain', 'iosArm64Main', 'iosSimulatorArm64Main',
  'jvmMain', 'jsMain', 'wasmJsMain', 'nativeMain', 'desktopMain',
  'commonTest', 'androidTest', 'androidUnitTest', 'iosTest', 'jvmTest',
  'jsTest', 'wasmJsTest', 'nativeTest', 'desktopTest', 'main', 'test',
}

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

local function modules_of(root)
  local modules = { '' }
  local settings = read_file(root .. '/settings.gradle.kts')
    or read_file(root .. '/settings.gradle') or ''
  for include in settings:gmatch('include%s*%(([^)]+)%)') do
    for name in include:gmatch('["\']([^"\']+)["\']') do
      modules[#modules + 1] = (name:gsub('^:', ''):gsub(':', '/'))
    end
  end
  for name in settings:gmatch('include%s+["\']([^"\']+)["\']') do
    modules[#modules + 1] = (name:gsub('^:', ''):gsub(':', '/'))
  end
  return modules
end

---@param root string
---@return table info
function M.detect(root)
  local info = { root = root, kotlin = false, kmp = false, source_sets = {},
    modules = modules_of(root) }
  local builds = {}
  for _, mod in ipairs(info.modules) do
    local dir = mod == '' and root or (root .. '/' .. mod)
    for _, name in ipairs({ 'build.gradle.kts', 'build.gradle' }) do
      local content = read_file(dir .. '/' .. name)
      if content then
        builds[#builds + 1] = content
        if content:find('kotlin', 1, true) or name:match('%.kts$') then
          info.kotlin = true
        end
        if content:find('multiplatform', 1, true) then info.kmp = true end
        -- application de verdade: plugin application, não
        -- com.android.application (substring gerava run inválido)
        for line in content:gmatch('[^\n]+') do
          if not line:find('apply%s+false') and not line:find('com%.android')
              and (line:match('id%s*%(?%s*[\'"]application[\'"]')
                or line:match('^%s*application%s*{')
                or line:match('kotlin%(%s*[\'"]jvm[\'"]%s*%)')
                and line:find('application', 1, true)) then
            info.application = true
          end
        end
        if content:match('%f[%w]jvm%s*%(%s*%)') then info.jvm_target = true end
        if content:find('com.android.application', 1, true)
            and not content:find('apply false', 1, true) then
          info.android_app = true
        end
        info.main_class = info.main_class
          or content:match('mainClass%s*%.?%s*set%s*%(%s*"([^"]+)"')
          or content:match('mainClass%s*=%s*"([^"]+)"')
          or content:match("mainClass%s*=%s*'([^']+)'")
        if content:find('android', 1, true) then info.android = true end
        info.kotlin_version = info.kotlin_version
          or content:match('kotlin%("jvm"%)%s*version%s*"([^"]+)"')
          or content:match('kotlin%("multiplatform"%)%s*version%s*"([^"]+)"')
          or content:match('id%("org%.jetbrains%.kotlin[^"]*"%)%s*version%s*"([^"]+)"')
      end
    end
    for _, set in ipairs(SOURCE_SETS) do
      local path = dir .. '/src/' .. set
      if exists(path) then
        -- src/main|test sozinho é Java/Groovy, não Kotlin
        if set ~= 'main' and set ~= 'test' then info.kotlin = true end
        info.source_sets[#info.source_sets + 1] = {
          module = mod, name = set, path = path,
          test = set:match('Test$') ~= nil or set == 'test',
        }
      end
    end
  end
  local catalog = read_file(root .. '/gradle/libs.versions.toml') or ''
  info.kotlin_version = info.kotlin_version
    or catalog:match('kotlin%s*=%s*"([^"]+)"')
  if catalog:find('kotlin', 1, true) then info.kotlin = true end
  info.gradle = exists(root .. '/gradlew') and (root .. '/gradlew')
    or (vim.fn.executable('gradle') == 1 and 'gradle' or nil)
  info.server = vim.fn.executable('kotlin-language-server') == 1
  return info
end

--- Classe <-> teste: Foo.kt <-> FooTest.kt entre source sets
--- main/test (commonMain/commonTest, jvmMain/jvmTest, main/test).
---@param file string|nil
---@return string|nil path, string|nil err
function M.counterpart(file)
  file = file or vim.api.nvim_buf_get_name(0)
  if not file:match('%.kt$') then
    return nil, 'arquivo atual não é Kotlin (.kt)'
  end
  local pairs_map = {
    commonMain = 'commonTest', jvmMain = 'jvmTest', androidMain = 'androidUnitTest',
    iosMain = 'iosTest', jsMain = 'jsTest', main = 'test',
  }
  local reverse = {}
  for main, test in pairs(pairs_map) do reverse[test] = main end
  local set = file:match('/src/([^/]+)/')
  local is_test = file:match('Test%.kt$') ~= nil
  local candidates = {}
  if set and pairs_map[set] and not is_test then
    candidates[#candidates + 1] = file:gsub('/src/' .. set .. '/',
      '/src/' .. pairs_map[set] .. '/'):gsub('%.kt$', 'Test.kt')
  elseif set and reverse[set] and is_test then
    candidates[#candidates + 1] = file:gsub('/src/' .. set .. '/',
      '/src/' .. reverse[set] .. '/'):gsub('Test%.kt$', '.kt')
  end
  -- mesmo source set, sufixo Test
  candidates[#candidates + 1] = is_test and file:gsub('Test%.kt$', '.kt')
    or file:gsub('%.kt$', 'Test.kt')
  for _, cand in ipairs(candidates) do
    if cand ~= file and exists(cand) then
      return cand
    end
  end
  return nil, 'contrapartida não encontrada: ' .. (candidates[1] or file)
end

---@return string|nil path, string|nil err
function M.goto_counterpart()
  local path, err = M.counterpart()
  if not path then return nil, err end
  vim.cmd('edit ' .. vim.fn.fnameescape(path))
  return path
end

---@param root string
---@return table[]
function M.tasks(root)
  local info = M.detect(root)
  if not info.kotlin then return {} end
  local gradle = info.gradle or 'gradle'
  local out = {}
  local function add(id, name, kind, args)
    local cmd = { gradle }
    vim.list_extend(cmd, args)
    out[#out + 1] = { id = id, name = name, source = 'kotlin', root = root,
      kind = kind, cmd = cmd }
  end
  if info.application or info.main_class then
    add('kotlin:run', 'Kotlin: run (Gradle application)', 'run', { 'run' })
  end
  add('kotlin:build', 'Kotlin: build (Gradle)', 'build', { 'build' })
  add('kotlin:test', 'Kotlin: test (Gradle)', 'test', { 'test' })
  add('kotlin:check', 'Kotlin: check (Gradle)', 'test', { 'check' })
  if info.android_app or info.android then
    add('kotlin:assemble-debug', 'Android: assembleDebug', 'build',
      { 'assembleDebug' })
    add('kotlin:lint', 'Android: lint', 'test', { 'lint' })
    add('kotlin:install-debug', 'Android: installDebug', 'run',
      { 'installDebug' })
  end
  if info.jvm_target then
    add('kotlin:jvm-test-declared', 'Kotlin: jvmTest', 'test', { 'jvmTest' })
  end
  local seen = {}
  for _, set in ipairs(info.source_sets) do
    if set.name == 'jvmMain' and not seen.jvm then
      seen.jvm = true
      local prefix = set.module ~= '' and (':' .. set.module:gsub('/', ':')) or ''
      add('kotlin:jvm-test', 'Kotlin: jvmTest', 'test', { prefix .. ':jvmTest' })
      add('kotlin:compile-jvm', 'Kotlin: compileKotlinJvm', 'build',
        { prefix .. ':compileKotlinJvm' })
    end
    if set.name == 'androidMain' and not seen.android then
      seen.android = true
      local prefix = set.module ~= '' and (':' .. set.module:gsub('/', ':')) or ''
      add('kotlin:android-test', 'Kotlin: testDebugUnitTest', 'test',
        { prefix .. ':testDebugUnitTest' })
    end
  end
  return out
end

---@param root string|nil
---@return string[]
function M.health_lines(root)
  root = root or require('grandoj.workspace.project').root()
  local info = M.detect(root)
  if not info.kotlin then
    return { 'kotlin: nenhum projeto Kotlin/Gradle Kotlin DSL aqui' }
  end
  local lines = { 'kotlin' .. (info.kmp and ' multiplatform (KMP)' or '') .. ':' }
  lines[#lines + 1] = '  versão declarada: ' .. tostring(info.kotlin_version or 'não declarada')
  lines[#lines + 1] = '  gradle: ' .. (info.gradle or 'ausente — use o wrapper do projeto ou instale o Gradle')
  lines[#lines + 1] = '  kotlin-language-server: '
    .. (info.server and 'encontrado no PATH'
      or 'ausente — instale o kotlin-language-server e deixe-o no PATH; nada é baixado sozinho')
  local sets = {}
  for _, set in ipairs(info.source_sets) do
    sets[#sets + 1] = (set.module ~= '' and (set.module .. ':') or '') .. set.name
  end
  lines[#lines + 1] = '  source sets: ' .. (#sets > 0 and table.concat(sets, ', ') or 'nenhum')
  if info.kmp then
    lines[#lines + 1] = '  limite: alvos iOS compilam só em macOS com Xcode; '
      .. 'aqui a edição e os demais alvos funcionam sem promessa iOS'
  end
  return lines
end

return M
