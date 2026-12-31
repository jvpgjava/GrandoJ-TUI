--- Pesquisa universal: uma entrada só para arquivos, conteúdo,
--- ações, buffers e recentes, agrupados e navegáveis por teclado e
--- clique, com preview e busca de conteúdo assíncrona cancelável.
local M = {}

local scopes = {
  everywhere = 'Pesquisa universal',
  files = 'Arquivos',
  content = 'Conteúdo do projeto',
  actions = 'Ações',
  recents = 'Recentes',
  symbols = 'Símbolos',
}
local scope_order = { 'everywhere', 'files', 'content', 'actions', 'recents', 'symbols' }

local state = {
  open = false,
  scope = 'everywhere',
  query = '',
  groups = {}, -- { { title, items } }
  flat = {}, -- itens selecionáveis na ordem renderizada
  selected = 1,
  generation = 0,
  handle = nil,
  timer = nil,
  regex = false,
  show_hidden = nil,
  status = '',
  input_buf = nil,
  input_win = nil,
  results_buf = nil,
  results_win = nil,
  preview_buf = nil,
  preview_win = nil,
  root = nil,
}

local function config()
  return require('grandoj.core').state().config
end

local function valid(win)
  return win ~= nil and vim.api.nvim_win_is_valid(win)
end

local function close_win(win)
  if valid(win) then
    vim.api.nvim_win_close(win, true)
  end
end

function M.close()
  state.generation = state.generation + 1
  if state.handle then
    state.handle.cancel()
    state.handle = nil
  end
  if state.timer then
    state.timer:stop()
    state.timer:close()
    state.timer = nil
  end
  close_win(state.preview_win)
  close_win(state.results_win)
  close_win(state.input_win)
  state.preview_win, state.results_win, state.input_win = nil, nil, nil
  state.preview_buf, state.results_buf, state.input_buf = nil, nil, nil
  state.open = false
  state.groups, state.flat = {}, {}
end

function M.is_open()
  return state.open and valid(state.input_win)
end

function M.state()
  return state
end

function M.results()
  return state.flat
end

