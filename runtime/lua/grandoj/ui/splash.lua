--- Tela inicial guiada do GrandoJ: ações clicáveis em português,
--- recentes úteis e atalhos visíveis. Nada aqui exige decorar
--- comando; clique, número ou Enter fazem a mesma coisa.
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

local actions = {
  { key = '1', id = 'open_folder', label = 'Abrir pasta', hint = 'Ctrl+O' },
  { key = '2', id = 'open_file', label = 'Abrir arquivo', hint = 'Ctrl+Shift+N' },
  { key = '3', id = 'new_file', label = 'Novo arquivo', hint = 'Ctrl+N' },
  { key = '4', id = 'search', label = 'Buscar no projeto', hint = 'Ctrl+Shift+F' },
  { key = '5', id = 'run', label = 'Rodar projeto', hint = 'Shift+F10' },
  { key = '6', id = 'tests', label = 'Rodar testes', hint = 'clique' },
  { key = '7', id = 'git', label = 'Git', hint = 'Alt+9' },
  { key = '8', id = 'terminal', label = 'Terminal', hint = 'Alt+F12' },
  { key = '9', id = 'ai', label = 'IA', hint = 'Alt+7' },
  { key = '0', id = 'help', label = 'Ajuda e atalhos', hint = 'F1' },
}

local state = { buf = nil, targets = {} }

local function center(text, width)
  local w = vim.fn.strdisplaywidth(text)
  if w >= width then return text end
  return string.rep(' ', math.floor((width - w) / 2)) .. text
end

local function truncate(text, width)
  if vim.fn.strdisplaywidth(text) <= width then return text end
  local out = ''
  for _, ch in ipairs(vim.fn.split(text, '\\zs')) do
    if vim.fn.strdisplaywidth(out .. ch) > width - 1 then break end
    out = out .. ch
  end
  return out .. '…'
end

local function root()
  local ok, value = pcall(function()
    return require('grandoj.ui.explorer').root()
  end)
  return ok and value or vim.fn.getcwd()
end

local function useful_recent(file)
  if type(file) ~= 'string' or vim.fn.filereadable(file) ~= 1 then
    return false
  end
  local lower = file:lower()
  if lower:match('/bin/') or lower:match('/obj/')
      or lower:match('/target/') or lower:match('/node_modules/') then
    return false
  end
  return not lower:match('%.(dll|exe|pdb|class|jar|war|zip|tar|gz|png|jpe?g|gif|ico|pdf)$')
end

