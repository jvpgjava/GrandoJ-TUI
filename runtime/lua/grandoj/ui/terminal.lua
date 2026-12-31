--- Terminal integrado: múltiplas sessões nomeadas sobre o terminal
--- nativo, cwd no root do projeto, shell do usuário e fechamento
--- com confirmação quando há processo rodando. Teclas do shell não
--- são interceptadas: só Alt+F12 alterna o painel.
local M = {}

local state = {
  sessions = {},
  current = nil,
  counter = 0,
  config = nil,
}

local function cfg()
  return state.config or require('grandoj.core').state().config
end

local function valid_buf(buf)
  return buf ~= nil and vim.api.nvim_buf_is_valid(buf)
end

---@return string shell detectado do usuário
function M.shell()
  local configured = cfg().terminal_shell
  if configured and configured ~= '' and vim.fn.executable(configured) == 1 then
    return configured
  end
  local env_shell = vim.fn.getenv('SHELL')
  if type(env_shell) == 'string' and env_shell ~= ''
      and vim.fn.executable(env_shell) == 1 then
    return env_shell
  end
  return 'sh'
end

---@param session table
---@return boolean processo do shell ainda rodando
function M.is_running(session)
  if not session or not session.job_id then
    return false
  end
  return vim.fn.jobwait({ session.job_id }, 0)[1] == -1
end

