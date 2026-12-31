local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local Screen = require('test.functional.ui.screen')

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local function make_project()
  return lua([[
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. '/src/main', 'p')
    vim.fn.mkdir(root .. '/build', 'p')
    vim.fn.writefile({ '<project/>' }, root .. '/pom.xml')
    vim.fn.writefile({ 'build/', '*.log', '!importante.log' }, root .. '/.gitignore')
    vim.fn.writefile({ 'class Main {}' }, root .. '/src/main/Main.java')
    vim.fn.writefile({ 'x' }, root .. '/build/Saida.class')
    vim.fn.writefile({ 'x' }, root .. '/debug.log')
    vim.fn.writefile({ 'x' }, root .. '/importante.log')
    vim.fn.writefile({ 'segredo' }, root .. '/.env')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    return root
  ]])
end

local function sidebar_text()
  return lua([[
    local win = require('grandoj.ui.layout').state().sidebar_win
    local buf = vim.api.nvim_win_get_buf(win)
    return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
  ]])
end

describe('GrandoJ TUI GJ06', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false })]])
    lua([[vim.wait(300)]])
    api.nvim_command('enew!')
  end)

  it('root por marcador com fallback honesto', function()
    local root = make_project()
    eq(root, lua(([[return require('grandoj.workspace.project').find_root(%q)]])
      :format(root .. '/src/main/Main.java')))
    local plain = lua([[
      -- fora da arvore do repo: tempname() pode cair dentro de build/,
      -- cujos ancestrais tem marcadores e mascaram o fallback
      local base = vim.fn.has('win32') == 1 and vim.fn.expand('$TEMP') or '/tmp'
      local dir = base .. '/grandoj-sem-marcador-' .. vim.fn.getpid()
        .. '-' .. math.floor(vim.uv.hrtime() / 1000)
      vim.fn.mkdir(dir, 'p')
      vim.cmd('cd ' .. vim.fn.fnameescape(dir))
      local found, detected = require('grandoj.workspace.project').find_root(dir)
      vim.fn.delete(dir, 'rf')
      return { found, detected }
    ]])
    eq(false, plain[2])
  end)

  it('explorador respeita gitignore, ocultos e pastas primeiro', function()
    make_project()
    lua([[require('grandoj.ui.layout').open_sidebar(); vim.wait(300)]])
    local text = sidebar_text()
    eq(true, text:match('src/') ~= nil)
    eq(true, text:match('pom%.xml') ~= nil)
    eq(true, text:match('importante%.log') ~= nil)
    eq(nil, text:match('debug%.log'))
    eq(nil, text:match('▸ build/'))
    eq(nil, text:match('%.env'))
    eq(true, text:find('src/') < text:find('pom%.xml'))
    lua([[require('grandoj.ui.explorer').toggle_hidden()]])
    eq(true, sidebar_text():match('%.env') ~= nil)
  end)

  it('clique expande pasta e abre arquivo', function()
    local root = make_project()
    Screen.new(80, 24)
    api.nvim_set_option_value('mouse', 'a', {})
    lua([[require('grandoj.ui.layout').open_sidebar(); vim.wait(300)]])
    local pos = lua([[
      local win = require('grandoj.ui.layout').state().sidebar_win
      local p = vim.api.nvim_win_get_position(win)
      local buf = vim.api.nvim_win_get_buf(win)
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      for i, line in ipairs(lines) do
        if line:match('src/') then
          return { p[1] + i, p[2] + 2 } -- +1 da winbar
        end
      end
    ]])
    api.nvim_input_mouse('left', 'press', '', 0, pos[1], pos[2])
    api.nvim_input_mouse('left', 'release', '', 0, pos[1], pos[2])
    lua([[vim.wait(300)]])
    eq(true, sidebar_text():match('main/') ~= nil)
    local opened = lua([[
      local explorer = require('grandoj.ui.explorer')
      for line, entry in ipairs(explorer.entries()) do
        if entry and entry.path:match('main$') then
          explorer.open_at(line)
          break
        end
      end
      for line, entry in ipairs(explorer.entries()) do
        if entry and entry.path:match('Main%.java$') then
          explorer.open_at(line)
          break
        end
      end
      return vim.api.nvim_buf_get_name(0)
    ]])
    eq(root .. '/src/main/Main.java', opened)
  end)

  it('CRUD com confirmação, traversal negado e buffer atualizado', function()
    local root = make_project()
    lua([[require('grandoj.ui.layout').open_sidebar(); vim.wait(300)]])
    local denied = lua(([[return require('grandoj.ui.explorer').create(%q, false, { confirm = false })]])
      :format(root .. '/Novo.java'))
    eq(false, denied)
    eq(0, lua(([[return vim.fn.filereadable(%q)]]):format(root .. '/Novo.java')))
    local outside = lua([[return require('grandoj.ui.explorer').create('/tmp/fora-gj06.txt', false, { confirm = true })]])
    eq(false, outside)
    local created = lua(([[return require('grandoj.ui.explorer').create(%q, false, { confirm = true })]])
      :format(root .. '/Novo.java'))
    eq(true, created)
    api.nvim_command('edit ' .. root .. '/Novo.java')
    local renamed = lua(([[return require('grandoj.ui.explorer').rename(%q, %q, { confirm = true })]])
      :format(root .. '/Novo.java', root .. '/Renomeado.java'))
    eq(true, renamed)
    eq(root .. '/Renomeado.java', api.nvim_buf_get_name(0))
    local deleted = lua(([[return require('grandoj.ui.explorer').delete(%q, { confirm = false })]])
      :format(root .. '/Renomeado.java'))
    eq(false, deleted)
    eq(1, lua(([[return vim.fn.filereadable(%q)]]):format(root .. '/Renomeado.java')))
  end)

  it('refresh automático por watcher mostra arquivo novo', function()
    local root = make_project()
    lua([[require('grandoj.ui.layout').open_sidebar(); vim.wait(300)]])
    lua(([[vim.fn.writefile({ 'novo' }, %q)]]):format(root .. '/Apareceu.java'))
    local seen = lua([[
      return vim.wait(3000, function()
        local win = require('grandoj.ui.layout').state().sidebar_win
        local buf = vim.api.nvim_win_get_buf(win)
        local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
        return text:match('Apareceu%.java') ~= nil
      end, 100)
    ]])
    eq(true, seen)
  end)

  it('sessão salva e restaura buffers como dados', function()
    local root = make_project()
    api.nvim_command('edit ' .. root .. '/src/main/Main.java')
    api.nvim_win_set_cursor(0, { 1, 3 })
    eq(true, lua([[return require('grandoj.core.actions').run('grandoj.session.save', {})]]))
    api.nvim_command('enew!')
    api.nvim_command('bwipeout! ' .. root .. '/src/main/Main.java')
    eq(true, lua([[return require('grandoj.core.actions').run('grandoj.session.restore', {})]]))
    eq(root .. '/src/main/Main.java', api.nvim_buf_get_name(0))
  end)

  it('tema claro pinta fundo do editor e paleta encolhe ao filtrar', function()
    api.nvim_command('colorscheme grandoj-light')
    eq('light', lua([[return vim.o.background]]))
    eq('grandoj-light', lua([[return vim.g.colors_name]]))
    -- fundo off-white do tema claro (#fbfcfd)
    eq(0xfbfcfd, lua([[return vim.api.nvim_get_hl(0, { name = 'Normal' }).bg]]))
    eq(0xfbfcfd, lua([[return vim.api.nvim_get_hl(0, { name = 'NormalNC' }).bg]]))
    local before = lua([[
      local win = require('grandoj.ui.palette').open()
      return vim.api.nvim_win_get_height(win)
    ]])
    api.nvim_input('/tema<CR>')
    lua([[vim.wait(200)]])
    local after = lua([[
      local wins = vim.api.nvim_list_wins()
      for _, win in ipairs(wins) do
        if vim.api.nvim_win_get_config(win).relative ~= '' then
          return vim.api.nvim_win_get_height(win)
        end
      end
      return -1
    ]])
    lua([[require('grandoj.ui.palette').close()]])
    eq(true, after > 0 and after < before)
  end)
end)
