local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

describe('GrandoJ usabilidade para usuário novo', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = true,
      layout_restore = false })]])
    lua([[vim.wait(80)]])
    api.nvim_set_option_value('columns', 120, {})
    api.nvim_set_option_value('lines', 40, {})
  end)

  it('início guiado tem ações clicáveis em português, sem comandos', function()
    api.nvim_command('enew!')
    eq(true, lua([[return require('grandoj.ui.splash').show()]]))
    local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
    for _, label in ipairs({ '[1 Abrir pasta', '[2 Abrir arquivo',
        '[3 Novo arquivo', '[4 Buscar no projeto', '[5 Rodar projeto',
        '[6 Rodar testes', '[7 Git', '[8 Terminal', '[9 IA',
        '[0 Ajuda e atalhos' }) do
      eq(true, text:find(label, 1, true) ~= nil, label)
    end
    eq(nil, text:find(':GrandoJ', 1, true))
    local compact = lua(
      [[return require('grandoj.ui.splash').lines(42, 20)]])
    eq(true, #compact <= 20)
  end)

  it('toolbar e faixa usam português e × fecha painéis', function()
    api.nvim_set_option_value('columns', 150, {})
    local tabline = lua([[return require('grandoj.ui.layout').tabline()]])
    for _, label in ipairs({ 'Abrir', 'Salvar', 'Buscar', 'Rodar',
        'Testes', 'Git', 'Terminal', 'IA', 'Ajuda' }) do
      eq(true, tabline:find(label, 1, true) ~= nil, label)
    end
    lua([[require('grandoj.ui.layout').open_ide()]])
    local strip = lua([[
      local buf = vim.api.nvim_win_get_buf(
        require('grandoj.ui.layout').state().strip_win)
      return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    ]])
    eq(true, strip:find('[×]', 1, true) ~= nil)
    eq(true, strip:find('Projeto', 1, true) ~= nil)
    eq(true, strip:find('Depurar', 1, true) ~= nil)
    lua([[require('grandoj.ui.layout').close_click(940001)]])
    eq(false, lua([[return require('grandoj.ui.layout').state().sidebar_open]]))
    lua([[require('grandoj.ui.layout').open_bottom('git')]])
    local bar = lua([[
      return vim.wo[require('grandoj.ui.layout').state().bottom_win].winbar
    ]])
    eq(true, bar:find('[×]', 1, true) ~= nil)
    lua([[require('grandoj.ui.layout').close_click(940002)]])
    eq(false, lua([[return require('grandoj.ui.layout').state().bottom_open]]))
  end)

  it('status explica modo e foco sem INSERT/NORMAL', function()
    api.nvim_command('edit Main.java')
    local status = lua([[return require('grandoj.ui.layout').statusline()]])
    eq(true, status:find('NAVEGAR · Editor', 1, true) ~= nil)
    eq(true, status:find('F1 ajuda', 1, true) ~= nil)
    eq(nil, status:find('NORMAL', 1, true))
    api.nvim_input('i')
    status = lua([[return require('grandoj.ui.layout').statusline()]])
    eq(true, status:find('EDITANDO · Editor', 1, true) ~= nil)
    eq(true, status:find('Esc navegar', 1, true) ~= nil)
    api.nvim_input('<Esc>')
  end)

  it('paleta mostra ação e atalho, nunca ID interno', function()
    lua([[require('grandoj.ui.palette').open()]])
    local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
    eq(true, text:find('Abrir pasta do projeto', 1, true) ~= nil)
    eq(true, text:find('Ctrl+O', 1, true) ~= nil)
    eq(nil, text:find('grandoj%.project%.open'))
    api.nvim_input('<Esc>')
  end)

  it('IA não é painel inferior', function()
    lua([[require('grandoj.ui.layout').open_bottom('ia')]])
    eq(true, lua([[return require('grandoj.ui.layout').state().ai_open]]))
    eq(false, lua([[return require('grandoj.ui.layout').state().bottom_open]]))
    local bar = lua([[
      return vim.wo[require('grandoj.ui.layout').state().ai_win].winbar
    ]])
    eq(true, bar:find('[×]', 1, true) ~= nil)
    lua([[require('grandoj.ui.layout').close_click(940003)]])
    eq(false, lua([[return require('grandoj.ui.layout').state().ai_open]]))
  end)
end)
