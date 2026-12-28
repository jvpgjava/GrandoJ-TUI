--- Registro de keymaps: perfil, sequencia, modo, prioridade e
--- alternativa, separado do registro de ações. O mêsmo ID de ação e
--- chamado por tecla, paleta, menu e teste. Mapeamento do usuário
--- nunca e sobrescrito: colisão vira conflito registrado e a tecla
--- do usuário permanece.
local M = {}

---@class grandoj.Binding
---@field action string id da ação registrada
---@field keys string[] sequencias principais (ex.: '<C-s>')
---@field fallback string[]|nil alternativas TUI (ex.: ',s' em normal)
---@field modes string[] modos do Neovim ('n', 'i', 'v', 'x', 't')
---@field priority integer|nil maior vence em duplicidade no perfil
---@field context string|nil contexto declarado (editor, terminal...)

local profiles = {} ---@type table<string, grandoj.Binding[]>
local applied = {} ---@type {mode: string, lhs: string, desc: string}[]
local conflicts = {} ---@type string[]
local current_profile = nil ---@type string|nil
local overrides = {} ---@type table<string, string|string[]|false>
local runner = nil ---@type function|nil

local DESC_PREFIX = 'GrandoJ: '

-- Defaults do runtime upstream que o perfil desloca e restaura ao
-- sair (i/v <C-s> e signature help do LSP): não são mapping do
-- usuário, mas também não podem sumir no perfil Vim.
local DISPLACEABLE = { ['i <C-s>'] = true, ['v <C-s>'] = true }

---@param name string
---@param bindings grandoj.Binding[]
function M.register_profile(name, bindings)
  profiles[name] = bindings
end

---@return string[]
function M.profile_names()
  local names = vim.tbl_keys(profiles)
  table.sort(names)
  return names
end

---@param name string
---@return grandoj.Binding[]|nil
function M.bindings(name)
  return profiles[name or current_profile]
end

---@return string|nil
function M.current()
  return current_profile
end

---@return string[]
function M.conflicts()
  return vim.deepcopy(conflicts)
end

---@return integer
function M.applied_count()
  return #applied
end

--- Define como uma ação e executada ao teclar (injetado pelo nucleo
--- para respeitar modo Lite e disponibilidade).
---@param fn function(id: string)
function M.set_runner(fn)
  runner = fn
end

--- Remapeamento do usuário sem editar arquivos internos:
--- bind('grandoj.editor.save', '<C-s>') troca as teclas da ação,
--- bind(id, false) remove os atalhos dela no perfil ativo.
---@param action string
---@param keys string|string[]|false
function M.bind(action, keys)
  overrides[action] = keys
  if current_profile then
    M.apply(current_profile)
  end
end

