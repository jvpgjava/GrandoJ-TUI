local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local fake = vim.fn.getcwd() .. '/test/functional/grandoj/fake_dap.py'

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local function make_project()
  return lua([[
    -- fora da arvore do repo e com marcador proprio: tempname() pode cair
    -- dentro de build/, cujos ancestrais tem marcadores e o root detectado
    -- vira o repo (breakpoint e painel de testes apontam para ele)
    local base = vim.fn.has('win32') == 1 and vim.fn.expand('$TEMP') or '/tmp'
    local root = base .. '/grandoj-gj13-' .. vim.fn.getpid()
      .. '-' .. math.floor(vim.uv.hrtime() / 1000)
    vim.fn.mkdir(root .. '/tests', 'p')
    vim.fn.writefile({ '[project]', 'name = "fixture"' },
      root .. '/pyproject.toml')
    vim.fn.writefile({
      'def soma(a, b):',
      '    total = a + b',
      '    return total',
      '',
      'print(soma(20, 22))',
    }, root .. '/app.py')
    vim.fn.writefile({
      'import unittest',
      'from app import soma',
      '',
      'class TestSoma(unittest.TestCase):',
      '    def test_soma(self):',
      '        self.assertEqual(soma(20, 22), 42)',
      '',
      '    def test_zero(self):',
      '        self.assertEqual(soma(0, 0), 0)',
    }, root .. '/tests/test_app.py')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    require('grandoj.core').setup()
    return root
  ]])
end

