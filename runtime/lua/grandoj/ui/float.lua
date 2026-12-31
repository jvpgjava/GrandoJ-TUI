--- Geometria de janelas flutuantes do GrandoJ: nenhum float cobre
--- a statusline/linha de comando, nenhuma linha quebra a borda
--- (wrap desligado e texto truncado na largura útil).
local M = {}
local close_wins = {}
local next_close_code = 940100

function M.close_click(code)
  local win = close_wins[code]
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_win_close(win, true)
  end
  close_wins[code] = nil
end

---@param text string
---@param width integer largura útil em células
---@return string
function M.truncate(text, width)
  if width < 1 then
    return ''
  end
  if vim.fn.strdisplaywidth(text) <= width then
    return text
  end
  local out = ''
  for _, ch in ipairs(vim.fn.split(text, '\\zs')) do
    if vim.fn.strdisplaywidth(out .. ch) > width - 1 then
      break
    end
    out = out .. ch
  end
  return out .. '…'
end

---@param lines string[]
---@param width integer
---@return string[]
function M.truncate_lines(lines, width)
  local out = {}
  for _, line in ipairs(lines) do
    out[#out + 1] = M.truncate(line, width)
  end
  return out
end

--- Limita largura/altura/posição ao editor sem cobrir tabline,
--- statusline nem linha de comando (borda conta 2 células).
---@param width integer desejada
---@param height integer desejada
---@param row integer|nil desejada (nil: centraliza)
---@param col integer|nil desejada (nil: centraliza)
---@return integer width, integer height, integer row, integer col
function M.geometry(width, height, row, col)
  local max_width = math.max(10, vim.o.columns - 2)
  local max_height = math.max(3, vim.o.lines - 5)
  width = math.max(10, math.min(width, max_width))
  height = math.max(1, math.min(height, max_height))
  if col == nil then
    col = math.floor((vim.o.columns - width - 2) / 2)
  end
  if row == nil then
    row = math.floor((vim.o.lines - height - 2) / 3)
  end
  col = math.max(0, math.min(col, vim.o.columns - width - 2))
  -- fundo da borda acima da statusline: row+height+2 <= lines-2
  row = math.max(0, math.min(row, vim.o.lines - height - 4))
  return width, height, row, col
end

function M.attach_close(win, title)
  next_close_code = next_close_code + 1
  close_wins[next_close_code] = win
  _G.grandoj_float_close_click = M.close_click
  vim.wo[win].winbar = '%#GrandoJPanelTitle# ' .. M.truncate(title, 40)
    .. ' %*%=%' .. next_close_code
    .. '@v:lua.grandoj_float_close_click@%#GrandoJTabClose# [×] %*%X'
  return next_close_code
end

--- Abre float rolável com linhas truncadas e wrap desligado.
---@param title string
---@param lines string[]
---@return integer win, integer buf
function M.open(title, lines)
  lines = require('grandoj.security').lines(lines)
  local width = math.min(100, math.max(20, vim.o.columns - 4))
  local height = math.max(3, math.min(#lines, vim.o.lines - 6))
  width, height = M.geometry(width, height)
  local _, _, row, col = M.geometry(width, height)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, M.truncate_lines(lines, width))
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor', width = width, height = height,
    row = row, col = col,
    style = 'minimal', border = 'rounded',
  })
  M.attach_close(win, title)
  vim.wo[win].wrap = false
  vim.wo[win].cursorline = true
  vim.wo[win].winhighlight = 'Normal:NormalFloat,CursorLine:GrandoJPaletteSel'
  for _, key in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', key, '<cmd>close<CR>', { buffer = buf, silent = true })
  end
  return win, buf
end

return M
