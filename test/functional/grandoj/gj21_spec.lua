local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local Screen = require('test.functional.ui.screen')

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local function click(row, col)
  api.nvim_input_mouse('left', 'press', '', 0, row, col)
  api.nvim_input_mouse('left', 'release', '', 0, row, col)
  lua([[vim.wait(150)]])
end

describe('GrandoJ cliques do mouse', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false })]])
    lua([[vim.wait(80)]])
    lua([[local l = require('grandoj.ui.layout')
      l.exit_fullscreen(); l.close_ide()]])
    api.nvim_set_option_value('columns', 120, {})
    api.nvim_set_option_value('lines', 40, {})
    api.nvim_set_option_value('mouse', 'a', {})
    lua([[
      local base = vim.fn.has('win32') == 1 and vim.fn.expand('$TEMP') or '/tmp'
      local root = base .. '/grandoj-mouse-' .. vim.fn.getpid()
        .. '-' .. math.floor(vim.uv.hrtime() / 1000)
      vim.fn.mkdir(root .. '/src/app', 'p')
      vim.fn.writefile({ '<project/>' }, root .. '/pom.xml')
      vim.fn.writefile({ 'package app;', 'class Loja {}' },
        root .. '/src/app/Loja.java')
      vim.fn.writefile({ 'package app;', 'class Carrinho {}' },
        root .. '/src/app/Carrinho.java')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      require('grandoj.workspace.trust').allow(root)
      vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/src/app/Loja.java'))
      _G.__mouse_root = root
    ]])
    Screen.new(120, 40)
    lua([[require('grandoj.ui.layout').open_ide()]])
    lua([[require('grandoj.ui.layout').focus_editor()]])
    lua([[vim.wait(100)]])
  end)

  it('faixa de ferramentas age no primeiro clique e troca de painel', function()
    -- Git e a terceira ferramenta: icone+rotulo nas linhas 7-8 do
    -- buffer da faixa (tela: toolbar + winbar deslocam 2)
    local pos = lua([[
      local win = require('grandoj.ui.layout').state().strip_win
      local p = vim.api.nvim_win_get_position(win)
      return { p[1], p[2] }
    ]])
    click(pos[1] + 7, pos[2] + 1) -- rotulo Git
    eq('git', lua([[return require('grandoj.ui.layout').state().bottom_panel]]))
    -- com o painel Git focado, clicar Run na faixa troca o painel:
    -- o handler local do Git nao pode sombrear o roteador central
    click(pos[1] + 9, pos[2] + 1) -- rotulo Run
    eq('tarefas', lua([[return require('grandoj.ui.layout').state().bottom_panel]]))
    click(pos[1] + 17, pos[2] + 1) -- rotulo Testes
    eq('testes', lua([[return require('grandoj.ui.layout').state().bottom_panel]]))
  end)

  it('abas do painel inferior tem regiao clicavel e trocam o painel', function()
    lua([[require('grandoj.ui.layout').open_bottom('terminal')]])
    local bar = lua([[
      local win = require('grandoj.ui.layout').state().bottom_win
      return vim.wo[win].winbar
    ]])
    eq(true, bar:match('grandoj_bottom_click') ~= nil)
    lua([[require('grandoj.ui.layout').bottom_click(920002)]])
    eq('problemas',
      lua([[return require('grandoj.ui.layout').state().bottom_panel]]))
    lua([[require('grandoj.ui.layout').bottom_click(920007)]])
    eq('testes', lua([[return require('grandoj.ui.layout').state().bottom_panel]]))
  end)

  it('clique na paleta executa a acao', function()
    lua([[require('grandoj.ui.palette').open()]])
    lua([[vim.wait(100)]])
    local pos = lua([[
      local p = require('grandoj.ui.palette').state()
      local cfg = vim.api.nvim_win_get_config(p.win)
      local lines = vim.api.nvim_buf_get_lines(p.buf, 0, -1, false)
      for i, line in ipairs(lines) do
        if line:match('theme%.toggle') then
          return { cfg.row + i, cfg.col + 3, vim.g.colors_name }
        end
      end
    ]])
    click(pos[1], pos[2])
    eq(false, lua([[return require('grandoj.ui.palette').is_open()]]))
    eq(true, lua([[return vim.g.colors_name]]) ~= pos[3])
  end)

  it('clique no resultado da pesquisa abre o arquivo', function()
    lua([[require('grandoj.ui.search').open('everywhere', 'Carrinho')]])
    lua([[vim.wait(400)]])
    local pos = lua([[
      local s = require('grandoj.ui.search').state()
      local cfg = vim.api.nvim_win_get_config(s.results_win)
      local lines = vim.api.nvim_buf_get_lines(s.results_buf, 0, -1, false)
      for i, line in ipairs(lines) do
        if line:match('Carrinho%.java') then
          return { cfg.row + i, cfg.col + 3 }
        end
      end
    ]])
    eq(true, pos ~= nil)
    click(pos[1], pos[2])
    eq(false, lua([[return require('grandoj.ui.search').is_open()]]))
    eq(true, lua([[return vim.api.nvim_buf_get_name(0)]])
      :match('Carrinho%.java$') ~= nil)
    eq('n', lua([[return vim.api.nvim_get_mode().mode]]))
  end)

  it('breadcrumb clicavel expande o explorador ate a pasta', function()
    local bar = lua([[return require('grandoj.ui.layout').breadcrumbs()]])
    eq(true, bar:match('grandoj_breadcrumb_click') ~= nil)
    -- segmento app: src(1) app(2) Loja.java(3)
    lua([[local buf = vim.api.nvim_get_current_buf()
      require('grandoj.ui.layout').breadcrumb_click(buf * 1000 + 2)]])
    local text = lua([[
      local win = require('grandoj.ui.layout').state().sidebar_win
      local buf = vim.api.nvim_win_get_buf(win)
      return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    ]])
    eq(true, text:match('Carrinho%.java') ~= nil)
  end)

  it('clique abaixo do conteudo do painel nao quebra', function()
    lua([[require('grandoj.ui.layout').open_bottom('tarefas')]])
    local ok = lua([[
      local ok = pcall(function()
        require('grandoj.ui.tasks').click({ line = 9999, winid = 0 })
        require('grandoj.ui.git').click({ line = 9999, winid = 0 })
        require('grandoj.ui.tests').click({ line = 9999, winid = 0 })
        require('grandoj.ui.java').click({ line = 9999, winid = 0 })
        require('grandoj.ui.debug').click({ line = 9999, winid = 0 })
      end)
      return ok
    ]])
    eq(true, ok)
  end)
end)
