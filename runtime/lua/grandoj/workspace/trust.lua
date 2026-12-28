--- Confiança de workspace: default deny para código do projeto.
--- A decisão persistida e a do mecanismo upstream (vim.secure.trust,
--- banco em stdpath('state')/trust), sempre pelo root canônico:
--- symlink ou alias não contorna a decisão.
local M = {}

---@param root string
---@return string|nil canonical, string|nil err
function M.canonical(root)
  if type(root) ~= 'string' or root == '' then
    return nil, 'root inválido'
  end
  local real = vim.uv.fs_realpath(vim.fs.normalize(root))
  if not real then
    return nil, 'caminho não existe: ' .. root
  end
  if real:find('%c') then
    return nil, 'caminho contém caractere de controle'
  end
  return vim.fs.normalize(real), nil
end

local function read_db()
  local db = {}
  local f = io.open(vim.fn.stdpath('state') .. '/trust', 'r')
  if not f then
    return db
  end
  local contents = f:read('*a')
  f:close()
  if contents then
    for line in vim.gsplit(contents, '\n') do
      local hash, path = line:match('^(%S+) (.+)$')
      if hash and path then
        db[path] = hash
      end
    end
  end
  return db
end

---@param root string
---@return 'trusted'|'denied'|'untrusted'|'invalid', string|nil canonical_or_err
function M.status(root)
  local canonical, err = M.canonical(root)
  if not canonical then
    return 'invalid', err
  end
  local entry = read_db()[canonical]
  if entry == 'directory' then
    return 'trusted', canonical
  elseif entry == '!' then
    return 'denied', canonical
  end
  return 'untrusted', canonical
end

---@param root string
---@return boolean
---@param status string
---@return string rótulo em português para a interface
function M.status_label(status)
  return ({ trusted = 'confiável', denied = 'confiança negada',
    untrusted = 'não confiável', invalid = 'caminho inválido' })[status]
    or tostring(status)
end

function M.is_trusted(root)
  return M.status(root) == 'trusted'
end

local function decide(root, action)
  local canonical, err = M.canonical(root)
  if not canonical then
    return false, err
  end
  vim.fn.mkdir(vim.fn.stdpath('state'), 'p')
  local ok, msg = vim.secure.trust({ action = action, path = canonical })
  return ok, msg
end

function M.allow(root)
  return decide(root, 'allow')
end

function M.deny(root)
  return decide(root, 'deny')
end

function M.revoke(root)
  return decide(root, 'remove')
end

--- Executa fn somente se o workspace for confiável. Sem prompt:
--- quem chama decide como pedir confirmação ao usuário.
---@param root string
---@param fn function
---@return boolean ok, any result_or_err
function M.guard(root, fn)
  local status, canonical = M.status(root)
  if status ~= 'trusted' then
    return false,
      ('workspace %s: %s'):format(M.status_label(status), tostring(canonical))
  end
  local ok, result = pcall(fn, canonical)
  if not ok then
    return false, result
  end
  return true, result
end

--- Pede confirmação explícita e, se aprovada, persiste e executa.
---@param root string
---@param fn function
---@param what string descrição do que será executado
---@return boolean ok, any result_or_err
function M.confirm_and_run(root, fn, what)
  local status, canonical = M.status(root)
  if status == 'trusted' then
    return M.guard(root, fn)
  end
  if status == 'invalid' then
    return false, canonical
  end
  local display = require('grandoj.security').display
  local choice = vim.fn.confirm(
    ('Workspace não confiável:\n%s\n\nExecutar %s?')
      :format(display(canonical), display(what)),
    '&Confiar e executar\n&Não confiar',
    2
  )
  if choice ~= 1 then
    return false, 'cancelado pelo usuário'
  end
  local ok, msg = M.allow(canonical)
  if not ok then
    return false, msg
  end
  return M.guard(canonical, fn)
end

return M
