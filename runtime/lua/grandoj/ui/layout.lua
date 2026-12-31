--- Layout IDE do GrandoJ na linguagem visual das IDEs modernas:
--- toolbar superior (projeto, branch, run/debug/search/IA), faixa
--- de tool windows à esquerda, sidebar de projeto, abas de editor,
--- breadcrumbs, painéis inferiores com abas, chat de IA lateral
--- direito (abre/fecha, largura ajustável e persistida; em tela
--- estreita vira sobreposição) e status bar rica.
--- Referência de design system apenas; identidade verde própria,
--- sem assets ou marca de terceiros. Tudo em buffers/janelas
--- nativos, clicável e operável por teclado.
local M = {}

local state = {
  sidebar_win = nil,
  sidebar_buf = nil,
  strip_win = nil,
  strip_buf = nil,
  bottom_win = nil,
  bottom_panel = nil,
  bottom_bufs = {},
  ai_win = nil, -- chat lateral direito (ou sobreposição estreita)
  ai_overlay = false,
  ai_width = nil, -- largura persistida do chat lateral
  editor_win = nil,
  expanded = {},
  fullscreen = nil, -- snapshot do layout ao entrar em tela inteira
  restoring = false,
}

local function config()
  return require('grandoj.core').state().config
end

local icon_sets = {
  unicode = {
    dir_open = '▾ ', dir_closed = '▸ ', file = '  ', branch = '◈ ',
    project = '▦', search = '⌕', git = '◈', run = '▶', debug = '◎',
    problems = '⚠', terminal = '❯', tests = '✓', ai = '✦', close = '×',
    api = '⇄', db = '⛁', docker = '▣', github = '⑂',
    modified = '●', sep = '›',
  },
  nerd = {
    dir_open = '▾ ', dir_closed = '▸ ', file = '  ', branch = '\u{e0a0} ',
    project = '\u{f07b}', search = '\u{f002}', git = '\u{f1d3}',
    run = '\u{f04b}', debug = '\u{f188}', problems = '\u{f071}', api = '\u{f0ec}', db = '\u{f1c0}',
    docker = '\u{f308}', github = '\u{f09b}',
    terminal = '\u{f120}', tests = '\u{f00c}', ai = '\u{f0e7}', close = '×',
    modified = '●', sep = '›',
  },
  ascii = {
    dir_open = '- ', dir_closed = '+ ', file = '  ', branch = 'git:',
    project = 'P', search = '?', git = 'G', run = '>', debug = 'D',
    problems = '!', terminal = '$', tests = 'T', ai = 'I', close = 'x',
    api = 'A', db = 'B', docker = 'K', github = 'H',
    modified = '*', sep = '>',
  },
}

local function icons()
  return icon_sets[config().icons] or icon_sets.unicode
end

--- Ícone de arquivo por extensão: letra em selo, como nas IDEs.
local file_badges = {
  java = 'J', kt = 'K', kts = 'K', scala = 'S', ts = 'TS', tsx = 'TS',
  js = 'JS', jsx = 'JS', html = 'H', css = 'C', scss = 'C', py = 'Py',
  go = 'Go', rs = 'Rs', c = 'C', h = 'C', cpp = 'C+', cs = 'C#',
  php = 'Php', rb = 'Rb', lua = 'Lua', md = 'Md', json = '{}',
  yml = 'Y', yaml = 'Y', toml = 'T', xml = 'X', sql = 'SQL',
  sh = '$', properties = 'P', env = 'E', gradle = 'G', dockerfile = 'D',
}

