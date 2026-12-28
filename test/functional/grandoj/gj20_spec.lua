local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

describe('GrandoJ tela inteira do editor', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false })]])
    lua([[vim.wait(50)]])
    -- estado salvo de outra spec nao vaza para ca
    lua([[local l = require('grandoj.ui.layout')
      l.exit_fullscreen(); l.close_ide()]])
    api.nvim_set_option_value('columns', 120, {})
    api.nvim_set_option_value('lines', 40, {})
    api.nvim_command('edit Loja.java')
    api.nvim_buf_set_lines(0, 0, -1, false, { 'class Loja {}' })
  end)

  it('esconde barras e paineis e restaura layout exato', function()
    lua([[require('grandoj.ui.layout').open_ide()]])
    lua([[require('grandoj.ui.layout').open_bottom('git')]])
    lua([[require('grandoj.ui.layout').focus_editor()]])
    local before = lua([[return require('grandoj.ui.layout').state()]])
    eq(true, before.sidebar_open)
    eq(true, before.strip_open)
    eq(true, before.bottom_open)
    eq('git', before.bottom_panel)
    local width = api.nvim_win_get_width(before.sidebar_win)
    local height = api.nvim_win_get_height(before.bottom_win)

    eq(true, lua([[return require('grandoj.ui.layout').toggle_fullscreen()]]))
    local full = lua([[return require('grandoj.ui.layout').state()]])
    eq(true, full.fullscreen)
    eq(false, full.sidebar_open)
    eq(false, full.strip_open)
    eq(false, full.bottom_open)
    eq(1, #api.nvim_list_wins())
    eq(0, api.nvim_get_option_value('showtabline', {}))
    eq(0, api.nvim_get_option_value('laststatus', {}))
    eq('', api.nvim_get_option_value('winbar', {}))
    -- editor ocupa a tela (menos a linha de comando)
    eq(120, api.nvim_win_get_width(0))
    eq(true, api.nvim_win_get_height(0) >= 38)

    eq(true, lua([[return require('grandoj.ui.layout').toggle_fullscreen()]]))
    local after = lua([[return require('grandoj.ui.layout').state()]])
    eq(false, after.fullscreen)
    eq(true, after.sidebar_open)
    eq(true, after.strip_open)
    eq(true, after.bottom_open)
    eq('git', after.bottom_panel)
    eq(width, api.nvim_win_get_width(after.sidebar_win))
    eq(height, api.nvim_win_get_height(after.bottom_win))
    eq(2, api.nvim_get_option_value('showtabline', {}))
    eq(3, api.nvim_get_option_value('laststatus', {}))
  end)

  it('acao, comando e atalhos IntelliJ registrados', function()
    eq(true, lua([[
      return require('grandoj.core.actions').run(
        'grandoj.layout.fullscreen', {})]]))
    eq(true, lua([[return require('grandoj.ui.layout').is_fullscreen()]]))
    api.nvim_command('GrandoJFullscreen')
    eq(false, lua([[return require('grandoj.ui.layout').is_fullscreen()]]))
    local maps = lua([[
      local out = {}
      for _, m in ipairs(vim.api.nvim_get_keymap('n')) do
        out[m.lhs] = m.desc or ''
      end
      return out
    ]])
    local found_full, found_side = false, false
    for lhs, desc in pairs(maps) do
      if desc:match('fullscreen') or lhs:match('F12') then
        found_full = true
      end
      if lhs:match('M%-1') or lhs:match('A%-1') then
        found_side = true
      end
    end
    eq(true, found_full)
    eq(true, found_side)
  end)

  it('abrir painel em tela inteira sai dela restaurando', function()
    lua([[require('grandoj.ui.layout').open_ide()]])
    lua([[require('grandoj.ui.layout').focus_editor()]])
    lua([[require('grandoj.ui.layout').enter_fullscreen()]])
    eq(true, lua([[return require('grandoj.ui.layout').is_fullscreen()]]))
    lua([[require('grandoj.ui.layout').toggle_sidebar()]])
    eq(false, lua([[return require('grandoj.ui.layout').is_fullscreen()]]))
    eq(true, lua([[return require('grandoj.ui.layout').state().sidebar_open]]))
    eq(2, api.nvim_get_option_value('showtabline', {}))
  end)

  it('sem layout aberto entra e sai sem inventar painel', function()
    api.nvim_set_option_value('columns', 80, {})
    api.nvim_set_option_value('lines', 24, {})
    lua([[require('grandoj.ui.layout').enter_fullscreen()]])
    eq(1, #api.nvim_list_wins())
    lua([[require('grandoj.ui.layout').exit_fullscreen()]])
    local state = lua([[return require('grandoj.ui.layout').state()]])
    eq(false, state.sidebar_open)
    eq(false, state.bottom_open)
    eq(2, api.nvim_get_option_value('showtabline', {}))
    eq(3, api.nvim_get_option_value('laststatus', {}))
  end)
end)
