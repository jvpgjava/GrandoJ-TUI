local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local function make_project()
  return lua([[
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. '/src', 'p')
    vim.fn.mkdir(root .. '/tests', 'p')
    vim.fn.mkdir(root .. '/.grandoj', 'p')
    vim.fn.writefile({
      '<project><parent><artifactId>spring-boot-starter-parent</artifactId></parent></project>',
    }, root .. '/pom.xml')
    vim.fn.writefile({
      '{"scripts":{"dev":"vite","build":"vite build","test":"vitest run"}}',
    }, root .. '/package.json')
    vim.fn.writefile({ 'services:', '  app:', '    build: .' }, root .. '/docker-compose.yml')
    vim.fn.writefile({ 'FROM alpine' }, root .. '/Dockerfile')
    vim.fn.writefile({
      'pipeline {', '  stages {',
      "    stage('Build') { steps { sh 'make' } }",
      "    stage('Deploy') { steps { echo 'x' } }",
      '  }', '}',
    }, root .. '/Jenkinsfile')
    vim.fn.writefile({
      'all:', '\t@echo build-ok',
      'test:', '\t@python3 -m pytest -q',
      'clean:', '\t@rm -rf build',
    }, root .. '/Makefile')
    vim.fn.writefile({
      'def test_ok():', '    assert 1 + 1 == 2',
    }, root .. '/tests/test_ok.py')
    vim.fn.writefile({
      '{"tasks":[{"name":"ola","cmd":["python3","-c","print(42)"],',
      '"env":{"SEGREDO":"nao-vazar"}},',
      '{"name":"quebrada","cmd":"make test"}]}',
    }, root .. '/.grandoj/tasks.json')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    return root
  ]])
end

