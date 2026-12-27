--- Interface do GrandoJ: tema, layout, paleta e abertura ligados ao
--- registro de acoes. Atalhos aqui sao provisorios; os perfis de
--- keymap (IntelliJ/Vim/hibrido) sao a GJ05.
local M = {}

local started = false

local function register_actions()
  local actions = require('grandoj.core.actions')
  local layout = require('grandoj.ui.layout')
  local function register(action)
    local ok, err = actions.register(action)
    if not ok and not err:match('ja registrada') then
      error(err)
    end
  end
  register({
    id = 'grandoj.layout.toggle',
    description = 'Alternar layout IDE (projeto e painel inferior)',
    optional = true,
    callback = function()
      return layout.toggle_ide()
    end,
  })
  register({
    id = 'grandoj.layout.sidebar',
    description = 'Alternar sidebar de projeto',
    optional = true,
    callback = function()
      return layout.toggle_sidebar()
    end,
  })
  register({
    id = 'grandoj.layout.bottom',
    description = 'Alternar painel inferior (terminal, problemas, tarefas)',
    optional = true,
    callback = function(panel)
      return layout.toggle_bottom(panel)
    end,
  })
  register({
    id = 'grandoj.layout.focus_editor',
    description = 'Focar o editor',
    optional = true,
    callback = function()
      return layout.focus_editor()
    end,
  })
  register({
    id = 'grandoj.palette.open',
    description = 'Abrir paleta de acoes',
    optional = true,
    callback = function()
      return require('grandoj.ui.palette').open()
    end,
  })
  register({
    id = 'grandoj.theme.toggle',
    description = 'Alternar tema escuro e claro',
    callback = function()
      local next_theme = vim.g.colors_name == 'grandoj-light' and 'grandoj' or 'grandoj-light'
      vim.cmd('colorscheme ' .. next_theme)
      layout.save()
      return next_theme
    end,
  })
  register({
    id = 'grandoj.splash.show',
    description = 'Mostrar tela de abertura',
    optional = true,
    callback = function()
      vim.cmd('enew')
      return require('grandoj.ui.splash').show()
    end,
  })
  register({
    id = 'grandoj.buffer.close',
    description = 'Fechar buffer com decisao se modificado',
    callback = function()
      return layout.close_buffer()
    end,
  })
end

local function create_commands(run)
  vim.api.nvim_create_user_command('GrandoJLayout', function()
    run('grandoj.layout.toggle')
  end, { desc = 'Alternar layout IDE do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJSidebar', function()
    run('grandoj.layout.sidebar')
  end, { desc = 'Alternar sidebar de projeto' })
  vim.api.nvim_create_user_command('GrandoJBottom', function(cmd)
    run('grandoj.layout.bottom', cmd.fargs[1])
  end, {
    nargs = '?',
    complete = function()
      return { 'terminal', 'problemas', 'tarefas' }
    end,
    desc = 'Alternar painel inferior',
  })
  vim.api.nvim_create_user_command('GrandoJPalette', function()
    run('grandoj.palette.open')
  end, { desc = 'Paleta de acoes do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJTheme', function(cmd)
    local variant = cmd.fargs[1]
    if variant == 'dark' or variant == 'light' then
      vim.cmd('colorscheme ' .. (variant == 'light' and 'grandoj-light' or 'grandoj'))
      require('grandoj.ui.layout').save()
    else
      run('grandoj.theme.toggle')
    end
  end, {
    nargs = '?',
    complete = function()
      return { 'dark', 'light' }
    end,
    desc = 'Tema do GrandoJ (dark, light ou alternar)',
  })
  vim.api.nvim_create_user_command('GrandoJSplash', function()
    run('grandoj.splash.show')
  end, { desc = 'Tela de abertura do GrandoJ' })
end

local function provisional_mappings(run)
  local maps = {
    { '<leader>e', 'grandoj.layout.sidebar', 'GrandoJ: projeto (provisorio GJ04)' },
    { '<leader>t', 'grandoj.layout.bottom', 'GrandoJ: painel inferior (provisorio GJ04)' },
    { '<leader>p', 'grandoj.palette.open', 'GrandoJ: paleta de acoes (provisorio GJ04)' },
  }
  for _, map in ipairs(maps) do
    if vim.fn.maparg(map[1], 'n') == '' then
      vim.keymap.set('n', map[1], function()
        run(map[2])
      end, { silent = true, desc = map[3] })
    end
  end
end

---@param config table configuracao validada da GJ03
function M.setup(config)
  local layout = require('grandoj.ui.layout')
  local actions = require('grandoj.core.actions')
  local function run(id, args)
    return actions.run(id, { optional_features = config.optional_features, args = args })
  end

  if config.theme ~= 'none' then
    vim.o.termguicolors = true
    if vim.g.colors_name ~= config.theme then
      vim.cmd('colorscheme ' .. config.theme)
    end
  end
  _G.grandoj_tabline = layout.tabline
  _G.grandoj_statusline = layout.statusline
  vim.o.showtabline = 2
  vim.o.tabline = '%!v:lua.grandoj_tabline()'
  vim.o.laststatus = 3
  vim.o.statusline = '%!v:lua.grandoj_statusline()'

  register_actions()
  create_commands(run)
  if config.optional_features then
    provisional_mappings(run)
  end

  local group = vim.api.nvim_create_augroup('grandoj_ui', { clear = true })
  vim.api.nvim_create_autocmd('VimResized', {
    group = group,
    desc = 'GrandoJ: layout acompanha resize sem perder paineis',
    callback = function()
      if layout.state().sidebar_open then
        layout.refresh_sidebar()
      end
    end,
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = group,
    desc = 'GrandoJ: persistir layout (somente dados)',
    callback = function()
      layout.save()
    end,
  })

  if not started then
    started = true
    if config.optional_features and config.layout_restore then
      local saved = layout.load_saved()
      if saved then
        vim.schedule(function()
          if not require('grandoj.core').state().config.layout_restore then
            return
          end
          if saved.theme == 'grandoj' or saved.theme == 'grandoj-light' then
            if config.theme ~= 'none' and vim.g.colors_name ~= saved.theme then
              vim.cmd('colorscheme ' .. saved.theme)
            end
          end
          if saved.sidebar_open then
            layout.open_sidebar()
            layout.focus_editor()
          end
          if saved.bottom_panel then
            layout.open_bottom(saved.bottom_panel)
            layout.focus_editor()
          end
          if not saved.sidebar_open and not saved.bottom_panel then
            require('grandoj.ui.splash').maybe_show()
          end
        end)
      else
        vim.schedule(function()
          require('grandoj.ui.splash').maybe_show()
        end)
      end
    end
  end
end

function M.teardown()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_ui')
  for _, cmd in ipairs({
    'GrandoJLayout', 'GrandoJSidebar', 'GrandoJBottom',
    'GrandoJPalette', 'GrandoJTheme', 'GrandoJSplash',
  }) do
    pcall(vim.api.nvim_del_user_command, cmd)
  end
  require('grandoj.ui.palette').close()
  require('grandoj.ui.layout').teardown()
  started = false
end

return M