local function recents(limit)
  local out, seen = {}, {}
  local project_files = require('grandoj.workspace.project').recents()
  for _, file in ipairs(vim.list_extend(project_files, vim.v.oldfiles or {})) do
    if useful_recent(file) and not seen[file] then
      seen[file] = true
      out[#out + 1] = file
      if #out >= limit then break end
    end
  end
  return out
end

local function button(action)
  return ('[%s %s · %s]'):format(action.key, action.label, action.hint)
end

---@param width integer
---@param height integer|nil
---@return string[] lines, table[] marks, table targets
function M.lines(width, height)
  local config = require('grandoj.core').state().config
  height = height or vim.o.lines
  local compact = height <= 27 or width < 72
  local lines, marks, targets = {}, {}, {}
  local function add(text, group)
    lines[#lines + 1] = center(text, width)
    if group then
      marks[#marks + 1] = { line = #lines - 1, group = group }
    end
    return #lines
  end
  if compact then
    add('GJ_  GrandoJ TUI', 'GrandoJSplashLogo')
    add(truncate('Clique numa ação ou aperte o número.', math.max(20, width - 2)), 'GrandoJSplashMuted')
  else
    add('')
    local art = config.icons == 'ascii' and logo_ascii or logo
    for _, row in ipairs(art) do add(row, 'GrandoJSplashLogo') end
    add('GrandoJ TUI', 'GrandoJSplashTitle')
    add('Your terminal. Your IDE.', 'GrandoJAccent')
    add(('versão %s · base %s'):format(
      require('grandoj').version, require('grandoj').base),
      'GrandoJSplashMuted')
    add('')
    add('O que você quer fazer? Clique ou aperte o número.',
      'GrandoJSplashTitle')
  end
  add(truncate('Projeto: ' .. vim.fn.fnamemodify(root(), ':~'),
    math.max(20, width - 4)), 'GrandoJSplashMuted')

  local two_columns = width >= 68
  if two_columns then
    for i = 1, #actions, 2 do
      local left, right = actions[i], actions[i + 1]
      local left_text = button(left)
      local right_text = right and button(right) or ''
      local cell = 34
      local text = left_text .. string.rep(' ',
        math.max(2, cell - vim.fn.strdisplaywidth(left_text))) .. right_text
      local line = add(text, 'GrandoJAccent')
      local indent = math.floor((width - vim.fn.strdisplaywidth(text)) / 2)
      targets[line] = {
        { first = indent + 1,
          last = indent + vim.fn.strdisplaywidth(left_text),
          action = left.id },
      }
      if right then
        targets[line][2] = {
          first = indent + cell + 1,
          last = indent + cell + vim.fn.strdisplaywidth(right_text),
          action = right.id,
        }
      end
    end
  else
    for _, action in ipairs(actions) do
      local text = button(action)
      local line = add(text, 'GrandoJAccent')
      local indent = math.floor((width - vim.fn.strdisplaywidth(text)) / 2)
      targets[line] = { { first = indent + 1,
        last = indent + vim.fn.strdisplaywidth(text), action = action.id } }
    end
  end

  local recent = recents(compact and 2 or 3)
  if #recent > 0 then
    add('Recentes — clique para abrir:', 'GrandoJSplashTitle')
    for _, file in ipairs(recent) do
      local text = truncate(vim.fn.fnamemodify(file, ':~'),
        math.max(20, width - 6))
      local line = add(text, 'GrandoJSplashMuted')
      local indent = math.floor((width - vim.fn.strdisplaywidth(text)) / 2)
      targets[line] = { { first = indent + 1,
        last = indent + vim.fn.strdisplaywidth(text), file = file } }
    end
  end
  add(truncate('Esc arquivos · F1 ajuda · Ctrl+S salva', math.max(20, width - 2)),
    'GrandoJSplashMuted')
  return lines, marks, targets
end

local function run_action(id)
  local actions_registry = require('grandoj.core.actions')
  local optional = require('grandoj.core').state().config.optional_features
  local function run(action_id)
    return actions_registry.run(action_id,
      { optional_features = optional })
  end
  if id == 'open_folder' then
    return M.open_folder()
  elseif id == 'open_file' then
    return M.open_file()
  elseif id == 'new_file' then
    return M.new_file()
  elseif id == 'search' then
    return require('grandoj.ui.search').open('everywhere')
  elseif id == 'run' then
    return run('grandoj.tasks.run')
  elseif id == 'tests' then
    return run('grandoj.tasks.test')
  elseif id == 'git' then
    return require('grandoj.ui.layout').open_bottom('git')
  elseif id == 'terminal' then
    return require('grandoj.ui.layout').open_bottom('terminal')
  elseif id == 'ai' then
    return require('grandoj.ui.ai').toggle_panel()
  elseif id == 'help' then
    return require('grandoj.keymaps.help').open()
  end
end

function M.activate(id)
  return run_action(id)
end

function M.open_folder(start_dir)
  local current = root()
  return require('grandoj.ui.file_picker').open({
    title = 'Abrir pasta do projeto',
    start_dir = start_dir or current,
    project = current,
    directories_only = true,
    on_pick = function(dir)
      require('grandoj.ui.explorer').set_root(dir)
      pcall(vim.cmd, 'cd ' .. vim.fn.fnameescape(dir))
      local layout = require('grandoj.ui.layout')
      layout.open_sidebar()
      layout.focus_editor()
      local buf = vim.api.nvim_get_current_buf()
      if vim.api.nvim_buf_get_name(buf) == ''
          and not vim.bo[buf].modified then
        vim.bo[buf].buftype = ''
        vim.bo[buf].filetype = ''
        vim.bo[buf].modifiable = true
        M.show()
      end
      layout.notify('Projeto aberto: ' .. vim.fn.fnamemodify(dir, ':~'))
    end,
  })
end

function M.open_file(start_dir)
  local current = root()
  return require('grandoj.ui.file_picker').open({
    title = 'Abrir arquivo',
    start_dir = start_dir or current,
    project = current,
    directories_only = false,
    on_pick_dir = function(dir)
      require('grandoj.ui.explorer').set_root(dir)
      pcall(vim.cmd, 'cd ' .. vim.fn.fnameescape(dir))
      require('grandoj.ui.layout').open_sidebar()
      require('grandoj.ui.layout').focus_editor()
    end,
    on_pick = function(path)
      require('grandoj.ui.layout').focus_editor()
      vim.cmd('edit ' .. vim.fn.fnameescape(path))
      require('grandoj.workspace.project').record_recent(path, current)
      if require('grandoj.core').state().config.keymap ~= 'vim' then
        vim.schedule(function() vim.cmd('startinsert') end)
      end
    end,
  })
end

function M.new_file()
  require('grandoj.ui.layout').focus_editor()
  vim.cmd('enew')
  vim.schedule(function() vim.cmd('startinsert') end)
  return true
end

---@param pos table getmousepos()
---@return boolean
function M.click(pos)
  local line_targets = state.targets[pos.line]
  if not line_targets then return false end
  local col = pos.column or 1
  for _, target in ipairs(line_targets) do
    if col >= target.first and col <= target.last then
      if target.file then
        require('grandoj.ui.layout').focus_editor()
        vim.cmd('edit ' .. vim.fn.fnameescape(target.file))
        if require('grandoj.core').state().config.keymap ~= 'vim' then
          vim.schedule(function() vim.cmd('startinsert') end)
        end
      else
        run_action(target.action)
      end
      return true
    end
  end
  return false
end

local function attach(buf)
  state.buf = buf
  local opts = { buffer = buf, silent = true, nowait = true }
  for _, action in ipairs(actions) do
    vim.keymap.set('n', action.key, function()
      run_action(action.id)
    end, vim.tbl_extend('force', opts,
      { desc = 'GrandoJ: ' .. action.label }))
  end
  vim.keymap.set('n', '<CR>', function()
    local line = vim.api.nvim_win_get_cursor(0)[1]
    local target = state.targets[line] and state.targets[line][1]
    if target then
      M.click({ line = line, column = target.first })
    else
      require('grandoj.ui.palette').open()
    end
  end, opts)
  vim.keymap.set('n', '<Esc>', function()
    require('grandoj.ui.layout').open_sidebar()
  end, opts)
  vim.keymap.set('n', 'e', function() M.new_file() end, opts)
  vim.keymap.set('n', 'i', function() M.new_file() end, opts)
  vim.keymap.set('n', 'q', function()
    require('grandoj.ui.layout').open_sidebar()
  end, opts)
end

---@return boolean shown
function M.show()
  local buf = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)
  if name ~= '' or vim.bo[buf].modified
      or (vim.bo[buf].buftype ~= ''
        and vim.bo[buf].filetype ~= 'grandoj-splash') then
    return false
  end
  local width = vim.api.nvim_win_get_width(0)
  local height = vim.api.nvim_win_get_height(0)
  local lines, marks, targets = M.lines(width, height)
  state.targets = targets
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'grandoj-splash'
  lines = require('grandoj.security').lines(lines)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local ns = vim.api.nvim_create_namespace('grandoj_splash')
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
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
  vim.wo.cursorline = true
  vim.wo.wrap = false
  attach(buf)
  for line in pairs(targets) do
    pcall(vim.api.nvim_win_set_cursor, 0, { line, 0 })
    break
  end
  return true
end

--- Tela mínima do Lite, também acionável e sem intro upstream.
---@return boolean shown
function M.show_minimal()
  local buf = vim.api.nvim_get_current_buf()
  if vim.api.nvim_buf_get_name(buf) ~= '' or vim.bo[buf].modified
      or vim.bo[buf].buftype ~= '' then
    return false
  end
  local width = vim.api.nvim_win_get_width(0)
  local lines = {
    '', center('GJ_  GrandoJ TUI', width),
    center('[1 Abrir pasta]  [2 Abrir arquivo]  [3 Novo arquivo]', width),
    center('[4 Buscar]  [8 Terminal]  [0 Ajuda]', width),
    center('Clique ou aperte o número · Esc arquivos', width),
  }
  state.targets = {
    [3] = {
      { first = math.max(1, math.floor((width - 51) / 2) + 1),
        last = math.max(1, math.floor((width - 51) / 2) + 16),
        action = 'open_folder' },
      { first = math.max(1, math.floor((width - 51) / 2) + 19),
        last = math.max(1, math.floor((width - 51) / 2) + 36),
        action = 'open_file' },
      { first = math.max(1, math.floor((width - 51) / 2) + 39),
        last = math.max(1, math.floor((width - 51) / 2) + 54),
        action = 'new_file' },
    },
  }
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'grandoj-splash'
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[buf].modifiable = false
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.signcolumn = 'no'
  vim.wo.cursorline = true
  vim.wo.wrap = false
  attach(buf)
  return true
end

function M.maybe_show_dir()
  local config = require('grandoj.core').state().config
  if not config.splash or not config.optional_features then
    return M.show_minimal()
  end
  return M.show()
end

function M.maybe_show()
  local config = require('grandoj.core').state().config
  if vim.fn.argc() > 0 then return false end
  if not config.splash or not config.optional_features then
    return M.show_minimal()
  end
  return M.show()
end

function M.state()
  return { buf = state.buf, targets = state.targets }
end

return M
