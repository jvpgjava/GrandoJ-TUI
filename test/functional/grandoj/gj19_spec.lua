local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

describe('GrandoJ chrome visual estilo IDE', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false })]])
    lua([[vim.wait(50)]])
  end)

  it('toolbar mostra projeto, botoes em portugues e abas com fechar', function()
    api.nvim_set_option_value('columns', 170, {})
    api.nvim_command('edit Loja.java')
    api.nvim_buf_set_lines(0, 0, -1, false, { 'class Loja {}' })
    local tabline = lua([[return require('grandoj.ui.layout').tabline()]])
    eq(true, tabline:match('GJ_') ~= nil)
    eq(true, tabline:match('Rodar') ~= nil)
    eq(true, tabline:match('Testes') ~= nil)
    eq(true, tabline:match('Buscar') ~= nil)
    eq(true, tabline:match('Loja%.java') ~= nil)
    eq(true, tabline:match('grandoj_toolbar_click') ~= nil)
    eq(true, tabline:match('Buscar em tudo') ~= nil)
    -- modificado vira ponto, nao fecha sem decisao
    eq(true, tabline:match('●') ~= nil)
  end)

  it('toolbar compacta em 80 colunas mantem abas', function()
    api.nvim_set_option_value('columns', 80, {})
    api.nvim_command('edit Loja.java')
    local tabline = lua([[return require('grandoj.ui.layout').tabline()]])
    eq(true, tabline:match('Loja%.java') ~= nil)
    eq(true, tabline:match(' Rodar ') == nil)
  end)

  it('faixa de tool windows abre com layout e ativa ferramentas', function()
    lua([[require('grandoj.ui.layout').open_ide()]])
    local state = lua([[return require('grandoj.ui.layout').state()]])
    eq(true, state.strip_open)
    local lines = lua([[
      local buf = vim.api.nvim_win_get_buf(
        require('grandoj.ui.layout').state().strip_win)
      return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    ]])
    for _, label in ipairs({ 'Projeto', 'Buscar', 'Git', 'Rodar', 'Depurar', 'Problemas', 'Terminal', 'Testes' }) do
      eq(true, lines:match(label) ~= nil, label)
    end
    lua([[require('grandoj.ui.layout').strip_activate('git')]])
    eq('git', lua([[return require('grandoj.ui.layout').state().bottom_panel]]))
    lua([[require('grandoj.ui.layout').strip_activate('git')]])
    eq(false, lua([[return require('grandoj.ui.layout').state().bottom_open]]))
    lua([[require('grandoj.ui.layout').close_ide()]])
    eq(1, #api.nvim_list_wins())
  end)

  it('breadcrumbs mostram caminho, classe e metodo', function()
    api.nvim_command('edit src/Loja.java')
    api.nvim_buf_set_lines(0, 0, -1, false, {
      'public class Loja {',
      '  public static void main(String[] args) {',
      '    System.out.println(1);',
      '  }',
      '}',
    })
    api.nvim_win_set_cursor(0, { 3, 4 })
    local crumbs = lua([[return require('grandoj.ui.layout').breadcrumbs()]])
    eq(true, crumbs:match('Loja%.java') ~= nil)
    eq(true, crumbs:match('Loja') ~= nil)
    eq(true, crumbs:match('main') ~= nil)
    lua([[require('grandoj.ui.layout').update_breadcrumbs()]])
    eq(true, api.nvim_get_option_value('winbar', {}):match('Breadcrumb') ~= nil)
  end)

  it('status bar mostra diagnosticos e ajuda', function()
    api.nvim_set_option_value('columns', 160, {})
    api.nvim_command('edit Quebrado.java')
    api.nvim_buf_set_lines(0, 0, -1, false, { 'class Quebrado {' })
    lua([[
      local ns = vim.api.nvim_create_namespace('teste-diag')
      vim.diagnostic.set(ns, 0, {
        { lnum = 0, col = 0, severity = vim.diagnostic.severity.ERROR,
          message = 'erro' },
        { lnum = 0, col = 0, severity = vim.diagnostic.severity.WARN,
          message = 'aviso' },
      })
    ]])
    local status = lua([[return require('grandoj.ui.layout').statusline()]])
    eq(true, status:match('GrandoJDiagError') ~= nil)
    eq(true, status:match('F1 ajuda') ~= nil)
    eq(true, status:match('Quebrado%.java') ~= nil)
  end)

  it('barras desligaveis e icones ascii/nerd', function()
    local cfg = lua([[
      local config = require('grandoj.config').validate({
        ui_toolbar = false, ui_toolwindow_bar = false,
        ui_breadcrumbs = false, icons = 'nerd' })
      return config
    ]])
    eq(false, cfg.ui_toolbar)
    eq(false, cfg.ui_toolwindow_bar)
    eq(false, cfg.ui_breadcrumbs)
    eq('nerd', cfg.icons)
    local lite = lua([[return require('grandoj.config').validate({ mode = 'lite' })]])
    eq(false, lite.ui_toolbar)
    eq(false, lite.ui_toolwindow_bar)
    eq(false, lite.ui_breadcrumbs)
    local lite_on = lua([[
      return require('grandoj.config').validate(
        { mode = 'lite', ui_toolbar = true })]])
    eq(true, lite_on.ui_toolbar)
  end)

  it('fundo transparente segue o terminal sem perder acento', function()
    local cfg = lua([[
      return require('grandoj.config').validate(
        { transparent_background = true })]])
    eq(true, cfg.transparent_background)
    lua([[require('grandoj.ui.theme').apply('dark', { transparent = true })]])
    eq(true, lua([[return vim.api.nvim_get_hl(0, { name = 'Normal' }).bg == nil]]))
    eq(true, lua([[return vim.api.nvim_get_hl(0, { name = 'GrandoJPanel' }).bg == nil]]))
    eq(true, lua([[return vim.api.nvim_get_hl(0,
      { name = 'GrandoJTabActive' }).bg ~= nil]]))
    lua([[require('grandoj.ui.theme').apply('dark', { transparent = false })]])
    eq(true, lua([[return vim.api.nvim_get_hl(0, { name = 'Normal' }).bg ~= nil]]))
  end)

  it('contraste AA das superficies novas nos dois temas', function()
    local ratios = lua([[
      local theme = require('grandoj.ui.theme')
      return {
        dark_panel = theme.contrast(theme.palettes.dark.fg, theme.palettes.dark.bg_panel),
        dark_muted_panel = theme.contrast(theme.palettes.dark.fg_muted, theme.palettes.dark.bg_panel),
        light_panel = theme.contrast(theme.palettes.light.fg, theme.palettes.light.bg_panel),
        light_muted_panel = theme.contrast(theme.palettes.light.fg_muted, theme.palettes.light.bg_panel),
      }
    ]])
    for name, ratio in pairs(ratios) do
      eq(true, ratio >= 4.5, name .. ' contraste ' .. ratio)
    end
  end)
end)
