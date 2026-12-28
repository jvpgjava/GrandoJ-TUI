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
  -- aviso de uma linha só, truncado na largura da tela: nunca
  -- vira hit-enter ("Press ENTER") ao abrir arquivo
  local one_line = tostring(msg):gsub('%s+', ' ')
  one_line = truncate(one_line, math.max(20, vim.o.columns - 2))
  vim.api.nvim_echo({ { one_line,
    level == vim.log.levels.WARN and 'WarningMsg'
      or level == vim.log.levels.ERROR and 'ErrorMsg' or nil } }, true, {})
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
  require('grandoj.security').write_private(layout_path(),
    vim.json.encode(data))
end

---@return table|nil
function M.load_saved()
  local f = io.open(layout_path(), 'r')
  if not f then
    return nil
  end
  local content = f:read('*a')
  f:close()
  if #content > 1024 * 1024 then
    return nil
  end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' then
    return nil
  end
  return data
end

-- Sidebar ---------------------------------------------------------------

function M.refresh_sidebar()
  require('grandoj.ui.explorer').refresh()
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
    vim.keymap.set('n', 'q', function()
      M.close_sidebar()
    end, { buffer = state.sidebar_buf, silent = true })
  end
  vim.cmd('topleft vertical ' .. config().sidebar_width .. 'split')
  state.sidebar_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(state.sidebar_win, state.sidebar_buf)
  vim.wo[state.sidebar_win].number = false
  vim.wo[state.sidebar_win].relativenumber = false
  vim.wo[state.sidebar_win].signcolumn = 'no'
  vim.wo[state.sidebar_win].winfixwidth = true
  vim.wo[state.sidebar_win].wrap = false
  vim.wo[state.sidebar_win].winhighlight =
    'Normal:GrandoJPanel,NormalNC:GrandoJPanel,EndOfBuffer:GrandoJPanel'
  vim.wo[state.sidebar_win].winbar = '%#GrandoJPanelTitle# PROJETO %*'
  require('grandoj.ui.explorer').attach(state.sidebar_buf, state.sidebar_win)
  M.save()
  return state.sidebar_win
end

function M.close_sidebar()
  require('grandoj.ui.explorer').detach()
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

local panels = { 'terminal', 'problemas', 'tarefas', 'java', 'git', 'debug', 'testes' }
local problemas_items = {}

local function panel_buffer(panel)
  if panel ~= 'terminal' and valid_buf(state.bottom_bufs[panel]) then
    return state.bottom_bufs[panel]
  end
  if panel == 'terminal' then
    -- sessões nomeadas da GJ09; o buffer é o da sessão atual
    local buf = require('grandoj.ui.terminal').current_buf()
    state.bottom_bufs[panel] = buf
    return buf
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'hide'
  vim.bo[buf].swapfile = false
  do
    vim.bo[buf].buftype = 'nofile'
    vim.bo[buf].filetype = 'grandoj-' .. panel
    if panel == 'tarefas' then
      require('grandoj.ui.tasks').attach(buf)
    end
    if panel == 'java' then
      require('grandoj.ui.java').attach(buf)
    end
    if panel == 'git' then
      require('grandoj.ui.git').attach(buf)
    end
    if panel == 'debug' then
      require('grandoj.ui.debug').attach(buf)
    end
    if panel == 'testes' then
      require('grandoj.ui.tests').attach(buf)
    end
    if panel == 'problemas' then
      vim.keymap.set('n', '<CR>', function()
        local item = problemas_items[vim.api.nvim_win_get_cursor(0)[1]]
        if item then
          M.focus_editor()
          vim.api.nvim_win_set_buf(0, item.bufnr)
          vim.api.nvim_win_set_cursor(0, { item.lnum + 1, item.col })
        end
      end, { buffer = buf, desc = 'GrandoJ: ir ao problema' })
    end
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
  problemas_items = diagnostics
  local lines = {}
  if #diagnostics == 0 then
    lines = { 'Nenhum problema conhecido.', 'Diagnósticos de LSP aparecem aqui; Enter pula para o problema.' }
  else
    local names = { 'ERRO', 'AVISO', 'INFO', 'DICA' }
    for _, d in ipairs(diagnostics) do
      local file = vim.api.nvim_buf_get_name(d.bufnr)
      lines[#lines + 1] = ('%s %s:%d %s'):format(
        names[d.severity] or '?',
        vim.fn.fnamemodify(file, ':~:.'),
        d.lnum + 1,
        require('grandoj.security').display(d.message)
      )
    end
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
end

