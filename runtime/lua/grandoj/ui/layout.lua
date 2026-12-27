--- Layout IDE do GrandoJ: sidebar de projeto, painel inferior,
--- tabline de buffers e statusline, tudo em buffers/janelas nativos.
--- O explorador completo e da GJ06; aqui a árvore e simples e honesta.
local M = {}

local state = {
  sidebar_win = nil,
  sidebar_buf = nil,
  bottom_win = nil,
  bottom_panel = nil,
  bottom_bufs = {},
  editor_win = nil,
  expanded = {},
}

local function config()
  return require('grandoj.core').state().config
end

local function icons()
  if config().icons == 'ascii' then
    return { dir_open = '- ', dir_closed = '+ ', file = '  ', branch = '' }
  end
  return { dir_open = '▾ ', dir_closed = '▸ ', file = '  ', branch = 'git ' }
end

local function valid_win(win)
  return win ~= nil and vim.api.nvim_win_is_valid(win)
end

local function valid_buf(buf)
  return buf ~= nil and vim.api.nvim_buf_is_valid(buf)
end

local function truncate(text, width)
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

--- Notificação discreta, sem roubar foco.
---@param msg string
---@param level integer|nil
function M.notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'GrandoJ' })
end

-- Persistencia do layout: somente dados, nunca script de sessao.
local function layout_path()
  return vim.fn.stdpath('state') .. '/grandoj-layout.json'
end

function M.save()
  if not config().layout_restore then
    return
  end
  local data = {
    sidebar_open = valid_win(state.sidebar_win),
    sidebar_width = valid_win(state.sidebar_win)
        and vim.api.nvim_win_get_width(state.sidebar_win)
      or config().sidebar_width,
    bottom_panel = valid_win(state.bottom_win) and state.bottom_panel or nil,
    bottom_height = valid_win(state.bottom_win)
        and vim.api.nvim_win_get_height(state.bottom_win)
      or config().bottom_height,
    theme = vim.g.colors_name,
  }
  vim.fn.mkdir(vim.fn.stdpath('state'), 'p')
  local f = io.open(layout_path(), 'w')
  if f then
    f:write(vim.json.encode(data))
    f:close()
  end
end

---@return table|nil
function M.load_saved()
  local f = io.open(layout_path(), 'r')
  if not f then
    return nil
  end
  local content = f:read('*a')
  f:close()
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' then
    return nil
  end
  return data
end

-- Sidebar ---------------------------------------------------------------

