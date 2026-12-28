local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local fake = vim.fn.getcwd() .. '/test/functional/grandoj/fake_lsp.py'

local function make_project()
  return lua([[
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. '/src', 'p')
    vim.fn.writefile({ '<project/>' }, root .. '/pom.xml')
    vim.fn.writefile({
      'public class Main {',
      '  public static void main(String[] args) {',
      '    Main outra = null;',
      '}',
    }, root .. '/src/Main.java')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    return root
  ]])
end

local function setup_fake()
  lua(([[require('grandoj').setup({
    splash = false, layout_restore = false,
    lsp_servers = { fake = { cmd = { 'python3', %q }, filetypes = { 'java' } },
                    ausente = { cmd = { 'grandoj-servidor-inexistente' }, filetypes = { 'python' },
                                install = 'instale o servidor de teste' } },
    snippets = { sout = 'System.out.println($1);' },
  })]]):format(fake))
end

describe('GrandoJ TUI GJ08', function()
  before_each(function()
    clear()
    api.nvim_command('filetype plugin indent on')
    api.nvim_command('syntax on')
    api.nvim_command('runtime plugin/grandoj.lua')
  end)

  it('attach, declaração, referências, diagnósticos e símbolos', function()
    local root = make_project()
    setup_fake()
    api.nvim_command('edit ' .. root .. '/src/Main.java')
    eq(true, lua([[return vim.wait(5000, function()
      return #vim.lsp.get_clients({ bufnr = 0 }) > 0 end, 50)]]))
    eq(true, lua([[return vim.wait(5000, function()
      return #vim.diagnostic.get(0) > 0 end, 50)]]))
    lua([[vim.api.nvim_win_set_cursor(0, { 3, 5 })]])
    local decl = lua([[return require('grandoj.lsp').declaration()]])
    eq(1, decl.lnum)
    local refs = lua([[return require('grandoj.lsp').references()]])
    eq(2, #refs)
    eq(2, lua([[return #vim.fn.getqflist()]]))
    api.nvim_command('cclose')
    local symbols = lua([[return require('grandoj.lsp').symbol_items('Main')]])
    eq(true, #symbols >= 2)
    local labels = {}
    for _, s in ipairs(symbols) do
      labels[#labels + 1] = s.label
    end
    eq(true, table.concat(labels, ','):match('Main%.main') ~= nil)
    -- painel de problemas reflete o diagnóstico real
    lua([[require('grandoj.ui.layout').open_bottom('problemas')]])
    local panel = lua([[
      local layout = require('grandoj.ui.layout')
      layout.refresh_problemas()
      return layout.problemas_items()
    ]])
    eq(true, #panel >= 1)
    eq(true, panel[1].message:match('servidor falso') ~= nil)
  end)

  it('rename com preview e code action aplicam edição real', function()
    local root = make_project()
    setup_fake()
    api.nvim_command('edit ' .. root .. '/src/Main.java')
    eq(true, lua([[return vim.wait(5000, function()
      return #vim.lsp.get_clients({ bufnr = 0 }) > 0 end, 50)]]))
    lua([[vim.api.nvim_win_set_cursor(0, { 1, 14 })]])
    local summary = lua([[
      local edit, summary = require('grandoj.lsp').rename_preview('Curso')
      _G._gj_edit = edit
      return summary
    ]])
    eq(1, summary.files)
    eq(2, summary.edits)
    -- preview não aplicou nada ainda
    eq('public class Main {', api.nvim_buf_get_lines(0, 0, 1, false)[1])
    lua([[require('grandoj.lsp').apply_edit(_G._gj_edit)]])
    eq('public class Curso {', api.nvim_buf_get_lines(0, 0, 1, false)[1])
    local actions = lua([[return require('grandoj.lsp').code_actions()]])
    eq(1, #actions)
    eq('Adicionar comentário de teste', actions[1].title)
    lua([[require('grandoj.lsp').apply_code_action(
      require('grandoj.lsp').code_actions()[1])]])
    eq('// corrigido', api.nvim_buf_get_lines(0, 0, 1, false)[1])
  end)

  it('servidor do projeto não roda sem confiança; ausente é diagnosticado', function()
    local root = make_project()
    lua(([[ 
      vim.fn.mkdir(%q .. '/.grandoj', 'p')
      vim.fn.writefile({ vim.json.encode({ servers = { proj = {
        cmd = { 'python3', %q }, filetypes = { 'grandojtest' } } } }) },
        %q .. '/.grandoj/lsp.json')
      vim.fn.writefile({ 'ola' }, %q .. '/arquivo.gt')
    ]]):format(root, fake, root, root))
    setup_fake()
    api.nvim_command('edit ' .. root .. '/arquivo.gt')
    lua([[vim.bo.filetype = 'grandojtest']])
    local state = lua([[local _, s = require('grandoj.lsp').maybe_start(0) return s]])
    eq('bloqueado', state)
    eq(0, lua([[return #vim.lsp.get_clients({ bufnr = 0 })]]))
    -- confiança explícita libera
    lua(([[require('grandoj.workspace.trust').allow(%q)]]):format(root))
    lua([[require('grandoj.lsp').maybe_start(0)]])
    eq(true, lua([[return vim.wait(5000, function()
      return #vim.lsp.get_clients({ bufnr = 0 }) > 0 end, 50)]]))
    -- servidor ausente: estado e instrução no health, sem download
    api.nvim_command('edit ' .. root .. '/script.py')
    lua([[vim.bo.filetype = 'python']])
    local missing = lua([[local _, s = require('grandoj.lsp').maybe_start(0) return s]])
    eq('ausente', missing)
    local health = table.concat(lua([[return require('grandoj.health').report()]]), '\n')
    eq(true, health:match('ausente') ~= nil)
    eq(true, health:match('instale o servidor de teste') ~= nil)
  end)

  it('detecção ampla de formatos e comentário correto', function()
    setup_fake()
    local cases = {
      ['app.properties'] = 'properties',
      ['.env'] = 'dotenv',
      ['.env.production'] = 'dotenv',
      ['config.yaml'] = 'yaml',
      ['docker-compose.yml'] = 'yaml.docker-compose',
      ['.gitlab-ci.yml'] = 'yaml.gitlab',
      ['Dockerfile'] = 'dockerfile',
      ['Dockerfile.dev'] = 'dockerfile',
      ['Containerfile'] = 'dockerfile',
      ['Jenkinsfile'] = 'groovy',
      ['Jenkinsfile.prod'] = 'groovy',
      ['Cargo.toml'] = 'toml',
      ['app.ini'] = 'dosini',
      ['dados.json'] = 'json',
      ['tsconfig.jsonc'] = 'jsonc',
      ['pom.xml'] = 'xml',
      ['build.gradle'] = 'groovy',
      ['build.gradle.kts'] = 'kotlin',
      ['main.tf'] = 'terraform',
      ['deploy.sh'] = 'sh',
      ['script.ps1'] = 'ps1',
      ['Makefile'] = 'make',
      ['CMakeLists.txt'] = 'cmake',
      ['consulta.sql'] = 'sql',
      ['schema.graphql'] = 'graphql',
      ['mensagem.proto'] = 'proto',
      ['requisicoes.http'] = 'http',
      ['README.adoc'] = 'asciidoc',
      ['tabela.csv'] = 'csv',
      ['Main.scala'] = 'scala',
      ['Program.cs'] = 'cs',
      ['index.php'] = 'php',
      ['app.rb'] = 'ruby',
    }
    for name, expected in pairs(cases) do
      local detected = lua(([[return vim.filetype.match({ filename = %q })]]):format(name))
      eq(expected, detected)
    end
    eq('yaml.github', lua(
      [[return require('grandoj.filetypes').detect('/proj/.github/workflows/ci.yml')]]))
    -- comentário por filetype
    local comments = {
      dotenv = '# %s', dockerfile = '# %s', groovy = '// %s',
      properties = '# %s', terraform = '# %s',
    }
    for ft, expected in pairs(comments) do
      local cs = lua(([[ 
        local buf = vim.api.nvim_create_buf(false, true)
        vim.bo[buf].filetype = %q
        vim.api.nvim_exec_autocmds('FileType', { buffer = buf })
        return vim.bo[buf].commentstring
      ]]):format(ft))
      eq(expected, cs)
    end
  end)

  it('.env editável, máscara opcional e valor fora do health', function()
    local root = make_project()
    setup_fake()
    lua(([[vim.fn.writefile({ 'SEGREDO=valor-super-secreto', 'PORTA=8080' }, %q)]])
      :format(root .. '/.env'))
    api.nvim_command('edit ' .. root .. '/.env')
    eq('dotenv', lua([[return vim.bo.filetype]]))
    local masked = lua([[return require('grandoj.filetypes').mask_env(0, true)]])
    eq(2, masked)
    -- edição continua normal com a máscara
    eq('SEGREDO=valor-super-secreto', api.nvim_buf_get_lines(0, 0, 1, false)[1])
    local health = table.concat(lua([[return require('grandoj.health').report()]]), '\n')
    eq(nil, health:match('valor%-super%-secreto'))
  end)

  it('tree-sitter ativo com parser, fallback declarado sem parser', function()
    local root = make_project()
    setup_fake()
    lua(([[vim.fn.writefile({ 'local x = { 1, 2 }', 'if x then', '  print(x[1])', 'end' }, %q)]])
      :format(root .. '/init.lua'))
    api.nvim_command('edit ' .. root .. '/init.lua')
    local ts = lua([[return { require('grandoj.editing').treesitter_status(0) }]])
    local state, lang = ts[1], ts[2]
    eq('ativo', state)
    eq('lua', lang)
    api.nvim_command('edit ' .. root .. '/src/Main.java')
    local java_state = lua([[return require('grandoj.editing').treesitter_status(0)]])
    eq('fallback', java_state)
  end)

  it('pares automáticos e snippet do usuário', function()
    setup_fake()
    api.nvim_command('enew!')
    lua([[vim.bo.filetype = 'java']])
    api.nvim_feedkeys('i(', 'mtx', false)
    eq('()', api.nvim_get_current_line())
    api.nvim_feedkeys('\27', 'mtx', false)
    api.nvim_command('enew!')
    lua([[vim.bo.filetype = 'java']])
    api.nvim_buf_set_lines(0, 0, -1, false, { 'sout' })
    api.nvim_win_set_cursor(0, { 1, 3 })
    eq(true, lua([[return require('grandoj.editing').expand_snippet()]]))
    eq('System.out.println();', api.nvim_get_current_line())
  end)
end)
