--- Paleta flutuante de ações: lista o registro da GJ03, filtra por
--- texto e executa a ação escolhida, por teclado ou clique.
local M = {}

local state = { win = nil, buf = nil, items = {}, filter = '' }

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
  local lines = {}
  if state.filter ~= '' then
    lines[#lines + 1] = 'Filtro: ' .. state.filter
  end
  if #state.items == 0 then
    lines[#lines + 1] = 'Nenhuma ação encontrada.'
  end
  for _, action in ipairs(state.items) do
    lines[#lines + 1] = ('%s  %s'):format(action.id, action.description)
  end
  vim.bo[state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[state.buf].modifiable = false
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    local height = math.min(#lines + 2, math.max(3, vim.o.lines - 6))
    vim.api.nvim_win_set_height(state.win, height)
  end
end

local function collect(filter)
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
  local offset = state.filter ~= '' and 1 or 0
  local line = vim.api.nvim_win_get_cursor(state.win)[1] - offset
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
  local width = math.min(72, math.max(40, vim.o.columns - 8))
  local height = math.min(#state.items + 2, math.max(6, vim.o.lines - 6))
  state.win = vim.api.nvim_open_win(state.buf, true, {
    relative = 'editor',
    width = width,
    height = height,
    row = math.max(1, math.floor((vim.o.lines - height) / 3)),
    col = math.max(0, math.floor((vim.o.columns - width) / 2)),
    style = 'minimal',
    border = 'rounded',
    title = ' Ações do GrandoJ ',
    title_pos = 'center',
  })
  vim.wo[state.win].cursorline = true
  vim.wo[state.win].winhighlight = 'Normal:NormalFloat,CursorLine:GrandoJPaletteSel'
  render()
  local opts = { buffer = state.buf, silent = true, nowait = true }
  vim.keymap.set('n', '<CR>', run_selected, opts)
  vim.keymap.set('n', '<LeftMouse>', function()
    local pos = vim.fn.getmousepos()
    if pos.winid == state.win and pos.line > 0 then
      vim.api.nvim_win_set_cursor(state.win, { pos.line, 0 })
      run_selected()
    end
  end, opts)
  vim.keymap.set('n', '<Esc>', close, opts)
  vim.keymap.set('n', 'q', close, opts)
  vim.keymap.set('n', '/', function()
    vim.ui.input({ prompt = 'Filtrar ações: ', default = state.filter }, function(input)
      if input == nil then
        return
      end
      state.filter = input
      state.items = collect(input)
      render()
      if state.win and vim.api.nvim_win_is_valid(state.win) then
        vim.api.nvim_win_set_cursor(state.win, { state.filter ~= '' and 2 or 1, 0 })
      end
    end)
  end, opts)
  return state.win
end

function M.close()
  close()
end

function M.is_open()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

return M
