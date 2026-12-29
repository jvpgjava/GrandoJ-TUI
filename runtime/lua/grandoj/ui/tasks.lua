--- Painel de tarefas: descobertas do projeto e cada execução
--- simultânea com status, saída ao vivo e erros clicáveis próprios
--- para arquivo:linha. Enter executa a tarefa (em paralelo com as
--- que já rodam) ou pula para o erro; c cancela a execução sob o
--- cursor, C cancela todas, r repete a sob o cursor (ou a última).
local M = {}

local OUTPUT_TAIL = 40 -- linhas de saída por execução no painel

local state = {
  buf = nil,
  line_task = {},
  line_error = {},
  line_run = {}, -- linha -> execução (cabeçalho, saída e erros dela)
  refresh_pending = false,
  unsubscribe = nil,
  coverage_tried_root = nil,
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

local run_and_refresh -- definido abaixo, usado pelas teclas

--- Refresh coalescido: várias tarefas despejando saída ao mesmo
--- tempo geram um redesenho só por volta do loop.
local function schedule_refresh()
  if state.refresh_pending then
    return
  end
  state.refresh_pending = true
  vim.schedule(function()
    state.refresh_pending = false
    M.refresh()
  end)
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
    M.cancel_current()
  end, opts)
  vim.keymap.set('n', 'C', function()
    local count = tasks().cancel_all()
    vim.notify(('%d tarefa(s) cancelada(s)'):format(count),
      vim.log.levels.INFO, { title = 'GrandoJ' })
    schedule_refresh()
  end, opts)
  vim.keymap.set('n', 'r', function()
    M.repeat_current()
  end, opts)
  vim.keymap.set('n', 'R', function()
    M.refresh()
  end, opts)
  -- saída de qualquer execução redesenha o painel, tenha ela
  -- nascido aqui, por atalho ou pelo agente
  if not state.unsubscribe then
    state.unsubscribe = tasks().on_change(schedule_refresh)
  end
  -- :GrandoJCoverage mora em grandoj.coverage (lazy: só carrega no
  -- uso); o comando nasce aqui para existir sem custo de abertura
  vim.api.nvim_create_user_command('GrandoJCoverage', function(cmd)
    require('grandoj.coverage').command(cmd.fargs)
    schedule_refresh()
  end, {
    nargs = '*',
    complete = function()
      return { 'import', 'auto', 'clear', 'summary' }
    end,
    desc = 'Cobertura: importar relatório, limpar ou resumo',
  })
end

--- Execução sob o cursor (cabeçalho, saída ou erro dela).
---@param line integer|nil
---@return table|nil run
function M.run_at(line)
  line = line or vim.api.nvim_win_get_cursor(0)[1]
  return state.line_run[line]
end

--- c: cancela só a execução sob o cursor; fora de uma, a mais
--- recente rodando. As outras simultâneas seguem.
---@param line integer|nil
---@return boolean
function M.cancel_current(line)
  local run = M.run_at(line)
  local cancelled = tasks().cancel(run)
  if not cancelled then
    vim.notify(run and 'essa execução já terminou' or 'nenhuma tarefa rodando',
      vim.log.levels.WARN, { title = 'GrandoJ' })
  end
  schedule_refresh()
  return cancelled
end

--- r: repete a execução sob o cursor; fora de uma, a última.
---@param line integer|nil
---@return boolean
function M.repeat_current(line)
  local run = M.run_at(line) or tasks().last_run()
  if not run then
    vim.notify('nenhuma tarefa executada ainda', vim.log.levels.WARN, { title = 'GrandoJ' })
    return false
  end
  run_and_refresh(run.task)
  return true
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
  state.line_run = {}
  local function push(line, run)
    lines[#lines + 1] = line
    if run then
      state.line_run[#lines] = run
    end
    return #lines
  end
  push(('Tarefas de %s (confiança: %s)'):format(root, trust))
  push('Enter executa (em paralelo) ou pula para o erro · c cancela a execução · '
    .. 'C cancela todas · r repete · R atualiza')
  for _, err in ipairs(errors) do
    push('  ! ' .. err)
  end
  -- cobertura: auto-detecta uma vez por root (só confiável, dentro
  -- de grandoj.coverage); resumo aparece sem abrir outro painel
  local core = package.loaded['grandoj.core']
  local lite = core and core.state().config.mode == 'lite'
  if not lite and state.coverage_tried_root ~= root then
    state.coverage_tried_root = root
    pcall(function()
      require('grandoj.coverage').auto_import(root)
    end)
  end
  local coverage = package.loaded['grandoj.coverage']
  if coverage and coverage.current() and coverage.current().root == root then
    push(coverage.summary_lines()[1]
      .. ' · :GrandoJCoverage summary|import <arquivo>|clear')
  end
  if #list == 0 then
    push('Nenhuma tarefa descoberta neste projeto.')
    push('Crie .grandoj/tasks.json com cmd em lista de argumentos, ou abra um projeto')
    push('com pom.xml, build.gradle, package.json, Makefile, Cargo.toml, go.mod ou pyproject.toml.')
  end
  local runs = mod.runs()
  if #runs > 0 then
    push('')
    push(('— Execuções: %d rodando (limite simultâneo %d) —')
      :format(mod.running_count(), mod.max_parallel()))
    -- mais recente primeiro; cada uma com status, saída e erros
    for index = #runs, 1, -1 do
      local run = runs[index]
      local mark = run.status == 'running' and '●'
        or run.status == 'success' and '✓' or '✗'
      local header = ('%s #%d %s [%s]'):format(mark, run.id,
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
      push(header, run)
      local omitted = (run.truncated or 0)
        + math.max(0, #run.lines - OUTPUT_TAIL)
      if omitted > 0 then
        push(('    (%d linhas antigas omitidas)'):format(omitted), run)
      end
      local first = math.max(1, #run.lines - OUTPUT_TAIL + 1)
      for i = first, #run.lines do
        push('    ' .. run.lines[i], run)
      end
      if #run.errors > 0 then
        push('    Erros (Enter pula para arquivo:linha):', run)
        for _, err in ipairs(run.errors) do
          local line = push(('      %s:%d:%d %s'):format(
            vim.fn.fnamemodify(err.file, ':~:.'), err.lnum, err.col, err.text), run)
          state.line_error[line] = err
        end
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

run_and_refresh = function(task)
  local layout = require('grandoj.ui.layout')
  layout.open_bottom('tarefas')
  -- o redesenho vem do on_change registrado no attach
  return tasks().run(task)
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

--- Repete uma execução específica (nova, em paralelo).
---@param run table
---@return table|nil run, string|nil err
function M.repeat_run(run)
  return run_and_refresh(run.task)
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

---@return table line_task, table line_error, table line_run (testes)
function M.mappings()
  return state.line_task, state.line_error, state.line_run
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
  if state.unsubscribe then
    state.unsubscribe()
    state.unsubscribe = nil
  end
  state.buf = nil
  state.line_task = {}
  state.line_error = {}
  state.line_run = {}
  state.coverage_tried_root = nil
end

return M
