--- Interface do GrandoJ: tema, layout, paleta e abertura ligados ao
--- registro de ações. Atalhos vivem nos perfis de grandoj.keymaps.
local M = {}

local started = false

local function register_actions()
  local actions = require('grandoj.core.actions')
  local layout = require('grandoj.ui.layout')
  local function register(action)
    local ok, err = actions.register(action)
    if not ok and not err:match('já registrada') then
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
    id = 'grandoj.layout.fullscreen',
    description = 'Tela inteira do editor (esconder barras e painéis)',
    optional = true,
    callback = function()
      return layout.toggle_fullscreen()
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
    description = 'Abrir paleta de ações',
    optional = true,
    callback = function()
      return require('grandoj.ui.palette').open()
    end,
  })
  register({
    id = 'grandoj.project.open',
    description = 'Abrir pasta do projeto',
    optional = true,
    callback = function(path)
      if path and path ~= '' then
        require('grandoj.ui.explorer').set_root(path)
        pcall(vim.cmd, 'cd ' .. vim.fn.fnameescape(path))
        layout.open_sidebar()
        layout.focus_editor()
        return path
      end
      return require('grandoj.ui.splash').open_folder()
    end,
  })
  register({
    id = 'grandoj.file.open',
    description = 'Abrir arquivo do computador',
    optional = true,
    callback = function()
      return require('grandoj.ui.splash').open_file()
    end,
  })
  register({
    id = 'grandoj.file.new',
    description = 'Novo arquivo',
    optional = true,
    callback = function()
      return require('grandoj.ui.splash').new_file()
    end,
  })
  register({
    id = 'grandoj.help.open',
    description = 'Ajuda e atalhos',
    optional = true,
    callback = function()
      return require('grandoj.keymaps.help').open()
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
    id = 'grandoj.explorer.refresh',
    description = 'Atualizar explorador de projeto',
    optional = true,
    callback = function()
      return require('grandoj.ui.explorer').refresh()
    end,
  })
  register({
    id = 'grandoj.explorer.toggle_hidden',
    description = 'Mostrar ou ocultar arquivos ocultos no explorador',
    optional = true,
    callback = function()
      return require('grandoj.ui.explorer').toggle_hidden()
    end,
  })
  register({
    id = 'grandoj.project.root',
    description = 'Mostrar ou trocar o root do projeto',
    optional = true,
    callback = function(root)
      local explorer = require('grandoj.ui.explorer')
      if root and root ~= '' then
        return explorer.set_root(root)
      end
      return explorer.root()
    end,
  })
  register({
    id = 'grandoj.session.save',
    description = 'Salvar sessão do projeto (somente dados)',
    optional = true,
    callback = function()
      local explorer = require('grandoj.ui.explorer')
      return require('grandoj.workspace.project').save_session(explorer.root(), {
        expanded = explorer.expanded(),
        sidebar_open = layout.state().sidebar_open,
        bottom_panel = layout.state().bottom_panel,
      })
    end,
  })
  register({
    id = 'grandoj.session.restore',
    description = 'Restaurar sessão do projeto',
    optional = true,
    callback = function()
      local explorer = require('grandoj.ui.explorer')
      local project = require('grandoj.workspace.project')
      local session = project.load_session(explorer.root())
      local ok = project.restore_session(explorer.root())
      if ok and session and type(session.extra) == 'table' then
        if session.extra.expanded then
          explorer.set_expanded(session.extra.expanded)
        end
        if session.extra.sidebar_open then
          layout.open_sidebar()
          layout.focus_editor()
        end
      end
      return ok
    end,
  })
  register({
    id = 'grandoj.buffer.close',
    description = 'Fechar buffer com decisão se modificado',
    callback = function()
      return layout.close_buffer()
    end,
  })
end