---@param name string|nil
---@param cwd string|nil padrão: root do projeto
---@return table session
function M.create(name, cwd)
  state.counter = state.counter + 1
  name = name and name ~= ''
      and require('grandoj.security').display(name)
    or ('terminal ' .. state.counter)
  cwd = cwd or require('grandoj.ui.explorer').root()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'hide'
  vim.bo[buf].swapfile = false
  local session = {
    id = state.counter,
    name = name,
    buf = buf,
    cwd = cwd,
    shell = M.shell(),
    exit_code = nil,
  }
  local job, term_buf
  vim.api.nvim_buf_call(buf, function()
    job = vim.fn.termopen({ session.shell }, {
      cwd = cwd,
      on_exit = function(_, code)
        session.exit_code = code
        vim.schedule(function()
          local layout = require('grandoj.ui.layout')
          if layout.state().bottom_panel == 'terminal' then
            layout.refresh_bottom()
          end
        end)
      end,
    })
    -- termopen pode trocar o buffer da janela pelo buffer do terminal
    term_buf = vim.api.nvim_get_current_buf()
  end)
  session.job_id = job
  if term_buf and term_buf ~= buf and valid_buf(term_buf) then
    local placeholder = buf
    session.buf = term_buf
    buf = term_buf
    pcall(vim.api.nvim_buf_delete, placeholder, { force = true })
    vim.bo[buf].bufhidden = 'hide'
    vim.bo[buf].swapfile = false
  end
  pcall(vim.api.nvim_buf_set_name, buf, 'grandoj://terminal/' .. name)
  local scrollback = cfg().terminal_scrollback or 10000
  pcall(function()
    vim.bo[buf].scrollback = scrollback
  end)
  state.sessions[#state.sessions + 1] = session
  state.current = session
  return session
end

---@return table|nil sessão atual (cria a primeira se não houver)
function M.ensure()
  if state.current and valid_buf(state.current.buf) then
    return state.current
  end
  for _, session in ipairs(state.sessions) do
    if valid_buf(session.buf) then
      state.current = session
      return session
    end
  end
  state.sessions = {}
  return M.create()
end

---@return integer buffer da sessão atual
function M.current_buf()
  return M.ensure().buf
end

---@return table[] sessões com estado
function M.list()
  local out = {}
  for _, session in ipairs(state.sessions) do
    if valid_buf(session.buf) then
      out[#out + 1] = {
        id = session.id,
        name = session.name,
        cwd = session.cwd,
        shell = session.shell,
        running = M.is_running(session),
        exit_code = session.exit_code,
        current = session == state.current,
      }
    end
  end
  return out
end

local function show(session)
  state.current = session
  local layout = require('grandoj.ui.layout')
  layout.open_bottom('terminal')
  return session
end

---@param name string|nil
---@return table session nova, já exibida no painel
function M.new_session(name)
  return show(M.create(name))
end

---@param direction integer 1 próxima, -1 anterior
---@return table|nil
function M.cycle(direction)
  local alive = {}
  for _, session in ipairs(state.sessions) do
    if valid_buf(session.buf) then
      alive[#alive + 1] = session
    end
  end
  if #alive == 0 then
    return show(M.create())
  end
  local index = 1
  for i, session in ipairs(alive) do
    if session == state.current then
      index = i
      break
    end
  end
  index = ((index - 1 + direction) % #alive) + 1
  return show(alive[index])
end

---@param name string
---@return boolean
function M.rename(name)
  local session = M.ensure()
  if not name or name == '' then
    return false
  end
  session.name = require('grandoj.security').display(name)
  pcall(vim.api.nvim_buf_set_name, session.buf, 'grandoj://terminal/' .. name)
  require('grandoj.ui.layout').refresh_bottom()
  return true
end

--- Fecha a sessão atual (ou a indicada). Com processo rodando,
--- pede confirmação; opts.confirm injeta a decisão (testes).
---@param opts table|nil { session?: table, confirm?: fun(msg): boolean, force?: boolean }
---@return boolean closed, string|nil err
function M.close_session(opts)
  opts = opts or {}
  local session = opts.session or state.current
  if not session then
    return false, 'nenhuma sessão de terminal'
  end
  if M.is_running(session) and not opts.force then
    local allowed
    if opts.confirm then
      allowed = opts.confirm(('Fechar "%s" com processo rodando?'):format(session.name)) == true
    else
      allowed = vim.fn.confirm(
        ('Fechar o terminal "%s" com processo rodando?'):format(session.name),
        '&Fechar\n&Cancelar', 2) == 1
    end
    if not allowed then
      return false, 'cancelado pelo usuário'
    end
  end
  if session.job_id then
    pcall(vim.fn.jobstop, session.job_id)
  end
  local remaining = {}
  for _, item in ipairs(state.sessions) do
    if item ~= session then
      remaining[#remaining + 1] = item
    end
  end
  state.sessions = remaining
  if valid_buf(session.buf) then
    pcall(vim.api.nvim_buf_delete, session.buf, { force = true })
  end
  if state.current == session then
    state.current = remaining[#remaining]
  end
  local layout = require('grandoj.ui.layout')
  if layout.state().bottom_panel == 'terminal' and layout.state().bottom_open then
    if state.current then
      layout.open_bottom('terminal')
    else
      layout.close_bottom()
    end
  end
  return true, nil
end

---@return string trecho da winbar com as sessões
function M.session_click(code)
  local close = code >= 960000
  local id = code - (close and 960000 or 950000)
  for _, session in ipairs(state.sessions) do
    if session.id == id then
      if close then
        M.close_session({ session = session })
      else
        show(session)
      end
      return true
    end
  end
  return false
end

function M.winbar()
  local parts = {}
  for _, session in ipairs(M.list()) do
    local label = session.name .. (session.running and '' or ' (encerrado)')
    local hl = session.current and '%#GrandoJPanelTitle#'
      or '%#GrandoJMuted#'
    parts[#parts + 1] = '%' .. (950000 + session.id)
      .. '@v:lua.grandoj_terminal_click@' .. hl .. ' '
      .. label:gsub('%%', '%%%%') .. ' %*%X'
      .. '%' .. (960000 + session.id)
      .. '@v:lua.grandoj_terminal_click@%#GrandoJTabClose#×%*%X'
  end
  return table.concat(parts, ' ')
end

---@return string|nil trecho da statusline
function M.statusline()
  local sessions = M.list()
  if #sessions == 0 then
    return nil
  end
  local current = state.current
  local running = 0
  for _, session in ipairs(sessions) do
    if session.running then
      running = running + 1
    end
  end
  return ('term:%s (%d/%d)'):format(
    current and current.name or '?', running, #sessions)
end

---@param config table
function M.setup(config)
  state.config = config
end

function M.teardown()
  for _, session in ipairs(state.sessions) do
    if session.job_id then
      pcall(vim.fn.jobstop, session.job_id)
    end
    if valid_buf(session.buf) then
      pcall(vim.api.nvim_buf_delete, session.buf, { force = true })
    end
  end
  state.sessions = {}
  state.current = nil
  state.counter = 0
end

return M
