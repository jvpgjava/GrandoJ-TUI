--- Paleta flutuante de ações: lista o registro da GJ03, filtra por
--- texto e executa a ação escolhida, por teclado ou clique.
local M = {}

local state = { win = nil, buf = nil, items = {}, filter = '' }
local collect

local function close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
  state.win, state.buf, state.items, state.filter = nil, nil, {}, ''
end

local function render()
  if not (state.buf and vim.api.nvim_buf_is_valid(state.buf)) then
    return
  end
  local float = require('grandoj.ui.float')
  local width = state.win and vim.api.nvim_win_is_valid(state.win)
    and vim.api.nvim_win_get_width(state.win) or 72
  local lines = { state.filter ~= '' and ('Filtro: ' .. state.filter)
    or 'Digite para filtrar · clique ou Enter executa · [×] fecha' }
  if #state.items == 0 then
    lines[#lines + 1] = 'Nenhuma ação encontrada. Apague o filtro com Backspace.'
  end
  local registry = require('grandoj.keymaps.registry')
  local shortcuts = {}
  for _, binding in ipairs(registry.bindings(registry.current() or 'intellij') or {}) do
    if binding.keys and binding.keys[1] and not shortcuts[binding.action] then
      shortcuts[binding.action] = binding.keys[1]
        :gsub('<C%-S%-', 'Ctrl+Shift+'):gsub('<C%-A%-', 'Ctrl+Alt+')
        :gsub('<C%-', 'Ctrl+'):gsub('<A%-', 'Alt+')
        :gsub('<S%-', 'Shift+'):gsub('[<>]', ''):gsub('(%+%a)$', function(x) return x:upper() end)
    end
  end
  for _, action in ipairs(state.items) do
    local shortcut = shortcuts[action.id]
    lines[#lines + 1] = shortcut
      and ('%s  [%s]'):format(action.description, shortcut)
      or action.description
  end
  vim.bo[state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false,
    float.truncate_lines(require('grandoj.security').lines(lines), width))
  vim.bo[state.buf].modifiable = false
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    local w, height, row, col = float.geometry(width, #lines)
    vim.api.nvim_win_set_config(state.win, {
      relative = 'editor', width = w, height = height, row = row, col = col,
    })
    local cursor = vim.api.nvim_win_get_cursor(state.win)[1]
    if cursor > #lines then
      vim.api.nvim_win_set_cursor(state.win, { math.max(2, #lines), 0 })
    end
  end
end

local function set_filter(filter)
  state.filter = filter
  state.items = collect(filter)
  render()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_set_cursor(state.win, { 2, 0 })
  end
end

collect = function(filter)
  local actions = require('grandoj.core.actions')
  local optional = require('grandoj.core').state().config.optional_features
  local items = {}
  for _, action in ipairs(actions.list()) do
    if actions.is_enabled(action, optional) then
      local haystack = (action.id .. ' ' .. action.description):lower()
      if filter == '' or haystack:find(filter:lower(), 1, true) then
        items[#items + 1] = action
      end
    end
  end
  return items
end

local function selected()
  local line = vim.api.nvim_win_get_cursor(state.win)[1] - 1
  return state.items[line]
end

local function run_selected()
  local action = selected()
  close()
  if not action then
    return
  end
  local ok, err = require('grandoj.core.actions').run(action.id, {
    optional_features = require('grandoj.core').state().config.optional_features,
  })
  if not ok then
    require('grandoj.ui.layout').notify(tostring(err), vim.log.levels.WARN)
  end
end

function M.open()
  close()
  state.items = collect('')
  state.buf = vim.api.nvim_create_buf(false, true)
  vim.bo[state.buf].buftype = 'nofile'
  vim.bo[state.buf].bufhidden = 'wipe'
  vim.bo[state.buf].swapfile = false
  vim.bo[state.buf].filetype = 'grandoj-palette'
  local width, height, row, col = require('grandoj.ui.float')
    .geometry(math.min(72, math.max(40, vim.o.columns - 8)), #state.items + 1)
  state.win = vim.api.nvim_open_win(state.buf, true, {
    relative = 'editor',
    width = width,
    height = height,
    row = row,
    col = col,
    style = 'minimal',
    border = 'rounded',
  })
  require('grandoj.ui.float').attach_close(
    state.win, 'O que você quer fazer?')
  vim.wo[state.win].wrap = false
  vim.wo[state.win].cursorline = true
  vim.wo[state.win].winhighlight = 'Normal:NormalFloat,CursorLine:GrandoJPaletteSel'
  render()
  local opts = { buffer = state.buf, silent = true, nowait = true }
  vim.keymap.set('n', '<CR>', run_selected, opts)
  -- clique: roteador central em ui/mouse.lua (primeiro clique age)
  vim.keymap.set('n', '<Esc>', close, opts)
  -- Digitar filtra de verdade: cada tecla imprimível entra no
  -- filtro (o buffer é somente leitura; nada vaza nem dá E21).
  -- Setas navegam; Backspace apaga; Esc fecha.
  for ch in ('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'
      .. '0123456789 -_./'):gmatch('.') do
    if ch ~= '/' then
      vim.keymap.set('n', ch, function()
        set_filter(state.filter .. ch)
      end, opts)
    end
  end
  for _, ch in ipairs(vim.fn.split('áàâãéêíóôõúüçÁÀÂÃÉÊÍÓÔÕÚÜÇ', '\\zs')) do
    vim.keymap.set('n', ch, function()
      set_filter(state.filter .. ch)
    end, opts)
  end
  vim.keymap.set('n', '<BS>', function()
    set_filter(state.filter:sub(1, -2))
  end, opts)
  vim.keymap.set('n', '<C-u>', function() set_filter('') end, opts)
  vim.keymap.set('n', '/', function()
    vim.ui.input({ prompt = 'Filtrar ações: ', default = state.filter }, function(input)
      if input ~= nil then
        set_filter(input)
      end
    end)
  end, opts)
  vim.api.nvim_win_set_cursor(state.win, { 2, 0 })
  return state.win
end

---@param pos table getmousepos()
function M.click(pos)
  if state.win and pos.winid == state.win and pos.line == 1
      and (pos.column or 1) >= 38 then
    close()
    return
  end
  if state.win and pos.winid == state.win and pos.line > 0
      and vim.api.nvim_win_is_valid(state.win) then
    local last = vim.api.nvim_buf_line_count(state.buf)
    vim.api.nvim_win_set_cursor(state.win, { math.min(pos.line, last), 0 })
    run_selected()
  end
end

function M.close()
  close()
end

---@return table estado para testes/diagnóstico
function M.state()
  local ids = {}
  for _, action in ipairs(state.items) do
    ids[#ids + 1] = action.id
  end
  return { filter = state.filter, items = ids, win = state.win, buf = state.buf }
end

function M.is_open()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

return M