local function create_commands(run)
  vim.api.nvim_create_user_command('GrandoJOpen', function(cmd)
    if cmd.args ~= '' then
      run('grandoj.project.open', vim.fn.expand(cmd.args))
    else
      run('grandoj.project.open')
    end
  end, { nargs = '?', complete = 'dir',
    desc = 'Abrir pasta do projeto (sem caminho abre o seletor)' })
  vim.api.nvim_create_user_command('GrandoJHelp', function()
    run('grandoj.help.open')
  end, { desc = 'Ajuda e atalhos do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJLayout', function()
    run('grandoj.layout.toggle')
  end, { desc = 'Alternar layout IDE do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJFullscreen', function()
    run('grandoj.layout.fullscreen')
  end, { desc = 'Tela inteira do editor (esconder barras e painéis)' })
  vim.api.nvim_create_user_command('GrandoJSidebar', function()
    run('grandoj.layout.sidebar')
  end, { desc = 'Alternar sidebar de projeto' })
  vim.api.nvim_create_user_command('GrandoJBottom', function(cmd)
    run('grandoj.layout.bottom', cmd.fargs[1])
  end, {
    nargs = '?',
    complete = function()
      return { 'terminal', 'problemas', 'tarefas', 'java', 'git', 'debug', 'testes' }
    end,
    desc = 'Alternar painel inferior',
  })
  vim.api.nvim_create_user_command('GrandoJSearch', function(cmd)
    local scope = cmd.fargs[1]
    local query = table.concat(vim.list_slice(cmd.fargs, 2), ' ')
    require('grandoj.ui.search').open(scope, query ~= '' and query or nil)
  end, {
    nargs = '*',
    complete = function()
      return { 'everywhere', 'files', 'content', 'actions', 'recents', 'symbols' }
    end,
    desc = 'Pesquisa universal do GrandoJ',
  })
  vim.api.nvim_create_user_command('GrandoJPalette', function()
    run('grandoj.palette.open')
  end, { desc = 'Paleta de ações do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJTheme', function(cmd)
    local msg, ok, applied = require('grandoj.ui.theme').command(cmd.fargs[1])
    if applied then
      require('grandoj.ui.layout').save()
    end
    vim.api.nvim_echo({ { msg, ok and nil or 'WarningMsg' } }, true, {})
  end, {
    nargs = '?',
    complete = function()
      return require('grandoj.ui.theme').variants()
    end,
    desc = 'Tema do GrandoJ (sem argumento lista as variantes)',
  })
  vim.api.nvim_create_user_command('GrandoJExplorer', function()
    run('grandoj.layout.sidebar')
  end, { desc = 'Explorador de projeto' })
  vim.api.nvim_create_user_command('GrandoJRoot', function(cmd)
    local ok, root = run('grandoj.project.root', cmd.fargs[1])
    vim.api.nvim_echo({ { 'root do projeto: ' .. tostring(root) } }, true, {})
    return ok
  end, { nargs = '?', complete = 'dir', desc = 'Root do projeto' })
  vim.api.nvim_create_user_command('GrandoJSession', function(cmd)
    local sub = cmd.fargs[1] or 'save'
    if sub == 'save' or sub == 'restore' then
      run('grandoj.session.' .. sub)
    else
      vim.api.nvim_echo({ { 'Uso: :GrandoJSession [save|restore]', 'ErrorMsg' } }, true, {})
    end
  end, {
    nargs = '?',
    complete = function()
      return { 'save', 'restore' }
    end,
    desc = 'Sessão do projeto (save|restore)',
  })
  vim.api.nvim_create_user_command('GrandoJSplash', function()
    run('grandoj.splash.show')
  end, { desc = 'Tela de abertura do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJTasks', function(cmd)
    local sub = cmd.fargs[1] or 'panel'
    local ui_tasks = require('grandoj.ui.tasks')
    if sub == 'panel' or sub == 'list' then
      run('grandoj.tasks.panel')
    elseif sub == 'run' then
      local name = table.concat(vim.list_slice(cmd.fargs, 2), ' ')
      if name == '' then
        ui_tasks.run_main()
      else
        local task = require('grandoj.tasks').find(name)
        if task then
          ui_tasks.run_task(task)
        else
          vim.api.nvim_echo({ { 'tarefa não encontrada: ' .. name, 'ErrorMsg' } }, true, {})
        end
      end
    elseif sub == 'build' or sub == 'test' then
      ui_tasks.run_kind(sub)
    elseif sub == 'test-file' then
      ui_tasks.run_test_file()
    elseif sub == 'run-file' then
      ui_tasks.run_current_file()
    elseif sub == 'cancel' then
      run('grandoj.tasks.cancel')
    elseif sub == 'repeat' then
      ui_tasks.repeat_last()
    else
      vim.api.nvim_echo(
        { { 'Uso: :GrandoJTasks [panel|run [nome]|run-file|build|test|test-file|cancel|repeat]', 'ErrorMsg' } },
        true, {})
    end
  end, {
    nargs = '*',
    complete = function()
      return { 'panel', 'run', 'run-file', 'build', 'test', 'test-file', 'cancel', 'repeat' }
    end,
    desc = 'Tarefas, build e testes do projeto',
  })
  vim.api.nvim_create_user_command('GrandoJTerminal', function(cmd)
    local sub = cmd.fargs[1] or 'toggle'
    local terminal = require('grandoj.ui.terminal')
    if sub == 'toggle' then
      run('grandoj.terminal.toggle')
    elseif sub == 'new' then
      terminal.new_session(table.concat(vim.list_slice(cmd.fargs, 2), ' '))
    elseif sub == 'next' then
      terminal.cycle(1)
    elseif sub == 'prev' then
      terminal.cycle(-1)
    elseif sub == 'close' then
      terminal.close_session()
    elseif sub == 'rename' then
      terminal.rename(table.concat(vim.list_slice(cmd.fargs, 2), ' '))
    elseif sub == 'list' then
      local lines = {}
      for _, session in ipairs(terminal.list()) do
        lines[#lines + 1] = ('%s%s (%s, %s)'):format(
          session.current and '* ' or '  ', session.name, session.shell,
          session.running and 'rodando' or 'encerrado')
      end
      vim.api.nvim_echo({ { table.concat(lines, '\n') } }, true, {})
    else
      vim.api.nvim_echo(
        { { 'Uso: :GrandoJTerminal [toggle|new [nome]|next|prev|close|rename <nome>|list]', 'ErrorMsg' } },
        true, {})
    end
  end, {
    nargs = '*',
    complete = function()
      return { 'toggle', 'new', 'next', 'prev', 'close', 'rename', 'list' }
    end,
    desc = 'Terminal integrado (sessões nomeadas)',
  })
end

--- Abertura real do editor: `grandoj .` (diretório) abre o layout
--- IDE com o explorador nesse root, não listagem de diretório em
--- tela cheia; sem argumento, tela de abertura (ou mínima no Lite).
---@return boolean handled
function M.handle_startup()
  local layout = require('grandoj.ui.layout')
  local buf = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)
  if name ~= '' and vim.fn.isdirectory(name) == 1 then
    local root = vim.fn.fnamemodify(name, ':p'):gsub('/$', '')
    if root == '' then root = '/' end
    require('grandoj.ui.explorer').set_root(root)
    vim.cmd('enew')
    if vim.api.nvim_buf_is_valid(buf) and buf ~= vim.api.nvim_get_current_buf() then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
    layout.open_sidebar()
    layout.focus_editor()
    require('grandoj.ui.splash').maybe_show_dir()
    return true
  end
  if vim.fn.argc() == 0 then
    return require('grandoj.ui.splash').maybe_show()
  end
  return false
end

---@param config table configuração validada da GJ03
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
  _G.grandoj_tab_click = function(minwid)
    if vim.api.nvim_buf_is_valid(minwid) then
      layout.focus_editor()
      vim.api.nvim_win_set_buf(0, minwid)
    end
  end
  _G.grandoj_statusline = layout.statusline
  _G.grandoj_toolbar_click = layout.toolbar_click
  _G.grandoj_close_click = layout.close_click
  _G.grandoj_terminal_click = function(code)
    require('grandoj.ui.terminal').session_click(code)
  end
  _G.grandoj_bottom_click = layout.bottom_click
  _G.grandoj_breadcrumb_click = layout.breadcrumb_click
  require('grandoj.ui.mouse').install()
  -- intro do Neovim upstream nunca aparece (Lite incluso)
  vim.opt.shortmess:append('I')
  vim.opt.fillchars:append({ eob = ' ' })
  vim.o.showtabline = 2
  vim.o.tabline = '%!v:lua.grandoj_tabline()'
  vim.o.laststatus = 3
  vim.o.showmode = false
  vim.o.statusline = '%!v:lua.grandoj_statusline()'

  register_actions()
  create_commands(run)

  local group = vim.api.nvim_create_augroup('grandoj_ui', { clear = true })
  vim.api.nvim_create_autocmd('VimEnter', {
    group = group,
    desc = 'GrandoJ: diretório abre layout IDE; sem arquivo, abertura',
    callback = function()
      M.handle_startup()
    end,
  })
  vim.api.nvim_create_autocmd({ 'BufEnter', 'WinEnter', 'CursorMoved' }, {
    group = group,
    desc = 'GrandoJ: breadcrumbs acompanham arquivo e cursor',
    callback = function()
      layout.update_breadcrumbs()
    end,
  })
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
      require('grandoj.ui.theme').restore_terminal()
    end,
  })

  if not started then
    started = true
    if config.optional_features and config.layout_restore then
      local saved = layout.load_saved()
      if saved then
        vim.schedule(function()
          if not started then return end
          if not require('grandoj.core').state().config.layout_restore then
            return
          end
          if saved.theme == 'grandoj' or saved.theme == 'grandoj-light' then
            if config.theme ~= 'none' and vim.g.colors_name ~= saved.theme then
              vim.cmd('colorscheme ' .. saved.theme)
            end
          end
          -- Abertura limpa: só arquivos restauram. Painel
          -- inferior e IA nunca reabrem sozinhos ocupando a tela.
          layout.open_sidebar()
          layout.focus_editor()
          require('grandoj.ui.splash').maybe_show()
        end)
      else
        vim.schedule(function()
          if started then
            require('grandoj.ui.splash').maybe_show()
          end
        end)
      end
    end
  end
end

function M.teardown()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_ui')
  for _, cmd in ipairs({
    'GrandoJOpen', 'GrandoJHelp', 'GrandoJLayout', 'GrandoJSidebar', 'GrandoJBottom', 'GrandoJFullscreen',
    'GrandoJPalette', 'GrandoJTheme', 'GrandoJSplash',
    'GrandoJExplorer', 'GrandoJRoot', 'GrandoJSession', 'GrandoJSearch',
    'GrandoJTasks', 'GrandoJTerminal',
  }) do
    pcall(vim.api.nvim_del_user_command, cmd)
  end
  require('grandoj.ui.palette').close()
  require('grandoj.ui.search').teardown()
  require('grandoj.ui.layout').teardown()
  started = false
end

return M