local bottom_winbar

local function refresh_tarefas()
  if valid_buf(state.bottom_bufs.tarefas) then
    require('grandoj.ui.tasks').refresh()
  end
end

local function refresh_debug()
  if valid_buf(state.bottom_bufs.debug) then
    require('grandoj.ui.debug').refresh()
  end
end

local function refresh_testes()
  if valid_buf(state.bottom_bufs.testes) then
    require('grandoj.ui.tests').refresh()
  end
end

local function refresh_git()
  if valid_buf(state.bottom_bufs.git) then
    require('grandoj.ui.git').refresh()
  end
end

local function refresh_java()
  if valid_buf(state.bottom_bufs.java) then
    require('grandoj.ui.java').refresh()
  end
end

--- Só a winbar do painel inferior (status de tarefa/sessão mudou).
function M.update_winbar()
  if valid_win(state.bottom_win) then
    vim.wo[state.bottom_win].winbar = bottom_winbar(state.bottom_panel)
  end
  pcall(vim.cmd, 'redrawstatus')
end

--- Atualiza winbar e conteúdo do painel inferior aberto.
function M.refresh_bottom()
  if not valid_win(state.bottom_win) then
    return
  end
  if state.bottom_panel == 'terminal' then
    -- a sessão atual pode ter trocado: reaponta o buffer
    local buf = require('grandoj.ui.terminal').current_buf()
    state.bottom_bufs.terminal = buf
    if vim.api.nvim_win_get_buf(state.bottom_win) ~= buf then
      vim.api.nvim_win_set_buf(state.bottom_win, buf)
    end
  end
  vim.wo[state.bottom_win].winbar = bottom_winbar(state.bottom_panel)
  if state.bottom_panel == 'tarefas' then
    refresh_tarefas()
  elseif state.bottom_panel == 'problemas' then
    refresh_problemas()
  elseif state.bottom_panel == 'java' then
    refresh_java()
  elseif state.bottom_panel == 'git' then
    refresh_git()
  elseif state.bottom_panel == 'debug' then
    refresh_debug()
  elseif state.bottom_panel == 'testes' then
    refresh_testes()
  end
end