---@param table_overrides table<string, string|string[]|false>|nil
function M.set_overrides(table_overrides)
  overrides = {}
  if type(table_overrides) == 'table' then
    for action, keys in pairs(table_overrides) do
      if type(action) == 'string' and (keys == false or type(keys) == 'string' or type(keys) == 'table') then
        overrides[action] = keys
      else
        conflicts[#conflicts + 1] = ('remapeamento inválido ignorado: %s'):format(tostring(action))
      end
    end
  end
end

local function remove_applied()
  for _, map in ipairs(applied) do
    local existing = vim.fn.maparg(map.lhs, map.mode, false, true)
    if existing and existing.desc == map.desc then
      pcall(vim.keymap.del, map.mode, map.lhs)
      if map.restore then
        local rhs = map.restore.callback or map.restore.rhs
        if rhs then
          vim.keymap.set(map.mode, map.lhs, rhs, {
            desc = map.restore.desc,
            expr = map.restore.expr == 1,
            silent = map.restore.silent == 1,
            noremap = map.restore.noremap == 1,
          })
        end
      elseif DISPLACEABLE[map.mode .. ' ' .. map.lhs] then
        vim.keymap.set(map.mode, map.lhs, function()
          vim.lsp.buf.signature_help()
        end, { desc = 'vim.lsp.buf.signature_help()' })
      end
    end
  end
  applied = {}
end

--- Tecla válida: texto não vazio, sem controle cru (notação
--- <C-s> é o caminho). Entrada hostil vira conflito, nunca crash.
local function valid_lhs(lhs)
  return type(lhs) == 'string' and lhs ~= '' and #lhs <= 64
    and not lhs:find('[%z\1-\31\127]')
end

local function expand(binding)
  local override = overrides[binding.action]
  if override == false then
    return {}
  end
  local keys = binding.keys or {}
  if override ~= nil then
    keys = type(override) == 'table' and override or { override }
    local out = {}
    for _, lhs in ipairs(keys) do
      if valid_lhs(lhs) then
        out[#out + 1] = { lhs = lhs, modes = binding.modes, fallback = false }
      else
        conflicts[#conflicts + 1] = ('tecla inválida ignorada para %s: %s')
          :format(binding.action, vim.inspect(lhs))
      end
    end
    return out
  end
  local out = {}
  for _, lhs in ipairs(keys) do
    out[#out + 1] = { lhs = lhs, modes = binding.modes, fallback = false }
  end
  -- Alternativas com vírgula só em modo normal: não interceptam
  -- digitação em Insert nem teclas do terminal integrado.
  for _, lhs in ipairs(binding.fallback or {}) do
    out[#out + 1] = { lhs = lhs, modes = { 'n' }, fallback = true }
  end
  return out
end

---@param name string perfil registrado
---@return boolean ok, string|nil err
function M.apply(name)
  local bindings = profiles[name]
  if not bindings then
    return false, 'perfil de keymap desconhecido: ' .. tostring(name)
  end
  remove_applied()
  conflicts = {}
  current_profile = name

  local sorted = vim.deepcopy(bindings)
  table.sort(sorted, function(a, b)
    return (a.priority or 0) > (b.priority or 0)
  end)

  local seen = {} ---@type table<string, string> modo+lhs -> ação
  for _, binding in ipairs(sorted) do
    local action = require('grandoj.core.actions').get(binding.action)
    local desc = DESC_PREFIX .. (action and action.description or binding.action)
    for _, entry in ipairs(expand(binding)) do
      for _, mode in ipairs(entry.modes) do
        local slot = mode .. ' ' .. entry.lhs
        if seen[slot] then
          conflicts[#conflicts + 1] = ('%s %s duplicado no perfil %s: %s mantido, %s ignorado'):format(
            mode, entry.lhs, name, seen[slot], binding.action)
        else
          local existing = vim.fn.maparg(entry.lhs, mode, false, true)
          local displace = existing and next(existing) ~= nil and DISPLACEABLE[slot]
            and existing.desc ~= desc
          if existing and next(existing) ~= nil and existing.desc ~= desc and not displace then
            conflicts[#conflicts + 1] = ('%s %s já é mapeamento do usuário; %s não aplicado'):format(
              mode, entry.lhs, binding.action)
            seen[slot] = binding.action
          else
            local action_id = binding.action
            local set_ok, set_err = pcall(vim.keymap.set, mode, entry.lhs, function()
              if runner then
                runner(action_id)
              end
            end, { silent = true, desc = desc, nowait = entry.lhs:sub(1, 1) == ',' })
            if not set_ok then
              conflicts[#conflicts + 1] = ('tecla recusada para %s (%s %s): %s')
                :format(binding.action, mode, entry.lhs, tostring(set_err))
              seen[slot] = binding.action
            else
              applied[#applied + 1] = {
                mode = mode, lhs = entry.lhs, desc = desc,
                restore = displace and existing or nil,
              }
              seen[slot] = binding.action
            end
          end
        end
      end
    end
  end
  vim.g.grandoj_keymap = name
  return true, nil
end

function M.teardown()
  remove_applied()
  conflicts = {}
  current_profile = nil
  overrides = {}
  runner = nil
  vim.g.grandoj_keymap = nil
end

return M
