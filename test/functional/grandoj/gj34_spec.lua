local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code) return api.nvim_exec_lua(code, {}) end

describe('grandoj tarefas simultaneas e cobertura', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false,
      trust_prompt = false })]])
    lua([[vim.wait(80)]])
    api.nvim_command('enew!')
  end)

  it('duas tarefas reais ao mesmo tempo, limite e cancelar uma so', function()
    local out = lua([==[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      require('grandoj.workspace.trust').allow(root)
      local tasks = require('grandoj.tasks')
      local function mk(name, code)
        return { id = 'teste:' .. name, name = name, source = 'teste',
          root = root, cwd = root, kind = 'other', available = true,
          env = {}, cmd = { 'python3', '-c', code } }
      end
      local a = tasks.run(mk('longa',
        'import time; print("inicio-a", flush=True); time.sleep(30)'))
      local b = tasks.run(mk('curta',
        'import time; time.sleep(1.5); print("fim-b", flush=True)'))
      local both_running = tasks.running_count() == 2
        and a.status == 'running' and b.status == 'running'
        and a.id ~= b.id and tasks.is_running()
      -- limite configurável barra a terceira sem matar as outras
      tasks.set_max_parallel(2)
      local third, third_err = tasks.run(mk('terceira', 'print(1)'))
      local limited = third == nil and third_err:match('limite de 2') ~= nil
        and tasks.running_count() == 2
      -- cancelar a longa não mata a curta
      local cancelled = tasks.cancel(a.id)
      vim.wait(5000, function() return a.status ~= 'running' end, 20)
      local b_survived = b.status == 'running'
      vim.wait(8000, function() return b.status ~= 'running' end, 20)
      tasks.set_max_parallel(nil)
      return {
        both_running = both_running, limited = limited,
        cancelled = cancelled, a_status = a.status,
        b_survived = b_survived, b_status = b.status,
        b_output = table.concat(b.lines, '\n'),
        a_output = table.concat(a.lines, '\n'),
        running_after = tasks.running_count(),
        runs = #tasks.runs(), last_is_b = tasks.last_run() == b,
        default_limit = tasks.max_parallel(),
      }
    ]==])
    eq(true, out.both_running)
    eq(true, out.limited)
    eq(true, out.cancelled)
    eq('cancelled', out.a_status)
    eq(true, out.b_survived)
    eq('success', out.b_status)
    eq(true, out.b_output:match('fim%-b') ~= nil)
    eq(nil, out.a_output:match('fim%-b'))
    eq(0, out.running_after)
    eq(2, out.runs)
    eq(true, out.last_is_b)
    eq(4, out.default_limit)
  end)

  it('painel lista cada execucao com erros clicaveis e repete', function()
    local out = lua([==[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src', 'p')
      vim.fn.writefile({ 'x = 1', 'y = 2', 'z = 3' }, root .. '/src/a.py')
      vim.fn.writefile({ 'x = 1', 'y = 2' }, root .. '/src/b.py')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      require('grandoj.workspace.trust').allow(root)
      require('grandoj.ui.explorer').set_root(root)
      local tasks = require('grandoj.tasks')
      local ui = require('grandoj.ui.tasks')
      local function mk(name, file, lnum)
        return { id = 'teste:' .. name, name = name, source = 'teste',
          root = root, cwd = root, kind = 'test', available = true, env = {},
          cmd = { 'python3', '-c', ('import sys; print("%s:%d: erro %s"); '
            .. 'sys.exit(3)'):format(file, lnum, name) } }
      end
      local ra = ui.run_task(mk('falha-a', 'src/a.py', 2))
      local rb = ui.run_task(mk('falha-b', 'src/b.py', 1))
      vim.wait(8000, function()
        return ra.status ~= 'running' and rb.status ~= 'running'
      end, 20)
      ui.refresh()
      local buf = vim.api.nvim_win_get_buf(
        require('grandoj.ui.layout').state().bottom_win)
      local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      local _, line_error, line_run = ui.mappings()
      local error_lines, owners = 0, {}
      local a_error_line = nil
      for line, err in pairs(line_error) do
        error_lines = error_lines + 1
        owners[line_run[line] and line_run[line].task.name or '?'] = true
        if err.file:match('a%.py$') then a_error_line = line end
      end
      -- Enter no erro da tarefa A pula para a.py:2
      local jumped = ui.activate(a_error_line)
      local jumped_file = vim.api.nvim_buf_get_name(0)
      local jumped_line = vim.api.nvim_win_get_cursor(0)[1]
      -- repetir a execução A gera uma terceira, própria
      local rc = ui.repeat_run(ra)
      vim.wait(8000, function() return rc.status ~= 'running' end, 20)
      -- cancelar pelo painel só a execução sob a linha dela
      local long = ui.run_task({ id = 'teste:longa', name = 'longa-painel',
        source = 'teste', root = root, cwd = root, kind = 'other',
        available = true, env = {},
        cmd = { 'python3', '-c', 'import time; time.sleep(30)' } })
      ui.refresh()
      local _, _, runs_map = ui.mappings()
      local long_line = nil
      for line, run in pairs(runs_map) do
        if run == long then long_line = line break end
      end
      local cancelled = ui.cancel_current(long_line)
      vim.wait(5000, function() return long.status ~= 'running' end, 20)
      return {
        a_status = ra.status, b_status = rb.status,
        panel_a = text:match('falha%-a %[falha%]') ~= nil,
        panel_b = text:match('falha%-b %[falha%]') ~= nil,
        panel_limit = text:match('limite simultâneo 4') ~= nil,
        error_lines = error_lines,
        owners = (owners['falha-a'] and owners['falha-b']) or false,
        jumped = jumped, jumped_a = jumped_file:match('a%.py$') ~= nil,
        jumped_line = jumped_line,
        repeated = rc ~= ra and rc.task.name == 'falha-a'
          and rc.status == 'failed',
        total_runs = #tasks.runs(),
        cancelled = cancelled, long_status = long.status,
      }
    ]==])
    eq('failed', out.a_status)
    eq('failed', out.b_status)
    eq(true, out.panel_a)
    eq(true, out.panel_b)
    eq(true, out.panel_limit)
    eq(2, out.error_lines)
    eq(true, out.owners)
    eq(true, out.jumped)
    eq(true, out.jumped_a)
    eq(2, out.jumped_line)
    eq(true, out.repeated)
    eq(4, out.total_runs)
    eq(true, out.cancelled)
    eq('cancelled', out.long_status)
  end)

  it('parse lcov, jacoco, cobertura, coverage.py e go', function()
    local out = lua([==[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src/main/java/com/ex', 'p')
      vim.fn.mkdir(root .. '/pkg', 'p')
      vim.fn.writefile({ 'a', 'b', 'c' }, root .. '/src/app.js')
      vim.fn.writefile({ 'a', 'b', 'c' }, root .. '/src/main/java/com/ex/A.java')
      vim.fn.writefile({ 'a', 'b', 'c' }, root .. '/pkg/mod.py')
      vim.fn.writefile({ 'a', 'b', 'c', 'd', 'e' }, root .. '/pkg/util.go')
      local cov = require('grandoj.coverage')
      local function pct(result)
        return ('%.1f'):format(result.summary.percent)
      end
      local lcov = cov.parse(table.concat({
        'TN:', 'SF:src/app.js', 'DA:1,5', 'DA:2,0', 'DA:3,1',
        'end_of_record', 'SF:/etc/passwd', 'DA:1,1', 'end_of_record',
      }, '\n'), { root = root })
      local jacoco = cov.parse(table.concat({
        '<?xml version="1.0"?>',
        '<report name="x"><package name="com/ex">',
        '<sourcefile name="A.java">',
        '<line nr="1" mi="0" ci="3" mb="0" cb="0"/>',
        '<line nr="2" mi="4" ci="0" mb="0" cb="0"/>',
        '<line nr="3" mi="0" ci="0" mb="0" cb="0"/>',
        '</sourcefile></package></report>',
      }, '\n'), { root = root })
      local cobertura = cov.parse(table.concat({
        '<?xml version="1.0"?>',
        '<coverage><sources><source>.</source></sources>',
        '<packages><package name="pkg"><classes>',
        '<class name="mod" filename="pkg/mod.py"><lines>',
        '<line number="1" hits="2"/><line number="2" hits="0"/>',
        '</lines></class></classes></package></packages></coverage>',
      }, '\n'), { root = root })
      local coverage_py = cov.parse(
        '{"files":{"pkg/mod.py":{"executed_lines":[1,3],'
        .. '"missing_lines":[2]}},"totals":{}}', { root = root })
      local go = cov.parse(table.concat({
        'mode: count',
        'example.com/mod/pkg/util.go:1.10,3.2 2 1',
        'example.com/mod/pkg/util.go:5.10,5.20 1 0',
      }, '\n'), { root = root })
      local function only_file(result)
        for path in pairs(result.files) do return path end
      end
      return {
        lcov_format = lcov.format, lcov_pct = pct(lcov),
        lcov_total = lcov.summary.total, lcov_skipped = lcov.skipped,
        jacoco_format = jacoco.format, jacoco_pct = pct(jacoco),
        jacoco_path = only_file(jacoco),
        cobertura_format = cobertura.format, cobertura_pct = pct(cobertura),
        py_format = coverage_py.format, py_pct = pct(coverage_py),
        go_format = go.format, go_pct = pct(go),
        go_path = only_file(go),
        detect = cov.detect_format('mode: set\n', 'x.out'),
        bad = select(2, cov.parse('isto nao e cobertura', { root = root })),
      }
    ]==])
    eq('lcov', out.lcov_format)
    eq('66.7', out.lcov_pct)
    eq(3, out.lcov_total) -- /etc/passwd fora do root, descartado
    eq(1, out.lcov_skipped)
    eq('jacoco', out.jacoco_format)
    eq('50.0', out.jacoco_pct)
    eq(true, out.jacoco_path:match('src/main/java/com/ex/A%.java$') ~= nil)
    eq('cobertura', out.cobertura_format)
    eq('50.0', out.cobertura_pct)
    eq('coverage.py', out.py_format)
    eq('66.7', out.py_pct)
    eq('go-coverprofile', out.go_format)
    eq('75.0', out.go_pct)
    eq(true, out.go_path:match('pkg/util%.go$') ~= nil)
    eq('go', out.detect)
    eq(true, out.bad:match('não reconhecido') ~= nil)
  end)

  it('lite mantem tarefas simultaneas com limite menor', function()
    lua([[require('grandoj').setup({ mode = 'lite', splash = false,
      layout_restore = false, trust_prompt = false })]])
    local out = lua([==[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      require('grandoj.workspace.trust').allow(root)
      local tasks = require('grandoj.tasks')
      local function mk(name)
        return { id = 'teste:' .. name, name = name, source = 'teste',
          root = root, cwd = root, kind = 'other', available = true,
          env = {}, cmd = { 'python3', '-c',
            'import time; time.sleep(0.6); print("ok", flush=True)' } }
      end
      local a, b = tasks.run(mk('lite-a')), tasks.run(mk('lite-b'))
      local both = tasks.running_count() == 2
      vim.wait(8000, function() return tasks.running_count() == 0 end, 20)
      return { limit = tasks.max_parallel(), both = both,
        a = a.status, b = b.status }
    ]==])
    eq(2, out.limit)
    eq(true, out.both)
    eq('success', out.a)
    eq('success', out.b)
  end)

  it('sinais na margem, auto-detect confiavel, comando e limpar', function()
    local out = lua([==[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src', 'p')
      vim.fn.mkdir(root .. '/coverage', 'p')
      vim.fn.writefile({ 'a = 1', 'b = 2', 'c = 3', 'd = 4' },
        root .. '/src/app.py')
      vim.fn.writefile({ 'SF:src/app.py', 'DA:1,1', 'DA:2,0', 'DA:3,2',
        'end_of_record' }, root .. '/coverage/lcov.info')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      require('grandoj.ui.explorer').set_root(root)
      local cov = require('grandoj.coverage')
      -- sem confiança, auto não importa; explícito importa
      local denied, denied_err = cov.auto_import(root)
      require('grandoj.workspace.trust').allow(root)
      vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/src/app.py'))
      local buf = vim.api.nvim_get_current_buf()
      local summary = cov.auto_import(root)
      local ns = vim.api.nvim_get_namespaces()['grandoj-coverage']
      local marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1,
        { details = true })
      local signs = {}
      for _, mark in ipairs(marks) do
        signs[#signs + 1] = (mark[2] + 1) .. ':'
          .. tostring(mark[4].sign_hl_group)
      end
      table.sort(signs)
      local file_summary = cov.file_summary(root .. '/src/app.py')
      local headline = cov.summary_lines()[1]
      -- comando limpa os sinais e auto não reimporta por cima
      vim.cmd('GrandoJCoverage clear')
      local after_clear = #vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})
      local suppressed, suppressed_err = cov.auto_import(root)
      -- comando importa de novo pelo caminho explícito
      vim.cmd('GrandoJCoverage import coverage/lcov.info')
      local after_import = #vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})
      return {
        denied = denied, denied_err = denied_err,
        percent = summary and ('%.1f'):format(summary.percent),
        signs = table.concat(signs, ','),
        file_percent = file_summary
          and ('%.1f'):format(file_summary.percent),
        headline = headline,
        after_clear = after_clear, suppressed = suppressed,
        suppressed_err = suppressed_err, after_import = after_import,
        autodetect = cov.autodetect(root),
      }
    ]==])
    eq(nil, out.denied)
    eq(true, out.denied_err:match('não confiável') ~= nil)
    eq('66.7', out.percent)
    eq('1:GrandoJCoverageCovered,2:GrandoJCoverageUncovered,'
      .. '3:GrandoJCoverageCovered', out.signs)
    eq('66.7', out.file_percent)
    eq(true, out.headline:match('cobertura lcov: 66%.7%%') ~= nil)
    eq(0, out.after_clear)
    eq(nil, out.suppressed)
    eq(true, out.suppressed_err:match('limpa pelo usuário') ~= nil)
    eq(3, out.after_import)
    eq(true, out.autodetect:match('coverage/lcov%.info$') ~= nil)
  end)
end)
