--- Registro de acoes: ID estavel e a unica fonte para menus, paleta,
--- keymaps e testes chamarem o mesmo comportamento sem duplicacao.
local M = {}

---@class grandoj.Action
---@field id string
---@field description string
---@field callback function
---@field context string|nil
---@field capability string|nil
---@field enabled boolean|function|nil
---@field optional boolean|nil

local registry = {} ---@type table<string, grandoj.Action>
local order = {} ---@type string[]

---@param action grandoj.Action
---@return boolean ok, string|nil err
function M.register(action)
  if type(action) ~= 'table' then
    return false, 'acao deve ser uma tabela'
  end
  if type(action.id) ~= 'string' or not action.id:match('^[a-z][a-z0-9_%.%-]*$') then
    return false, 'id de acao invalido: ' .. vim.inspect(action.id)
  end
  if type(action.description) ~= 'string' or action.description == '' then
    return false, 'acao ' .. action.id .. ' sem descricao'
  end
  if type(action.callback) ~= 'function' then
    return false, 'acao ' .. action.id .. ' sem callback'
  end
  if registry[action.id] then
    return false, 'acao ja registrada: ' .. action.id
  end
  registry[action.id] = action
  order[#order + 1] = action.id
  return true, nil
end

---@param id string
---@return grandoj.Action|nil
function M.get(id)
  return registry[id]
end

---@param context string|nil
---@return grandoj.Action[]
function M.list(context)
  local actions = {}
  for _, id in ipairs(order) do
    local action = registry[id]
    if not context or action.context == context or action.context == nil then
      actions[#actions + 1] = action
    end
  end
  return actions
end

---@param action grandoj.Action
---@param optional_features boolean
---@return boolean
function M.is_enabled(action, optional_features)
  if action.optional and not optional_features then
    return false
  end
  if type(action.enabled) == 'function' then
    local ok, result = pcall(action.enabled)
    return ok and result == true
  end
  return action.enabled ~= false
end

---@param id string
---@param opts table|nil { optional_features?: boolean, args?: any }
---@return boolean ok, any result_or_err
function M.run(id, opts)
  opts = opts or {}
  local action = registry[id]
  if not action then
    return false, 'acao desconhecida: ' .. tostring(id)
  end
  if not M.is_enabled(action, opts.optional_features ~= false) then
    return false, 'acao indisponivel neste contexto: ' .. id
  end
  local ok, result = pcall(action.callback, opts.args)
  if not ok then
    return false, ('acao %s falhou: %s'):format(id, result)
  end
  return true, result
end

function M.clear()
  registry = {}
  order = {}
end

return M
