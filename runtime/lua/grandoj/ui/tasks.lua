--- Painel de tarefas: descobertas do projeto, saída ao vivo da
--- execução, status com código e erros clicáveis para arquivo:linha.
--- Enter executa a tarefa ou pula para o erro; c cancela; r repete.
local M = {}

local state = {
  buf = nil,
  line_task = {},
  line_error = {},
}

local kind_labels = {
  run = 'Executar', build = 'Build', test = 'Testes',
  clean = 'Limpeza', other = 'Outras',
}
local kind_order = { 'run', 'build', 'test', 'clean', 'other' }
local status_labels = {
  running = 'rodando', success = 'sucesso', failed = 'falha',
  cancelled = 'cancelada', timeout = 'tempo esgotado',
}

local function tasks()
  return require('grandoj.tasks')
end

---@param buf integer
function M.attach(buf)
  state.buf = buf
  local opts = { buffer = buf, silent = true, nowait = true }
  vim.keymap.set('n', '<CR>', function()
    M.activate()
  end, opts)
  -- clique: roteador central em ui/mouse.lua (primeiro clique age)
  vim.keymap.set('n', 'c', function()
    tasks().cancel()
  end, opts)
  vim.keymap.set('n', 'r', function()
    M.repeat_last()
  end, opts)
  vim.keymap.set('n', 'R', function()
    M.refresh()
  end, opts)
end

---@param pos table getmousepos()
function M.click(pos)
  if pos.line > 0 and state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and pos.line <= vim.api.nvim_buf_line_count(state.buf) then
    if vim.api.nvim_win_is_valid(pos.winid) then
      vim.api.nvim_set_current_win(pos.winid)
      vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
    end
    M.activate(pos.line)
  end
end

function M.refresh()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local mod = tasks()
  local list, errors, root = mod.discover()
  local trust_mod = require('grandoj.workspace.trust')
  local trust = trust_mod.status_label(trust_mod.status(root))
  local lines = {}
  state.line_task = {}
  state.line_error = {}
  local function push(line)
    lines[#lines + 1] = line
    return #lines
  end
  push(('Tarefas de %s (confiança: %s)'):format(root, trust))
  push('Enter executa ou pula para o erro · c cancela · r repete a última · R atualiza')
  for _, err in ipairs(errors) do
    push('  ! ' .. err)
  end
  if #list == 0 then
    push('Nenhuma tarefa descoberta neste projeto.')
    push('Crie .grandoj/tasks.json com cmd em lista de argumentos, ou abra um projeto')
    push('com pom.xml, build.gradle, package.json, Makefile, Cargo.toml, go.mod ou pyproject.toml.')
  end
  local run = mod.last_run()
  if run then
    push('')
    local header = ('— Saída: %s [%s]'):format(
      run.task.name, status_labels[run.status] or run.status)
    if run.exit_code ~= nil then
      header = header .. (' código %d'):format(run.exit_code)
    end
    if run.duration_ms then
      header = header .. (' em %d ms'):format(run.duration_ms)
    end
    if run.summary then
      header = header .. ' — ' .. run.summary
    end
    push(header)
    if run.truncated then
      push(('  (%d linhas antigas omitidas)'):format(run.truncated))
    end
    local first = math.max(1, #run.lines - 200)
    for i = first, #run.lines do
      push('  ' .. run.lines[i])
    end
    if #run.errors > 0 then
      push('— Erros (Enter pula para arquivo:linha) —')
      for _, err in ipairs(run.errors) do
        local line = push(('  %s:%d:%d %s'):format(
          vim.fn.fnamemodify(err.file, ':~:.'), err.lnum, err.col, err.text))
        state.line_error[line] = err
      end
    end
  end

  for _, kind in ipairs(kind_order) do
    local group = {}
    for _, task in ipairs(list) do
      if task.kind == kind then
        group[#group + 1] = task
      end
    end
    if #group > 0 then
      push(('— %s —'):format(kind_labels[kind]))
      for _, task in ipairs(group) do
        local mark = task.readonly and '◌' or task.available and '▸' or '✗'
        local suffix = ''
        if task.readonly then
          suffix = ' (somente leitura)'
        elseif not task.available then
          suffix = (' (ferramenta ausente: %s)'):format(tostring(task.missing))
        elseif task.destructive then
          suffix = ' (destrutiva: pede confirmação)'
        end
        local line = push(('  %s %s%s'):format(mark, task.name, suffix))
        state.line_task[line] = task
        push('      ' .. mod.display_cmd(task))
      end
    end
  end

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[buf].modifiable = false
  require('grandoj.ui.layout').update_winbar()
end

local function run_and_refresh(task)
  local layout = require('grandoj.ui.layout')
  layout.open_bottom('tarefas')
  return tasks().run(task, {
    on_update = function()
      vim.schedule(M.refresh)
    end,
  })
end

---@param task table
---@return table|nil run, string|nil err
function M.run_task(task)
  return run_and_refresh(task)
end

---@param line integer|nil
---@return boolean
function M.activate(line)
  line = line or vim.api.nvim_win_get_cursor(0)[1]
  local err = state.line_error[line]
  if err then
    require('grandoj.ui.layout').focus_editor()
    vim.cmd('edit ' .. vim.fn.fnameescape(err.file))
    pcall(vim.api.nvim_win_set_cursor, 0, { err.lnum, math.max(0, err.col - 1) })
    return true
  end
  local task = state.line_task[line]
  if task then
    run_and_refresh(task)
    return true
  end
  return false
end

---@return boolean
function M.repeat_last()
  local run = tasks().last_run()
  if not run then
    vim.notify('nenhuma tarefa executada ainda', vim.log.levels.WARN, { title = 'GrandoJ' })
    return false
  end
  run_and_refresh(run.task)
  return true
end

--- Shift+F10: tarefa principal ou escolha quando não há nenhuma.
---@return table|nil run, string|nil err
function M.run_main()
  local task = tasks().main_task()
  if not task then
    require('grandoj.ui.layout').open_bottom('tarefas')
    vim.notify('nenhuma tarefa executável descoberta neste projeto',
      vim.log.levels.WARN, { title = 'GrandoJ' })
    return nil, 'nenhuma tarefa'
  end
  return run_and_refresh(task)
end

---@param kind string
---@return table|nil run, string|nil err
function M.run_kind(kind)
  local task = tasks().first_of_kind(kind)
  if not task then
    require('grandoj.ui.layout').open_bottom('tarefas')
    vim.notify('nenhuma tarefa de ' .. kind .. ' descoberta',
      vim.log.levels.WARN, { title = 'GrandoJ' })
    return nil, 'nenhuma tarefa de ' .. kind
  end
  return run_and_refresh(task)
end

---@return table|nil run, string|nil err
function M.run_test_file()
  local task, err = tasks().test_file_task()
  if not task then
    vim.notify(tostring(err), vim.log.levels.WARN, { title = 'GrandoJ' })
    return nil, err
  end
  return run_and_refresh(task)
end

---@return table line_task, table line_error (testes)
function M.mappings()
  return state.line_task, state.line_error
end

--- Executar o arquivo atual como tarefa (mesma confiança).
function M.run_current_file()
  require('grandoj.ui.layout').focus_editor()
  local task, err = tasks().current_file_task()
  if not task then
    require('grandoj.ui.layout').notify(tostring(err), vim.log.levels.WARN)
    return nil, err
  end
  return run_and_refresh(task)
end

function M.teardown()
  state.buf = nil
  state.line_task = {}
  state.line_error = {}
end

return M
