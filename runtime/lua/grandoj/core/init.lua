--- Nucleo do GrandoJ: lifecycle idempotente, estado e acoes padrao.
--- Setup repetido nao duplica autocmds, comandos nem acoes.
local M = {}

local state = nil

local function default_actions()
  local actions = require('grandoj.core.actions')
  local trust = require('grandoj.workspace.trust')
  local function register(action)
    local ok, err = actions.register(action)
    if not ok and not err:match('ja registrada') then
      error(err)
    end
  end
  register({
    id = 'grandoj.health',
    description = 'Mostrar diagnostico do GrandoJ',
    callback = function()
      local lines = require('grandoj.health').report()
      vim.api.nvim_echo({ { table.concat(lines, '\n') } }, true, {})
      return lines
    end,
  })
  register({
    id = 'grandoj.actions',
    description = 'Listar acoes registradas',
    callback = function()
      local lines = {}
      for _, action in ipairs(actions.list()) do
        lines[#lines + 1] = ('%s - %s'):format(action.id, action.description)
      end
      vim.api.nvim_echo({ { table.concat(lines, '\n') } }, true, {})
      return lines
    end,
  })
  register({
    id = 'grandoj.trust.status',
    description = 'Mostrar confianca do workspace atual',
    context = 'workspace',
    callback = function(root)
      return trust.status(root or vim.fn.getcwd())
    end,
  })
  register({
    id = 'grandoj.trust.allow',
    description = 'Confiar no workspace atual',
    context = 'workspace',
    callback = function(root)
      return trust.allow(root or vim.fn.getcwd())
    end,
  })
  register({
    id = 'grandoj.trust.deny',
    description = 'Negar confianca ao workspace atual',
    context = 'workspace',
    callback = function(root)
      return trust.deny(root or vim.fn.getcwd())
    end,
  })
  register({
    id = 'grandoj.trust.revoke',
    description = 'Revogar decisao de confianca do workspace atual',
    context = 'workspace',
    callback = function(root)
      return trust.revoke(root or vim.fn.getcwd())
    end,
  })
end

local function create_commands()
  local actions = require('grandoj.core.actions')
  local function run(id, args)
    return actions.run(id, {
      optional_features = state.config.optional_features,
      args = args,
    })
  end
  vim.api.nvim_create_user_command('GrandoJHealth', function()
    run('grandoj.health')
  end, { desc = 'Diagnostico do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJActions', function()
    run('grandoj.actions')
  end, { desc = 'Listar acoes do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJTrust', function(cmd)
    local sub = cmd.fargs[1] or 'status'
    local root = cmd.fargs[2] or vim.fn.getcwd()
    local ids = {
      status = 'grandoj.trust.status',
      allow = 'grandoj.trust.allow',
      deny = 'grandoj.trust.deny',
      revoke = 'grandoj.trust.revoke',
    }
    if not ids[sub] then
      vim.api.nvim_echo(
        { { 'Uso: :GrandoJTrust [status|allow|deny|revoke] [caminho]', 'ErrorMsg' } },
        true,
        {}
      )
      return
    end
    local ok, result = run(ids[sub], root)
    local msg = ok and ('confianca (%s): %s'):format(sub, tostring(result))
      or ('confianca: ' .. tostring(result))
    vim.api.nvim_echo({ { msg } }, true, {})
  end, {
    nargs = '*',
    complete = function()
      return { 'status', 'allow', 'deny', 'revoke' }
    end,
    desc = 'Confianca do workspace',
  })
end

---@param opts table|nil configuracao do usuario (ver grandoj.config)
---@return table state
function M.setup(opts)
  local config_mod = require('grandoj.config')
  local errors = {}
  if opts == nil and state == nil then
    local file_opts, file_err = config_mod.load_user_file()
    opts = file_opts
    if file_err then
      errors[#errors + 1] = file_err
    end
  end
  local config, validate_errors = config_mod.validate(opts)
  vim.list_extend(errors, validate_errors)

  local first = state == nil
  state = { config = config, errors = errors, started = true }

  vim.g.grandoj_version = require('grandoj').version
  vim.g.grandoj_base = require('grandoj').base
  vim.g.grandoj_mode = config.mode

  default_actions()
  create_commands()

  local group = vim.api.nvim_create_augroup('grandoj_core', { clear = true })
  if config.optional_features then
    vim.api.nvim_create_autocmd('DirChanged', {
      group = group,
      desc = 'Atualizar estado de confianca do workspace',
      callback = function()
        state.cwd = vim.fn.getcwd()
        state.trust_status = require('grandoj.workspace.trust').status(state.cwd)
      end,
    })
  end
  state.cwd = vim.fn.getcwd()
  state.trust_status = require('grandoj.workspace.trust').status(state.cwd)
  state.first_setup = first
  require('grandoj.ui').setup(config)
  require('grandoj.keymaps').setup(config)
  return state
end

function M.teardown()
  require('grandoj.keymaps').teardown()
  require('grandoj.ui').teardown()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_core')
  for _, cmd in ipairs({ 'GrandoJHealth', 'GrandoJActions', 'GrandoJTrust' }) do
    pcall(vim.api.nvim_del_user_command, cmd)
  end
  require('grandoj.core.actions').clear()
  state = nil
end

---@return table
function M.state()
  if state == nil then
    return M.setup()
  end
  return state
end

return M
