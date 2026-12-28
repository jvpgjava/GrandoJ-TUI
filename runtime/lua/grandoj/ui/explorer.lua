--- Explorador de projeto da GJ06: árvore com gitignore, status Git,
--- clique do mouse, CRUD com confirmação e refresh por watcher.
local M = {}

local state = {
  buf = nil,
  win = nil,
  root = nil,
  expanded = {},
  entries = {},
  show_hidden = nil,
  watchers = {},
  timer = nil,
}

local function config()
  return require('grandoj.core').state().config
end

local function display(text)
  return require('grandoj.security').display(text)
end

local function project()
  return require('grandoj.workspace.project')
end

local function icons()
  if config().icons == 'ascii' then
    return { dir_open = '- ', dir_closed = '+ ', file = '  ' }
  end
  return { dir_open = '▾ ', dir_closed = '▸ ', file = '  ' }
end

function M.root()
  if not state.root then
    state.root = project().root()
  end
  return state.root
end

function M.set_root(root)
  state.root = project().set_root(root)
  state.expanded = {}
  M.refresh()
  M.watch()
  return state.root
end

function M.show_hidden()
  if state.show_hidden == nil then
    state.show_hidden = config().explorer_show_hidden == true
  end
  return state.show_hidden
end

function M.toggle_hidden()
  state.show_hidden = not M.show_hidden()
  M.refresh()
  return state.show_hidden
end