bottom_winbar = function(active)
  local parts = {}
  for _, panel in ipairs(panels) do
    local label = panel:upper()
    if panel == active then
      parts[#parts + 1] = '%#GrandoJPanelTitle# ' .. label .. ' %*'
    else
      parts[#parts + 1] = '%#GrandoJMuted# ' .. label .. ' %*'
    end
  end
  local bar = table.concat(parts, ' ')
  if active == 'terminal' then
    local sessions = require('grandoj.ui.terminal').winbar()
    if sessions ~= '' then
      bar = bar .. '  ' .. sessions
    end
  elseif active == 'tarefas' then
    local run = require('grandoj.tasks').last_run()
    if run then
      bar = bar .. '  %#GrandoJMuted# '
        .. require('grandoj.security').display(run.task.name):gsub('%%', '%%%%')
        .. ' [' .. run.status .. '] %*'
    end
  end
  return bar
end

---@param panel string|nil terminal|problemas|tarefas|java|git|debug|testes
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
  elseif panel == 'java' then
    refresh_java()
  elseif panel == 'git' then
    refresh_git()
  elseif panel == 'debug' then
    refresh_debug()
  elseif panel == 'testes' then
    refresh_testes()
  elseif panel == 'terminal'
      and vim.api.nvim_get_current_win() == state.bottom_win
      and vim.api.nvim_get_mode().mode:sub(1, 1) == 'n' then
    -- foco no terminal já digita no shell; Alt+F12 volta ao editor
    -- (agendado: startinsert síncrono dentro de comando não pega)
    vim.schedule(function()
      if valid_win(state.bottom_win)
          and vim.api.nvim_get_current_win() == state.bottom_win
          and state.bottom_panel == 'terminal'
          and vim.api.nvim_get_mode().mode:sub(1, 1) == 'n' then
        vim.cmd('startinsert')
      end
    end)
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
function M.refresh_problemas()
  refresh_problemas()
end

---@return table[] diagnósticos exibidos no painel
function M.problemas_items()
  return problemas_items
end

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
    parts[#parts + 1] = '%' .. buf.bufnr .. '@v:lua.grandoj_tab_click@'
      .. group .. ' ' .. truncate(require('grandoj.security').display(name), 28):gsub('%%', '%%%%') .. ' %*%X'
    ::continue::
  end
  if #parts == 0 then
    return '%#GrandoJTabInactive# GrandoJ %*'
  end
  return table.concat(parts, '')
end

local branch_cache = { cwd = nil, value = nil, at = 0 }
local function git_branch()
  -- statusline redesenha a cada tecla: branch vem de cache curto
  local now = vim.uv.now()
  if branch_cache.cwd == vim.fn.getcwd() and now - branch_cache.at < 2000 then
    return branch_cache.value
  end
  local dir = vim.fn.getcwd()
  for _ = 1, 12 do
    local head = dir .. '/.git/HEAD'
    local f = io.open(head, 'r')
    if f then
      local content = f:read('*l') or ''
      f:close()
      local branch = content:match('ref: refs/heads/(.+)$')
      branch_cache = { cwd = vim.fn.getcwd(),
        value = branch or content:sub(1, 7), at = now }
      return branch_cache.value
    end
    local parent = vim.fn.fnamemodify(dir, ':h')
    if parent == dir then
      break
    end
    dir = parent
  end
  branch_cache = { cwd = vim.fn.getcwd(), value = nil, at = now }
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
  -- 80 colunas: segmentos opcionais saem antes de cortar o modo
  local columns = vim.o.columns
  local right = (' %s | %s | %s | %d:%d '):format(
    filetype, encoding, lsp, pos[1], pos[2] + 1)
  if columns < 100 then
    right = (' %s | %s | %d:%d '):format(filetype, lsp, pos[1], pos[2] + 1)
  end
  local fixed = #mode + 2 + vim.fn.strdisplaywidth(right) + #flags + 2
  local extras = {}
  if branch then
    local label = ' ' .. icons().branch
      .. truncate(require('grandoj.security').display(branch), 24) .. ' '
    extras[#extras + 1] = { text = label,
      hl = '%#GrandoJStatusAccent#' .. label:gsub('%%', '%%%%') .. '%*' }
  end
  local term = package.loaded['grandoj.ui.terminal']
    and require('grandoj.ui.terminal').statusline() or nil
  if term then
    local label = ' ' .. truncate(
      require('grandoj.security').display(term),
      columns >= 100 and 40 or 16) .. ' '
    extras[#extras + 1] = { text = label, hl = label:gsub('%%', '%%%%') }
  end
  local run = package.loaded['grandoj.tasks']
    and require('grandoj.tasks').last_run() or nil
  if run and run.status == 'running' then
    local label = ' tarefa: '
      .. truncate(require('grandoj.security').display(run.task.name), 20)
      .. ' rodando '
    extras[#extras + 1] = { text = label,
      hl = '%#GrandoJStatusAccent#' .. label:gsub('%%', '%%%%') .. '%*' }
  end
  local extras_width = 0
  for _, extra in ipairs(extras) do
    extras_width = extras_width + vim.fn.strdisplaywidth(extra.text)
  end
  local name_width = math.max(8, columns - fixed - extras_width)
  local parts = {
    '%#GrandoJStatusMode# ' .. mode .. ' %*',
    ' ' .. truncate(require('grandoj.security').display(name),
      name_width):gsub('%%', '%%%%') .. flags .. ' ',
  }
  for _, extra in ipairs(extras) do
    parts[#parts + 1] = extra.hl
  end
  parts[#parts + 1] = '%='
  parts[#parts + 1] = right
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
  if package.loaded['grandoj.ui.explorer'] then
    require('grandoj.ui.explorer').teardown()
  end
  if package.loaded['grandoj.ui.tasks'] then
    require('grandoj.ui.tasks').teardown()
  end
  if package.loaded['grandoj.ui.java'] then
    require('grandoj.ui.java').teardown()
  end
  if package.loaded['grandoj.ui.git'] then
    require('grandoj.ui.git').teardown()
  end
  if package.loaded['grandoj.ui.debug'] then
    require('grandoj.ui.debug').teardown()
  end
  if package.loaded['grandoj.ui.tests'] then
    require('grandoj.ui.tests').teardown()
  end
  if package.loaded['grandoj.ui.terminal'] then
    require('grandoj.ui.terminal').teardown()
  end
  M.close_ide()
  state.bottom_bufs = {}
  state.sidebar_buf = nil
end

return M
