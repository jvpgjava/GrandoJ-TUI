local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code) return api.nvim_exec_lua(code, {}) end

describe('grandoj segunda varredura linguagens e formatos', function()
  before_each(function()
    clear()
    lua([[require('grandoj').setup({})]])
  end)

  it('root, tarefas e LSP das linguagens novas', function()
    local out = lua([==[
      local project = require('grandoj.workspace.project')
      local langs = require('grandoj.langs')
      local known = require('grandoj.lsp').known
      local cases = {
        { 'build.zig', 'src/main.zig', 'zig:test', 'zig' },
        { 'app.nimble', 'src/main.nim', 'nim:test', 'nim' },
        { 'shard.yml', 'src/main.cr', 'crystal:test', 'crystal' },
        { 'Project.toml', 'src/main.jl', 'julia:test', 'julia' },
        { 'DESCRIPTION', 'R/foo.R', 'r:test', 'r' },
        { 'cpanfile', 'main.pl', 'perl:test', 'perl' },
        { 'dune-project', 'bin/main.ml', 'ocaml:test', 'ocaml' },
        { 'foundry.toml', 'src/Token.sol', 'solidity:test', 'solidity' },
        { 'Chart.yaml', 'templates/deploy.yaml', 'helm:lint', 'helm' },
        { 'ansible.cfg', 'playbook.yml', 'ansible:syntax', 'ansible' },
        { 'MODULE.bazel', 'BUILD.bazel', 'bazel:test', 'bazel' },
        { 'flake.nix', 'flake.nix', 'nix:check', 'nix' },
        { 'buf.yaml', 'api.proto', 'proto:lint', 'proto' },
        { 'prisma/schema.prisma', 'prisma/schema.prisma',
          'prisma:validate', 'prisma' },
      }
      local results = {}
      for _, case in ipairs(cases) do
        local root = vim.fn.tempname()
        local dir = vim.fn.fnamemodify(case[2], ':h')
        vim.fn.mkdir(dir ~= '.' and (root .. '/' .. dir) or root, 'p')
        local mdir = vim.fn.fnamemodify(case[1], ':h')
        if mdir ~= '.' then vim.fn.mkdir(root .. '/' .. mdir, 'p') end
        vim.fn.writefile({ '' }, root .. '/' .. case[1])
        vim.fn.writefile({ '' }, root .. '/' .. case[2])
        local found, detected = project.find_root(root .. '/' .. case[2])
        local has_task = false
        for _, task in ipairs(langs.tasks(root)) do
          if task.id == case[3] then has_task = true end
        end
        results[#results + 1] = detected and found == root
          and has_task and known[case[4]] ~= nil
      end
      return results
    ]==])
    eq({ true, true, true, true, true, true, true, true, true,
      true, true, true, true, true }, out)
  end)

  it('filetypes e debug declarado', function()
    local out = lua([[
      local ft = require('grandoj.filetypes')
      local dap = require('grandoj.dap')
      return {
        ft.detect('/p/DESCRIPTION'), ft.detect('/p/cpanfile'),
        ft.detect('/p/.envrc'),
        ft.detect('/p/chart/templates/deploy.yaml'),
        ft.detect('/p/chart/templates/_helpers.tpl'),
        ft.detect('/p/roles/web/tasks/main.yml'),
        dap.adapters.zig ~= nil, dap.adapters.fsharp ~= nil,
        dap.no_adapter.julia ~= nil, dap.no_adapter.solidity ~= nil,
        ft.commentstrings.crystal, ft.commentstrings.fsharp,
      }
    ]])
    eq({ 'r', 'perl', 'dotenv', 'helm', 'helm', 'yaml.ansible',
      true, true, true, true, '# %s', '// %s' }, out)
  end)

  it('erros clicaveis das toolchains novas', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src', 'p')
      vim.fn.mkdir(root .. '/bin', 'p')
      for _, name in ipairs({ 'src/main.nim', 'src/main.cr',
          'src/main.jl', 'main.pl', 'bin/main.ml', 'src/Token.sol',
          'main.asm', 'main.zig' }) do
        vim.fn.writefile({ '' }, root .. '/' .. name)
      end
      local errors = require('grandoj.tasks').parse_errors({
        'src/main.nim(2, 5) Error: undeclared',
        'In src/main.cr:2:5',
        'in expression starting at src/main.jl:2',
        'syntax error at main.pl line 2',
        'File "bin/main.ml", line 2, characters 4-5:',
        'src/Token.sol:2:5: ParserError: expected',
        'main.asm:4: error: parser',
        'main.zig:2:5: error: expected',
      }, root)
      local tools = {}
      for _, e in ipairs(errors) do tools[#tools + 1] = e.tool end
      table.sort(tools)
      return tools
    ]])
    eq({ 'crystal', 'gcc', 'hardhat', 'julia', 'nasm', 'nim',
      'ocaml', 'perl' }, out)
  end)

  it('segredo envrc, conteudo e metadados de imagem', function()
    local out = lua([[
      local attach = require('grandoj.ai_attach')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ 'export TOKEN=falso123' }, root .. '/.envrc')
      vim.fn.writefile({ 'password: falso123' }, root .. '/config.txt')
      local a1 = attach.read_attachment(root, root .. '/.envrc', {})
      local a2 = attach.read_attachment(root, root .. '/config.txt', {})
      local png = '\137PNG\r\n\26\n'
        .. string.char(0,0,0,5) .. 'tEXt' .. 'GPS\0x' .. 'crc!'
        .. string.char(0,0,0,0) .. 'IEND' .. 'crc!'
      local stripped = attach.strip_image_metadata('image/png', png)
      return { a1 == nil, a2 == nil,
        attach.is_secret_path('token.txt'),
        stripped:find('GPS', 1, true) == nil,
        stripped:find('IEND', 1, true) ~= nil }
    ]])
    eq({ true, true, true, true, true }, out)
  end)

  it('notebook ipynb extrai celulas sem base64', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      local nb = vim.json.encode({
        cells = {
          { cell_type = 'markdown', source = { '# Titulo' } },
          { cell_type = 'code', source = { 'print(42)' },
            outputs = { { data = {
              ['image/png'] = 'QUJDREVGRw==',
              ['text/plain'] = { '42' } } } } },
        },
        metadata = { kernelspec = { language = 'python' } },
        nbformat = 4,
      })
      vim.fn.writefile({ nb }, root .. '/nb.ipynb')
      local got = require('grandoj.ai_extract')
        .extract(root .. '/nb.ipynb', 'nb.ipynb', {})
      return { got ~= nil and got.doc_type,
        got.text:find('print%(42%)') ~= nil,
        got.text:find('QUJD', 1, true) == nil,
        got.meta:find('notebook', 1, true) ~= nil }
    ]])
    eq({ 'ipynb', true, true, true }, out)
  end)

  it('rake sem gem no lock nao usa bundle exec', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ "source 'x'" }, root .. '/Gemfile')
      vim.fn.writefile({ 'task :test' }, root .. '/Rakefile')
      for _, task in ipairs(require('grandoj.langs').tasks(root)) do
        if task.id == 'ruby:rake-test' then
          return table.concat(task.cmd, ' ')
        end
      end
      return 'sem tarefa'
    ]])
    eq('rake test', out)
  end)
end)
