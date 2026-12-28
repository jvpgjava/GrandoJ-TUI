--- Tela de abertura do GrandoJ: identidade GJ_ em arte de terminal,
--- versão, ações principais e recentes reais. Só sem arquivo aberto.
local M = {}

local logo = {
  ' ██████╗      ██╗  ',
  '██╔════╝      ██║  ',
  '██║  ███╗     ██║  ',
  '██║   ██║██   ██║  ',
  '╚██████╔╝╚█████╔╝▄ ',
  ' ╚═════╝  ╚════╝ ▀ ',
}

local logo_ascii = {
  '  ____      _  ',
  ' / ___|    | | ',
  '| |  _  _  | | ',
  '| |_| || |_| | ',
  ' \\____| \\___/ _',
  '               ',
}

local function center(text, width)
  local w = vim.fn.strdisplaywidth(text)
  if w >= width then
    return text
  end
  return string.rep(' ', math.floor((width - w) / 2)) .. text
end

---@param width integer
---@return string[] lines, table[] marks {line, group}
function M.lines(width)
  local config = require('grandoj.core').state().config
  local art = config.icons == 'ascii' and logo_ascii or logo
  local lines, marks = {}, {}
  local function add(text, group)
    lines[#lines + 1] = center(text, width)
    if group then
      marks[#marks + 1] = { line = #lines - 1, group = group }
    end
  end
  add('')
  for _, row in ipairs(art) do
    add(row, 'GrandoJSplashLogo')
  end
  add('')
  add('GrandoJ TUI', 'GrandoJSplashTitle')
  add('Your terminal. Your IDE.', 'GrandoJAccent')
  add(('versão %s - base %s'):format(require('grandoj').version, require('grandoj').base),
    'GrandoJSplashMuted')
  add('')
  add('Paleta de ações .... :GrandoJPalette', 'GrandoJSplashMuted')
  add('Layout IDE ......... :GrandoJLayout', 'GrandoJSplashMuted')
  add('Projeto ............ :GrandoJSidebar', 'GrandoJSplashMuted')
  add('Diagnóstico ........ :GrandoJHealth', 'GrandoJSplashMuted')
  add('Novo arquivo ....... e', 'GrandoJSplashMuted')
  local recents = {}
  local seen = {}
  local project_files = require('grandoj.workspace.project').recents()
  for _, file in ipairs(vim.list_extend(project_files, vim.v.oldfiles or {})) do
    if type(file) == 'string' and vim.fn.filereadable(file) == 1 and not seen[file] then
      seen[file] = true
      recents[#recents + 1] = file
      if #recents >= 5 then
        break
      end
    end
  end
  if #recents > 0 then
    add('')
    add('Recentes:', 'GrandoJSplashTitle')
    for _, file in ipairs(recents) do
      add(vim.fn.fnamemodify(file, ':~'), 'GrandoJSplashMuted')
    end
  end
  return lines, marks
end

---@return boolean shown
function M.show()
  local buf = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)
  if name ~= '' or vim.bo[buf].modified or vim.bo[buf].buftype ~= '' then
    return false
  end
  local width = vim.api.nvim_win_get_width(0)
  local lines, marks = M.lines(width)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'grandoj-splash'
  lines = require('grandoj.security').lines(lines)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local ns = vim.api.nvim_create_namespace('grandoj_splash')
  for _, mark in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(buf, ns, mark.line, 0, {
      end_col = #lines[mark.line + 1],
      hl_group = mark.group,
      priority = 200,
    })
  end
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.signcolumn = 'no'
  vim.wo.cursorline = false
  local function dismiss(cmd)
    return function()
      vim.cmd('enew')
      if cmd then
        vim.cmd(cmd)
      end
    end
  end
  local opts = { buffer = buf, silent = true, nowait = true }
  vim.keymap.set('n', 'e', dismiss(), opts)
  vim.keymap.set('n', 'i', dismiss('startinsert'), opts)
  vim.keymap.set('n', 'q', dismiss(), opts)
  vim.keymap.set('n', '<CR>', function()
    require('grandoj.ui.palette').open()
  end, opts)
  return true
end

--- Tela mínima com identidade para quando a abertura completa
--- está desligada (Lite): nunca o intro do Neovim upstream.
---@return boolean shown
function M.show_minimal()
  local buf = vim.api.nvim_get_current_buf()
  if vim.api.nvim_buf_get_name(buf) ~= '' or vim.bo[buf].modified
      or vim.bo[buf].buftype ~= '' then
    return false
  end
  local width = vim.api.nvim_win_get_width(0)
  local lines = {
    '', center('GJ_', width), center('GrandoJ TUI', width),
    center(('versão %s - base %s'):format(
      require('grandoj').version, require('grandoj').base), width),
    '', center('Paleta de ações: :GrandoJPalette', width),
    center('Diagnóstico: :GrandoJHealth', width),
  }
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'grandoj-splash'
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[buf].modifiable = false
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.signcolumn = 'no'
  vim.wo.cursorline = false
  local opts = { buffer = buf, silent = true, nowait = true }
  vim.keymap.set('n', 'e', function() vim.cmd('enew') end, opts)
  vim.keymap.set('n', 'i', function()
    vim.cmd('enew')
    vim.cmd('startinsert')
  end, opts)
  vim.keymap.set('n', 'q', function() vim.cmd('enew') end, opts)
  return true
end

--- Abertura no editor vazio ao abrir um diretório como projeto.
function M.maybe_show_dir()
  local config = require('grandoj.core').state().config
  if not config.splash or not config.optional_features then
    return M.show_minimal()
  end
  return M.show()
end

--- Mostra a abertura apenas quando o editor abre sem arquivo;
--- sem splash (Lite), a tela mínima com identidade.
function M.maybe_show()
  local config = require('grandoj.core').state().config
  if vim.fn.argc() > 0 then
    return false
  end
  if not config.splash or not config.optional_features then
    return M.show_minimal()
  end
  return M.show()
end

return M
