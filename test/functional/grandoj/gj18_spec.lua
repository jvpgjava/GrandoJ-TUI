local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local function repo_root()
  for _, dir in ipairs({
    vim.fn.getcwd(),
    vim.fn.fnamemodify(vim.env.VIMRUNTIME or '', ':h'),
  }) do
    if dir ~= '' and vim.fn.filereadable(dir .. '/VERSION') == 1 then
      return dir
    end
  end
  return nil
end

local function read(path)
  return table.concat(vim.fn.readfile(path), '\n')
end

describe('grandoj auditoria funcional', function()
  before_each(function()
    clear()
    api.nvim_command('filetype plugin indent on')
    api.nvim_command('syntax on')
    lua([[require('grandoj.core').setup({ splash = false, layout_restore = false })]])
  end)

  it('debug: aliases react, csharp netcoredbg e linguagens sem adaptador declaradas', function()
    local out = lua([[
      local dap = require('grandoj.dap')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src/App/bin/Debug/net8.0', 'p')
      vim.fn.writefile({ 'dll' }, root .. '/src/App/bin/Debug/net8.0/App.dll')
      vim.fn.writefile({ 'dll' }, root .. '/src/App/bin/Debug/net8.0/App.Tests.dll')
      local cs, cs_err = dap.launch_config('cs', root .. '/src/App/Program.cs', root)
      local empty = vim.fn.tempname()
      vim.fn.mkdir(empty, 'p')
      local cs_none, cs_none_err = dap.launch_config('cs', empty .. '/P.cs', empty)
      local health = table.concat(dap.health_lines(root), '\n')
      return {
        tsx = dap.adapters.typescriptreact.name,
        jsx = dap.adapters.javascriptreact.name,
        cs_cmd = table.concat(dap.adapters.cs.command(), ' '),
        cs_type = cs and cs.type, cs_program = cs and cs.program,
        cs_err = cs_err, cs_none = cs_none, cs_none_err = cs_none_err,
        php = dap.no_adapter.php, ruby = dap.no_adapter.ruby,
        scala = dap.no_adapter.scala, sh = dap.no_adapter.sh,
        health_php = health:find('sem adaptador de debug conhecido para PHP', 1, true) ~= nil,
        health_shell = health:find('shell:', 1, true) ~= nil,
      }
    ]])
    eq('js-debug', out.tsx)
    eq('js-debug', out.jsx)
    eq('netcoredbg --interpreter=vscode', out.cs_cmd)
    eq('coreclr', out.cs_type)
    eq(true, out.cs_program:match('App%.dll$') ~= nil)
    eq(nil, out.cs_none)
    eq(true, out.cs_none_err:match('compile antes') ~= nil)
    for _, msg in ipairs({ out.php, out.ruby, out.scala, out.sh }) do
      eq(true, msg:match('sem adaptador de debug conhecido') ~= nil)
    end
    eq(true, out.health_php)
    eq(true, out.health_shell)
  end)

  it('debug: rust/cpp usam binario compilado, nunca a fonte', function()
    local out = lua([[
      local dap = require('grandoj.dap')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src', 'p')
      vim.fn.writefile({ '[package]', 'name = "demo"', 'version = "0.1.0"' },
        root .. '/Cargo.toml')
      vim.fn.writefile({ 'fn main() {}' }, root .. '/src/main.rs')
      local missing, missing_err = dap.launch_config('rust', root .. '/src/main.rs', root)
      vim.fn.mkdir(root .. '/target/debug', 'p')
      vim.fn.writefile({ '#!/bin/sh' }, root .. '/target/debug/demo')
      vim.fn.setfperm(root .. '/target/debug/demo', 'rwxr-xr-x')
      local rust = dap.launch_config('rust', root .. '/src/main.rs', root)
      vim.fn.mkdir(root .. '/build', 'p')
      vim.fn.writefile({ 'int main(){}' }, root .. '/main.cpp')
      local cpp_missing, cpp_err = dap.launch_config('cpp', root .. '/main.cpp', root)
      vim.fn.writefile({ '#!/bin/sh' }, root .. '/build/meuapp')
      vim.fn.setfperm(root .. '/build/meuapp', 'rwxr-xr-x')
      local cpp = dap.launch_config('cpp', root .. '/main.cpp', root)
      return { missing = missing, missing_err = missing_err,
        rust_program = rust and rust.program,
        cpp_missing = cpp_missing, cpp_err = cpp_err,
        cpp_program = cpp and cpp.program }
    ]])
    eq(nil, out.missing)
    eq(true, out.missing_err:match('compile antes') ~= nil)
    eq(true, out.rust_program:match('/target/debug/demo$') ~= nil)
    eq(nil, out.cpp_missing)
    eq(true, out.cpp_err:match('compile antes') ~= nil)
    eq(true, out.cpp_program:match('/build/meuapp$') ~= nil)
  end)

  it('debug: java/kotlin derivam mainClass e nunca lancam vazio', function()
    local out = lua([[
      local dap = require('grandoj.dap')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/src/main/java/com/exemplo', 'p')
      local java_file = root .. '/src/main/java/com/exemplo/App.java'
      vim.fn.writefile({ 'package com.exemplo;', 'class App {}' }, java_file)
      local java = dap.launch_config('java', java_file, root)
      local solto = root .. '/Solto.java'
      vim.fn.writefile({ 'class Solto {}' }, solto)
      local java_none, java_err = dap.launch_config('java', solto, root)
      vim.fn.mkdir(root .. '/src/main/kotlin/com/exemplo', 'p')
      local kt_file = root .. '/src/main/kotlin/com/exemplo/Main.kt'
      vim.fn.writefile({ 'package com.exemplo', 'fun main() {}' }, kt_file)
      local kotlin = dap.launch_config('kotlin', kt_file, root)
      vim.fn.writefile({ 'application { mainClass.set("com.exemplo.BootKt") }' },
        root .. '/build.gradle.kts')
      local kotlin_gradle = dap.launch_config('kotlin', kt_file, root)
      return { java = java and java.mainClass, java_none = java_none,
        java_err = java_err, kotlin = kotlin and kotlin.mainClass,
        kotlin_gradle = kotlin_gradle and kotlin_gradle.mainClass }
    ]])
    eq('com.exemplo.App', out.java)
    eq(nil, out.java_none)
    eq(true, out.java_err:match('mainClass') ~= nil)
    eq('com.exemplo.MainKt', out.kotlin)
    eq('com.exemplo.BootKt', out.kotlin_gradle)
  end)

  it('debug: debugpy so presente se importa, preferindo o venv', function()
    local out = lua([[
      local dap = require('grandoj.dap')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/.venv/bin', 'p')
      vim.fn.writefile({ '#!/bin/sh', 'exit 0' }, root .. '/.venv/bin/python')
      vim.fn.setfperm(root .. '/.venv/bin/python', 'rwxr-xr-x')
      local _, present = dap.adapter_for('python', root)
      local cmd = dap.adapters.python.command(root)
      local launch = dap.launch_config('python', root .. '/main.py', root)
      local root2 = vim.fn.tempname()
      vim.fn.mkdir(root2 .. '/.venv/bin', 'p')
      vim.fn.writefile({ '#!/bin/sh', 'exit 1' }, root2 .. '/.venv/bin/python')
      vim.fn.setfperm(root2 .. '/.venv/bin/python', 'rwxr-xr-x')
      local cmd2 = dap.adapters.python.command(root2)
      return { present = present, cmd1 = cmd and cmd[1],
        python = launch and launch.python,
        venv_broken_used = cmd2 ~= nil and cmd2[1] == root2 .. '/.venv/bin/python' }
    ]])
    eq(true, out.present)
    eq(true, out.cmd1:match('/%.venv/bin/python$') ~= nil)
    eq(true, out.python:match('/%.venv/bin/python$') ~= nil)
    eq(false, out.venv_broken_used)
  end)

  it('debug: launch.json vira escolha e a config escolhida chega ao start', function()
    local out = lua([[
      -- Fora da arvore do repo: no CI o tempname() cai dentro de
      -- build/Xtest_xdg/, cujos ancestrais tem marcadores e o root
      -- detectado vira o repo, escondendo o launch.json do fixture
      local base = vim.fn.has('win32') == 1 and vim.fn.expand('$TEMP') or '/tmp'
      local root = base .. '/grandoj-gj18-' .. vim.fn.getpid()
        .. '-' .. math.floor(vim.uv.hrtime() / 1000)
      vim.fn.mkdir(root .. '/.grandoj', 'p')
      vim.fn.writefile({ '[project]', 'name = "fixture"' },
        root .. '/pyproject.toml')
      vim.fn.writefile({ 'print(1)' }, root .. '/main.py')
      vim.fn.writefile({
        '{"configurations":[{"name":"Minha config","type":"python",',
        '"request":"launch","program":"${workspaceFolder}/main.py"}]}',
      }, root .. '/.grandoj/launch.json')
      require('grandoj.workspace.trust').allow(root)
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/main.py'))
      local dap = require('grandoj.dap')
      local original_start = dap.start
      local captured, offered
      dap.start = function(opts)
        captured = opts
        return true
      end
      local original_select = vim.ui.select
      vim.ui.select = function(items, _, on_choice)
        offered = items
        on_choice(items[1])
      end
      local ok = require('grandoj.ui.debug').start_or_continue()
      vim.ui.select = original_select
      dap.start = original_start
      return { ok = ok, offered = offered and #offered,
        first = offered and offered[1].name,
        config_name = captured and captured.config and captured.config.name,
        config_program = captured and captured.config and captured.config.program }
    ]])
    eq(true, out.ok)
    eq(2, out.offered)
    eq('Minha config', out.first)
    eq('Minha config', out.config_name)
    eq(true, out.config_program:match('%${workspaceFolder}') ~= nil)
  end)

  it('tarefas: run de python/rails/php/kotlin/go/node/deno/bun/meson/csharp', function()
    local out = lua([[
      local function ids(root)
        local list = require('grandoj.tasks').discover({ root = root })
        local by_id = {}
        for _, task in ipairs(list) do by_id[task.id] = task end
        return by_id
      end
      local function root_with(files)
        local root = vim.fn.tempname()
        vim.fn.mkdir(root, 'p')
        for path, lines in pairs(files) do
          vim.fn.mkdir(vim.fn.fnamemodify(root .. '/' .. path, ':h'), 'p')
          vim.fn.writefile(lines, root .. '/' .. path)
        end
        return root
      end
      local py = ids(root_with({
        ['main.py'] = { 'print(1)' },
        ['pyproject.toml'] = { '[project]', 'name = "demo"',
          '[project.scripts]', 'demo-cli = "demo.cli:main"' },
      }))
      local rails_root = root_with({
        ['Gemfile'] = { "source 'https://rubygems.org'" },
        ['bin/rails'] = { '#!/bin/sh' },
      })
      vim.fn.setfperm(rails_root .. '/bin/rails', 'rwxr-xr-x')
      local rails = ids(rails_root)
      local php = ids(root_with({
        ['composer.json'] = { '{"name":"exemplo/demo"}' },
        ['artisan'] = { '<?php' },
      }))
      local php_public = ids(root_with({
        ['public/index.php'] = { '<?php' },
      }))
      local php_test = ids(root_with({
        ['composer.json'] = { '{"scripts":{"test":"phpunit"}}' },
      }))
      local kotlin = ids(root_with({
        ['build.gradle.kts'] = { 'plugins { kotlin("jvm"); application }',
          'application { mainClass.set("com.exemplo.MainKt") }' },
      }))
      local go = ids(root_with({
        ['go.mod'] = { 'module exemplo.com/demo', 'go 1.23' },
        ['cmd/servidor/main.go'] = { 'package main' },
      }))
      local node = ids(root_with({
        ['package.json'] = { '{"main":"src/index.js","scripts":{"dev":"node ."}}' },
        ['src/index.js'] = { 'console.log(1)' },
        ['bun.lockb'] = { '' },
      }))
      local deno = ids(root_with({
        ['deno.json'] = { '{"tasks":{"dev":"deno run main.ts"}}' },
      }))
      local meson = ids(root_with({
        ['meson.build'] = { "project('demo', 'c')" },
      }))
      local cs_root = root_with({
        ['Demo.sln'] = { '' },
        ['src/Demo/Demo.csproj'] = { '<Project></Project>' },
        ['tests/Demo.Tests/Demo.Tests.csproj'] = { '<Project></Project>' },
      })
      local cs = ids(cs_root)
      local cmake_root = root_with({
        ['CMakeLists.txt'] = { 'cmake_minimum_required(VERSION 3.20)' },
      })
      local main = require('grandoj.tasks').main_task({ root = cmake_root })
      return {
        py_run = py['python:run'] and table.concat(py['python:run'].cmd, ' '),
        py_script = py['python:script:demo-cli']
          and table.concat(py['python:script:demo-cli'].cmd, ' '),
        rails = rails['ruby:rails-server']
          and table.concat(rails['ruby:rails-server'].cmd, ' '),
        php_artisan = php['php:artisan-serve']
          and table.concat(php['php:artisan-serve'].cmd, ' '),
        php_composer_sem_script = php['php:composer-test'] ~= nil,
        php_public = php_public['php:serve']
          and table.concat(php_public['php:serve'].cmd, ' '),
        php_composer_com_script = php_test['php:composer-test'] ~= nil,
        kotlin_run = kotlin['kotlin:run']
          and table.concat(kotlin['kotlin:run'].cmd, ' '),
        go_cmd = go['go:run:servidor']
          and table.concat(go['go:run:servidor'].cmd, ' '),
        node_main = node['node:main'] and table.concat(node['node:main'].cmd, ' '),
        node_dev = node['node:dev'] and table.concat(node['node:dev'].cmd, ' '),
        deno = deno['deno:dev'] and table.concat(deno['deno:dev'].cmd, ' '),
        meson_setup = meson['meson:setup'] ~= nil,
        meson_compile = meson['meson:compile'] ~= nil,
        meson_test = meson['meson:test'] ~= nil,
        cs_run = cs['dotnet:run'] and table.concat(cs['dotnet:run'].cmd, ' '),
        cmake_main = main and main.id,
      }
    ]])
    eq(true, out.py_run:match('main%.py$') ~= nil)
    eq(true, out.py_script:match('from demo%.cli import main') ~= nil)
    eq(true, out.rails:match('bin/rails server$') ~= nil)
    eq('php artisan serve', out.php_artisan)
    eq(false, out.php_composer_sem_script)
    eq('php -S localhost:8000 -t public', out.php_public)
    eq(true, out.php_composer_com_script)
    eq(true, out.kotlin_run:match('run$') ~= nil)
    eq('go run ./cmd/servidor', out.go_cmd)
    eq('bun src/index.js', out.node_main)
    eq('bun run dev', out.node_dev)
    eq('deno task dev', out.deno)
    eq(true, out.meson_setup and out.meson_compile and out.meson_test)
    eq(true, out.cs_run:match('src/Demo/Demo%.csproj$') ~= nil)
    eq('cmake:configure', out.cmake_main)
  end)

  it('tarefas: executar arquivo atual entra no painel sem furar a confianca', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ 'print("oi")' }, root .. '/solto.py')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/solto.py'))
      local tasks = require('grandoj.tasks')
      local current = tasks.current_file_task({ root = root })
      local list = tasks.discover({ root = root })
      local in_panel = false
      for _, task in ipairs(list) do
        if task.id == 'arquivo:executar' then in_panel = true end
      end
      local run, err = tasks.run(current, { confirm = function() return false end })
      return { cmd = current and table.concat(current.cmd, ' '),
        in_panel = in_panel, run = run, err = err }
    ]])
    eq(true, out.cmd:match('solto%.py$') ~= nil)
    eq(true, out.in_panel)
    eq(nil, out.run)
    eq(true, out.err:match('não confiável') ~= nil)
  end)

  it('uso real: arquivo abre desdobrado com folding disponivel', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ '# Titulo', '', 'texto', '', '## Secao', 'mais' },
        root .. '/README.md')
      vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/README.md'))
      return { foldlevel = vim.wo.foldlevel, foldmethod = vim.wo.foldmethod,
        closed = vim.fn.foldclosed(1) }
    ]])
    eq(99, out.foldlevel)
    eq(-1, out.closed)
  end)

  it('uso real: paleta filtra ao digitar sem E21 e float nao cobre statusline', function()
    api.nvim_set_option_value('columns', 80, {})
    api.nvim_set_option_value('lines', 24, {})
    lua([[require('grandoj.ui.palette').open()]])
    api.nvim_input('git')
    local state = lua([[return require('grandoj.ui.palette').state()]])
    eq('git', state.filter)
    eq(true, #state.items > 0)
    for _, id in ipairs(state.items) do
      eq(true, id:lower():find('git', 1, true) ~= nil
        or lua([[return require('grandoj.core.actions').get(]] ..
          string.format('%q', id) .. [[).description:lower():find('git', 1, true) ~= nil]]))
    end
    local messages = lua([[return vim.fn.execute('messages')]])
    eq(nil, messages:find('E21', 1, true))
    local geo = lua([[
      local win = require('grandoj.ui.palette').state().win
      local cfg = vim.api.nvim_win_get_config(win)
      return { bottom = cfg.row + cfg.height + 2, wrap = vim.wo[win].wrap,
        width = cfg.width, col = cfg.col }
    ]])
    eq(true, geo.bottom <= 22)
    eq(false, geo.wrap)
    eq(true, geo.col + geo.width + 2 <= 80)
    api.nvim_input('<Esc>')
    eq(false, lua([[return require('grandoj.ui.palette').is_open()]]))
  end)

  it('uso real: busca, ajuda e health cabem em 80x24 sem pager', function()
    api.nvim_set_option_value('columns', 80, {})
    api.nvim_set_option_value('lines', 24, {})
    local out = lua([[
      local function float_geo()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
          local cfg = vim.api.nvim_win_get_config(win)
          if cfg.relative ~= '' then
            return { bottom = cfg.row + cfg.height + 2,
              right = cfg.col + cfg.width + 2, wrap = vim.wo[win].wrap,
              buf = vim.api.nvim_win_get_buf(win) }
          end
        end
      end
      require('grandoj.ui.search').open('files')
      local search = float_geo()
      require('grandoj.ui.search').close()
      vim.cmd('stopinsert')
      require('grandoj.keymaps.help').open()
      local help = float_geo()
      vim.cmd('close')
      vim.cmd('GrandoJHealth')
      local health = float_geo()
      local health_lines = table.concat(
        vim.api.nvim_buf_get_lines(health.buf, 0, -1, false), '\n')
      vim.cmd('close')
      return { search = search, help = help, health = health,
        health_untrusted = health_lines:find('(untrusted)', 1, true) ~= nil,
        health_pt = health_lines:find('não confiável', 1, true) ~= nil
          or health_lines:find('confiável', 1, true) ~= nil }
    ]])
    for _, geo in ipairs({ out.search, out.help, out.health }) do
      eq(true, geo.bottom <= 22)
      eq(true, geo.right <= 80)
      eq(false, geo.wrap)
    end
    eq(false, out.health_untrusted)
    eq(true, out.health_pt)
  end)

  it('uso real: tema lista sem argumento, aceita aliases e mantem no invalido', function()
    local out = lua([[
      local theme = require('grandoj.ui.theme')
      local msg_list, ok_list = theme.command(nil)
      local before = vim.g.colors_name
      local msg_bad, ok_bad = theme.command('nao-existe')
      local after_bad = vim.g.colors_name
      theme.command('light')
      local light = vim.g.colors_name
      theme.command('grandoj')
      local dark = vim.g.colors_name
      theme.command('grandoj-light')
      local light2 = vim.g.colors_name
      theme.command('dark')
      return { msg_list = msg_list, ok_list = ok_list, before = before,
        msg_bad = msg_bad, ok_bad = ok_bad, after_bad = after_bad,
        light = light, dark = dark, light2 = light2 }
    ]])
    eq(true, out.ok_list)
    eq(true, out.msg_list:match('dark') ~= nil and out.msg_list:match('light') ~= nil)
    eq(false, out.ok_bad)
    eq(out.before, out.after_bad)
    eq(true, out.msg_bad:match('mantido') ~= nil)
    eq('grandoj-light', out.light)
    eq('grandoj', out.dark)
    eq('grandoj-light', out.light2)
    -- registro unico do comando
    local root = repo_root()
    local core_src = read(root .. '/runtime/lua/grandoj/core/init.lua')
    local ui_src = read(root .. '/runtime/lua/grandoj/ui/init.lua')
    eq(nil, core_src:find("nvim_create_user_command('GrandoJTheme'", 1, true))
    eq(true, ui_src:find("nvim_create_user_command('GrandoJTheme'", 1, true) ~= nil)
  end)

  it('uso real: lite sem splash mostra identidade, nunca intro upstream', function()
    local out = lua([[
      require('grandoj.core').teardown()
      require('grandoj.core').setup({ mode = 'lite', layout_restore = false })
      vim.cmd('enew!')
      local shown = require('grandoj.ui.splash').maybe_show()
      local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
      return { shown = shown, text = text, shortmess = vim.o.shortmess }
    ]])
    eq(true, out.shown)
    eq(true, out.text:match('GrandoJ TUI') ~= nil)
    eq(nil, out.text:find('Nvim is open source', 1, true))
    eq(true, out.shortmess:find('I', 1, true) ~= nil)
  end)

  it('uso real: diretorio abre layout IDE com explorer no root', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ 'x' }, root .. '/arquivo.txt')
      vim.cmd('edit ' .. vim.fn.fnameescape(root))
      local handled = require('grandoj.ui').handle_startup()
      local layout = require('grandoj.ui.layout').state()
      return { handled = handled, sidebar = layout.sidebar_open,
        root = require('grandoj.ui.explorer').root(), expected = root,
        current_ft = vim.bo.filetype }
    ]])
    eq(true, out.handled)
    eq(true, out.sidebar)
    eq(out.expected, out.root)
    eq(true, out.current_ft ~= 'netrw')
  end)

  it('uso real: config invalida avisa curto e com acento', function()
    local out = lua([[
      require('grandoj.core').teardown()
      require('grandoj.core').setup({ splash = false, layout_restore = false,
        mode = 'errado', sidebar_width = 'largo' })
      vim.wait(300)
      local errors = table.concat(require('grandoj.core').state().errors, '\n')
      return { errors = errors, messages = vim.fn.execute('messages') }
    ]])
    eq(true, out.errors:match('inválida') ~= nil)
    eq(nil, out.errors:find('invalida', 1, true))
    eq(true, out.errors:match('deve ser número, recebido texto') ~= nil)
    eq(true, out.messages:match('Configuração com problema') ~= nil)
  end)

  it('uso real: prompt de confianca com teclas distintas e lang info do arquivo', function()
    local root = repo_root()
    local trust_src = read(root .. '/runtime/lua/grandoj/workspace/trust.lua')
    eq(true, trust_src:find("'&Confiar e executar\\n&Não confiar'", 1, true) ~= nil)
    local out = lua([[
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, 'p')
      vim.fn.writefile({ 'chave: valor' }, dir .. '/app.yaml')
      vim.cmd('edit ' .. vim.fn.fnameescape(dir .. '/app.yaml'))
      local lines = table.concat(
        require('grandoj.langs').info_lines(dir, 0), '\n')
      return { lines = lines,
        bottom = vim.fn.getcompletion('GrandoJBottom ', 'cmdline'),
        search = vim.fn.getcompletion('GrandoJSearch ', 'cmdline') }
    ]])
    eq(true, out.lines:match('filetype: yaml') ~= nil)
    eq(true, out.lines:match('servidor deste arquivo: yaml') ~= nil)
    eq(true, vim.tbl_contains(out.bottom, 'git'))
    eq(true, vim.tbl_contains(out.bottom, 'debug'))
    eq(true, vim.tbl_contains(out.bottom, 'testes'))
    eq(true, vim.tbl_contains(out.search, 'symbols'))
  end)

  it('uso real: aviso LSP ausente uma vez, curto, sem bloquear', function()
    local out = lua([[
      if vim.fn.executable('yaml-language-server') == 1 then
        return { skipped = true }
      end
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, 'p')
      vim.fn.writefile({ 'a: 1' }, dir .. '/um.yaml')
      vim.fn.writefile({ 'b: 2' }, dir .. '/dois.yaml')
      vim.cmd('messages clear')
      vim.cmd('edit ' .. vim.fn.fnameescape(dir .. '/um.yaml'))
      vim.cmd('edit ' .. vim.fn.fnameescape(dir .. '/dois.yaml'))
      local messages = vim.fn.execute('messages')
      local _, count = messages:gsub('LSP yaml ausente', '')
      return { count = count, messages = messages }
    ]])
    if not out.skipped then
      eq(1, out.count, out.messages)
      eq(nil, out.messages:find('Press ENTER', 1, true))
    end
  end)

  it('testes: JUnit anotado com qualquer nome e reconhecido uma vez', function()
    local out = lua([[
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir .. '/src/test/java/app', 'p')
      vim.fn.writefile({
        'package app;',
        'import org.junit.jupiter.api.Test;',
        'class CarrinhoTest {',
        '    @Test',
        '    void somaItens() {}',
        '    @Test',
        '    void testTotal() {}',
        '}',
      }, dir .. '/src/test/java/app/CarrinhoTest.java')
      local suites = require('grandoj.tests').discover(dir)
      local cases = {}
      for _, suite in ipairs(suites) do
        for _, case in ipairs(suite.cases) do cases[#cases + 1] = case.name end
      end
      return cases
    ]])
    eq({ 'somaItens', 'testTotal' }, out)
  end)

  it('pacote: pasta interna estavel, permissoes normalizadas e readme honesto', function()
    local root = repo_root()
    local package = read(root .. '/scripts/grandoj/package.sh')
    eq(true, package:find('name="grandoj-linux-$arch"', 1, true) ~= nil)
    eq(true, package:find('chmod -R a+rX,go-w', 1, true) ~= nil)
    eq(true, package:find('chmod a-s', 1, true) ~= nil)
    local readme = read(root .. '/README.md')
    eq(true, readme:find('./grandoj-linux-x86_64/install.sh', 1, true) ~= nil)
    local missing = {}
    for _, cmd in ipairs({ 'GrandoJTasks', 'GrandoJTerminal', 'GrandoJPalette',
        'GrandoJSession', 'GrandoJLayout', 'GrandoJSidebar', 'GrandoJBottom',
        'GrandoJSplash' }) do
      if not readme:find(cmd, 1, true) then missing[#missing + 1] = cmd end
    end
    eq('', table.concat(missing, ','))
    eq(true, readme:find('não têm adaptador de debug conhecido', 1, true) ~= nil)
    eq(nil, readme:find('testados instalando e removendo de verdade', 1, true))
  end)
end)