local function scan(dir, depth, lines, entries)
  if depth > 2 or #lines > 400 then
    return
  end
  local handle = vim.uv.fs_scandir(dir)
  if not handle then
    return
  end
  local dirs, files = {}, {}
  while true do
    local name, kind = vim.uv.fs_scandir_next(handle)
    if not name then
      break
    end
    if name ~= '.git' then
      if kind == 'directory' then
        dirs[#dirs + 1] = name
      else
        files[#files + 1] = name
      end
    end
  end
  table.sort(dirs)
  table.sort(files)
  local ic = icons()
  local indent = string.rep('  ', depth)
  for _, name in ipairs(dirs) do
    local path = dir .. '/' .. name
    local open = state.expanded[path] == true
    lines[#lines + 1] = indent .. (open and ic.dir_open or ic.dir_closed) .. name .. '/'
    entries[#entries + 1] = { path = path, dir = true }
    if open then
      scan(path, depth + 1, lines, entries)
    end
  end
  for _, name in ipairs(files) do
    lines[#lines + 1] = indent .. ic.file .. name
    entries[#entries + 1] = { path = dir .. '/' .. name, dir = false }
  end
end

local sidebar_entries = {}

function M.refresh_sidebar()
  if not valid_buf(state.sidebar_buf) then
    return
  end
  local root = vim.fn.getcwd()
  local lines = { truncate(vim.fn.fnamemodify(root, ':~'), 60), '' }
  sidebar_entries = { false, false }
  scan(root, 0, lines, sidebar_entries)
  if #lines == 2 then
    lines[#lines + 1] = '(diretório vazio)'
    sidebar_entries[#sidebar_entries + 1] = false
  end
  vim.bo[state.sidebar_buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.sidebar_buf, 0, -1, false, lines)
  vim.bo[state.sidebar_buf].modifiable = false
end

local function sidebar_open_entry()
  local line = vim.api.nvim_win_get_cursor(state.sidebar_win)[1]
  local entry = sidebar_entries[line]
  if not entry then
    return
  end
  if entry.dir then
    state.expanded[entry.path] = not state.expanded[entry.path]
    M.refresh_sidebar()
    return
  end
  M.focus_editor()
  vim.cmd('edit ' .. vim.fn.fnameescape(entry.path))
end

function M.open_sidebar()
  if valid_win(state.sidebar_win) then
    vim.api.nvim_set_current_win(state.sidebar_win)
    return state.sidebar_win
  end
  state.editor_win = vim.api.nvim_get_current_win()
  if not valid_buf(state.sidebar_buf) then
    state.sidebar_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[state.sidebar_buf].buftype = 'nofile'
    vim.bo[state.sidebar_buf].bufhidden = 'hide'
    vim.bo[state.sidebar_buf].swapfile = false
    vim.bo[state.sidebar_buf].filetype = 'grandoj-sidebar'
    vim.api.nvim_buf_set_name(state.sidebar_buf, 'grandoj://projeto')
    vim.keymap.set('n', '<CR>', sidebar_open_entry, { buffer = state.sidebar_buf, silent = true })
    vim.keymap.set('n', 'q', function()
      M.close_sidebar()
    end, { buffer = state.sidebar_buf, silent = true })
    vim.keymap.set('n', 'r', function()
      M.refresh_sidebar()
    end, { buffer = state.sidebar_buf, silent = true })
  end
  vim.cmd('topleft vertical ' .. config().sidebar_width .. 'split')
  state.sidebar_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(state.sidebar_win, state.sidebar_buf)
  vim.wo[state.sidebar_win].number = false
  vim.wo[state.sidebar_win].relativenumber = false
  vim.wo[state.sidebar_win].signcolumn = 'no'
  vim.wo[state.sidebar_win].winfixwidth = true
  vim.wo[state.sidebar_win].winhighlight =
    'Normal:GrandoJPanel,NormalNC:GrandoJPanel,EndOfBuffer:GrandoJPanel'
  vim.wo[state.sidebar_win].winbar = '%#GrandoJPanelTitle# PROJETO %*'
  M.refresh_sidebar()
  M.save()
  return state.sidebar_win
end

function M.close_sidebar()
  if valid_win(state.sidebar_win) then
    vim.api.nvim_win_close(state.sidebar_win, false)
  end
  state.sidebar_win = nil
  M.focus_editor()
  M.save()
end

function M.toggle_sidebar()
  if valid_win(state.sidebar_win) then
    M.close_sidebar()
    return false
  end
  M.open_sidebar()
  return true
end

-- Painel inferior ---------------------------------------------------------

local panels = { 'terminal', 'problemas', 'tarefas' }

local function panel_buffer(panel)
  if valid_buf(state.bottom_bufs[panel]) then
    return state.bottom_bufs[panel]
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'hide'
  vim.bo[buf].swapfile = false
  if panel == 'terminal' then
    vim.api.nvim_buf_call(buf, function()
      vim.cmd('terminal')
    end)
  else
    vim.bo[buf].buftype = 'nofile'
    vim.bo[buf].filetype = 'grandoj-' .. panel
  end
  state.bottom_bufs[panel] = buf
  return buf
end

local function refresh_problemas()
  local buf = state.bottom_bufs.problemas
  if not valid_buf(buf) then
    return
  end
  local diagnostics = vim.diagnostic.get()
  local lines = {}
  if #diagnostics == 0 then
    lines = { 'Nenhum problema conhecido.', 'Diagnosticos de LSP aparecem aqui a partir da GJ08.' }
  else
    local names = { 'ERRO', 'AVISO', 'INFO', 'DICA' }
    for _, d in ipairs(diagnostics) do
      local file = vim.api.nvim_buf_get_name(d.bufnr)
      lines[#lines + 1] = ('%s %s:%d %s'):format(
        names[d.severity] or '?',
        vim.fn.fnamemodify(file, ':~:.'),
        d.lnum + 1,
        d.mêssage:gsub('\n', ' ')
      )
    end
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
end

local function refresh_tarefas()
  local buf = state.bottom_bufs.tarefas
  if not valid_buf(buf) then
    return
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    'Nenhuma tarefa configurada.',
    'Build, testes e execução chegam na GJ09, sempre por ação explicita.',
  })
  vim.bo[buf].modifiable = false
end

local function bottom_winbar(active)
  local parts = {}
  for _, panel in ipairs(panels) do
    local label = panel:upper()
    if panel == active then
      parts[#parts + 1] = '%#GrandoJPanelTitle# ' .. label .. ' %*'
    else
      parts[#parts + 1] = '%#GrandoJMuted# ' .. label .. ' %*'
    end
  end
  return table.concat(parts, ' ')
end

---@param panel string|nil terminal|problemas|tarefas
function M.open_bottom(panel)
  panel = panel or state.bottom_panel or 'terminal'
  if not vim.tbl_contains(panels, panel) then
    M.notify('Painel desconhecido: ' .. tostring(panel), vim.log.levels.WARN)
    return nil
  end
  if not valid_win(state.bottom_win) then
    if valid_win(state.sidebar_win) and vim.api.nvim_get_current_win() == state.sidebar_win then
      M.focus_editor()
    end
    state.editor_win = vim.api.nvim_get_current_win()
    vim.cmd('botright ' .. config().bottom_height .. 'split')
    state.bottom_win = vim.api.nvim_get_current_win()
    vim.wo[state.bottom_win].winfixheight = true
    vim.wo[state.bottom_win].number = false
    vim.wo[state.bottom_win].signcolumn = 'no'
    vim.wo[state.bottom_win].winhighlight =
      'Normal:GrandoJPanel,NormalNC:GrandoJPanel,Terminal:GrandoJPanel,EndOfBuffer:GrandoJPanel'
  else
    vim.api.nvim_set_current_win(state.bottom_win)
  end
  state.bottom_panel = panel
  vim.api.nvim_win_set_buf(state.bottom_win, panel_buffer(panel))
  vim.wo[state.bottom_win].winbar = bottom_winbar(panel)
  if panel == 'problemas' then
    refresh_problemas()
  elseif panel == 'tarefas' then
    refresh_tarefas()
  end
  M.save()
  return state.bottom_win
end

function M.close_bottom()
  if valid_win(state.bottom_win) then
    vim.api.nvim_win_close(state.bottom_win, false)
  end
  state.bottom_win = nil
  M.focus_editor()
  M.save()
end

---@param panel string|nil
function M.toggle_bottom(panel)
  if valid_win(state.bottom_win) and (panel == nil or panel == state.bottom_panel) then
    M.close_bottom()
    return false
  end
  M.open_bottom(panel)
  return true
end

-- Foco --------------------------------------------------------------------

function M.focus_editor()
  if valid_win(state.editor_win) and state.editor_win ~= state.sidebar_win
      and state.editor_win ~= state.bottom_win then
    vim.api.nvim_set_current_win(state.editor_win)
    return true
  end
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if win ~= state.sidebar_win and win ~= state.bottom_win
        and vim.api.nvim_win_get_config(win).relative == '' then
      state.editor_win = win
      vim.api.nvim_set_current_win(win)
      return true
    end
  end
  return false
end

function M.focus_sidebar()
  if not valid_win(state.sidebar_win) then
    M.open_sidebar()
  else
    vim.api.nvim_set_current_win(state.sidebar_win)
  end
end

function M.focus_bottom()
  if not valid_win(state.bottom_win) then
    M.open_bottom()
  else
    vim.api.nvim_set_current_win(state.bottom_win)
  end
end

--- Layout IDE completo: sidebar + painel inferior, foco no editor.
function M.open_ide()
  M.open_sidebar()
  M.focus_editor()
  M.open_bottom(state.bottom_panel or 'terminal')
  M.focus_editor()
end

function M.close_ide()
  if valid_win(state.bottom_win) then
    vim.api.nvim_win_close(state.bottom_win, false)
    state.bottom_win = nil
  end
  if valid_win(state.sidebar_win) then
    vim.api.nvim_win_close(state.sidebar_win, false)
    state.sidebar_win = nil
  end
  M.focus_editor()
  M.save()
end

function M.toggle_ide()
  if valid_win(state.sidebar_win) or valid_win(state.bottom_win) then
    M.close_ide()
    return false
  end
  M.open_ide()
  return true
end

-- Tabline de buffers e statusline ------------------------------------------

function M.tabline()
  local parts = {}
  local current = vim.api.nvim_get_current_buf()
  for _, buf in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
    if vim.bo[buf.bufnr].buftype ~= '' then
      goto continue
    end
    local name = buf.name ~= '' and vim.fn.fnamemodify(buf.name, ':t') or '[sem nome]'
    if buf.changed == 1 then
      name = name .. ' +'
    end
    local group = buf.bufnr == current and '%#GrandoJTabActive#' or '%#GrandoJTabInactive#'
    parts[#parts + 1] = group .. ' ' .. truncate(name, 28):gsub('%%', '%%%%') .. ' %*'
    ::continue::
  end
  if #parts == 0 then
    return '%#GrandoJTabInactive# GrandoJ %*'
  end
  return table.concat(parts, '')
end

local function git_branch()
  local dir = vim.fn.getcwd()
  for _ = 1, 12 do
    local head = dir .. '/.git/HEAD'
    local f = io.open(head, 'r')
    if f then
      local content = f:read('*l') or ''
      f:close()
      local branch = content:match('ref: refs/heads/(.+)$')
      return branch or content:sub(1, 7)
    end
    local parent = vim.fn.fnamemodify(dir, ':h')
    if parent == dir then
      break
    end
    dir = parent
  end
  return nil
end

local mode_labels = {
  n = 'NORMAL', i = 'INSERT', v = 'VISUAL', V = 'V-LINE', ['\22'] = 'V-BLOCK',
  c = 'COMMAND', R = 'REPLACE', t = 'TERMINAL', s = 'SELECT', S = 'S-LINE',
}

function M.statusline()
  local mode = mode_labels[vim.api.nvim_get_mode().mode] or vim.api.nvim_get_mode().mode:upper()
  local buf = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)
  name = name ~= '' and vim.fn.fnamemodify(name, ':~:.') or '[sem nome]'
  local flags = ''
  if vim.bo[buf].modified then
    flags = flags .. ' +'
  end
  if vim.bo[buf].readonly then
    flags = flags .. ' [RO]'
  end
  local branch = git_branch()
  local clients = #vim.lsp.get_clients({ bufnr = buf })
  local lsp = clients > 0 and ('LSP ' .. clients) or 'LSP -'
  local pos = vim.api.nvim_win_get_cursor(0)
  local encoding = vim.bo[buf].fileencoding ~= '' and vim.bo[buf].fileencoding or vim.o.encoding
  local filetype = vim.bo[buf].filetype ~= '' and vim.bo[buf].filetype or 'texto'
  if filetype == 'grandoj-splash' then
    name, filetype = 'GrandoJ', 'início'
  end
  local parts = {
    '%#GrandoJStatusMode# ' .. mode .. ' %*',
    ' ' .. truncate(name, math.max(12, vim.o.columns - 46)):gsub('%%', '%%%%') .. flags .. ' ',
  }
  if branch then
    parts[#parts + 1] = '%#GrandoJStatusAccent# ' .. icons().branch
      .. branch:gsub('%%', '%%%%') .. ' %*'
  end
  parts[#parts + 1] = '%='
  parts[#parts + 1] = (' %s | %s | %s | %d:%d '):format(filetype, encoding, lsp, pos[1], pos[2] + 1)
  return table.concat(parts, '')
end

-- Fechar buffer com decisão -------------------------------------------------

---@param buf integer|nil
function M.close_buffer(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.bo[buf].modified then
    vim.api.nvim_buf_delete(buf, {})
    return true
  end
  local name = vim.api.nvim_buf_get_name(buf)
  name = name ~= '' and vim.fn.fnamemodify(name, ':t') or '[sem nome]'
  vim.ui.select(
    { 'Salvar e fechar', 'Descartar alteráções', 'Cancelar' },
    { prompt = 'Buffer modificado: ' .. name },
    function(choice)
      if choice == 'Salvar e fechar' then
        vim.api.nvim_buf_call(buf, function()
          vim.cmd('write')
        end)
        vim.api.nvim_buf_delete(buf, {})
      elseif choice == 'Descartar alteráções' then
        vim.api.nvim_buf_delete(buf, { force = true })
      end
    end
  )
  return false
end

function M.state()
  return {
    sidebar_open = valid_win(state.sidebar_win),
    bottom_open = valid_win(state.bottom_win),
    bottom_panel = state.bottom_panel,
    sidebar_win = state.sidebar_win,
    bottom_win = state.bottom_win,
  }
end

function M.teardown()
  M.close_ide()
  state.bottom_bufs = {}
  state.sidebar_buf = nil
end

return M
