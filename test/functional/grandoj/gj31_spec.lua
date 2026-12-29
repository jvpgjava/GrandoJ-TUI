local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code) return api.nvim_exec_lua(code, {}) end

describe('grandoj matriz de linguagens auditada', function()
  before_each(function()
    clear()
    lua([[require('grandoj').setup({})]])
  end)

  it('root detecta cpp, csharp, elixir, flutter, swift e infra', function()
    local out = lua([[
      local project = require('grandoj.workspace.project')
      local cases = {
        { 'CMakeLists.txt', 'src/main.cpp' },
        { 'app.csproj', 'Program.cs' },
        { 'mix.exs', 'lib/demo.ex' },
        { 'pubspec.yaml', 'lib/main.dart' },
        { 'Package.swift', 'Sources/App/main.swift' },
        { 'docker-compose.yml', 'Dockerfile' },
        { 'main.tf', 'main.tf' },
        { 'deno.jsonc', 'main.ts' },
      }
      local results = {}
      for _, case in ipairs(cases) do
        local root = vim.fn.tempname()
        local dir = vim.fn.fnamemodify(case[2], ':h')
        vim.fn.mkdir(dir ~= '.' and (root .. '/' .. dir) or root, 'p')
        vim.fn.writefile({ '' }, root .. '/' .. case[1])
        vim.fn.writefile({ '' }, root .. '/' .. case[2])
        local found, detected = project.find_root(root .. '/' .. case[2])
        results[#results + 1] = detected and found == root
      end
      return results
    ]])
    eq({ true, true, true, true, true, true, true, true }, out)
  end)

  it('python nao nasce de tests/ sozinho e flutter nao vira python', function()
    local out = lua([[
      local langs = require('grandoj.langs')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/test', 'p')
      vim.fn.writefile({ 'name: demo', 'dependencies:', '  flutter:', '    sdk: flutter' },
        root .. '/pubspec.yaml')
      vim.fn.mkdir(root .. '/lib', 'p')
      vim.fn.writefile({ 'void main() {}' }, root .. '/lib/main.dart')
      local info = langs.detect(root)
      local ids = {}
      for _, task in ipairs(langs.tasks(root)) do ids[#ids + 1] = task.id end
      return { python = info.python ~= nil, flutter = info.dart and info.dart.flutter,
        ids = table.concat(ids, ',') }
    ]])
    eq(false, out.python)
    eq(true, out.flutter)
    eq(true, out.ids:find('dart:test', 1, true) ~= nil)
  end)

  it('novas linguagens geram tarefas e LSP conhecido', function()
    local out = lua([[
      local langs = require('grandoj.langs')
      local known = require('grandoj.lsp').known
      local fixtures = {
        { 'mix.exs', 'elixir:test' }, { 'rebar.config', 'erlang:eunit' },
        { 'stack.yaml', 'haskell:test' }, { 'Package.swift', 'swift:test' },
        { 'main.tf', 'terraform:validate' }, { 'build.sc', 'scala:test' },
      }
      local results = {}
      for _, case in ipairs(fixtures) do
        local root = vim.fn.tempname()
        vim.fn.mkdir(root, 'p')
        vim.fn.writefile({ '' }, root .. '/' .. case[1])
        local found = false
        for _, task in ipairs(langs.tasks(root)) do
          if task.id == case[2] then found = true end
        end
        results[#results + 1] = found
      end
      return { tasks = results,
        lsp = known.vue ~= nil and known.svelte ~= nil and known.dart ~= nil
          and known.swift ~= nil and known.elixir ~= nil
          and known.haskell ~= nil and known.toml ~= nil }
    ]])
    eq({ true, true, true, true, true, true }, out.tasks)
    eq(true, out.lsp)
  end)

  it('parse de erros reais tsc, msbuild, traceback e php', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src', 'p')
      for _, name in ipairs({ 'src/App.tsx', 'Program.cs', 'main.py', 'index.php' }) do
        vim.fn.writefile({ '' }, root .. '/' .. name)
      end
      local errors = require('grandoj.tasks').parse_errors({
        'src/App.tsx(3,5): error TS2304: Cannot find name',
        'Program.cs(10,5): error CS1002: ; expected',
        '  File "main.py", line 3, in <module>',
        'PHP Parse error: syntax error in index.php on line 3',
      }, root)
      local tools = {}
      for _, e in ipairs(errors) do tools[#tools + 1] = e.tool .. ':' .. e.lnum end
      return tools
    ]])
    eq({ 'tsc:3', 'msbuild:10', 'python:3', 'php:3' }, out)
  end)

  it('resumos vitest, node:test, bun, rspec e dotnet', function()
    local out = lua([[
      local summary = require('grandoj.tasks').test_summary
      return {
        summary({ 'Tests  1 failed | 2 passed (3)' }),
        summary({ '# pass 4', '# fail 1' }),
        summary({ ' 2 pass', ' 1 fail' }),
        summary({ '5 examples, 1 failure' }),
        summary({ 'Failed: 1, Passed: 4, Skipped: 0' }),
      }
    ]])
    eq('Vitest: 2 passaram, 1 falharam', out[1])
    eq('node:test: 4 passaram, 1 falharam', out[2])
    eq('bun test: 2 passaram, 1 falharam', out[3])
    eq('RSpec: 5 exemplo(s), 1 falha(s)', out[4])
    eq('dotnet: 4 passaram, 1 falharam', out[5])
  end)

  it('jsonc valido nao e acusado e yaml block scalar passa', function()
    local out = lua([[
      local langs = require('grandoj.langs')
      vim.cmd('enew')
      vim.bo.filetype = 'jsonc'
      vim.api.nvim_buf_set_lines(0, 0, -1, false,
        { '{ // comentario', '  "a": 1,', '}' })
      local jsonc = langs.validate(0)
      vim.cmd('enew')
      vim.bo.filetype = 'yaml'
      vim.api.nvim_buf_set_lines(0, 0, -1, false,
        { 'nome: >', '  texto livre', '  mais texto', 'idade: 3' })
      local yaml = langs.validate(0)
      return { jsonc == nil, yaml == nil }
    ]])
    eq({ true, true }, out)
  end)

  it('descoberta de testes tsx/js com test() e run bun', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src', 'p')
      vim.fn.writefile({ '' }, root .. '/bun.lock')
      vim.fn.writefile({ "test('soma', () => {})" }, root .. '/src/soma.test.ts')
      vim.fn.writefile({ "describe('App', () => { it('renderiza', () => {}) })" },
        root .. '/src/App.test.tsx')
      local suites = require('grandoj.tests').discover(root)
      local names = {}
      for _, suite in ipairs(suites) do
        for _, case in ipairs(suite.cases) do names[#names + 1] = case.name end
      end
      local task = suites[1] and require('grandoj.tests').run_task(root, suites[1])
      return { names = table.concat(names, ','), cmd = task and task.cmd[1] }
    ]])
    eq(true, out.names:find('soma', 1, true) ~= nil)
    eq(true, out.names:find('renderiza', 1, true) ~= nil)
    eq('bun', out.cmd)
  end)

  it('kotlin nao nasce de src/main e android groovy tem tarefas', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src/main/java', 'p')
      vim.fn.writefile({ "plugins { id 'java' }" }, root .. '/build.gradle')
      local java_only = require('grandoj.kotlin').detect(root).kotlin
      local root2 = vim.fn.tempname()
      vim.fn.mkdir(root2 .. '/app', 'p')
      vim.fn.writefile({ "include ':app'" }, root2 .. '/settings.gradle')
      vim.fn.writefile({
        "plugins { id 'com.android.application'; id 'org.jetbrains.kotlin.android' }",
      }, root2 .. '/app/build.gradle')
      vim.fn.writefile({ '' }, root2 .. '/build.gradle')
      local ids = {}
      local list = require('grandoj.tasks').discover({ root = root2 })
      for _, task in ipairs(list) do ids[#ids + 1] = task.id end
      return { java_only = java_only, ids = table.concat(ids, ',') }
    ]])
    eq(false, out.java_only)
    eq(true, out.ids:find('kotlin:assemble-debug', 1, true) ~= nil
      or out.ids:find('gradle:', 1, true) ~= nil)
  end)

  it('packageManager declarado e package.json invalido reporta', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ '{"packageManager":"pnpm@9.0.0","scripts":{"dev":"vite"}}' },
        root .. '/package.json')
      local list = require('grandoj.tasks').discover({ root = root })
      local cmd
      for _, task in ipairs(list) do
        if task.id == 'node:dev' then cmd = task.cmd[1] end
      end
      vim.fn.writefile({ '{ invalido' }, root .. '/package.json')
      local _, errors = require('grandoj.tasks').discover({ root = root })
      return { cmd = cmd, errors = table.concat(errors, ';') }
    ]])
    eq('pnpm', out.cmd)
    eq(true, out.errors:find('package.json inválido', 1, true) ~= nil)
  end)
end)