local function scan(dir, depth, lines, entries, rules, status, budget)
  if budget.left <= 0 then
    budget.truncated = true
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
    local path = dir .. '/' .. name
    local rel = path:sub(#state.root + 2)
    local is_dir = kind == 'directory'
    local hidden = name:sub(1, 1) == '.'
    if name == '.git' then
      -- nunca listar o diretório do Git
    elseif hidden and not M.show_hidden() then
      -- oculto escondido
    elseif project().is_ignored(rules, rel, is_dir) then
      -- gitignored
    elseif is_dir then
      dirs[#dirs + 1] = name
    else
      files[#files + 1] = name
    end
  end
  table.sort(dirs)
  table.sort(files)
  local ic = icons()
  local indent = string.rep('  ', depth)
  for _, name in ipairs(dirs) do
    if budget.left <= 0 then
      budget.truncated = true
      return
    end
    budget.left = budget.left - 1
    local path = dir .. '/' .. name
    local open = state.expanded[path] == true
    lines[#lines + 1] = indent .. (open and ic.dir_open or ic.dir_closed) .. display(name) .. '/'
    entries[#entries + 1] = { path = path, dir = true }
    if open then
      scan(path, depth + 1, lines, entries, rules, status, budget)
    end
  end
  for _, name in ipairs(files) do
    if budget.left <= 0 then
      budget.truncated = true
      return
    end
    budget.left = budget.left - 1
    local path = dir .. '/' .. name
    local code = status[path]
    local suffix = code and ('  [' .. vim.trim(code) .. ']') or ''
    lines[#lines + 1] = indent .. ic.file .. display(name) .. suffix
    entries[#entries + 1] = { path = path, dir = false }
  end
end

function M.refresh()
  if not (state.buf and vim.api.nvim_buf_is_valid(state.buf)) then
    return
  end
  local root = M.root()
  local rules = project().gitignore_rules(root)
  -- Lite não paga status Git síncrono a cada refresh do explorador
  local status = config().mode == 'lite' and {} or project().git_status(root)
  local lines = { display(vim.fn.strcharpart(vim.fn.fnamemodify(root, ':~'), 0, config().sidebar_width)), '' }
  local entries = { false, false }
  local budget = { left = config().explorer_limit or 2000, truncated = false }
  scan(root, 0, lines, entries, rules, status, budget)
  state.truncated = budget.truncated
  if budget.truncated then
    lines[#lines + 1] = ('… cortado em %d entradas (explorer_limit); '
      .. 'use a pesquisa para o resto'):format(config().explorer_limit or 2000)
    entries[#entries + 1] = false
  end
  if #lines == 2 then
    lines[#lines + 1] = '(diretório vazio)'
    entries[#entries + 1] = false
  end
  state.entries = entries
  local cursor = state.win and vim.api.nvim_win_is_valid(state.win)
      and vim.api.nvim_win_get_cursor(state.win)
    or nil
  vim.bo[state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false, lines)
  vim.bo[state.buf].modifiable = false
  if cursor and state.win and vim.api.nvim_win_is_valid(state.win) then
    pcall(vim.api.nvim_win_set_cursor, state.win,
      { math.min(cursor[1], #lines), cursor[2] })
  end
end

function M.entries()
  return state.entries
end

---@return boolean último refresh cortou no limite de entradas
function M.truncated()
  return state.truncated == true
end

function M.expanded()
  return state.expanded
end

function M.set_expanded(expanded)
  local clean = {}
  if type(expanded) == 'table' then
    for path, open in pairs(expanded) do
      if type(path) == 'string' and open == true
          and inside_root(path) then
        clean[path] = true
      end
    end
  end
  state.expanded = clean
  M.refresh()
end

---@param line integer|nil
function M.open_at(line)
  line = line or (state.win and vim.api.nvim_win_get_cursor(state.win)[1])
  local entry = line and state.entries[line]
  if not entry then
    return false
  end
  if entry.dir then
    state.expanded[entry.path] = not state.expanded[entry.path]
    M.refresh()
    M.watch()
    return true
  end
  require('grandoj.ui.layout').focus_editor()
  vim.cmd('edit ' .. vim.fn.fnameescape(entry.path))
  project().record_recent(entry.path, state.root)
  return true
end

function M.selected()
  if not (state.win and vim.api.nvim_win_is_valid(state.win)) then
    return nil
  end
  local entry = state.entries[vim.api.nvim_win_get_cursor(state.win)[1]]
  return entry or nil
end

-- Watcher debounced ---------------------------------------------------------

local function schedule_refresh()
  if not state.timer then
    state.timer = vim.uv.new_timer()
  end
  state.timer:stop()
  state.timer:start(150, 0, vim.schedule_wrap(function()
    M.refresh()
  end))
end

function M.watch()
  M.unwatch()
  if not (state.buf and vim.api.nvim_buf_is_valid(state.buf)) then
    return
  end
  local dirs = { M.root() }
  for path, open in pairs(state.expanded) do
    if open then
      dirs[#dirs + 1] = path
    end
  end
  for _, dir in ipairs(dirs) do
    local handle = vim.uv.new_fs_event()
    if handle then
      local ok = handle:start(dir, {}, function(err)
        if not err then
          schedule_refresh()
        end
      end)
      if ok == 0 then
        state.watchers[#state.watchers + 1] = handle
      else
        handle:close()
      end
    end
  end
end

function M.unwatch()
  for _, handle in ipairs(state.watchers) do
    if not handle:is_closing() then
      handle:stop()
      handle:close()
    end
  end
  state.watchers = {}
  if state.timer and not state.timer:is_closing() then
    state.timer:stop()
    state.timer:close()
  end
  state.timer = nil
end

-- CRUD com confirmação e sem traversal --------------------------------------

--- Contenção com symlink resolvido: pai symlink para fora do
--- projeto não contorna criar/renomear/excluir.
local function inside_root(path)
  return require('grandoj.security').inside_root(M.root(), path)
end


local function confirm(opts, message)
  if opts and opts.confirm ~= nil then
    if type(opts.confirm) == 'function' then
      return opts.confirm(message) == true
    end
    return opts.confirm == true
  end
  return vim.fn.confirm(message, '&Sim\n&Não', 2) == 1
end

---@param path string
---@param is_dir boolean
---@param opts table|nil
---@return boolean, string|nil
function M.create(path, is_dir, opts)
  path = project().normalize(path)
  if not inside_root(path) then
    return false, 'caminho fora do root do projeto: ' .. path
  end
  if vim.uv.fs_stat(path) then
    return false, 'já existe: ' .. path
  end
  if not confirm(opts, ('Criar %s?'):format(display(path))) then
    return false, 'cancelado'
  end
  if is_dir then
    vim.fn.mkdir(path, 'p')
  else
    vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
    -- exclusivo: symlink plantado entre a checagem e a criação
    -- não vira escrita no alvo
    local fd = vim.uv.fs_open(path, 'wx', 420)
    if not fd then
      return false, 'não foi possível criar: ' .. path
    end
    vim.uv.fs_close(fd)
  end
  M.refresh()
  return true
end

local function update_buffers(old, new)
  for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
    if info.name == old or info.name:sub(1, #old + 1) == old .. '/' then
      local target = new .. info.name:sub(#old + 1)
      vim.api.nvim_buf_set_name(info.bufnr, target)
    end
  end
end

---@param old string
---@param new string
---@param opts table|nil
---@return boolean, string|nil
function M.rename(old, new, opts)
  old, new = project().normalize(old), project().normalize(new)
  if old == project().normalize(M.root()) then
    return false, 'o root do projeto não pode ser movido pelo explorador'
  end
  local old_stat = vim.uv.fs_lstat(old)
  local old_is_link = old_stat and old_stat.type == 'link'
  local old_inside = inside_root(old)
    or (old_is_link and opts and opts.follow_symlink
      and inside_root(vim.fn.fnamemodify(old, ':h')))
  if not old_inside or not inside_root(new) then
    return false, 'renomear/mover fora do root do projeto não é permitido'
  end
  if not vim.uv.fs_stat(old) then
    return false, 'não existe: ' .. old
  end
  if vim.uv.fs_stat(new) then
    return false, 'destino já existe: ' .. new
  end
  local stat = vim.uv.fs_lstat(old)
  if stat and stat.type == 'link' and not (opts and opts.follow_symlink) then
    return false, 'symlink não é movido sem confirmação explícita'
  end
  if not confirm(opts, ('Mover %s para %s?'):format(display(old), display(new))) then
    return false, 'cancelado'
  end
  vim.fn.mkdir(vim.fn.fnamemodify(new, ':h'), 'p')
  local ok, err = vim.uv.fs_rename(old, new)
  if not ok then
    return false, tostring(err)
  end
  update_buffers(old, new)
  if state.expanded[old] ~= nil then
    state.expanded[new] = state.expanded[old]
    state.expanded[old] = nil
  end
  M.refresh()
  M.watch()
  return true
end

M.move = M.rename

---@param path string
---@param opts table|nil
---@return boolean, string|nil
function M.delete(path, opts)
  path = project().normalize(path)
  if path == M.root() then
    return false, 'o root do projeto não pode ser excluído pelo explorador'
  end
  local lstat = vim.uv.fs_lstat(path)
  local is_link = lstat and lstat.type == 'link'
  -- excluir o symlink em si só remove o link; excluir através
  -- dele (pai resolvendo para fora) é bloqueado
  local contained = inside_root(path)
    or (is_link and inside_root(vim.fn.fnamemodify(path, ':h')))
  if not contained and not (opts and opts.force_outside) then
    return false, 'excluir fora do root exige confirmação forte explícita'
  end
  if not vim.uv.fs_lstat(path) then
    return false, 'não existe: ' .. path
  end
  if not confirm(opts, ('Excluir %s? Isso não tem desfazer.'):format(display(path))) then
    return false, 'cancelado'
  end
  local ok = vim.fn.delete(path, 'rf') == 0
  if not ok then
    return false, 'não foi possível excluir: ' .. path
  end
  for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
    if info.name == path or info.name:sub(1, #path + 1) == path .. '/' then
      pcall(vim.api.nvim_buf_delete, info.bufnr, { force = true })
    end
  end
  state.expanded[path] = nil
  M.refresh()
  M.watch()
  return true
end

-- Ligação com a sidebar do layout -------------------------------------------

---@param buf integer
---@param win integer
function M.attach(buf, win)
  state.buf, state.win = buf, win
  if not state.root then
    state.root = project().root()
  end
  local opts = { buffer = buf, silent = true }
  vim.keymap.set('n', '<CR>', function()
    M.open_at()
  end, opts)
  -- Global: o primeiro clique com foco no editor também expande/abre,
  -- sem exigir um clique só para focar a sidebar.
  vim.keymap.set('n', '<LeftMouse>', function()
    local pos = vim.fn.getmousepos()
    if pos.winid == state.win and pos.line > 0 then
      vim.schedule(function()
        if state.win and vim.api.nvim_win_is_valid(state.win) then
          vim.api.nvim_set_current_win(state.win)
          vim.api.nvim_win_set_cursor(state.win, { pos.line, 0 })
          M.open_at(pos.line)
        end
      end)
      return ''
    end
    return '<LeftMouse>'
  end, { expr = true, silent = true, desc = 'GrandoJ: clique no explorador' })
  vim.keymap.set('n', '<2-LeftMouse>', function()
    local pos = vim.fn.getmousepos()
    if pos.winid == state.win and pos.line > 0 then
      M.open_at(pos.line)
    end
  end, opts)
  vim.keymap.set('n', 'r', M.refresh, opts)
  vim.keymap.set('n', '.', M.toggle_hidden, opts)
  M.refresh()
  M.watch()
end

function M.detach()
  M.unwatch()
  state.win = nil
end

function M.teardown()
  pcall(vim.keymap.del, 'n', '<LeftMouse>')
  M.unwatch()
  state.buf, state.win, state.entries = nil, nil, {}
end

return M