local function file_icon(name)
  local base = vim.fn.fnamemodify(name, ':t'):lower()
  if base == 'dockerfile' or base == 'containerfile' then
    return file_badges.dockerfile
  end
  if base == 'jenkinsfile' then
    return 'Jk'
  end
  local ext = base:match('%.([%w]+)$')
  return (ext and file_badges[ext]) or '·'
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
  -- em tela inteira persiste o layout de antes dela, não o vazio
  local snap = state.fullscreen
  local data = {
    sidebar_open = snap and snap.sidebar_open
      or valid_win(state.sidebar_win),
    sidebar_width = snap and snap.sidebar_width
      or valid_win(state.sidebar_win)
        and vim.api.nvim_win_get_width(state.sidebar_win)
      or config().sidebar_width,
    bottom_panel = snap and snap.bottom_panel
      or valid_win(state.bottom_win) and state.bottom_panel or nil,
    bottom_height = snap and snap.bottom_height
      or valid_win(state.bottom_win)
        and vim.api.nvim_win_get_height(state.bottom_win)
      or config().bottom_height,
    ai_width = (snap and snap.ai_width)
      or (valid_win(state.ai_win) and not state.ai_overlay
        and vim.api.nvim_win_get_width(state.ai_win))
      or state.ai_width,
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


-- Faixa de tool windows ---------------------------------------------------
-- Coluna estreita à esquerda, como nas IDEs modernas: cada item
-- abre/fecha sua ferramenta com clique ou Enter, sem tirar o
-- teclado de quem prefere atalho.

local strip_items = {
  { id = 'projeto', icon = 'project', label = 'Projeto' },
  { id = 'buscar', icon = 'search', label = 'Buscar' },
  { id = 'git', icon = 'git', label = 'Git' },
  { id = 'rodar', icon = 'run', label = 'Rodar' },
  { id = 'debug', icon = 'debug', label = 'Depurar' },
  { id = 'problemas', icon = 'problems', label = 'Problemas' },
  { id = 'terminal', icon = 'terminal', label = 'Terminal' },
  { id = 'testes', icon = 'tests', label = 'Testes' },
  { id = 'ia', icon = 'ai', label = 'IA' },
  { id = 'api', icon = 'api', label = 'API' },
  { id = 'db', icon = 'db', label = 'Banco' },
  { id = 'docker', icon = 'docker', label = 'Docker' },
  { id = 'github', icon = 'github', label = 'GitHub' },
}

local strip_ns = vim.api.nvim_create_namespace('grandoj_strip')

local function strip_active(id)
  if id == 'projeto' then
    return valid_win(state.sidebar_win)
  end
  if id == 'ia' then
    return valid_win(state.ai_win)
  end
  local panel = ({ git = 'git', rodar = 'tarefas', debug = 'debug',
    problemas = 'problemas', terminal = 'terminal',
    testes = 'testes' })[id]
  return panel ~= nil and valid_win(state.bottom_win)
    and state.bottom_panel == panel
end

function M.refresh_strip()
  if not valid_buf(state.strip_buf) then
    return
  end
  local ic = icons()
  local lines = { ' GJ_      [×]', '' }
  for _, item in ipairs(strip_items) do
    lines[#lines + 1] = ' ' .. ic[item.icon] .. ' ' .. item.label
  end
  vim.bo[state.strip_buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.strip_buf, 0, -1, false, lines)
  vim.bo[state.strip_buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(state.strip_buf, strip_ns, 0, -1)
  vim.api.nvim_buf_add_highlight(state.strip_buf, strip_ns,
    'GrandoJAccent', 0, 0, -1)
  for i, item in ipairs(strip_items) do
    if strip_active(item.id) then
      local first = 1 + i
      vim.api.nvim_buf_add_highlight(state.strip_buf, strip_ns,
        'GrandoJToolWindowActive', first, 0, -1)
    end
  end
end

local function run_action(id, fallback)
  local ok = require('grandoj.core.actions').run(id,
    { optional_features = config().optional_features })
  if not ok and fallback then
    fallback()
  end
end

function M.strip_activate(id)
  if id == 'projeto' then
    M.toggle_sidebar()
  elseif id == 'buscar' then
    run_action('grandoj.search.everywhere', function()
      require('grandoj.ui.search').open('everywhere')
    end)
  else
    if id == 'ia' then
      -- clique abre/fecha o chat lateral; abrir sem sessão pede
      -- login direto, sem apertar L
      require('grandoj.ui.ai').toggle_panel()
    elseif id == 'api' then
      require('grandoj.http_client').setup(config())
      require('grandoj.ui.http_panel').toggle()
    elseif id == 'db' then
      require('grandoj.db').setup(config())
      require('grandoj.db').toggle_panel()
    elseif id == 'docker' then
      require('grandoj.docker').setup(config())
      require('grandoj.docker').open()
    elseif id == 'github' then
      require('grandoj.github').setup(config())
      require('grandoj.github').open_panel()
    else
      local panel = ({ git = 'git', rodar = 'tarefas', debug = 'debug',
        problemas = 'problemas', terminal = 'terminal',
        testes = 'testes' })[id]
      if panel then
        M.toggle_bottom(panel)
      end
    end
  end
  M.refresh_strip()
end

local function strip_item_at_line(line)
  local idx = line - 2
  if line >= 3 and strip_items[idx] then
    return strip_items[idx].id
  end
  return nil
end

function M.open_strip()
  if state.fullscreen and not state.restoring then M.exit_fullscreen() end
  if not config().ui_toolwindow_bar then
    return nil
  end
  if valid_win(state.strip_win) then
    M.refresh_strip()
    return state.strip_win
  end
  if not valid_buf(state.strip_buf) then
    state.strip_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[state.strip_buf].buftype = 'nofile'
    vim.bo[state.strip_buf].bufhidden = 'hide'
    vim.bo[state.strip_buf].swapfile = false
    vim.bo[state.strip_buf].filetype = 'grandoj-toolwindows'
    vim.api.nvim_buf_set_name(state.strip_buf, 'grandoj://ferramentas')
    local function activate()
      local id = strip_item_at_line(vim.api.nvim_win_get_cursor(0)[1])
      if id then
        M.strip_activate(id)
      end
    end
    vim.keymap.set('n', '<CR>', activate,
      { buffer = state.strip_buf, silent = true,
        desc = 'GrandoJ: abrir ferramenta' })
  end
  vim.cmd('topleft vertical 13split')
  state.strip_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_width(state.strip_win, 13)
  vim.api.nvim_win_set_buf(state.strip_win, state.strip_buf)
  vim.wo[state.strip_win].number = false
  vim.wo[state.strip_win].relativenumber = false
  vim.wo[state.strip_win].signcolumn = 'no'
  vim.wo[state.strip_win].winfixwidth = true
  vim.wo[state.strip_win].wrap = false
  vim.wo[state.strip_win].cursorline = false
  vim.wo[state.strip_win].winhighlight =
    'Normal:GrandoJToolWindowBar,NormalNC:GrandoJToolWindowBar,'
    .. 'EndOfBuffer:GrandoJToolWindowBar'
  M.refresh_strip()
  return state.strip_win
end

---@param pos table getmousepos()
function M.strip_click(pos)
  if pos.line == 1 and (pos.column or 1) >= 11 then
    M.close_strip()
    M.focus_editor()
    return
  end
  local id = strip_item_at_line(pos.line)
  if id then
    M.strip_activate(id)
  end
end

function M.close_strip()
  if valid_win(state.strip_win) then
    vim.api.nvim_win_close(state.strip_win, false)
  end
  state.strip_win = nil
end

local function refresh_splash()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == 'grandoj-splash' then
      local current = vim.api.nvim_get_current_win()
      vim.api.nvim_set_current_win(win)
      require('grandoj.ui.splash').show()
      if valid_win(current) then
        vim.api.nvim_set_current_win(current)
      end
      return
    end
  end
end

-- Sidebar ---------------------------------------------------------------

function M.refresh_sidebar()
  require('grandoj.ui.explorer').refresh()
end

function M.open_sidebar()
  if state.fullscreen and not state.restoring then M.exit_fullscreen() end
  if valid_win(state.sidebar_win) then
    vim.api.nvim_set_current_win(state.sidebar_win)
    -- já aberta pode estar vigiando outro projeto; ressincroniza
    require('grandoj.ui.explorer').refresh()
    require('grandoj.ui.explorer').watch()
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
  if config().ui_toolwindow_bar then
    M.open_strip()
    vim.api.nvim_set_current_win(state.strip_win)
    local width = config().sidebar_width
    if vim.o.columns < 100 then
      width = math.min(width, 20)
    end
    vim.cmd('vertical rightbelow ' .. width .. 'split')
  else
    vim.cmd('topleft vertical ' .. config().sidebar_width .. 'split')
  end
  state.sidebar_win = vim.api.nvim_get_current_win()
  local sidebar_width = config().sidebar_width
  if vim.o.columns < 100 then
    sidebar_width = math.min(sidebar_width, 20)
  end
  vim.api.nvim_win_set_width(state.sidebar_win, sidebar_width)
  if valid_win(state.strip_win) then
    vim.api.nvim_win_set_width(state.strip_win, 13)
  end
  vim.api.nvim_win_set_buf(state.sidebar_win, state.sidebar_buf)
  vim.wo[state.sidebar_win].number = false
  vim.wo[state.sidebar_win].relativenumber = false
  vim.wo[state.sidebar_win].signcolumn = 'no'
  vim.wo[state.sidebar_win].winfixwidth = true
  vim.wo[state.sidebar_win].wrap = false
  vim.wo[state.sidebar_win].winhighlight =
    'Normal:GrandoJPanel,NormalNC:GrandoJPanel,EndOfBuffer:GrandoJPanel'
  vim.wo[state.sidebar_win].winbar = '%#GrandoJPanelTitle# '
    .. icons().project .. ' Projeto %*%=%940001@v:lua.grandoj_close_click@'
    .. '%#GrandoJTabClose# [×] %*%X'
  require('grandoj.ui.explorer').attach(state.sidebar_buf, state.sidebar_win)
  refresh_splash()
  M.refresh_strip()
  M.save()
  return state.sidebar_win
end

function M.close_sidebar()
  require('grandoj.ui.explorer').detach()
  if valid_win(state.sidebar_win) then
    vim.api.nvim_win_close(state.sidebar_win, false)
  end
  state.sidebar_win = nil
  refresh_splash()
  M.refresh_strip()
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
    if panel == 'ia' then
      require('grandoj.ui.ai').attach(buf)
    end
    if panel == 'problemas' then
      vim.keymap.set('n', '<CR>', function()
        M.problemas_click({ line = vim.api.nvim_win_get_cursor(0)[1] })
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

---@param pos table getmousepos() ou { line = n }
function M.problemas_click(pos)
  local item = problemas_items[pos.line]
  if item then
    M.focus_editor()
    vim.api.nvim_win_set_buf(0, item.bufnr)
    vim.api.nvim_win_set_cursor(0, { item.lnum + 1, item.col })
  end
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

local function refresh_ia()
  if package.loaded['grandoj.ui.ai'] then
    require('grandoj.ui.ai').refresh()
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

local panel_labels = {
  terminal = { 'terminal', 'Terminal' },
  problemas = { 'problems', 'Problemas' },
  tarefas = { 'run', 'Rodar' },
  java = { 'project', 'Java' },
  git = { 'git', 'Git' },
  debug = { 'debug', 'Depurar' },
  testes = { 'tests', 'Testes' },
}

bottom_winbar = function(active)
  local ic = icons()
  local parts = {}
  for index, panel in ipairs(panels) do
    local meta = panel_labels[panel]
    local label = ic[meta[1]] .. ' ' .. meta[2]
    local panel_width = valid_win(state.bottom_win)
      and vim.api.nvim_win_get_width(state.bottom_win) or vim.o.columns
    if panel_width < 95 and panel ~= active then
      label = ic[meta[1]]
    elseif panel_width < 95 then
      local short = ({ Terminal = 'Term', Problemas = 'Prob',
        Testes = 'Test' })[meta[2]]
      if short then
        label = ic[meta[1]] .. ' ' .. short
      end
    end
    local hl = panel == active and '%#GrandoJPanelTitle#' or '%#GrandoJMuted#'
    parts[#parts + 1] = '%' .. (920000 + index)
      .. '@v:lua.grandoj_bottom_click@' .. hl .. ' ' .. label .. ' %*%X'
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
  return bar .. '%=%940002@v:lua.grandoj_close_click@'
    .. '%#GrandoJTabClose# [×] %*%X'
end

---@param code integer 920001.. na ordem de panels
function M.bottom_click(code)
  local panel = panels[code - 920000]
  if panel then
    M.open_bottom(panel)
  end
end

---@param panel string|nil terminal|problemas|tarefas|java|git|debug|testes
function M.open_bottom(panel)
  if panel == 'ia' then
    -- compatibilidade: o chat de IA mora na lateral direita
    return M.open_ai()
  end
  if state.fullscreen and not state.restoring then M.exit_fullscreen() end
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
    if valid_win(state.strip_win) or valid_win(state.sidebar_win) then
      M.focus_editor()
      state.editor_win = vim.api.nvim_get_current_win()
      vim.cmd('belowright ' .. config().bottom_height .. 'split')
    else
      vim.cmd('botright ' .. config().bottom_height .. 'split')
    end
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
  if valid_win(state.strip_win) then
    vim.api.nvim_win_set_width(state.strip_win, 13)
  end
  if valid_win(state.sidebar_win) then
    local w = config().sidebar_width
    if vim.o.columns < 100 then w = math.min(w, 20) end
    vim.api.nvim_win_set_width(state.sidebar_win, w)
  end
  refresh_splash()
  M.refresh_strip()
  M.save()
  return state.bottom_win
end

function M.close_bottom()
  if valid_win(state.bottom_win) then
    vim.api.nvim_win_close(state.bottom_win, false)
  end
  state.bottom_win = nil
  refresh_splash()
  M.refresh_strip()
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

-- Chat de IA lateral direito ---------------------------------------------
-- Como o painel de IA das IDEs modernas: coluna à direita do
-- editor, abre/fecha no clique/Alt+7/comando, largura ajustável
-- arrastando a borda (ou < > no chat) e persistida no layout.
-- Em tela estreita (<100 colunas, ex. 80x24) vira sobreposição
-- flutuante à direita para o editor não sumir; fechar devolve o
-- foco ao editor.

local ai_autocmd_done = false

---@return integer largura desejada do chat lateral
function M.ai_width()
  local width = state.ai_width
  if not width then
    local saved = M.load_saved()
    width = saved and tonumber(saved.ai_width) or nil
  end
  width = width or 46
  return math.max(30, math.min(76, width))
end

---@return boolean chat lateral aberto (split ou sobreposição)
function M.is_ai_open()
  return valid_win(state.ai_win)
end

---@return integer|nil win do chat lateral
function M.open_ai()
  if state.fullscreen and not state.restoring then
    M.exit_fullscreen()
  end
  if valid_win(state.ai_win) then
    vim.api.nvim_set_current_win(state.ai_win)
    return state.ai_win
  end
  local current = vim.api.nvim_get_current_win()
  if current ~= state.sidebar_win and current ~= state.strip_win
      and current ~= state.bottom_win then
    state.editor_win = current
  end
  local buf = panel_buffer('ia')
  local width = M.ai_width()
  if vim.o.columns < 100 then
    local float_width = math.min(width, vim.o.columns - 4)
    float_width = math.max(32, float_width)
    state.ai_win = vim.api.nvim_open_win(buf, true, {
      relative = 'editor',
      row = 1,
      col = vim.o.columns - float_width - 1,
      width = float_width,
      height = math.max(10, vim.o.lines - 4),
      style = 'minimal',
      border = 'rounded',
      zindex = 60,
      title = ' ' .. icons().ai .. ' IA · chat · [×] fecha ',
      title_pos = 'left',
    })
    state.ai_overlay = true
  else
    M.focus_editor()
    local split_width = math.min(width,
      math.max(30, vim.o.columns - 50))
    vim.cmd('botright vertical ' .. split_width .. 'split')
    state.ai_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(state.ai_win, buf)
    vim.api.nvim_win_set_width(state.ai_win, split_width)
    state.ai_overlay = false
  end
  vim.wo[state.ai_win].number = false
  vim.wo[state.ai_win].relativenumber = false
  vim.wo[state.ai_win].signcolumn = 'no'
  vim.wo[state.ai_win].winfixwidth = true
  vim.wo[state.ai_win].wrap = true
  vim.wo[state.ai_win].linebreak = true
  vim.wo[state.ai_win].winhighlight =
    'Normal:GrandoJPanel,NormalNC:GrandoJPanel,EndOfBuffer:GrandoJPanel'
  vim.wo[state.ai_win].winbar = '%#GrandoJStatusAccent# '
    .. icons().ai .. ' IA %*%#GrandoJTabInactive# chat %*'
    .. '%=%940003@v:lua.grandoj_close_click@'
    .. '%#GrandoJTabClose# [×] %*%X'
  if not ai_autocmd_done then
    ai_autocmd_done = true
    local group = vim.api.nvim_create_augroup(
      'grandoj_ai_layout', { clear = true })
    vim.api.nvim_create_autocmd('WinResized', {
      group = group,
      callback = function()
        if valid_win(state.ai_win) and not state.ai_overlay then
          local resized = (vim.v.event or {}).windows or {}
          for _, win in ipairs(resized) do
            if win == state.ai_win then
              state.ai_width =
                vim.api.nvim_win_get_width(state.ai_win)
              M.save()
            end
          end
        end
      end,
    })
    vim.api.nvim_create_autocmd('VimResized', {
      group = group,
      callback = function()
        -- cruzou o limiar estreito/largo: refaz split<->overlay
        if valid_win(state.ai_win)
            and state.ai_overlay ~= (vim.o.columns < 100) then
          local was_current =
            vim.api.nvim_get_current_win() == state.ai_win
          vim.api.nvim_win_close(state.ai_win, false)
          state.ai_win = nil
          M.open_ai()
          if not was_current then
            M.focus_editor()
          end
        end
      end,
    })
  end
  refresh_ia()
  refresh_splash()
  M.refresh_strip()
  M.save()
  return state.ai_win
end

---@return boolean fechou
function M.close_ai()
  if not valid_win(state.ai_win) then
    state.ai_win = nil
    state.ai_overlay = false
    return false
  end
  if not state.ai_overlay then
    state.ai_width = vim.api.nvim_win_get_width(state.ai_win)
  end
  vim.api.nvim_win_close(state.ai_win, false)
  state.ai_win = nil
  state.ai_overlay = false
  refresh_splash()
  M.refresh_strip()
  M.focus_editor()
  M.save()
  return true
end

---@return boolean aberto depois do toggle
function M.toggle_ai()
  if valid_win(state.ai_win) then
    M.close_ai()
    return false
  end
  M.open_ai()
  return true
end

---@param delta integer colunas a somar/subtrair
---@return integer largura resultante
function M.resize_ai(delta)
  local width = math.max(30, math.min(76, M.ai_width() + delta))
  state.ai_width = width
  if valid_win(state.ai_win) and not state.ai_overlay then
    vim.api.nvim_win_set_width(state.ai_win, width)
    width = vim.api.nvim_win_get_width(state.ai_win)
    state.ai_width = width
  end
  M.save()
  return width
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
      and state.editor_win ~= state.bottom_win
      and state.editor_win ~= state.ai_win
      and state.editor_win ~= state.strip_win then
    vim.api.nvim_set_current_win(state.editor_win)
    return true
  end
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if win ~= state.sidebar_win and win ~= state.bottom_win
        and win ~= state.ai_win and win ~= state.strip_win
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
  if valid_win(state.ai_win) then
    vim.api.nvim_win_close(state.ai_win, false)
    state.ai_win = nil
    state.ai_overlay = false
  end
  if valid_win(state.bottom_win) then
    vim.api.nvim_win_close(state.bottom_win, false)
    state.bottom_win = nil
  end
  if valid_win(state.sidebar_win) then
    vim.api.nvim_win_close(state.sidebar_win, false)
    state.sidebar_win = nil
  end
  M.close_strip()
  M.focus_editor()
  M.save()
end

function M.toggle_ide()
  if valid_win(state.sidebar_win) or valid_win(state.bottom_win)
      or valid_win(state.ai_win) or valid_win(state.strip_win) then
    M.close_ide()
    return false
  end
  M.open_ide()
  return true
end

-- Tela inteira do editor ---------------------------------------------------
-- Como o "Hide All Tool Windows" das IDEs (Ctrl+Shift+F12): some
-- explorador, faixa de ferramentas, painel inferior, toolbar/abas,
-- breadcrumbs e status bar; o arquivo ocupa a tela toda. Ao sair,
-- o layout anterior volta exatamente como estava.

function M.is_fullscreen()
  return state.fullscreen ~= nil
end

function M.enter_fullscreen()
  if state.fullscreen then
    return true
  end
  M.focus_editor()
  state.fullscreen = {
    sidebar_open = valid_win(state.sidebar_win),
    sidebar_width = valid_win(state.sidebar_win)
      and vim.api.nvim_win_get_width(state.sidebar_win) or nil,
    strip_open = valid_win(state.strip_win),
    bottom_open = valid_win(state.bottom_win),
    bottom_panel = valid_win(state.bottom_win) and state.bottom_panel or nil,
    bottom_height = valid_win(state.bottom_win)
      and vim.api.nvim_win_get_height(state.bottom_win) or nil,
    ai_open = valid_win(state.ai_win),
    ai_width = valid_win(state.ai_win) and not state.ai_overlay
      and vim.api.nvim_win_get_width(state.ai_win)
      or state.ai_width,
    showtabline = vim.o.showtabline,
    laststatus = vim.o.laststatus,
    editor_win = state.editor_win,
  }
  if valid_win(state.ai_win) then
    vim.api.nvim_win_close(state.ai_win, false)
    state.ai_win = nil
    state.ai_overlay = false
  end
  if valid_win(state.bottom_win) then
    vim.api.nvim_win_close(state.bottom_win, false)
    state.bottom_win = nil
  end
  if valid_win(state.sidebar_win) then
    require('grandoj.ui.explorer').detach()
    vim.api.nvim_win_close(state.sidebar_win, false)
    state.sidebar_win = nil
  end
  M.close_strip()
  vim.o.showtabline = 0
  vim.o.laststatus = 0
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative == ''
        and vim.wo[win].winbar:match('GrandoJBreadcrumb') then
      vim.wo[win].winbar = ''
    end
  end
  M.focus_editor()
  M.notify('Tela inteira do editor — Ctrl+Shift+F12 ou ,F volta ao layout')
  return true
end

function M.exit_fullscreen()
  local snap = state.fullscreen
  if not snap then
    return false
  end
  state.fullscreen = nil
  state.restoring = true
  vim.o.showtabline = snap.showtabline
  vim.o.laststatus = snap.laststatus
  if snap.sidebar_open then
    M.open_sidebar()
    if snap.sidebar_width and valid_win(state.sidebar_win) then
      vim.api.nvim_win_set_width(state.sidebar_win, snap.sidebar_width)
    end
  elseif snap.strip_open then
    M.open_strip()
  end
  if snap.bottom_open then
    M.open_bottom(snap.bottom_panel)
    if snap.bottom_height and valid_win(state.bottom_win) then
      vim.api.nvim_win_set_height(state.bottom_win, snap.bottom_height)
    end
  end
  if snap.ai_open then
    if snap.ai_width then
      state.ai_width = snap.ai_width
    end
    M.open_ai()
  end
  state.restoring = false
  if valid_win(snap.editor_win) then
    state.editor_win = snap.editor_win
  end
  M.focus_editor()
  M.update_breadcrumbs()
  M.refresh_strip()
  M.save()
  return true
end

function M.toggle_fullscreen()
  if state.fullscreen then
    return M.exit_fullscreen()
  end
  return M.enter_fullscreen()
end

-- Tabline de buffers e statusline ------------------------------------------

local branch_cache = { cwd = nil, value = nil, at = 0 }
local git_branch -- definido abaixo, usado na toolbar e na status bar

-- Toolbar superior + abas de editor ---------------------------------------
-- Uma linha só (tabline): à esquerda projeto/branch e botões
-- Run/Debug/Search/Git/Terminal clicáveis, depois as abas com
-- ícone, modificado e fechar. Em 80 colunas os rótulos somem e
-- ficam só os ícones, para as abas não serem expulsas.

local toolbar_buttons = {
  { code = 910001, icon = 'project', label = 'Abrir',
    hl = 'GrandoJToolbarButton', action = 'grandoj.project.open' },
  { code = 910002, icon = 'modified', label = 'Salvar',
    hl = 'GrandoJToolbarButton', action = 'grandoj.editor.save' },
  { code = 910003, icon = 'search', label = 'Buscar',
    hl = 'GrandoJToolbarButton', action = 'grandoj.search.everywhere' },
  { code = 910004, icon = 'run', label = 'Rodar',
    hl = 'GrandoJToolbarButton', action = 'grandoj.tasks.run' },
  { code = 910005, icon = 'tests', label = 'Testes',
    hl = 'GrandoJToolbarButton', action = 'grandoj.tasks.test' },
  { code = 910006, icon = 'git', label = 'Git',
    hl = 'GrandoJToolbarButton', action = 'grandoj.git.panel' },
  { code = 910007, icon = 'terminal', label = 'Terminal',
    hl = 'GrandoJToolbarButton', action = 'grandoj.terminal.toggle' },
  { code = 910008, icon = 'ai', label = 'IA',
    hl = 'GrandoJToolbarButton', action = 'grandoj.ai.panel' },
  { code = 910009, icon = 'problems', label = 'Ajuda',
    hl = 'GrandoJToolbarButton', action = 'grandoj.help.open' },
}

function M.toolbar_click(code)
  if code > 800000 and code < 900000 then
    local buf = code - 800000
    if vim.api.nvim_buf_is_valid(buf) then
      M.close_buffer(buf)
    end
    return
  end
  for _, button in ipairs(toolbar_buttons) do
    if button.code == code then
      run_action(button.action, function()
        if button.icon == 'git' then
          M.toggle_bottom('git')
        elseif button.icon == 'terminal' then
          M.toggle_bottom('terminal')
        elseif button.icon == 'search' then
          require('grandoj.ui.search').open('everywhere')
        elseif button.icon == 'run' then
          require('grandoj.ui.tasks').run_main()
        elseif button.icon == 'tests' then
          require('grandoj.ui.tasks').run_kind('test')
        elseif button.label == 'Abrir' then
          require('grandoj.ui.splash').open_folder()
        elseif button.label == 'Salvar' then
          vim.cmd('write')
        elseif button.label == 'Ajuda' then
          require('grandoj.keymaps.help').open()
        elseif button.icon == 'ai' then
          require('grandoj.ui.ai').toggle_panel()
        end
      end)
      return
    end
  end
end

local function project_name()
  local root
  if package.loaded['grandoj.ui.explorer'] then
    local ok, value = pcall(require('grandoj.ui.explorer').root)
    if ok then root = value end
  end
  root = root or vim.fn.getcwd()
  return vim.fn.fnamemodify(root, ':t')
end

function M.tabline()
  local ic = icons()
  local columns = vim.o.columns
  local parts = {}
  if config().ui_toolbar then
    local wide = columns >= 125
    local project = truncate(
      require('grandoj.security').display(project_name()),
      wide and 24 or 12):gsub('%%', '%%%%')
    parts[#parts + 1] = '%#GrandoJToolbarProject# GJ_ ' .. project .. ' %*'
    local branch = git_branch()
    if branch and wide then
      parts[#parts + 1] = '%#GrandoJToolbarButton# ' .. ic.branch
        .. truncate(require('grandoj.security').display(branch), 20)
          :gsub('%%', '%%%%') .. ' %*'
    end
    for _, button in ipairs(toolbar_buttons) do
      local text = ' ' .. ic[button.icon]
        .. (wide and (' ' .. button.label) or '') .. ' '
      parts[#parts + 1] = '%' .. button.code
        .. '@v:lua.grandoj_toolbar_click@%#' .. button.hl .. '#'
        .. text .. '%*%X'
    end
    parts[#parts + 1] = '%#GrandoJToolbar#│%*'
  end
  local current = vim.api.nvim_get_current_buf()
  local tabs = {}
  for _, buf in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
    if vim.bo[buf.bufnr].buftype == '' then
      local name = buf.name ~= '' and vim.fn.fnamemodify(buf.name, ':t')
        or '[sem nome]'
      local group = buf.bufnr == current and '%#GrandoJTabActive#'
        or '%#GrandoJTabInactive#'
      local mark = (buf.changed == 1
        and ('%#GrandoJTabModified#' .. ic.modified .. ' %*') or '')
        .. '%#GrandoJTabClose#' .. ic.close .. '%*'
      tabs[#tabs + 1] = '%' .. buf.bufnr .. '@v:lua.grandoj_tab_click@'
        .. group .. ' ' .. file_icon(name) .. ' '
        .. truncate(require('grandoj.security').display(name), 28)
          :gsub('%%', '%%%%') .. ' %*%X'
        .. '%' .. (800000 + buf.bufnr)
        .. '@v:lua.grandoj_toolbar_click@' .. mark .. ' %X'
    end
  end
  if #tabs == 0 then
    tabs[1] = '%#GrandoJTabInactive# GrandoJ %*'
  end
  parts[#parts + 1] = table.concat(tabs, '')
  if config().ui_toolbar and columns >= 160 then
    parts[#parts + 1] = '%=%#GrandoJToolbarButton# ' .. ic.search
      .. ' Buscar em tudo  Ctrl+Shift+A %*'
  end
  return table.concat(parts, '')
end

-- Breadcrumbs --------------------------------------------------------------
-- Caminho relativo ao projeto + classe/método envolvente, na winbar
-- do editor, como nas IDEs modernas. Detecção textual barata e com
-- cache por buffer/linha: nada de LSP a cada tecla.

local breadcrumb_cache = {}
local breadcrumb_targets = {}

---@param code integer buf * 1000 + indice do segmento
function M.breadcrumb_click(code)
  local buf = math.floor(code / 1000)
  local target = (breadcrumb_targets[buf] or {})[code % 1000]
  if not target or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if target.symbol then
    M.focus_editor()
    vim.api.nvim_win_set_buf(0, buf)
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    for i, line in ipairs(lines) do
      if line:find(target.symbol, 1, true) then
        vim.api.nvim_win_set_cursor(0, { i, 0 })
        break
      end
    end
  elseif target.file then
    M.focus_editor()
    vim.api.nvim_win_set_buf(0, buf)
  elseif target.dir then
    M.open_sidebar()
    local explorer = require('grandoj.ui.explorer')
    local expanded = explorer.expanded()
    local root = explorer.root()
    local rel = target.dir:sub(#root + 2)
    local acc = root
    for part in rel:gmatch('[^/]+') do
      acc = acc .. '/' .. part
      expanded[acc] = true
    end
    explorer.set_expanded(expanded)
    explorer.refresh()
    if valid_win(state.sidebar_win) then
      vim.api.nvim_set_current_win(state.sidebar_win)
      for line, entry in ipairs(explorer.entries()) do
        if entry and entry.path == target.dir then
          vim.api.nvim_win_set_cursor(state.sidebar_win, { line, 0 })
          break
        end
      end
    end
  end
end

local function enclosing_symbol(buf, lnum)
  local patterns = {
    'class%s+([%w_]+)', 'interface%s+([%w_]+)', 'enum%s+([%w_]+)',
    'record%s+([%w_]+)', 'object%s+([%w_]+)',
    'fun%s+([%w_]+)%s*%(', 'def%s+([%w_]+)%s*%(',
    'function%s+([%w_]+)%s*%(', 'func%s+([%w_]+)%s*%(',
    'fn%s+([%w_]+)%s*%(',
    '[%w_<>%[%]]+%s+([%w_]+)%s*%([^)]*%)%s*{',
  }
  if vim.b[buf].grandoj_large_file then
    return nil, nil
  end
  local first = math.max(1, lnum - 300)
  local lines = vim.api.nvim_buf_get_lines(buf, first - 1, lnum, false)
  local found = {}
  for i = #lines, 1, -1 do
    local line = lines[i]
    if #line > 1000 then
      -- Linha minificada: padrão textual nela é quadrático e trava
      -- o redraw. Breadcrumb é enfeite; nunca custa a edição.
      line = ''
    end
    for pi, pattern in ipairs(patterns) do
      local name = line:match(pattern)
      if name and name ~= 'if' and name ~= 'for' and name ~= 'while'
          and name ~= 'return' and name ~= 'new' then
        found[pi <= 5 and 'type' or 'method'] = found[pi <= 5 and 'type'
          or 'method'] or name
        break
      end
    end
    if found.type and found.method then
      break
    end
  end
  return found.type, found.method
end

function M.breadcrumbs(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buf) then
    return ''
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == '' or vim.bo[buf].buftype ~= '' then
    return ''
  end
  local win = vim.api.nvim_get_current_win()
  local lnum = vim.api.nvim_win_get_buf(win) == buf
    and vim.api.nvim_win_get_cursor(win)[1] or 1
  local key = buf .. ':' .. lnum .. ':' .. name
  if breadcrumb_cache.key == key then
    return breadcrumb_cache.value
  end
  local ic = icons()
  local rel = vim.fn.fnamemodify(name, ':~:.')
  local segments = vim.split(rel, '/', { plain = true })
  local parts = {}
  local targets = {}
  local acc = vim.fn.fnamemodify(name, ':h')
  local dirs = {}
  for i = #segments - 1, 1, -1 do
    dirs[i] = acc
    acc = vim.fn.fnamemodify(acc, ':h')
  end
  for i, segment in ipairs(segments) do
    local hl = i == #segments and '%#GrandoJBreadcrumbFile#'
      or '%#GrandoJBreadcrumb#'
    targets[#targets + 1] = i == #segments and { file = name }
      or { dir = dirs[i] }
    parts[#parts + 1] = '%' .. (buf * 1000 + #targets)
      .. '@v:lua.grandoj_breadcrumb_click@' .. hl .. ' '
      .. require('grandoj.security').display(segment):gsub('%%', '%%%%')
      .. ' %*%X'
  end
  local type_name, method = enclosing_symbol(buf, lnum)
  for _, symbol in ipairs({ type_name, method }) do
    if symbol then
      targets[#targets + 1] = { symbol = symbol }
      parts[#parts + 1] = '%#GrandoJBreadcrumb#' .. ic.sep .. '%*'
        .. '%' .. (buf * 1000 + #targets)
        .. '@v:lua.grandoj_breadcrumb_click@%#GrandoJBreadcrumb# '
        .. require('grandoj.security').display(symbol):gsub('%%', '%%%%')
        .. ' %*%X'
    end
  end
  breadcrumb_targets[buf] = targets
  local value = table.concat(parts, '')
  breadcrumb_cache = { key = key, value = value }
  return value
end

function M.update_breadcrumbs()
  if state.fullscreen then
    return
  end
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if win ~= state.sidebar_win and win ~= state.bottom_win
        and win ~= state.ai_win and win ~= state.strip_win
        and vim.api.nvim_win_get_config(win).relative == '' then
      local buf = vim.api.nvim_win_get_buf(win)
      if config().ui_breadcrumbs
          and not vim.bo[buf].filetype:match('^grandoj%-') then
        local bar = M.breadcrumbs(buf)
        if vim.wo[win].winbar ~= bar then
          vim.wo[win].winbar = bar
        end
      elseif vim.wo[win].winbar:match('GrandoJBreadcrumb') then
        vim.wo[win].winbar = ''
      end
    end
  end
end

git_branch = function()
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
  n = 'NAVEGAR', i = 'EDITANDO', v = 'SELECIONANDO',
  V = 'SELECIONANDO', ['\22'] = 'SELECIONANDO',
  c = 'COMANDO', R = 'SUBSTITUINDO', t = 'TERMINAL',
  s = 'SELECIONANDO', S = 'SELECIONANDO',
}

local function focus_label(buf)
  local ft = vim.bo[buf].filetype
  if ft == 'grandoj-sidebar' then return 'Arquivos' end
  if ft == 'grandoj-splash' then return 'Início' end
  if ft == 'grandoj-ia' then return 'IA' end
  if ft == 'grandoj-git' then return 'Git' end
  if ft == 'grandoj-tarefas' then return 'Rodar' end
  if ft == 'grandoj-testes' then return 'Testes' end
  if vim.bo[buf].buftype == 'terminal' then return 'Terminal' end
  if ft:match('^grandoj%-') then return 'Painel' end
  return 'Editor'
end

function M.statusline()
  local raw_mode = vim.api.nvim_get_mode().mode
  local mode = mode_labels[raw_mode] or raw_mode:upper()
  local buf = vim.api.nvim_get_current_buf()
  local focus = focus_label(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  name = name ~= '' and vim.fn.fnamemodify(name, ':~:.') or '[sem nome]'
  local flags = ''
  if vim.bo[buf].modified then
    flags = flags .. ' ● não salvo'
  end
  if vim.bo[buf].readonly then
    flags = flags .. ' [somente leitura]'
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
  -- diagnósticos do buffer, como os contadores da status bar
  local diag = { 0, 0 }
  for _, d in ipairs(vim.diagnostic.get(buf)) do
    if d.severity == vim.diagnostic.severity.ERROR then
      diag[1] = diag[1] + 1
    elseif d.severity == vim.diagnostic.severity.WARN then
      diag[2] = diag[2] + 1
    end
  end
  local diag_text = ''
  if diag[1] > 0 or diag[2] > 0 then
    diag_text = '%#GrandoJDiagError# ' .. icons().problems .. ' ' .. diag[1]
      .. ' %*%#GrandoJDiagWarn# ' .. diag[2] .. ' %*'
  end
  local indent = vim.bo[buf].expandtab
    and ('espaços:' .. vim.bo[buf].shiftwidth) or 'tab'
  local eol = ({ unix = 'LF', dos = 'CRLF', mac = 'CR' })[vim.bo[buf].fileformat]
    or vim.bo[buf].fileformat
  -- 80 colunas: segmentos opcionais saem antes de cortar o modo
  local columns = vim.o.columns
  local hint = raw_mode:sub(1, 1) == 'i'
    and 'Esc navegar · Ctrl+S salvar'
    or (vim.o.columns < 100 and 'F1 ajuda'
      or 'F1 ajuda · Ctrl+Shift+P ações')
  if vim.bo[buf].buftype == 'terminal' then
    hint = 'Alt+F12 editor · [×] fecha'
  elseif focus == 'Início' then
    hint = 'clique ou número · F1 ajuda'
  elseif focus ~= 'Editor' then
    hint = 'Esc editor · [×] fecha'
  end
  local right = diag_text .. (' %s | %s | %d:%d '):format(
    hint, filetype, pos[1], pos[2] + 1)
  if columns < 130 then
    right = diag_text .. (' %s | %d:%d '):format(
      hint, pos[1], pos[2] + 1)
  end
  local right_visible = right:gsub('%%#[^#]*#', ''):gsub('%%[*=]', '')
  local fixed = vim.fn.strdisplaywidth(mode .. ' · ' .. focus) + 4
    + vim.fn.strdisplaywidth(right_visible)
    + vim.fn.strdisplaywidth(flags) + 2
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
  if fixed + extras_width > columns - 8 then
    extras, extras_width = {}, 0
  end
  local name_width = math.max(0, columns - fixed - extras_width)
  local parts = {
    '%#GrandoJStatusMode# ' .. mode .. ' · ' .. focus .. ' %*',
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
    vim.cmd('redrawtabline')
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
        vim.cmd('redrawtabline')
      elseif choice == 'Descartar alteráções' then
        vim.api.nvim_buf_delete(buf, { force = true })
        vim.cmd('redrawtabline')
      end
    end
  )
  return false
end

--- Clique nos [×] visíveis de painéis e janelas do layout.
---@param code integer
function M.close_click(code)
  if code == 940001 then
    M.close_sidebar()
  elseif code == 940002 then
    M.close_bottom()
  elseif code == 940003 then
    M.close_ai()
  elseif code == 940004 then
    M.close_strip()
    M.focus_editor()
  elseif code == 940005 then
    if package.loaded['grandoj.ui.http_panel'] then
      require('grandoj.ui.http_panel').close()
    end
    M.focus_editor()
  elseif code == 940006 then
    if package.loaded['grandoj.db'] then
      require('grandoj.db').close_panel()
    end
    M.focus_editor()
  elseif code == 940007 then
    if package.loaded['grandoj.db_visual'] then
      require('grandoj.db_visual').close()
    end
    M.focus_editor()
  end
end

function M.state()
  return {
    sidebar_open = valid_win(state.sidebar_win),
    bottom_open = valid_win(state.bottom_win),
    bottom_panel = state.bottom_panel,
    sidebar_win = state.sidebar_win,
    bottom_win = state.bottom_win,
    strip_open = valid_win(state.strip_win),
    strip_win = state.strip_win,
    ai_open = valid_win(state.ai_win),
    ai_win = state.ai_win,
    ai_overlay = state.ai_overlay,
    ai_width = valid_win(state.ai_win) and not state.ai_overlay
      and vim.api.nvim_win_get_width(state.ai_win) or M.ai_width(),
    fullscreen = state.fullscreen ~= nil,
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
  if package.loaded['grandoj.ui.ai'] then
    require('grandoj.ui.ai').teardown()
  end
  if package.loaded['grandoj.ui.terminal'] then
    require('grandoj.ui.terminal').teardown()
  end
  if state.fullscreen then
    vim.o.showtabline = state.fullscreen.showtabline
    vim.o.laststatus = state.fullscreen.laststatus
    state.fullscreen = nil
  end
  M.close_ide()
  state.ai_win = nil
  state.ai_overlay = false
  state.strip_buf = nil
  state.bottom_bufs = {}
  state.sidebar_buf = nil
end

return M