local function group(title, items)
  if #items > 0 then
    state.groups[#state.groups + 1] = { title = title, items = items }
  end
end

local function render()
  if not (state.results_buf and vim.api.nvim_buf_is_valid(state.results_buf)) then
    return
  end
  local lines, flat, line_of = {}, {}, {}
  for _, g in ipairs(state.groups) do
    lines[#lines + 1] = '— ' .. g.title .. ' —'
    for _, item in ipairs(g.items) do
      flat[#flat + 1] = item
      line_of[#flat] = #lines + 1
      local detail = item.detail or ''
      if item.kind == 'content' then
        lines[#lines + 1] = ('  %s  %s'):format(item.label, detail)
      elseif detail ~= '' and detail ~= item.label then
        lines[#lines + 1] = ('  %s  ·  %s'):format(item.label, detail)
      else
        lines[#lines + 1] = '  ' .. item.label
      end
    end
  end
  if #flat == 0 then
    lines[#lines + 1] = state.query == '' and 'Digite para pesquisar.'
      or 'Nada encontrado para "' .. state.query .. '".'
  end
  if state.status ~= '' then
    lines[#lines + 1] = state.status
  end
  state.flat, state.line_of = flat, line_of
  if state.selected > #flat then
    state.selected = math.max(1, #flat)
  end
  vim.bo[state.results_buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.results_buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[state.results_buf].modifiable = false
  if valid(state.results_win) then
    local height = math.min(math.max(#lines, 3), math.max(6, vim.o.lines - 8))
    vim.api.nvim_win_set_height(state.results_win, height)
    if valid(state.preview_win) then
      vim.api.nvim_win_set_height(state.preview_win, height)
    end
    if line_of[state.selected] then
      pcall(vim.api.nvim_win_set_cursor, state.results_win, { line_of[state.selected], 0 })
    end
  end
  M.update_preview()
end

function M.update_preview()
  if not valid(state.preview_win) then
    return
  end
  local item = state.flat[state.selected]
  local lines = {}
  if item and item.path and vim.fn.filereadable(item.path) == 1 then
    local stat = vim.uv.fs_stat(item.path)
    if stat and stat.size > 2 * 1024 * 1024 then
      lines = { '(arquivo grande demais para preview)' }
    else
      local all = vim.fn.readfile(item.path, '', 400)
      local center = item.lnum or 1
      local first = math.max(1, center - 6)
      local security = require('grandoj.security')
      local env_file = security.is_env_file(item.path)
        or require('grandoj.ai_attach').is_secret_path(item.path)
      for i = first, math.min(#all, first + 24) do
        local marker = i == center and '>' or ' '
        local text = env_file and security.mask_env_line(all[i]) or all[i]
        lines[#lines + 1] = ('%s %4d %s'):format(marker, i, text)
      end
      if #lines == 0 then
        lines = { '(arquivo vazio)' }
      end
    end
  elseif item and item.kind == 'action' then
    lines = { item.label, '', item.detail or '' }
  else
    lines = { '(sem preview)' }
  end
  vim.bo[state.preview_buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.preview_buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[state.preview_buf].modifiable = false
end

local function collect_immediate()
  local search = require('grandoj.search')
  local root, query = state.root, state.query
  local limit = config().search_limit or 200
  state.groups = {}
  if state.scope == 'everywhere' or state.scope == 'files' then
    group('Arquivos', search.file_items(root, query, {
      show_hidden = state.show_hidden,
      limit = state.scope == 'files' and limit or 12,
    }))
  end
  -- Conteúdo entra de forma assíncrona logo após os arquivos.
  state.content_group = nil
  if state.scope == 'everywhere' or state.scope == 'actions' then
    group('Ações', search.action_items(query, { limit = state.scope == 'actions' and limit or 8 }))
  end
  if state.scope == 'symbols' or (state.scope == 'everywhere' and query ~= '') then
    group('Símbolos', require('grandoj.lsp').symbol_items(query))
  end
  if state.scope == 'everywhere' or state.scope == 'recents' then
    group('Buffers abertos', search.buffer_items(query, { limit = 8 }))
    group('Recentes', search.recent_items(query, {
      limit = state.scope == 'recents' and limit or 8,
    }))
  end
end

local function run_search()
  if not M.is_open() then
    return
  end
  state.generation = state.generation + 1
  local generation = state.generation
  if state.handle then
    state.handle.cancel()
    state.handle = nil
  end
  state.selected = 1
  collect_immediate()
  local wants_content = state.scope == 'everywhere' or state.scope == 'content'
  if wants_content and state.query ~= '' then
    state.status = 'pesquisando conteúdo…'
    render()
    local search = require('grandoj.search')
    state.handle = search.content_search_async(state.root, state.query, {
      regex = state.regex,
      show_hidden = state.show_hidden,
      limit = config().search_limit or 200,
      timeout_ms = config().search_timeout_ms or 10000,
    }, function(result)
      if generation ~= state.generation or not M.is_open() then
        return -- resultado antigo nunca sobrescreve consulta nova
      end
      state.handle = nil
      local notes = { 'conteúdo: ' .. (result.engine or '') }
      if result.truncated then
        notes[#notes + 1] = 'resultados limitados'
      end
      if result.timed_out then
        notes[#notes + 1] = 'tempo esgotado'
      end
      if (result.skipped_binary or 0) > 0 then
        notes[#notes + 1] = result.skipped_binary .. ' binário(s) ignorado(s)'
      end
      if (result.skipped_symlinks or 0) > 0 then
        notes[#notes + 1] = result.skipped_symlinks .. ' symlink(s) fora do projeto não seguido(s)'
      end
      state.status = table.concat(notes, ' · ')
      -- insere o grupo de conteúdo após Arquivos
      local insert_at = 1
      for i, g in ipairs(state.groups) do
        if g.title == 'Arquivos' then
          insert_at = i + 1
        end
      end
      if #(result.items or {}) > 0 then
        table.insert(state.groups, insert_at, { title = 'Conteúdo', items = result.items })
      end
      render()
    end)
  else
    state.status = ''
    render()
  end
end

local function schedule_search()
  if state.timer then
    state.timer:stop()
  else
    state.timer = vim.uv.new_timer()
  end
  state.timer:start(120, 0, vim.schedule_wrap(run_search))
end

function M.set_query(query)
  state.query = query or ''
  if state.input_buf and vim.api.nvim_buf_is_valid(state.input_buf) then
    vim.api.nvim_buf_set_lines(state.input_buf, 0, -1, false, { state.query })
  end
  run_search()
end

function M.select(delta)
  if #state.flat == 0 then
    return
  end
  state.selected = math.min(#state.flat, math.max(1, state.selected + delta))
  if valid(state.results_win) and state.line_of[state.selected] then
    pcall(vim.api.nvim_win_set_cursor, state.results_win, { state.line_of[state.selected], 0 })
  end
  M.update_preview()
  return state.flat[state.selected]
end

function M.open_selected()
  local item = state.flat[state.selected]
  if not item then
    return nil
  end
  local query, scope = state.query, state.scope
  M.close()
  vim.cmd('stopinsert')
  require('grandoj.search').record_history(query, scope)
  if item.kind == 'action' then
    local ok, err = require('grandoj.core.actions').run(item.action_id, {
      optional_features = config().optional_features,
    })
    if not ok then
      require('grandoj.ui.layout').notify(tostring(err), vim.log.levels.WARN)
    end
    return item
  end
  require('grandoj.ui.layout').focus_editor()
  if item.kind == 'buffer' and item.bufnr and vim.api.nvim_buf_is_valid(item.bufnr) then
    vim.api.nvim_win_set_buf(0, item.bufnr)
  elseif item.path then
    vim.cmd('edit ' .. vim.fn.fnameescape(item.path))
    require('grandoj.workspace.project').record_recent(item.path, state.root)
  end
  if item.lnum then
    pcall(vim.api.nvim_win_set_cursor, 0, { item.lnum, math.max(0, (item.col or 1) - 1) })
    vim.cmd('normal! zz')
  end
  if config().keymap ~= 'vim' and vim.bo.buftype == '' then
    vim.schedule(function() vim.cmd('startinsert') end)
  end
  return item
end

local function cycle_scope()
  local index = 1
  for i, scope in ipairs(scope_order) do
    if scope == state.scope then
      index = i
    end
  end
  state.scope = scope_order[index % #scope_order + 1]
  if valid(state.input_win) then
    vim.api.nvim_win_set_config(state.input_win, { title = ' ' .. scopes[state.scope] .. ' ' })
  end
  run_search()
end

---@param scope string|nil everywhere|files|content|actions|recents
---@param query string|nil consulta inicial
---@param pos table getmousepos()
function M.click(pos)
  if pos.winid == state.results_win and pos.line > 0 then
    for index, line in pairs(state.line_of or {}) do
      if line == pos.line then
        state.selected = index
        M.open_selected()
        return
      end
    end
  end
end

function M.open(scope, query)
  M.close()
  state.scope = scopes[scope] and scope or 'everywhere'
  state.query = query or ''
  state.regex = false
  state.show_hidden = config().search_show_hidden == true
  state.root = require('grandoj.ui.explorer').root()
  state.selected = 1
  state.status = ''
  state.open = true

  local float = require('grandoj.ui.float')
  local width = math.min(110, math.max(40, vim.o.columns - 8))
  local row = 1
  -- entrada (3 com borda) + resultados cabem acima da statusline
  local results_height = math.max(3, vim.o.lines - row - 9)
  width, results_height, row = float.geometry(width, results_height, row)
  local col = math.max(0, math.floor((vim.o.columns - width - 2) / 2))
  local with_preview = vim.o.columns >= 110
  local results_width = with_preview and math.floor(width * 0.58) or width

  state.input_buf = vim.api.nvim_create_buf(false, true)
  vim.bo[state.input_buf].buftype = 'nofile'
  vim.bo[state.input_buf].bufhidden = 'wipe'
  vim.bo[state.input_buf].swapfile = false
  vim.bo[state.input_buf].filetype = 'grandoj-search'
  vim.api.nvim_buf_set_lines(state.input_buf, 0, -1, false, { state.query })
  state.input_win = vim.api.nvim_open_win(state.input_buf, true, {
    relative = 'editor',
    width = width,
    height = 1,
    row = row,
    col = col,
    style = 'minimal',
    border = 'rounded',
    title = ' ' .. scopes[state.scope] .. ' · digite · [×] fecha ',
    title_pos = 'center',
  })
  vim.wo[state.input_win].wrap = false
  vim.wo[state.input_win].winhighlight = 'Normal:NormalFloat'

  state.results_buf = vim.api.nvim_create_buf(false, true)
  vim.bo[state.results_buf].buftype = 'nofile'
  vim.bo[state.results_buf].bufhidden = 'wipe'
  vim.bo[state.results_buf].swapfile = false
  vim.bo[state.results_buf].filetype = 'grandoj-search-results'
  state.results_win = vim.api.nvim_open_win(state.results_buf, false, {
    relative = 'editor',
    width = results_width,
    height = results_height,
    row = row + 3,
    col = col,
    style = 'minimal',
    border = 'rounded',
    title = ' Resultados · clique abre · [×] fecha ',
    title_pos = 'center',
  })
  vim.wo[state.results_win].cursorline = true
  vim.wo[state.results_win].winhighlight = 'Normal:NormalFloat,CursorLine:GrandoJPaletteSel'
  vim.wo[state.results_win].wrap = false

  if with_preview then
    state.preview_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[state.preview_buf].buftype = 'nofile'
    vim.bo[state.preview_buf].bufhidden = 'wipe'
    vim.bo[state.preview_buf].swapfile = false
    state.preview_win = vim.api.nvim_open_win(state.preview_buf, false, {
      relative = 'editor',
      width = width - results_width - 2,
      height = results_height,
      row = row + 3,
      col = col + results_width + 2,
      style = 'minimal',
      border = 'rounded',
      title = ' Prévia ',
      title_pos = 'center',
    })
    vim.wo[state.preview_win].winhighlight = 'Normal:NormalFloat'
    vim.wo[state.preview_win].wrap = false
  end

  local group = vim.api.nvim_create_augroup('grandoj_search', { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChangedI', 'TextChanged' }, {
    group = group,
    buffer = state.input_buf,
    callback = function()
      local line = vim.api.nvim_buf_get_lines(state.input_buf, 0, 1, false)[1] or ''
      if line ~= state.query then
        state.query = line
        schedule_search()
      end
    end,
  })

  local opts = { buffer = state.input_buf, silent = true, nowait = true }
  for _, key in ipairs({ '<Down>', '<C-n>' }) do
    vim.keymap.set({ 'i', 'n' }, key, function()
      M.select(1)
    end, opts)
  end
  for _, key in ipairs({ '<Up>', '<C-p>' }) do
    vim.keymap.set({ 'i', 'n' }, key, function()
      M.select(-1)
    end, opts)
  end
  vim.keymap.set({ 'i', 'n' }, '<CR>', function()
    M.open_selected()
  end, opts)
  vim.keymap.set({ 'i', 'n' }, '<Esc>', M.close, opts)
  vim.keymap.set({ 'i', 'n' }, '<F2>', cycle_scope, opts)
  vim.keymap.set({ 'i', 'n' }, '<C-r>', function()
    state.regex = not state.regex
    require('grandoj.ui.layout').notify(
      'busca de conteúdo: ' .. (state.regex and 'regex' or 'literal'),
      vim.log.levels.INFO
    )
    run_search()
  end, opts)
  vim.keymap.set('n', 'q', M.close, opts)
  vim.keymap.set({ 'i', 'n' }, '<LeftMouse>', function()
    local pos = vim.fn.getmousepos()
    if pos.winid == state.input_win and pos.line == 0 then
      M.close()
    elseif pos.winid == state.results_win then
      M.click(pos)
    else
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(
        '<LeftMouse>', true, false, true), 'n', false)
    end
  end, opts)

  local ropts = { buffer = state.results_buf, silent = true, nowait = true }
  vim.keymap.set('n', '<CR>', function()
    M.open_selected()
  end, ropts)
  vim.keymap.set('n', '<Esc>', M.close, ropts)
  vim.keymap.set('n', 'q', M.close, ropts)
  -- clique: roteador central em ui/mouse.lua (primeiro clique age)

  vim.api.nvim_set_current_win(state.input_win)
  vim.cmd('startinsert!')
  run_search()
  return state.input_win
end

--- Substituir no projeto com preview e confirmação por arquivo.
function M.replace_prompt()
  local root = require('grandoj.ui.explorer').root()
  vim.ui.input({ prompt = 'Substituir no projeto (literal): ' }, function(query)
    if not query or query == '' then
      return
    end
    vim.ui.input({ prompt = ('Substituir "%s" por: '):format(query) }, function(replacement)
      if replacement == nil then
        return
      end
      local summary = require('grandoj.search').replace_in_project(root, query, replacement, {
        show_hidden = config().search_show_hidden == true,
        limit = 5000,
        confirm = function(rel, count, preview)
          local msg = require('grandoj.security').display(
            ('%s: %d ocorrência(s)\n%s\nSubstituir neste arquivo?'):format(
              rel, count, table.concat(preview, '\n')))
          local choice = vim.fn.confirm(msg, '&Sim\n&Não\n&Cancelar', 2)
          if choice == 3 then
            return 'cancel'
          end
          return choice == 1
        end,
      })
      require('grandoj.search').record_history(query, 'replace')
      local msg = ('substituição: %d arquivo(s), %d ocorrência(s)'):format(
        summary.files_changed,
        summary.replacements
      )
      if #summary.skipped_modified > 0 then
        msg = msg .. (' · pulado(s) por buffer modificado: %s'):format(
          table.concat(summary.skipped_modified, ', ')
        )
      end
      require('grandoj.ui.layout').notify(msg, vim.log.levels.INFO)
    end)
  end)
end

function M.teardown()
  M.close()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_search')
end

return M
