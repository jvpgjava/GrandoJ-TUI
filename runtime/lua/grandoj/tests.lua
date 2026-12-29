--- Descoberta hierárquica de testes: suite/classe/método por
--- reconhecimento textual honesto por linguagem, execução de
--- teste individual pela ferramenta real do projeto quando ela
--- suporta filtro conhecido. Nada executa sem ação explícita em
--- workspace confiável (a execução passa pelas tarefas).
local M = {}

local patterns = {
  { glob = '**/*Test.java', lang = 'java',
    class = 'class%s+([%w_]+)', method = '@Test[^%w].-\n%s*[%w<>%[%]]+%s+([%w_]+)%s*%(',
    method_line = '^%s*[%w<>%[%]]+%s+(test[%w_]*)%s*%(' },
  { glob = '**/test_*.py', lang = 'python',
    class = 'class%s+([%w_]+)', method_line = '^%s*def%s+(test_[%w_]+)%s*%(' },
  { glob = '**/*_test.py', lang = 'python',
    class = 'class%s+([%w_]+)', method_line = '^%s*def%s+(test_[%w_]+)%s*%(' },
  { glob = '**/*_test.go', lang = 'go',
    method_line = '^func%s+(Test[%w_]+)%s*%(' },
  { glob = '**/*.spec.ts', lang = 'typescript',
    class = "describe%(%s*['\"]([^'\"]+)['\"]",
    method_line = "^%s*[it][te][s]?[t]?%(%s*['\"]([^'\"]+)['\"]" },
  { glob = '**/*.test.ts', lang = 'typescript',
    class = "describe%(%s*['\"]([^'\"]+)['\"]",
    method_line = "^%s*[it][te][s]?[t]?%(%s*['\"]([^'\"]+)['\"]" },
  { glob = '**/*.test.tsx', lang = 'typescript',
    class = "describe%(%s*['\"]([^'\"]+)['\"]",
    method_line = "^%s*[it][te][s]?[t]?%(%s*['\"]([^'\"]+)['\"]" },
  { glob = '**/*.spec.tsx', lang = 'typescript',
    class = "describe%(%s*['\"]([^'\"]+)['\"]",
    method_line = "^%s*[it][te][s]?[t]?%(%s*['\"]([^'\"]+)['\"]" },
  { glob = '**/*.test.js', lang = 'typescript',
    class = "describe%(%s*['\"]([^'\"]+)['\"]",
    method_line = "^%s*[it][te][s]?[t]?%(%s*['\"]([^'\"]+)['\"]" },
  { glob = '**/*.test.jsx', lang = 'typescript',
    class = "describe%(%s*['\"]([^'\"]+)['\"]",
    method_line = "^%s*[it][te][s]?[t]?%(%s*['\"]([^'\"]+)['\"]" },
  { glob = '**/*.test.mjs', lang = 'typescript',
    class = "describe%(%s*['\"]([^'\"]+)['\"]",
    method_line = "^%s*[it][te][s]?[t]?%(%s*['\"]([^'\"]+)['\"]" },
  { glob = '**/*_spec.rb', lang = 'ruby',
    class = "describe%s+['\"]([^'\"]+)['\"]",
    method_line = "^%s*it%s+['\"]([^'\"]+)['\"]" },
  { glob = '**/*_test.exs', lang = 'elixir',
    class = 'defmodule%s+([%w%.]+)',
    method_line = '^%s*test%s+"([^"]+)"' },
  { glob = '**/*_test.dart', lang = 'dart',
    class = "group%(%s*['\"]([^'\"]+)['\"]",
    method_line = "^%s*test%(%s*['\"]([^'\"]+)['\"]" },
  { glob = '**/*Test.kt', lang = 'kotlin',
    class = 'class%s+([%w_]+)', method_line = '^%s*fun%s+`?([%w_ ]+)`?%s*%(' },
}

