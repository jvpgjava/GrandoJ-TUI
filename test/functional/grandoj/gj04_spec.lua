local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

describe('GrandoJ TUI GJ04', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false })]])
    lua([[vim.wait(50)]])
  end)

  it('tema escuro e claro aplicam com contraste AA', function()
    eq('grandoj', api.nvim_get_var('colors_name'))
    eq('dark', api.nvim_get_option_value('background', {}))
    local ratios = lua([[
      local theme = require('grandoj.ui.theme')
      return {
        dark_normal = theme.contrast(theme.palettes.dark.fg, theme.palettes.dark.bg),
        dark_muted = theme.contrast(theme.palettes.dark.fg_muted, theme.palettes.dark.bg),
        dark_panel = theme.contrast(theme.palettes.dark.fg, theme.palettes.dark.bg_panel),
        light_normal = theme.contrast(theme.palettes.light.fg, theme.palettes.light.bg),
        light_muted = theme.contrast(theme.palettes.light.fg_muted, theme.palettes.light.bg),
        accent = theme.contrast(theme.palettes.dark.accent_fg, theme.palettes.dark.accent_bg),
      }
    ]])
    for name, ratio in pairs(ratios) do
      eq(true, ratio >= 4.5, name .. ' contraste ' .. ratio)
    end
    api.nvim_command('GrandoJTheme light')
    eq('grandoj-light', api.nvim_get_var('colors_name'))
    eq('light', api.nvim_get_option_value('background', {}))
    -- sem argumento lista as variantes e mantém o tema atual
    api.nvim_command('GrandoJTheme')
    eq('grandoj-light', api.nvim_get_var('colors_name'))
    local listed = lua([[return vim.fn.execute('messages')]])
    eq(true, listed:match('temas:') ~= nil)
    eq(true, listed:match('dark') ~= nil)
    -- tema inválido avisa e mantém o atual
    api.nvim_command('GrandoJTheme nao-existe')
    eq('grandoj-light', api.nvim_get_var('colors_name'))
    eq(true, lua([[return vim.fn.execute('messages')]])
      :match('tema desconhecido') ~= nil)
  end)

  it('layout abre e fecha sidebar e painel inferior com foco', function()
    lua([[vim.wait(300); require('grandoj.ui.layout').close_ide()]])
    eq(1, #api.nvim_list_wins())
    lua([[require('grandoj.ui.layout').open_ide()]])
    -- editor + faixa + sidebar + painel inferior (abertura explicita)
    eq(4, #api.nvim_list_wins())
    local state = lua([[return require('grandoj.ui.layout').state()]])
    eq(true, state.sidebar_open)
    eq(true, state.bottom_open)
    eq('terminal', state.bottom_panel)
    -- foco volta ao editor apos abrir o layout
    eq(true, api.nvim_get_current_win() ~= state.sidebar_win)
    eq(true, api.nvim_get_current_win() ~= state.bottom_win)
    lua([[require('grandoj.ui.layout').focus_sidebar()]])
    eq(state.sidebar_win, api.nvim_get_current_win())
    local sidebar_lines = lua([[
      local buf = vim.api.nvim_win_get_buf(require('grandoj.ui.layout').state().sidebar_win)
      return vim.api.nvim_buf_get_lines(buf, 0, 3, false)
    ]])
    eq(true, sidebar_lines[1] ~= nil and sidebar_lines[1] ~= '')
    lua([[require('grandoj.ui.layout').open_bottom('problemas')]])
    eq('problemas', lua([[return require('grandoj.ui.layout').state().bottom_panel]]))
    local problemas = lua([[
      local buf = vim.api.nvim_win_get_buf(require('grandoj.ui.layout').state().bottom_win)
      return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    ]])
    eq(true, problemas:match('Nenhum problema conhecido') ~= nil)
    lua([[require('grandoj.ui.layout').open_bottom('tarefas')]])
    local tarefas = lua([[
      local buf = vim.api.nvim_win_get_buf(require('grandoj.ui.layout').state().bottom_win)
      return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    ]])
    eq(true, tarefas:match('Tarefas de') ~= nil)
    lua([[require('grandoj.ui.layout').close_ide()]])
    eq(1, #api.nvim_list_wins())
  end)

  it('tabline lista buffers e statusline mostra modo e posicao', function()
    api.nvim_command('edit arquivo-teste.java')
    api.nvim_buf_set_lines(0, 0, -1, false, { 'class Teste {}' })
    local tabline = lua([[return require('grandoj.ui.layout').tabline()]])
    eq(true, tabline:match('arquivo%-teste%.java') ~= nil)
    eq(true, tabline:match('GrandoJTabActive') ~= nil)
    local statusline = lua([[return require('grandoj.ui.layout').statusline()]])
    eq(true, statusline:match('NAVEGAR') ~= nil)
    eq(true, statusline:match('arquivo%-teste%.java') ~= nil)
    eq(true, statusline:match('F1 ajuda') ~= nil)
    eq(true, statusline:match('1:1') ~= nil)
    eq(2, api.nvim_get_option_value('showtabline', {}))
    eq(3, api.nvim_get_option_value('laststatus', {}))
  end)

  it('paleta lista acoes do registro e fecha com Esc', function()
    lua([[require('grandoj.ui.palette').open()]])
    eq(true, lua([[return require('grandoj.ui.palette').is_open()]]))
    local lines = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
    eq(true, lines:match('Alternar sidebar de projeto') ~= nil)
    eq(true, lines:match('Mostrar diagnóstico do GrandoJ') ~= nil)
    api.nvim_input('<Esc>')
    eq(false, lua([[return require('grandoj.ui.palette').is_open()]]))
  end)

  it('splash aparece sem arquivo e some ao editar', function()
    lua([[require('grandoj').setup({ splash = true, layout_restore = false })]])
    api.nvim_command('enew!')
    eq(true, lua([[return require('grandoj.ui.splash').show()]]))
    eq('grandoj-splash', api.nvim_get_option_value('filetype', { buf = 0 }))
    local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
    eq(true, text:match('GrandoJ TUI') ~= nil)
    eq(true, text:match('Abrir pasta') ~= nil)
    eq(nil, text:match(':GrandoJ'))
    api.nvim_input('e')
    lua([[vim.wait(50)]])
    eq('', api.nvim_get_option_value('filetype', { buf = 0 }))
    api.nvim_input('<Esc>')
    -- com arquivo aberto, splash nao toma a tela
    api.nvim_command('edit outro.java')
    eq(false, lua([[return require('grandoj.ui.splash').show()]]))
  end)

  it('modo compacto 80x24 abre layout sem erro', function()
    api.nvim_set_option_value('columns', 80, {})
    api.nvim_set_option_value('lines', 24, {})
    lua([[require('grandoj.ui.layout').open_ide()]])
    -- editor + faixa + sidebar + painel inferior (abertura explicita)
    eq(4, #api.nvim_list_wins())
    local splash_lines = lua([[return require('grandoj.ui.splash').lines(80)]])
    eq(true, #splash_lines >= 9)
    lua([[require('grandoj.ui.layout').close_ide()]])
    eq(1, #api.nvim_list_wins())
  end)

  it('fechar buffer modificado pede decisao e cancelar mantem', function()
    api.nvim_command('edit modificado.java')
    api.nvim_buf_set_lines(0, 0, -1, false, { 'class Modificado {}' })
    eq(true, api.nvim_get_option_value('modified', { buf = 0 }))
    local result = lua([[
      local seen = {}
      local original = vim.ui.select
      vim.ui.select = function(items, opts, on_choice)
        seen.items = items
        seen.prompt = opts.prompt
        on_choice('Cancelar')
      end
      local closed = require('grandoj.ui.layout').close_buffer()
      vim.ui.select = original
      return { closed = closed, items = seen.items, prompt = seen.prompt }
    ]])
    eq(false, result.closed)
    eq(3, #result.items)
    eq(true, result.prompt:match('modificado%.java') ~= nil)
    eq(true, api.nvim_buf_is_valid(api.nvim_get_current_buf()))
    eq(true, api.nvim_get_option_value('modified', { buf = 0 }))
  end)

  it('acoes e comandos de layout registrados sem duplicar', function()
    lua([[require('grandoj').setup({ splash = false, layout_restore = false })]])
    local count = lua([[return #require('grandoj.core.actions').list()]])
    lua([[require('grandoj').setup({ splash = false, layout_restore = false })]])
    eq(count, lua([[return #require('grandoj.core.actions').list()]]))
    local ids = lua([[
      local out = {}
      for _, a in ipairs(require('grandoj.core.actions').list()) do out[#out + 1] = a.id end
      return out
    ]])
    eq(true, vim.tbl_contains(ids, 'grandoj.layout.toggle'))
    eq(true, vim.tbl_contains(ids, 'grandoj.palette.open'))
    eq(true, vim.tbl_contains(ids, 'grandoj.theme.toggle'))
    eq(2, lua([[return vim.fn.exists(':GrandoJLayout')]]))
    eq(2, lua([[return vim.fn.exists(':GrandoJPalette')]]))
    eq(2, lua([[return vim.fn.exists(':GrandoJTheme')]]))
  end)
end)
