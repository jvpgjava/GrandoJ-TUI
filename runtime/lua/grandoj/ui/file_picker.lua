--- Seletor de arquivos do computador para anexar no chat:
--- navega por pastas (setas/Enter/voltar, clique do mouse),
--- mostra ocultos sob demanda e filtra digitando. Só lista
--- nomes: quem lê o arquivo escolhido é grandoj.ai_attach, com
--- os mesmos limites e confirmações (fora do projeto, segredo).
--- Nenhum download, nenhuma rede.
local M = {}

local state = {
  buf = nil, win = nil, dir = nil, home = nil, project = nil,
  entries = {}, visible = {}, selected = 1, filter = '',
  show_hidden = false, on_pick = nil, on_cancel = nil,
  directories_only = false, title = nil, line_map = {}, on_pick_dir = nil,
  truncated = false,
}
local MAX_ENTRIES = 2000

local function is_dir(path)
  local stat = vim.uv.fs_stat(path)
  return stat ~= nil and stat.type == 'directory'
end

local function join(dir, name)
  if dir:sub(-1) == '/' then return dir .. name end
  return dir .. '/' .. name
end

local function parent(dir)
  local p = vim.fn.fnamemodify(dir, ':h')
  return p ~= '' and p or '/'
end

local function scan()
  state.entries = {}
  state.truncated = false
  local handle = vim.uv.fs_scandir(state.dir)
  if not handle then return end
  while true do
    local name, kind = vim.uv.fs_scandir_next(handle)
    if not name then break end
    if state.show_hidden or name:sub(1, 1) ~= '.' then
      local path = join(state.dir, name)
      local dir = kind == 'directory'
        or (kind == 'link' and is_dir(path))
      if not state.directories_only or dir then
        state.entries[#state.entries + 1] =
          { name = name, path = path, dir = dir }
      end
      if #state.entries >= MAX_ENTRIES then
        state.truncated = true
        break
      end
    end
  end
  table.sort(state.entries, function(a, b)
    if a.dir ~= b.dir then return a.dir end
    return a.name:lower() < b.name:lower()
  end)
end

local function apply_filter()
  state.visible = {}
  local needle = state.filter:lower()
  for _, entry in ipairs(state.entries) do
    if needle == ''
        or entry.name:lower():find(needle, 1, true) then
      state.visible[#state.visible + 1] = entry
    end
  end
  state.selected = math.min(math.max(1, state.selected),
    math.max(1, #state.visible))
end

local function render()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return
  end
  local attach = require('grandoj.ai_attach')
  local lines = {
    state.title or 'Anexar arquivo do computador',
    state.dir,
    ('[↑ Pasta acima] [Início] [Projeto] [Ocultos: %s]%s [× Fechar]')
      :format(state.show_hidden and 'sim' or 'não',
        state.directories_only and ' [Usar esta pasta]' or ' [Abrir esta pasta]'),
    ('Filtro: %s%s'):format(state.filter,
      state.filter == '' and ' (digite para filtrar)' or ''),
    state.directories_only
      and 'Clique entra · [Usar esta pasta] confirma · Esc cancela'
      or 'Clique numa pasta para entrar e num arquivo para abrir · Esc fecha',
    '',
  }
  state.line_map = {}
  if #state.visible == 0 then
    lines[#lines + 1] = state.filter ~= ''
      and 'nenhum nome casa com o filtro nesta pasta'
      or 'pasta vazia (ocultos ' ..
        (state.show_hidden and 'visíveis' or 'escondidos: aperte .') .. ')'
  end
  -- janela de itens em volta da seleção, sem esconder o total
  local first = math.max(1, math.min(state.selected - 6,
    math.max(1, #state.visible - 13)))
  local last = math.min(#state.visible, first + 13)
  for i = first, last do
    local entry = state.visible[i]
    local tag = not entry.dir and attach.path_tag(entry.name)
    lines[#lines + 1] = ('%s %s %s%s'):format(
      i == state.selected and '›' or ' ',
      entry.dir and '▸' or '·',
      entry.name .. (entry.dir and '/' or ''),
      tag and ('  [' .. tag .. ']') or '')
    state.line_map[#lines] = i
  end
  if #state.visible > 0 then
    lines[#lines + 1] = ('%d de %d item(ns)%s'):format(
      #state.visible, #state.entries,
      state.truncated and ' · listagem cortada em '
        .. MAX_ENTRIES or '')
  end
  vim.bo[state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[state.buf].modifiable = false
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    pcall(vim.api.nvim_win_set_config, state.win, {
      height = math.min(#lines, math.max(3, vim.o.lines - 6)) })
    for line, index in pairs(state.line_map) do
      if index == state.selected then
        pcall(vim.api.nvim_win_set_cursor, state.win, { line, 0 })
      end
    end
  end
end

local function refresh()
  scan()
  apply_filter()
  render()
end

---@param delta integer
function M.move(delta)
  if #state.visible == 0 then return end
  state.selected = math.min(#state.visible,
    math.max(1, state.selected + delta))
  render()
end

function M.up()
  if state.dir == '/' then return false end
  local came_from = vim.fn.fnamemodify(state.dir, ':t')
  state.dir = parent(state.dir)
  state.filter = ''
  state.selected = 1
  refresh()
  for i, entry in ipairs(state.visible) do
    if entry.name == came_from then
      state.selected = i
      render()
      break
    end
  end
  return true
end

function M.toggle_hidden()
  state.show_hidden = not state.show_hidden
  refresh()
  return state.show_hidden
end

---@param text string
function M.set_filter(text)
  state.filter = text or ''
  state.selected = 1
  apply_filter()
  render()
end

---@param dir string
---@return boolean
function M.goto_dir(dir)
  if type(dir) ~= 'string' or not is_dir(dir) then return false end
  state.dir = vim.uv.fs_realpath(dir) or dir
  state.filter = ''
  state.selected = 1
  refresh()
  return true
end

function M.close(cancelled)
  local on_cancel = state.on_cancel
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
  state.win, state.buf, state.on_pick, state.on_cancel, state.on_pick_dir =
    nil, nil, nil, nil, nil
  state.directories_only, state.title = false, nil
  if cancelled and on_cancel then on_cancel() end
end

--- Modo pasta: confirma a pasta atualmente aberta.
---@return boolean
function M.pick_current()
  if not state.directories_only and not state.on_pick_dir then
    return false
  end
  local on_pick = state.directories_only and state.on_pick
    or state.on_pick_dir
  local dir = state.dir
  M.close()
  if on_pick then on_pick(dir) end
  return true
end

--- Enter/clique no item: pasta entra, arquivo anexa (callback).
---@param index integer|nil
---@return boolean
function M.choose(index)
  local entry = state.visible[index or state.selected]
  if not entry then return false end
  if entry.dir then
    return M.goto_dir(entry.path)
  end
  local on_pick = state.on_pick
  M.close()
  if on_pick then on_pick(entry.path) end
  return true
end

---@param pos table getmousepos()
function M.click(pos)
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return false
  end
  local line = pos.line or 0
  local col = pos.column or 1
  local text = vim.api.nvim_buf_get_lines(
    state.buf, line - 1, line, false)[1] or ''
  local function hit(label)
    local s = text:find(label, 1, true)
    return s and col >= s and col < s + #label
  end
  if state.line_map[line] then
    state.selected = state.line_map[line]
    return M.choose(state.selected)
  elseif hit('[↑ Pasta acima]') then
    return M.up()
  elseif hit('[Início]') then
    return M.goto_dir(state.home)
  elseif hit('[Projeto]') then
    return M.goto_dir(state.project)
  elseif hit('[Ocultos:') then
    M.toggle_hidden()
    return true
  elseif hit('[Usar esta pasta]') or hit('[Abrir esta pasta]') then
    return M.pick_current()
  elseif hit('[× Fechar]') then
    M.close(true)
    return true
  end
  return false
end

---@param opts table { start_dir?, project?, title?, directories_only?, on_pick: fun(path), on_cancel?: fun() }
---@return boolean abriu
function M.open(opts)
  opts = opts or {}
  state.home = vim.uv.os_homedir() or '/'
  state.project = opts.project
  local start = opts.start_dir
  if not start or not is_dir(start) then
    start = (opts.project and is_dir(opts.project))
      and opts.project or state.home
  end
  state.dir = vim.uv.fs_realpath(start) or start
  state.filter, state.selected = '', 1
  state.show_hidden = opts.show_hidden or false
  state.on_pick = opts.on_pick
  state.on_pick_dir = opts.on_pick_dir
  state.on_cancel = opts.on_cancel
  state.directories_only = opts.directories_only or false
  state.title = opts.title
  local float = require('grandoj.ui.float')
  local win, buf = float.open(opts.title or 'Anexar arquivo',
    { '…' })
  state.win, state.buf = win, buf
  vim.bo[buf].filetype = 'grandoj-file-picker'
  local map_opts = { buffer = buf, silent = true, nowait = true }
  local function map(key, fn, desc)
    vim.keymap.set('n', key, fn,
      vim.tbl_extend('force', map_opts, { desc = desc }))
  end
  map('<Down>', function() M.move(1) end, 'GrandoJ anexar: próximo')
  map('<Up>', function() M.move(-1) end, 'GrandoJ anexar: anterior')
  map('<C-n>', function() M.move(1) end, 'GrandoJ anexar: próximo')
  map('<C-p>', function() M.move(-1) end, 'GrandoJ anexar: anterior')
  map('<CR>', function() M.choose() end,
    'GrandoJ anexar: abrir pasta / anexar arquivo')
  map('<Right>', function() M.choose() end,
    'GrandoJ anexar: abrir pasta / anexar arquivo')
  map('<Left>', M.up, 'GrandoJ anexar: pasta acima')
  map('<BS>', function()
    if state.filter ~= '' then
      M.set_filter(state.filter:sub(1, -2))
    else
      M.up()
    end
  end, 'GrandoJ anexar: apagar filtro / pasta acima')
  map('.', M.toggle_hidden, 'GrandoJ anexar: mostrar/ocultar ocultos')
  map('<Esc>', function()
    if state.filter ~= '' then
      M.set_filter('')
    else
      M.close(true)
    end
  end, 'GrandoJ anexar: limpar filtro / fechar')
  if state.directories_only then
    map('u', M.pick_current,
      'GrandoJ pasta: usar esta pasta')
  end
  map('q', function() M.set_filter(state.filter .. 'q') end,
    'GrandoJ anexar: filtrar')
  vim.keymap.set('n', '<LeftMouse>', function()
    M.click(vim.fn.getmousepos())
  end, vim.tbl_extend('force', map_opts,
    { desc = 'GrandoJ anexar: clique abre/anexa' }))
  -- digitar filtra (letras, números e sinais de nome de arquivo)
  for ch in ('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'
      .. '0123456789-_ '):gmatch('.') do
    if ch ~= 'q'
        and not (state.directories_only and ch == 'u') then
      map(ch, function() M.set_filter(state.filter .. ch) end,
        'GrandoJ anexar: filtrar digitando')
    end
  end
  refresh()
  return true
end

function M.state()
  local visible = {}
  for _, entry in ipairs(state.visible) do
    visible[#visible + 1] = { name = entry.name,
      path = entry.path, dir = entry.dir }
  end
  return {
    open = state.buf ~= nil
      and vim.api.nvim_buf_is_valid(state.buf),
    buf = state.buf, win = state.win, dir = state.dir,
    filter = state.filter, show_hidden = state.show_hidden,
    selected = state.selected, visible = visible,
    directories_only = state.directories_only,
    lines = state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and vim.api.nvim_buf_get_lines(state.buf, 0, -1, false) or {},
  }
end

return M
