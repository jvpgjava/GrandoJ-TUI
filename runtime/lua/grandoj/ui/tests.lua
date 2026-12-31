--- Painel de testes: hierarquia suite/caso descoberta no projeto,
--- Enter roda o caso, a roda a suite, resultado e duração vêm da
--- execução real das tarefas.
local M = {}

local state = { buf = nil, line_target = {}, suites = {} }

function M.refresh()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local root = require('grandoj.workspace.project').root()
  state.suites = require('grandoj.tests').discover(root)
  local lines = {}
  state.line_target = {}
  local function push(line, target)
    lines[#lines + 1] = line
    if target then state.line_target[#lines] = target end
  end
  push(('Testes de %s'):format(root))
  push('[Rodar testes] clique roda · Enter caso · a suite · o arquivo · [×] fecha')
  local total = 0
  for _, suite in ipairs(state.suites) do
    total = total + #suite.cases
  end
  push(('— Suites (%d) · casos (%d) —'):format(#state.suites, total))
  if #state.suites == 0 then
    push('  Nenhum teste reconhecido ainda.')
    push('  Abra um projeto com testes ou crie um arquivo de teste; R atualiza.')
  end
  for _, suite in ipairs(state.suites) do
    push(('  %s [%s] %s'):format(suite.name, suite.lang,
      vim.fn.fnamemodify(suite.file, ':~:.')),
      { kind = 'suite', suite = suite })
    for _, case in ipairs(suite.cases) do
      push(('    · %s'):format(case.name),
        { kind = 'case', suite = suite, case = case })
    end
  end
  local run = require('grandoj.tasks').last_run()
  if run and run.task.kind == 'test' then
    push(('— Última execução: %s [%s]%s —'):format(run.task.name, run.status,
      run.duration_ms and (' em ' .. run.duration_ms .. ' ms') or ''))
    for _, line in ipairs(run.lines or {}) do
      push('  ' .. line)
    end
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[buf].modifiable = false
  require('grandoj.ui.layout').update_winbar()
end

local function run(target, whole_suite)
  if not target then return false end
  local root = require('grandoj.workspace.project').root()
  local task, err = require('grandoj.tests').run_task(root, target.suite,
    whole_suite and nil or target.case)
  if not task then
    vim.api.nvim_echo({ { tostring(err), 'WarningMsg' } }, true, {})
    return false
  end
  local started = require('grandoj.ui.tasks').run_task(task)
  return started ~= nil
end

---@param pos table getmousepos()
function M.click(pos)
  if pos.line > 0 and state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and pos.line <= vim.api.nvim_buf_line_count(state.buf)
      and vim.api.nvim_win_is_valid(pos.winid) then
    vim.api.nvim_set_current_win(pos.winid)
    vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
    local text = vim.api.nvim_buf_get_lines(
      state.buf, pos.line - 1, pos.line, false)[1] or ''
    if text:find('[Rodar testes]', 1, true)
        and (pos.column or 1) <= 16 then
      require('grandoj.ui.tasks').run_kind('test')
    else
      local target = state.line_target[pos.line]
      if target then run(target, target.kind == 'suite') end
    end
  end
end

---@param buf integer
function M.attach(buf)
  state.buf = buf
  local opts = { buffer = buf, silent = true, nowait = true }
  local function map(key, fn, desc)
    vim.keymap.set('n', key, fn,
      vim.tbl_extend('force', opts, { desc = desc }))
  end
  local function target()
    return state.line_target[vim.api.nvim_win_get_cursor(0)[1]]
  end
  map('<CR>', function() run(target(), false) end,
    'GrandoJ Testes: rodar caso')
  -- clique: roteador central em ui/mouse.lua (primeiro clique age)
  map('a', function() run(target(), true) end,
    'GrandoJ Testes: rodar suite')
  map('o', function()
    local t = target()
    if t then
      require('grandoj.ui.layout').focus_editor()
      vim.cmd('edit ' .. vim.fn.fnameescape(t.suite.file))
      if t.case then
        pcall(vim.api.nvim_win_set_cursor, 0, { t.case.line, 0 })
      end
    end
  end, 'GrandoJ Testes: abrir arquivo')
  map('R', function() M.refresh() end, 'GrandoJ Testes: atualizar')
  map('q', function()
    require('grandoj.ui.layout').close_bottom()
  end, 'GrandoJ Testes: fechar painel')
end

function M.state()
  return { suites = state.suites, line_target = state.line_target }
end

function M.teardown()
  state.buf = nil
  state.line_target = {}
  state.suites = {}
end

return M