local function scan_file(root, file, spec)
  local f = io.open(file, 'r')
  if not f then return nil end
  local suite = {
    file = file, lang = spec.lang,
    name = vim.fn.fnamemodify(file, ':t:r'),
    cases = {},
  }
  local current_class = nil
  local pending_test = false
  local lnum = 0
  for line in f:lines() do
    lnum = lnum + 1
    if (spec.lang == 'java' or spec.lang == 'kotlin')
        and line:match('@Test%f[^%w]') then
      pending_test = true
    elseif pending_test and line:match('%S') and not line:match('^%s*@') then
      local annotated = line:match('^%s*[%w<>%[%]]+%s+([%w_]+)%s*%(')
        or line:match('^%s*fun%s+`?([%w_ ]+)`?%s*%(')
      if annotated and annotated ~= 'main' then
        suite.cases[#suite.cases + 1] = {
          name = annotated, class = current_class, line = lnum, file = file,
        }
      end
      pending_test = false
    end
    if spec.class then
      local class = line:match(spec.class)
      if class then
        current_class = class
        if spec.lang ~= 'typescript' then
          suite.name = class
        end
      end
    end
    if spec.method_line then
      local method = line:match(spec.method_line)
        or (spec.lang == 'typescript'
          and line:match("[it][te][s]?[t]?%(%s*['\"]([^'\"]+)['\"]"))
      local last = suite.cases[#suite.cases]
      if method and method ~= 'main' and not (last and last.line == lnum) then
        suite.cases[#suite.cases + 1] = {
          name = method, class = current_class, line = lnum, file = file,
        }
      end
    end
  end
  f:close()
  -- Rust: #[test] fn nome
  if file:match('%.rs$') then
    suite.lang = 'rust'
    local content = table.concat(vim.fn.readfile(file), '\n')
    for name in content:gmatch('#%[test%][^f]*fn%s+([%w_]+)%s*%(') do
      suite.cases[#suite.cases + 1] = { name = name, file = file, line = 1 }
    end
  end
  return #suite.cases > 0 and suite or nil
end

---@param root string
---@return table[] suites { name, file, lang, cases[] }
function M.discover(root)
  local suites, seen = {}, {}
  local files = {}
  for _, spec in ipairs(patterns) do
    for _, file in ipairs(vim.fn.glob(root .. '/' .. spec.glob, false, true)) do
      local rel = file:sub(#root + 2)
      if not rel:find('^node_modules/') and not rel:find('/node_modules/')
          and not rel:find('^target/') and not rel:find('/target/')
          and not rel:find('^build/') and not rel:find('/build/')
          and not seen[file] then
        seen[file] = true
        files[#files + 1] = { file = file, spec = spec }
      end
    end
  end
  for _, file in ipairs(vim.fn.glob(root .. '/**/*.rs', false, true)) do
    local rel = file:sub(#root + 2)
    if not rel:find('^target/') and not rel:find('/target/') and not seen[file] then
      seen[file] = true
      files[#files + 1] = { file = file, spec = { lang = 'rust' } }
    end
  end
  table.sort(files, function(a, b) return a.file < b.file end)
  for _, item in ipairs(files) do
    local suite = scan_file(root, item.file, item.spec)
    if suite then
      suites[#suites + 1] = suite
      if #suites >= 200 then break end
    end
  end
  return suites
end

--- Tarefa para rodar um caso individual, quando a ferramenta
--- suporta filtro conhecido; senão, erro honesto.
---@param root string
---@param suite table
---@param case table|nil nil = suite inteira
---@return table|nil task, string|nil err
function M.run_task(root, suite, case)
  if not suite then return nil, 'nenhuma suite selecionada' end
  local rel = suite.file:sub(#root + 2)
  local name = case and case.name or nil
  local cmd
  if suite.lang == 'python' then
    local pytest = vim.fn.executable(root .. '/.venv/bin/pytest') == 1
      and root .. '/.venv/bin/pytest' or 'pytest'
    if vim.fn.executable(pytest) == 1 or pytest ~= 'pytest' then
      cmd = { pytest, '-q', rel .. (name and ('::' .. (case.class and (case.class .. '::') or '') .. name) or '') }
    else
      local module = rel:gsub('/', '.'):gsub('%.py$', '')
      cmd = { 'python3', '-m', 'unittest',
        module .. (name and ('.' .. (case.class or '') .. '.' .. name) or '') }
    end
  elseif suite.lang == 'go' then
    cmd = { 'go', 'test', './...', '-run', name and ('^' .. name .. '$') or '.' }
  elseif suite.lang == 'rust' then
    cmd = { 'cargo', 'test', name or '' }
    if not name then table.remove(cmd) end
  elseif suite.lang == 'java' then
    local filter = suite.name .. (name and ('#' .. name) or '')
    if vim.uv.fs_stat(root .. '/pom.xml') then
      local mvn = vim.uv.fs_stat(root .. '/mvnw') and root .. '/mvnw' or 'mvn'
      cmd = { mvn, '-Dtest=' .. filter, 'test' }
    else
      local gradle = vim.uv.fs_stat(root .. '/gradlew') and root .. '/gradlew' or 'gradle'
      cmd = { gradle, 'test', '--tests', '*' .. filter }
    end
  elseif suite.lang == 'kotlin' then
    local gradle = vim.uv.fs_stat(root .. '/gradlew') and root .. '/gradlew' or 'gradle'
    cmd = { gradle, 'test', '--tests', '*' .. suite.name
      .. (name and ('.' .. name) or '') }
  elseif suite.lang == 'typescript' then
    if vim.uv.fs_stat(root .. '/deno.json') or vim.uv.fs_stat(root .. '/deno.jsonc') then
      cmd = { 'deno', 'test', '--allow-all', rel }
      if name then cmd[#cmd + 1] = '--filter'; cmd[#cmd + 1] = name end
    elseif vim.uv.fs_stat(root .. '/bun.lock') or vim.uv.fs_stat(root .. '/bun.lockb') then
      cmd = { 'bun', 'test', rel }
      if name then cmd[#cmd + 1] = '-t'; cmd[#cmd + 1] = name end
    else
      local pm = vim.uv.fs_stat(root .. '/pnpm-lock.yaml') and 'pnpm'
        or vim.uv.fs_stat(root .. '/yarn.lock') and 'yarn' or 'npm'
      cmd = { pm, 'test', '--', rel }
      if name then
        cmd[#cmd + 1] = '-t'
        cmd[#cmd + 1] = name
      end
    end
  elseif suite.lang == 'ruby' then
    cmd = { 'bundle', 'exec', 'rspec', rel }
    if name then cmd[#cmd + 1] = '-e'; cmd[#cmd + 1] = name end
  elseif suite.lang == 'elixir' then
    cmd = { 'mix', 'test', rel }
  elseif suite.lang == 'dart' then
    local tool = vim.uv.fs_stat(root .. '/pubspec.yaml') and 'flutter' or 'dart'
    cmd = { tool, 'test', rel }
    if name then cmd[#cmd + 1] = '--name'; cmd[#cmd + 1] = name end
  else
    return nil, 'sem filtro conhecido para ' .. tostring(suite.lang)
  end
  return {
    name = 'Teste: ' .. suite.name .. (name and ('.' .. name) or ''),
    cmd = cmd, cwd = root, root = root, id = 'teste-' .. suite.name,
    env = suite.lang == 'python' and { PYTHONPATH = root } or {},
    destructive = false,
    available = vim.fn.executable(cmd[1]) == 1
      or vim.uv.fs_stat(cmd[1]) ~= nil,
    missing = vim.fn.executable(cmd[1]) ~= 1 and cmd[1] or nil,
    kind = 'test',
  }
end

return M