describe('grandoj debugger dap e painel de testes', function()
  before_each(function()
    clear({ args = { '--clean' } })
    api.nvim_exec_lua("vim.opt.runtimepath:append(vim.fn.getcwd())", {})
  end)

  it('breakpoint persiste, sessao para, inspeciona, step e encerra sem orfao', function()
    local root = make_project()
    local result = lua(([[
      local root = %q
      local dap = require('grandoj.dap')
      local file = root .. '/app.py'
      vim.cmd('edit ' .. vim.fn.fnameescape(file))
      local active = dap.toggle_breakpoint(file, 3)
      local bps = dap.list_breakpoints(root)
      local fake = %q
      require('grandoj.workspace.trust').allow(root)
      local ok, err = dap.start({
        file = file, root = root, filetype = 'python',
        adapter_cmd = { 'python3', fake },
        config = { type = 'python', request = 'launch',
          program = file, cwd = root },
      })
      local stopped = vim.wait(15000, function()
        local s = dap.session()
        return s and s.state == 'parado' and #s.stack > 0
          and #s.variables > 0
      end, 50)
      local s = dap.session()
      local stack_name = s and s.stack and s.stack[1] and s.stack[1].name
      local current_line = s and s.current and s.current.line
      local vars = {}
      for _, v in ipairs(s and s.variables or {}) do vars[v.name] = v.value end
      dap.add_watch('total')
      dap.refresh_watches(10)
      vim.wait(10000, function()
        local ss = dap.session()
        return ss and ss.watch_values and ss.watch_values['total'] == '42'
      end, 50)
      local watch = dap.session() and dap.session().watch_values and dap.session().watch_values['total']
      local eval_result
      dap.evaluate('total', function(ok2, body)
        eval_result = ok2 and body.result or tostring(body)
      end)
      vim.wait(10000, function() return eval_result ~= nil end, 50)
      dap.step_over()
      local stepped = vim.wait(10000, function()
        local ss = dap.session()
        return ss and ss.stop_reason == 'step'
      end, 50)
      dap.continue()
      local ended = vim.wait(15000, function()
        return dap.session() == nil
      end, 50)
      -- segredo da variavel nao persiste em disco
      local state_content = ''
      local f = io.open(vim.fn.stdpath('state') .. '/grandoj-breakpoints.json', 'r')
      if f then state_content = f:read('*a') f:close() end
      return {
        active = active, bps = #bps, bp_line = bps[1] and bps[1].line,
        ok = ok, err = err, stopped = stopped,
        stack_name = stack_name, current_line = current_line,
        total = vars['total'], watch = watch, eval_result = eval_result,
        stepped = stepped, ended = ended,
        secret_persisted = state_content:find('nao-persistir') ~= nil,
      }
    ]]):format(root, fake))
    eq(true, result.active)
    eq(1, result.bps)
    eq(3, result.bp_line)
    eq(true, result.ok, vim.inspect(result))
    eq(true, result.stopped, vim.inspect(result))
    eq('main', result.stack_name)
    eq(3, result.current_line)
    eq('42', result.total)
    eq('42', result.watch)
    eq('42', result.eval_result)
    eq(true, result.stepped)
    eq(true, result.ended)
    eq(false, result.secret_persisted)
  end)

  it('adaptador ausente diagnostica e launch do projeto exige confianca', function()
    local root = make_project()
    local result = lua(([[
      local root = %q
      local dap = require('grandoj.dap')
      local trust = require('grandoj.workspace.trust')
      trust.revoke(root)
      vim.fn.mkdir(root .. '/.grandoj', 'p')
      vim.fn.writefile({ '{"configurations":[{"type":"python",'
        .. '"request":"launch","program":"app.py"}]}' },
        root .. '/.grandoj/launch.json')
      local configs, err = dap.launch_configs(root)
      trust.allow(root)
      local configs2 = dap.launch_configs(root)
      trust.revoke(root)
      local adapter, present = dap.adapter_for('linguagem-inexistente')
      local ok_start, err_start = dap.start({
        file = root .. '/app.py', root = root,
        filetype = 'linguagem-inexistente' })
      local ok_attach, err_attach = dap.start({
        file = root .. '/app.py', root = root, filetype = 'python',
        adapter_cmd = { 'python3', '-c', 'pass' },
        config = { type = 'python', request = 'attach',
          host = '192.168.0.10', port = 5678, cwd = root } })
      local health = table.concat(dap.health_lines(root), '\n')
      return {
        configs = configs, err = err,
        configs2 = configs2 and #configs2,
        adapter = adapter, present = present,
        ok_start = ok_start, err_start = err_start,
        ok_attach = ok_attach, err_attach = err_attach,
        health = health:find('debugpy') ~= nil,
      }
    ]]):format(root))
    eq(nil, result.configs)
    eq(true, result.err:find('confiável') ~= nil)
    eq(1, result.configs2)
    eq(nil, result.adapter)
    eq(false, result.ok_start)
    eq(false, result.ok_attach)
    eq(true, result.err_attach:find('localhost') ~= nil)
    eq(true, result.health)
  end)

  it('painel de testes descobre hierarquia e roda caso individual', function()
    local root = make_project()
    local result = lua(([[
      local root = %q
      local trust = require('grandoj.workspace.trust')
      trust.allow(root)
      local suites = require('grandoj.tests').discover(root)
      local suite = suites[1]
      local cases = {}
      for _, c in ipairs(suite and suite.cases or {}) do
        cases[#cases + 1] = c.name
      end
      local task, err = require('grandoj.tests').run_task(root, suite,
        suite and suite.cases[1])
      vim.cmd('GrandoJTests')
      local panel = require('grandoj.ui.layout').state().bottom_panel
      local buf = vim.api.nvim_get_current_buf()
      local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      -- executa o caso de verdade pelas tarefas
      local run = task and require('grandoj.ui.tasks').run_task(task)
      local finished = vim.wait(15000, function()
        local last = require('grandoj.tasks').last_run()
        return last and last.status ~= 'running'
      end, 100)
      local last = require('grandoj.tasks').last_run()
      trust.revoke(root)
      return {
        suites = #suites, suite_name = suite and suite.name,
        cases = cases, task_cmd = task and table.concat(task.cmd, ' '),
        err = err, panel = panel,
        panel_has_case = text:find('test_soma') ~= nil,
        run_started = run ~= nil, finished = finished,
        status = last and last.status,
        duration = last and last.duration_ms,
        task_lines = last and table.concat(last.lines or {}, ' | '),
      }
    ]]):format(root))
    eq(1, result.suites)
    eq('TestSoma', result.suite_name)
    eq({ 'test_soma', 'test_zero' }, result.cases)
    eq('testes', result.panel)
    eq(true, result.panel_has_case)
    eq(true, result.run_started, vim.inspect(result))
    eq(true, result.finished)
    eq('success', result.status, vim.inspect(result))
    eq(true, result.duration ~= nil)
  end)

  it('acoes de debug reais e painel', function()
    local root = make_project()
    local result = lua(([[
      local root = %q
      local actions = require('grandoj.core.actions')
      local ids = {}
      for _, a in ipairs(actions.list()) do
        ids[a.id] = a.enabled ~= false
      end
      vim.cmd('GrandoJDebug panel')
      local panel = require('grandoj.ui.layout').state().bottom_panel
      local buf = vim.api.nvim_get_current_buf()
      local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      local help = table.concat(require('grandoj.keymaps.help').lines(), '\n')
      return {
        panel = panel,
        start_enabled = ids['grandoj.debug.start'],
        breakpoint_enabled = ids['grandoj.debug.breakpoint'],
        tests_panel = ids['grandoj.tests.panel'],
        panel_text = text:find('nenhuma sessão ativa') ~= nil,
        help_debug = help:find('depuração') ~= nil,
      }
    ]]):format(root))
    eq('debug', result.panel)
    eq(true, result.start_enabled)
    eq(true, result.breakpoint_enabled)
    eq(true, result.tests_panel)
    eq(true, result.panel_text)
    eq(true, result.help_debug)
  end)
end)
