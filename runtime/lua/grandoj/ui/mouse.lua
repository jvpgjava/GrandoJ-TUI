--- Roteador central de clique: o primeiro clique num painel,
--- faixa de ferramentas, paleta ou resultado de busca age de
--- verdade, sem exigir um clique só para focar a janela.
--- Sem isso, o handler global do explorador devolvia o clique
--- padrão e os handlers locais dos outros buffers nunca viam
--- o evento quando o foco estava no editor.
local M = {}

local installed = false

local routes = {
  ['grandoj-sidebar'] = function(pos)
    require('grandoj.ui.explorer').click(pos)
  end,
  ['grandoj-toolwindows'] = function(pos)
    require('grandoj.ui.layout').strip_click(pos)
  end,
  ['grandoj-palette'] = function(pos)
    require('grandoj.ui.palette').click(pos)
  end,
  ['grandoj-search-results'] = function(pos)
    require('grandoj.ui.search').click(pos)
  end,
  ['grandoj-tarefas'] = function(pos)
    require('grandoj.ui.tasks').click(pos)
  end,
  ['grandoj-git'] = function(pos)
    require('grandoj.ui.git').click(pos)
  end,
  ['grandoj-testes'] = function(pos)
    require('grandoj.ui.tests').click(pos)
  end,
  ['grandoj-java'] = function(pos)
    require('grandoj.ui.java').click(pos)
  end,
  ['grandoj-debug'] = function(pos)
    require('grandoj.ui.debug').click(pos)
  end,
  ['grandoj-ia'] = function(pos)
    require('grandoj.ui.ai').click(pos)
  end,
  ['grandoj-http'] = function(pos)
    require('grandoj.ui.http_panel').click(pos)
  end,
  ['grandoj-db'] = function(pos)
    require('grandoj.db').click(pos)
  end,
  ['grandoj-db-visual'] = function(pos)
    require('grandoj.db_visual').click(pos)
  end,
  ['grandoj-docker'] = function(pos)
    vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
  end,
  ['grandoj-github'] = function(pos)
    vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
  end,
  ['grandoj-problemas'] = function(pos)
    require('grandoj.ui.layout').problemas_click(pos)
  end,
  ['grandoj-splash'] = function(pos)
    require('grandoj.ui.splash').click(pos)
  end,
  ['grandoj-file-picker'] = function(pos)
    require('grandoj.ui.file_picker').click(pos)
  end,
  ['grandoj-help'] = function(pos)
    require('grandoj.keymaps.help').click(pos)
  end,
}

---@param pos table getmousepos()
---@return boolean handled
function M.dispatch(pos)
  if not pos or not pos.winid or pos.winid == 0 or pos.line == 0 then
    return false
  end
  if not vim.api.nvim_win_is_valid(pos.winid) then
    return false
  end
  local buf = vim.api.nvim_win_get_buf(pos.winid)
  local text = vim.api.nvim_buf_get_lines(
    buf, pos.line - 1, pos.line, false)[1] or ''
  local function hit(label)
    local first = text:find(label, 1, true)
    return first and (pos.column or 1) >= first
      and (pos.column or 1) < first + #label
  end
  if hit('[Abrir pasta]') then
    vim.schedule(function()
      require('grandoj.ui.splash').open_folder()
    end)
    return true
  end
  if hit('[Depurar]') then
    vim.schedule(function()
      require('grandoj.ui.debug').start_or_continue()
    end)
    return true
  end
  local route = routes[vim.bo[buf].filetype]
  if not route and vim.b[buf].grandoj_panel == 'git' then
    route = routes['grandoj-git']
  end
  if not route then
    -- Clique no editor já deixa digitar no perfil familiar;
    -- Vim continua modal sem interferência.
    local config = require('grandoj.core').state().config
    if config.keymap ~= 'vim' and vim.bo[buf].buftype == ''
        and vim.api.nvim_buf_get_name(buf) ~= '' then
      vim.schedule(function()
        if vim.api.nvim_win_is_valid(pos.winid) then
          vim.api.nvim_set_current_win(pos.winid)
          pcall(vim.api.nvim_win_set_cursor, pos.winid,
            { pos.line, math.max(0, (pos.column or 1) - 1) })
          vim.cmd('startinsert')
        end
      end)
      return true
    end
    return false
  end
  vim.schedule(function()
    route(pos)
  end)
  return true
end

function M.install()
  if installed then
    return
  end
  installed = true
  for _, mode in ipairs({ 'n', 'i' }) do
    vim.keymap.set(mode, '<LeftMouse>', function()
      if M.dispatch(vim.fn.getmousepos()) then
        return ''
      end
      return '<LeftMouse>'
    end, { expr = true, silent = true, desc = 'GrandoJ: clique' })
  end
end

function M.teardown()
  installed = false
  for _, mode in ipairs({ 'n', 'i' }) do
    pcall(vim.keymap.del, mode, '<LeftMouse>')
  end
end

return M
