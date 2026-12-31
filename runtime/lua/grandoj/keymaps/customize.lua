--- Atalhos configuráveis: tela com todas as ações do chat e da
--- IDE, busca digitando, troca capturando a tecla, conflito
--- avisado sem aplicar, reset por ação e geral. O remapeamento
--- persiste em JSON privado na pasta de dados e vale sobre o
--- perfil ativo (IntelliJ/Vim/híbrido) e sobre keybindings da
--- configuração; reset volta ao padrão do perfil/configuração.
local M = {}

local state = {
  buf = nil, win = nil, filter = '', selected = 1,
  rows = {}, line_map = {}, message = nil, config_overrides = {},
}

---@return string caminho do JSON privado de atalhos
function M.path()
  return vim.fn.stdpath('data') .. '/grandoj-keybindings.json'
end

---@return table<string, string|false> remapeamentos salvos
function M.load()
  local f = io.open(M.path(), 'r')
  if not f then return {} end
  local content = f:read('*a') or ''
  f:close()
  if #content > 65536 then return {} end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table'
      or type(data.bindings) ~= 'table' then
    return {}
  end
  local out = {}
  for action, keys in pairs(data.bindings) do
    if type(action) == 'string'
        and (keys == false or (type(keys) == 'string' and keys ~= ''
          and #keys <= 64 and not keys:find('[%z\1-\31\127]'))) then
      out[action] = keys
    end
  end
  return out
end

---@param bindings table<string, string|false>
---@return boolean gravou
function M.save(bindings)
  return require('grandoj.security').write_private(M.path(),
    vim.json.encode({ version = 1, bindings = bindings }) .. '\n')
end

--- Aplica na inicialização: configuração embaixo, JSON da tela
--- por cima. Guarda a configuração para o reset voltar a ela.
---@param config_overrides table|nil
function M.apply_saved(config_overrides)
  state.config_overrides = vim.deepcopy(config_overrides or {})
  local merged = vim.deepcopy(state.config_overrides)
  for action, keys in pairs(M.load()) do
    merged[action] = keys
  end
  require('grandoj.keymaps.registry').set_overrides(merged)
  return merged
end

---@return table[] linhas { id, description, keys, custom, group }
function M.rows()
  local registry = require('grandoj.keymaps.registry')
  local rows = {}
  for _, action in ipairs(require('grandoj.core.actions').list()) do
    local keys, custom = registry.effective_keys(action.id)
    rows[#rows + 1] = {
      id = action.id, description = action.description,
      keys = keys, custom = custom,
      group = action.id:match('^grandoj%.ai%.') and 'Chat IA' or 'IDE',
    }
  end
  table.sort(rows, function(a, b)
    if a.group ~= b.group then return a.group < b.group end
    return a.description < b.description
  end)
  return rows
end

local function visible_rows()
  local needle = state.filter:lower()
  local out = {}
  for _, row in ipairs(M.rows()) do
    local haystack = (row.description .. ' ' .. row.id .. ' '
      .. table.concat(row.keys, ' ')):lower()
    if needle == '' or haystack:find(needle, 1, true) then
      out[#out + 1] = row
    end
  end
  return out
end

local function render()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return
  end
  local registry = require('grandoj.keymaps.registry')
  state.rows = visible_rows()
  state.selected = math.min(math.max(1, state.selected),
    math.max(1, #state.rows))
  local lines = {
    ('Atalhos configuráveis · perfil %s · remapeamento vale '
      .. 'sobre o perfil'):format(registry.current() or '?'),
    ('Busca: %s%s'):format(state.filter,
      state.filter == '' and ' (digite para buscar ação/tecla)' or ''),
    '↑↓ escolhe · Enter troca a tecla (aperte a nova) · '
      .. 'Ctrl+R padrão da ação · [Reset geral] · Esc fecha',
    state.message or '',
    '',
  }
  state.line_map = {}
  local group = nil
  local first = math.max(1, math.min(state.selected - 8,
    math.max(1, #state.rows - 17)))
  local last = math.min(#state.rows, first + 17)
  for i = first, last do
    local row = state.rows[i]
    if row.group ~= group then
      group = row.group
      lines[#lines + 1] = '— ' .. group .. ' —'
    end
    local keys = #row.keys > 0 and table.concat(row.keys, ' ')
      or '(sem tecla)'
    lines[#lines + 1] = ('%s %-16s %s%s'):format(
      i == state.selected and '›' or ' ', keys, row.description,
      row.custom and '  [personalizado]' or '')
    state.line_map[#lines] = i
  end
  if #state.rows == 0 then
    lines[#lines + 1] = 'nenhuma ação casa com a busca'
  else
    lines[#lines + 1] = ('%d ação(ões) · salvo em %s'):format(
      #state.rows, M.path())
  end
  vim.bo[state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[state.buf].modifiable = false
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    local cfg = vim.api.nvim_win_get_config(state.win)
    local room = math.max(3, vim.o.lines - (cfg.row or 0) - 7)
    pcall(vim.api.nvim_win_set_config, state.win, {
      height = math.min(#lines, room) })
    for line, index in pairs(state.line_map) do
      if index == state.selected then
        pcall(vim.api.nvim_win_set_cursor, state.win, { line, 0 })
      end
    end
  end
end

local function note(message)
  state.message = message
  render()
end

---@param text string
function M.set_filter(text)
  state.filter = text or ''
  state.selected = 1
  render()
end

---@param delta integer
function M.move(delta)
  state.selected = math.min(math.max(1, #state.rows),
    math.max(1, state.selected + delta))
  render()
end

---@return table|nil linha selecionada
function M.selected_row()
  return state.rows[state.selected]
end

--- Troca a tecla de uma ação. Conflito é avisado e nada muda:
--- nunca aplica por cima de outra ação nem de mapeamento seu.
---@param action string
---@param lhs string tecla em notação <C-x>
---@return boolean ok, string message
function M.rebind(action, lhs)
  local registry = require('grandoj.keymaps.registry')
  if type(lhs) ~= 'string' or lhs == '' or #lhs > 64
      or lhs:find('[%z\1-\31\127]') then
    return false, 'tecla inválida: ' .. vim.inspect(lhs)
  end
  local conflict = registry.conflict_for(action, lhs)
  if conflict then
    local message = 'conflito, nada foi aplicado: ' .. conflict
      .. '. Escolha outra tecla ou resete a ação dona dela.'
    note(message)
    return false, message
  end
  local saved = M.load()
  saved[action] = lhs
  if not M.save(saved) then
    local message = 'não consegui gravar ' .. M.path()
    note(message)
    return false, message
  end
  registry.bind(action, lhs)
  local message = ('%s agora é %s (salvo; vale sobre o perfil %s)')
    :format(action, lhs, registry.current() or '?')
  note(message)
  return true, message
end

--- Volta uma ação ao padrão do perfil/configuração.
---@param action string
---@return boolean, string
function M.reset(action)
  local saved = M.load()
  saved[action] = nil
  M.save(saved)
  require('grandoj.keymaps.registry').bind(action,
    state.config_overrides[action])
  local message = action .. ' voltou ao padrão do perfil'
  note(message)
  return true, message
end

--- Apaga todo remapeamento salvo na tela.
---@return boolean, string
function M.reset_all()
  M.save({})
  local registry = require('grandoj.keymaps.registry')
  registry.set_overrides(state.config_overrides)
  if registry.current() then registry.apply(registry.current()) end
  local message = 'todos os atalhos voltaram ao padrão do perfil'
  note(message)
  return true, message
end

--- Captura a próxima tecla apertada (com modificadores) e
--- converte para notação <C-x>/<A-7>/<F5>. Esc cancela.
---@return string|nil lhs
function M.capture_key()
  vim.api.nvim_echo({ { 'Aperte a nova tecla (Esc cancela)…',
    'GrandoJChatAssistantLabel' } }, false, {})
  local ok, raw = pcall(vim.fn.getcharstr)
  if not ok or not raw or raw == '' or raw == '\27' then
    return nil
  end
  local lhs = vim.fn.keytrans(raw):gsub('<M%-', '<A-')
  -- normaliza ordem/caixa: <A-C-K> vira <C-A-k>, como nos perfis
  local inner = lhs:match('^<(.+)>$')
  if inner and inner:find('-', 1, true) then
    local parts = vim.split(inner, '-', { plain = true })
    local key = table.remove(parts)
    local order = { C = 1, A = 2, S = 3, D = 4 }
    table.sort(parts, function(a, b)
      return (order[a] or 9) < (order[b] or 9)
    end)
    local has = {}
    for _, mod in ipairs(parts) do has[mod] = true end
    if has.C and not has.S and #key == 1 then
      key = key:lower()
    end
    lhs = '<' .. table.concat(parts, '-') .. '-' .. key .. '>'
  end
  return lhs
end

function M.rebind_selected()
  local row = M.selected_row()
  if not row then return false end
  local lhs = M.capture_key()
  if not lhs then
    note('troca cancelada; nada mudou')
    return false
  end
  local ok = M.rebind(row.id, lhs)
  return ok
end

function M.close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
  state.win, state.buf = nil, nil
end

---@param pos table getmousepos()
function M.click(pos)
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return false
  end
  local line, col = pos.line or 0, pos.column or 1
  local text = vim.api.nvim_buf_get_lines(
    state.buf, line - 1, line, false)[1] or ''
  local s = text:find('[Reset geral]', 1, true)
  if s and col >= s and col < s + #'[Reset geral]' then
    if vim.fn.confirm('Voltar TODOS os atalhos ao padrão?',
        '&Resetar\n&Cancelar', 2) == 1 then
      M.reset_all()
    end
    return true
  end
  if state.line_map[line] then
    state.selected = state.line_map[line]
    render()
    return true
  end
  return false
end

---@param filter string|nil busca inicial
---@return integer buf
function M.open(filter)
  state.filter = filter or ''
  state.selected = 1
  state.message = nil
  local win, buf = require('grandoj.ui.float')
    .open('Atalhos GrandoJ', { '…' })
  state.win, state.buf = win, buf
  vim.bo[buf].filetype = 'grandoj-keybindings'
  local opts = { buffer = buf, silent = true, nowait = true }
  local function map(key, fn, desc)
    vim.keymap.set('n', key, fn,
      vim.tbl_extend('force', opts, { desc = desc }))
  end
  map('<Down>', function() M.move(1) end, 'GrandoJ atalhos: próxima')
  map('<Up>', function() M.move(-1) end, 'GrandoJ atalhos: anterior')
  map('<C-n>', function() M.move(1) end, 'GrandoJ atalhos: próxima')
  map('<C-p>', function() M.move(-1) end, 'GrandoJ atalhos: anterior')
  map('<CR>', M.rebind_selected,
    'GrandoJ atalhos: trocar tecla da ação')
  map('<C-r>', function()
    local row = M.selected_row()
    if row then M.reset(row.id) end
  end, 'GrandoJ atalhos: padrão da ação')
  map('<BS>', function()
    M.set_filter(state.filter:sub(1, -2))
  end, 'GrandoJ atalhos: apagar busca')
  map('<Esc>', function()
    if state.filter ~= '' then M.set_filter('') else M.close() end
  end, 'GrandoJ atalhos: limpar busca / fechar')
  vim.keymap.set('n', '<LeftMouse>', function()
    M.click(vim.fn.getmousepos())
  end, vim.tbl_extend('force', opts,
    { desc = 'GrandoJ atalhos: clique seleciona' }))
  for ch in ('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'
      .. '0123456789-_ '):gmatch('.') do
    map(ch, function() M.set_filter(state.filter .. ch) end,
      'GrandoJ atalhos: buscar digitando')
  end
  render()
  return buf
end

function M.state()
  return {
    open = state.buf ~= nil
      and vim.api.nvim_buf_is_valid(state.buf),
    buf = state.buf, win = state.win, filter = state.filter,
    selected = state.selected, rows = state.rows,
    message = state.message, path = M.path(),
    lines = state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and vim.api.nvim_buf_get_lines(state.buf, 0, -1, false) or {},
  }
end

return M
