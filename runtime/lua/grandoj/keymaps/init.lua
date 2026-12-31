--- Perfis de keymap do GrandoJ: IntelliJ (padrão), Vim e híbrido
--- sobre o registro de ações, sem desativar a máquina modal.
local M = {}

local config_ref = nil

local function runner(id)
  local actions = require('grandoj.core.actions')
  local ok, err = actions.run(id, {
    optional_features = not config_ref or config_ref.optional_features,
  })
  if not ok then
    local action = actions.get(id)
    local msg = (action and action.unavailable) or tostring(err)
    if id:match('^grandoj%.ai%.') then
      require('grandoj.ui.layout').open_ai()
      require('grandoj.ui.ai').note(msg)
    else
      vim.api.nvim_echo({ { msg, 'WarningMsg' } }, true, {})
    end
  end
  return ok
end

---@param config table configuração validada
function M.setup(config)
  config_ref = config
  require('grandoj.keymaps.actions').register_all()
  local registry = require('grandoj.keymaps.registry')
  require('grandoj.keymaps.profiles').register_all()
  registry.set_runner(runner)
  -- JSON da tela de atalhos (dados privados) vale sobre a
  -- configuração e sobre o perfil ativo
  require('grandoj.keymaps.customize').apply_saved(config.keybindings)
  local ok, err = registry.apply(config.keymap or 'intellij')
  if not ok then
    vim.api.nvim_echo({ { tostring(err), 'ErrorMsg' } }, true, {})
  end
  -- Esc consistente: em painel volta ao editor; no terminal
  -- integrado sai do modo terminal sem fechar a sessão.
  vim.keymap.set('n', '<Esc>', function()
    local ft = vim.bo.filetype
    if ft:match('^grandoj%-') and ft ~= 'grandoj-splash'
        and ft ~= 'grandoj-ia' then
      require('grandoj.ui.layout').focus_editor()
    else
      vim.cmd('nohlsearch')
    end
  end, { silent = true, desc = 'GrandoJ: Esc volta ao editor' })
  if config.keymap ~= 'vim' then
    vim.keymap.set('t', '<Esc>', '<C-\\><C-n>',
      { silent = true, desc = 'GrandoJ: sair do modo terminal' })
  end
  vim.api.nvim_create_user_command('GrandoJKeymap', function(cmd)
    local arg = cmd.fargs[1]
    if arg == nil or arg == 'help' then
      require('grandoj.keymaps.help').open()
    elseif arg == 'intellij' or arg == 'vim' or arg == 'hybrid' then
      M.set_profile(arg)
      vim.api.nvim_echo({ { 'perfil de atalhos: ' .. arg } }, true, {})
    else
      vim.api.nvim_echo(
        { { 'Uso: :GrandoJKeymap [intellij|vim|hybrid|help]', 'ErrorMsg' } },
        true, {})
    end
  end, {
    nargs = '?',
    complete = function()
      return { 'intellij', 'vim', 'hybrid', 'help' }
    end,
    desc = 'Perfil de atalhos do GrandoJ (sem argumento abre a ajuda)',
  })
  vim.api.nvim_create_user_command('GrandoJKeybindings', function(cmd)
    local arg = cmd.fargs[1]
    if arg == 'reset' then
      if vim.fn.confirm('Voltar TODOS os atalhos ao padrão?',
          '&Resetar\n&Cancelar', 2) == 1 then
        local _, message =
          require('grandoj.keymaps.customize').reset_all()
        vim.api.nvim_echo({ { message } }, true, {})
      end
    else
      require('grandoj.keymaps.customize').open(
        arg and table.concat(cmd.fargs, ' ') or nil)
    end
  end, {
    nargs = '*',
    complete = function() return { 'reset' } end,
    desc = 'Atalhos configuráveis: buscar, trocar tecla, resetar',
  })
end

---@param name string intellij|vim|hybrid
---@return boolean ok, string|nil err
function M.set_profile(name)
  local registry = require('grandoj.keymaps.registry')
  local ok, err = registry.apply(name)
  if ok and config_ref then
    config_ref.keymap = name
  end
  return ok, err
end

function M.teardown()
  pcall(vim.keymap.del, 'n', '<Esc>')
  pcall(vim.keymap.del, 't', '<Esc>')
  pcall(vim.api.nvim_del_user_command, 'GrandoJKeymap')
  pcall(vim.api.nvim_del_user_command, 'GrandoJKeybindings')
  require('grandoj.keymaps.registry').teardown()
  config_ref = nil
end

return M
