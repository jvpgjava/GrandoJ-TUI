--- Perfis de keymap do GrandoJ: IntelliJ (padrao), Vim e hibrido
--- sobre o registro de acoes, sem desativar a maquina modal.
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
    vim.api.nvim_echo({ { msg, 'WarningMsg' } }, true, {})
  end
  return ok
end

---@param config table configuracao validada
function M.setup(config)
  config_ref = config
  require('grandoj.keymaps.actions').register_all()
  local registry = require('grandoj.keymaps.registry')
  require('grandoj.keymaps.profiles').register_all()
  registry.set_runner(runner)
  registry.set_overrides(config.keybindings)
  local ok, err = registry.apply(config.keymap or 'intellij')
  if not ok then
    vim.api.nvim_echo({ { tostring(err), 'ErrorMsg' } }, true, {})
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
  pcall(vim.api.nvim_del_user_command, 'GrandoJKeymap')
  require('grandoj.keymaps.registry').teardown()
  config_ref = nil
end

return M