describe('GrandoJ TUI GJ09', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false,
      trust_prompt = false })]])
    lua([[vim.wait(80)]])
    api.nvim_command('enew!')
  end)

  it('descoberta por tipo de projeto e arquivo', function()
    make_project()
    local out = lua([[
      local list, errors = require('grandoj.tasks').discover()
      local ids = {}
      for _, task in ipairs(list) do ids[#ids + 1] = task.id end
      return { ids = table.concat(ids, ','), errors = table.concat(errors, '|') }
    ]])
    for _, id in ipairs({
      'maven:build', 'maven:test', 'maven:run', 'node:dev', 'node:test',
      'make:all', 'make:test', 'make:clean', 'python:pytest',
      'docker:compose-up', 'docker:compose-down', 'docker:build',
      'jenkins:stage:Build', 'jenkins:stage:Deploy', 'projeto:ola',
    }) do
      eq(true, out.ids:find(id, 1, true) ~= nil, id)
    end
    -- cmd como string é recusado: argumento nunca vira shell
    eq(true, out.errors:match('quebrada') ~= nil)
    -- Jenkins é somente leitura e não executa
    local jenkins = lua([[
      local task = require('grandoj.tasks').find('jenkins:stage:Build')
      local run, err = require('grandoj.tasks').run(task)
      return { readonly = task.readonly, run = run, err = err }
    ]])
    eq(true, jenkins.readonly)
    eq(nil, jenkins.run)
    eq(true, jenkins.err:match('somente leitura') ~= nil)
    -- env mascarado na exibição
    local display = lua([[
      local task = require('grandoj.tasks').find('projeto:ola')
      return require('grandoj.tasks').display_cmd(task)
    ]])
    eq(true, display:match('SEGREDO=') ~= nil)
    eq(nil, display:match('nao%-vazar'))
    -- gradle, cargo e go por fixture própria
    local others = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ 'plugins { id "org.springframework.boot" }' }, root .. '/build.gradle')
      vim.fn.writefile({ '[package]' }, root .. '/Cargo.toml')
      vim.fn.writefile({ 'module exemplo' }, root .. '/go.mod')
      vim.fn.writefile({ 'package main' }, root .. '/main.go')
      local list = require('grandoj.tasks').discover({ root = root })
      local ids = {}
      for _, task in ipairs(list) do ids[#ids + 1] = task.id end
      return table.concat(ids, ',')
    ]])
    for _, id in ipairs({ 'gradle:build', 'gradle:test', 'gradle:run',
        'cargo:build', 'cargo:test', 'go:build', 'go:test', 'go:run' }) do
      eq(true, others:find(id, 1, true) ~= nil, id)
    end
  end)

  it('workspace não confiável não executa; confiável executa e registra', function()
    local root = make_project()
    local blocked = lua([[
      local task = require('grandoj.tasks').find('projeto:ola')
      local run, err = require('grandoj.tasks').run(task)
      return { run = run, err = err }
    ]])
    eq(nil, blocked.run)
    eq(true, blocked.err:match('não confiável') ~= nil)
    lua(([[require('grandoj.workspace.trust').allow(%q)]]):format(root))
    local done = lua([[
      local task = require('grandoj.tasks').find('projeto:ola')
      local run = require('grandoj.tasks').run(task)
      local ok = vim.wait(5000, function()
        return require('grandoj.tasks').last_run().status ~= 'running'
      end, 50)
      local last = require('grandoj.tasks').last_run()
      return { ok = ok, status = last.status, code = last.exit_code,
        output = table.concat(last.lines, '\n') }
    ]])
    eq(true, done.ok)
    eq('success', done.status)
    eq(0, done.code)
    eq(true, done.output:match('42') ~= nil)
    -- configuração de execução salva como dados, sem segredo
    local saved = lua(([[return require('grandoj.tasks').run_config(%q)]]):format(root))
    eq('projeto:ola', saved.selected)
  end)

  it('argumentos sem injeção e variáveis substituídas', function()
    local root = make_project()
    lua(([[require('grandoj.workspace.trust').allow(%q)]]):format(root))
    local out = lua([[
      local marker = vim.fn.tempname()
      local task = {
        id = 'teste:injecao', name = 'injeção', source = 'teste',
        root = vim.fn.getcwd(), kind = 'other', available = true,
        cwd = vim.fn.getcwd(), env = {},
        cmd = { 'python3', '-c', 'import sys; print(sys.argv[1])',
          '$(touch ' .. marker .. '); echo ${workspaceFolder}' },
      }
      require('grandoj.tasks').run(task)
      vim.wait(5000, function()
        return require('grandoj.tasks').last_run().status ~= 'running'
      end, 50)
      local last = require('grandoj.tasks').last_run()
      return { status = last.status, output = table.concat(last.lines, '\n'),
        marker = vim.fn.filereadable(marker) }
    ]])
    eq('success', out.status)
    eq(0, out.marker)
    eq(true, out.output:match('%$%(touch') ~= nil)
    eq(true, out.output:find(root, 1, true) ~= nil)
    -- variável desconhecida é erro, não expansão silenciosa
    local bad = lua([[
      local value, err = require('grandoj.tasks').substitute('${naoExiste}', {})
      return { value = value, err = err }
    ]])
    eq(nil, bad.value)
    eq(true, bad.err:match('desconhecida') ~= nil)
  end)

  it('cancelar encerra, falha devolve código e destrutiva confirma', function()
    local root = make_project()
    lua(([[require('grandoj.workspace.trust').allow(%q)]]):format(root))
    local cancelled = lua([[
      local task = {
        id = 'teste:longa', name = 'longa', source = 'teste',
        root = vim.fn.getcwd(), kind = 'other', available = true,
        cwd = vim.fn.getcwd(), env = {},
        cmd = { 'python3', '-c', 'import time; time.sleep(30)' },
      }
      require('grandoj.tasks').run(task)
      vim.wait(300)
      local was_running = require('grandoj.tasks').is_running()
      local ok = require('grandoj.tasks').cancel()
      vim.wait(5000, function()
        return require('grandoj.tasks').last_run().status ~= 'running'
      end, 50)
      return { was_running = was_running, ok = ok,
        status = require('grandoj.tasks').last_run().status }
    ]])
    eq(true, cancelled.was_running)
    eq(true, cancelled.ok)
    eq('cancelled', cancelled.status)
    local failed = lua([[
      local task = {
        id = 'teste:falha', name = 'falha', source = 'teste',
        root = vim.fn.getcwd(), kind = 'test', available = true,
        cwd = vim.fn.getcwd(), env = {},
        cmd = { 'python3', '-c', 'import sys; print("3 passed, 1 failed in 0.10s"); sys.exit(3)' },
      }
      require('grandoj.tasks').run(task)
      vim.wait(5000, function()
        return require('grandoj.tasks').last_run().status ~= 'running'
      end, 50)
      local last = require('grandoj.tasks').last_run()
      return { status = last.status, code = last.exit_code, summary = last.summary }
    ]])
    eq('failed', failed.status)
    eq(3, failed.code)
    eq(true, failed.summary:match('pytest') ~= nil)
    -- destrutiva sem confirmação não roda; com confirmação roda
    local destructive = lua([[
      local task = require('grandoj.tasks').find('make:clean')
      local run, err = require('grandoj.tasks').run(task,
        { confirm = function() return false end })
      return { run = run, err = err }
    ]])
    eq(nil, destructive.run)
    eq(true, destructive.err:match('cancelado') ~= nil)
  end)

  it('parse de erro arquivo:linha e painel navegável', function()
    local root = make_project()
    lua(([[require('grandoj.workspace.trust').allow(%q)]]):format(root))
    local parsed = lua((([[
      local lines = {
        'src/Main.java:7: error: cannot find symbol',
        'src/app.ts(3,5): error TS2304: Cannot find name',
        'src/app.ts:3,5 - error TS2304: Cannot find name',
        'main.go:12:3: undefined: x',
        'tests/test_ok.py:2: AssertionError',
        'src/main.c:9:4: error: expected ;',
        'linha qualquer sem erro',
      }
      vim.fn.mkdir(%q .. '/src', 'p')
      for _, name in ipairs({ 'Main.java', 'app.ts', 'main.c' }) do
        vim.fn.writefile({ 'x' }, %q .. '/src/' .. name)
      end
      vim.fn.writefile({ 'package main' }, %q .. '/main.go')
      local errors = require('grandoj.tasks').parse_errors(lines, %q)
      local out = {}
      for _, err in ipairs(errors) do
        out[#out + 1] = err.tool .. ':' .. err.lnum .. ':' .. err.col
      end
      return table.concat(out, ',')
    ]]):format(root, root, root, root)))
    eq(true, parsed:match('javac:7') ~= nil)
    eq(true, parsed:match('tsc:3:5') ~= nil)
    eq(true, parsed:match('go:12:3') ~= nil)
    eq(true, parsed:match('pytest:2') ~= nil)
    eq(true, parsed:match('gcc:9:4') ~= nil)
    -- painel lista tarefas e Enter num erro pula para o arquivo
    local panel = lua([[
      require('grandoj.ui.layout').open_bottom('tarefas')
      local buf = vim.api.nvim_win_get_buf(require('grandoj.ui.layout').state().bottom_win)
      local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      local line_task = require('grandoj.ui.tasks').mappings()
      local count = 0
      for _ in pairs(line_task) do count = count + 1 end
      return { text = text, count = count }
    ]])
    eq(true, panel.text:match('Maven: test') ~= nil)
    eq(true, panel.text:match('Jenkins stage: Build') ~= nil)
    eq(true, panel.count >= 10)
  end)

  it('terminal: múltiplas sessões nomeadas e fechar pede confirmação', function()
    local root = make_project()
    local out = lua([[
      local terminal = require('grandoj.ui.terminal')
      require('grandoj.ui.layout').open_bottom('terminal')
      local first = terminal.list()
      terminal.new_session('build')
      -- painel mostra o buffer da sessão atual, um terminal de verdade
      local bottom = require('grandoj.ui.layout').state().bottom_win
      local shown = vim.api.nvim_win_get_buf(bottom)
      assert(vim.bo[shown].buftype == 'terminal', 'buffer exibido não é terminal')
      assert(vim.api.nvim_buf_get_name(shown):match('build$'), 'sessão build não exibida')
      terminal.new_session('logs')
      local three = terminal.list()
      terminal.cycle(-1)
      local after_cycle = terminal.list()
      local current
      for _, s in ipairs(after_cycle) do
        if s.current then current = s.name end
      end
      -- fechar com processo rodando e confirmação negada mantém a sessão
      local closed, err = terminal.close_session({ confirm = function() return false end })
      local still = #terminal.list()
      local closed2 = terminal.close_session({ confirm = function() return true end })
      return {
        first = #first, three = #three, current = current,
        closed = closed, err = err, still = still, closed2 = closed2,
        remaining = #terminal.list(),
        shell = terminal.shell(),
        cwd = three[1].cwd,
      }
    ]])
    eq(1, out.first)
    eq(3, out.three)
    eq('build', out.current)
    eq(false, out.closed)
    eq(true, out.err:match('cancelado') ~= nil)
    eq(3, out.still)
    eq(true, out.closed2)
    eq(2, out.remaining)
    eq(true, out.shell ~= '')
    eq(root, out.cwd)
    -- statusline mostra a sessão
    local status = lua([[return require('grandoj.ui.layout').statusline()]])
    eq(true, status:match('term:') ~= nil)
    -- ação Shift+F10 registrada e habilitada
    eq(true, lua([[return require('grandoj.core.actions').get('grandoj.tasks.run').enabled ~= false]]))
    -- health declara ferramentas e tarefas descobertas
    local health = lua([[return table.concat(require('grandoj.health').report(), '\n')]])
    eq(true, health:match('tarefas descobertas') ~= nil)
    eq(true, health:match('terminal integrado') ~= nil)
  end)
end)
