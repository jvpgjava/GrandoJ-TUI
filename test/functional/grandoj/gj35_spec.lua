local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code) return api.nvim_exec_lua(code, {}) end

-- Fakes no PATH: docker registra cada chamada (args já separados
-- pelo exec em lista) e responde JSON como o CLI real; php/rdbg/
-- metals/php-debug-adapter só existem para detecção/derivação.
-- Adaptador real nenhum roda aqui: sessão PHP/Ruby/Scala de
-- verdade segue não provada nesta VM.
local setup_fake = [==[
  local bindir = vim.fn.tempname()
  local root = vim.fn.tempname()
  vim.fn.mkdir(bindir, 'p')
  vim.fn.mkdir(root .. '/spec', 'p')
  vim.fn.mkdir(root .. '/src/main/scala', 'p')
  vim.fn.mkdir(root .. '/src/test/scala', 'p')
  local log = bindir .. '/docker.log'
  vim.fn.writefile({}, log)
  local function fake(name, lines)
    vim.fn.writefile(lines, bindir .. '/' .. name)
    vim.fn.setfperm(bindir .. '/' .. name, 'rwxr-xr-x')
  end
  fake('docker', {
    '#!/bin/sh',
    'printf "%s\\n" "$*" >> "$FAKE_DOCKER_LOG"',
    'if [ "$FAKE_DOCKER_DAEMON" = down ]; then',
    '  echo "Cannot connect to the Docker daemon at'
      .. ' unix:///var/run/docker.sock. Is the docker daemon'
      .. ' running?" >&2',
    '  exit 1',
    'fi',
    'case "$*" in',
    '  "ps -a --format {{json .}}")',
    '    echo \'{"ID":"abc123","Names":"web","Image":"nginx:1",'
      .. '"State":"running","Status":"Up 2h"}\'',
    '    echo \'{"ID":"def456","Names":"db","Image":"postgres:16",'
      .. '"State":"exited","Status":"Exited (0)"}\' ;;',
    '  "images --format {{json .}}")',
    '    echo \'{"Repository":"nginx","Tag":"1","ID":"sha256:aa",'
      .. '"Size":"100MB"}\' ;;',
    '  "volume ls --format {{json .}}")',
    '    echo \'{"Name":"dados","Driver":"local"}\' ;;',
    '  "network ls --format {{json .}}")',
    '    echo \'{"Name":"app_default","Driver":"bridge",'
      .. '"Scope":"local"}\' ;;',
    '  "compose version") echo "Docker Compose version v2.0" ;;',
    '  *"config --services") printf "web\\ndb\\n" ;;',
    '  *"ps -a --format json")',
    '    echo \'[{"Service":"web","State":"running",'
      .. '"Status":"Up","ID":"abc123"}]\' ;;',
    '  "logs --tail 200 web") printf "linha um\\nlinha dois\\n" ;;',
    '  *"logs --no-color --tail 200 web") echo "log do servico" ;;',
    '  "version --format {{.Server.Version}}") echo "27.0.3" ;;',
    '  *) echo ok ;;',
    'esac',
  })
  fake('php', {
    '#!/bin/sh',
    'if [ "$1" = -m ]; then echo "[PHP Modules]";'
      .. ' if [ "$FAKE_PHP_XDEBUG" = 1 ]; then echo Xdebug; fi; fi',
  })
  fake('php-debug-adapter', { '#!/bin/sh', 'exit 0' })
  fake('rdbg', { '#!/bin/sh', 'exit 0' })
  fake('metals', { '#!/bin/sh', 'exit 0' })
  vim.env.FAKE_DOCKER_LOG = log
  vim.env.FAKE_DOCKER_DAEMON = ''
  vim.env.FAKE_PHP_XDEBUG = '1'
  vim.env.PATH = bindir .. ':' .. vim.env.PATH
  vim.fn.writefile({ 'services:', '  web:', '    image: nginx:1',
    '  db:', '    image: postgres:16' }, root .. '/compose.yml')
  vim.fn.writefile({ "source 'https://rubygems.org'" },
    root .. '/Gemfile')
  vim.fn.writefile({ '<?php echo 1;' }, root .. '/index.php')
  vim.fn.writefile({ 'puts 1' }, root .. '/app.rb')
  vim.fn.writefile({ 'RSpec.describe 1 do end' },
    root .. '/spec/foo_spec.rb')
  vim.fn.writefile({ 'package app', '', '@main def main(): Unit = {}' },
    root .. '/src/main/scala/Main.scala')
  vim.fn.writefile({ 'package app', '',
    'object Servidor extends App {}' },
    root .. '/src/main/scala/Servidor.scala')
  vim.fn.writefile({ 'package app', 'class FooTest {}' },
    root .. '/src/test/scala/FooTest.scala')
  require('grandoj.workspace.trust').allow(root)
  _G.gj35 = { bindir = bindir, root = root, log = log }
  return { bindir, root }
]==]

describe('grandoj debug php ruby scala e painel docker', function()
  before_each(function()
    clear()
    lua([[require('grandoj').setup({})]])
    lua(setup_fake)
  end)

  it('launch PHP derivado com Xdebug e adaptador detectado', function()
    local out = lua([[
      local dap = require('grandoj.dap')
      local root = _G.gj35.root
      local adapter, present = dap.adapter_for('php', root)
      local config = dap.launch_config('php', root .. '/index.php', root)
      return {
        present, adapter.name, adapter.command()[1],
        config.type, config.request, config.program == root .. '/index.php',
        config.cwd == root, config.port, config.runtimeExecutable,
        dap.no_adapter.php == nil,
      }
    ]])
    eq({ true, 'php-debug (Xdebug)', 'php-debug-adapter', 'php',
      'launch', true, true, 9003, 'php' }, vim.list_slice(out, 1, 9))
    eq(true, out[10])
  end)

  it('PHP sem Xdebug declara e não deriva launch fingido', function()
    local out = lua([[
      vim.env.FAKE_PHP_XDEBUG = '0'
      local dap = require('grandoj.dap')
      local root = _G.gj35.root
      local config, err = dap.launch_config(
        'php', root .. '/index.php', root)
      return { config == nil, err:find('Xdebug ausente', 1, true) ~= nil,
        err:find('launch.json', 1, true) ~= nil }
    ]])
    eq({ true, true, true }, out)
  end)

  it('launch Ruby derivado: script, bundler e rspec', function()
    local out = lua([[
      local dap = require('grandoj.dap')
      local root = _G.gj35.root
      local adapter, present = dap.adapter_for('ruby', root)
      local plain = dap.launch_config('ruby', root .. '/app.rb', root)
      local spec = dap.launch_config(
        'ruby', root .. '/spec/foo_spec.rb', root)
      local ok, err = dap.start({ file = root .. '/app.rb',
        root = root, filetype = 'ruby' })
      return {
        present, adapter.transport, plain.type,
        plain.script == root .. '/app.rb', plain.useBundler,
        plain.command == nil, spec.command, ok,
        err:find('socket', 1, true) ~= nil,
        err:find('não iniciada', 1, true) ~= nil,
        dap.no_adapter.ruby == nil,
      }
    ]])
    eq({ true, 'socket', 'rdbg', true, true }, vim.list_slice(out, 1, 5))
    eq(true, out[6])
    eq({ 'bundle exec rspec', false, true, true },
      vim.list_slice(out, 7, 10))
    eq(true, out[11])
  end)

  it('launch Scala derivado: @main, App e descoberta Metals', function()
    local out = lua([[
      local dap = require('grandoj.dap')
      local root = _G.gj35.root
      local adapter, present = dap.adapter_for('scala', root)
      local main = dap.launch_config('scala',
        root .. '/src/main/scala/Main.scala', root)
      local app = dap.launch_config('scala',
        root .. '/src/main/scala/Servidor.scala', root)
      local test = dap.launch_config('scala',
        root .. '/src/test/scala/FooTest.scala', root)
      local ok, err = dap.start({
        file = root .. '/src/main/scala/Main.scala',
        root = root, filetype = 'scala' })
      return {
        present, adapter.transport, main.type, main.mainClass,
        main.metals.mainClass, app.mainClass, test.mainClass == nil,
        test.metals.runType, test.path:find('FooTest', 1, true) ~= nil,
        ok, err:find('TCP', 1, true) ~= nil, dap.no_adapter.scala == nil,
      }
    ]])
    eq({ true, 'tcp', 'scala', 'app.main', 'app.main',
      'app.Servidor' }, vim.list_slice(out, 1, 6))
    eq(true, out[7])
    eq({ 'testFile', true, false, true }, vim.list_slice(out, 8, 11))
    eq(true, out[12])
  end)

  it('adaptadores ausentes: instrução declarada, sem download', function()
    local out = lua([[
      local empty = vim.fn.tempname()
      vim.fn.mkdir(empty, 'p')
      local old_path, old_home = vim.env.PATH, vim.env.HOME
      vim.env.PATH = empty
      vim.env.HOME = empty
      local dap = require('grandoj.dap')
      local root = _G.gj35.root
      local _, php_present = dap.adapter_for('php', root)
      local _, ruby_present = dap.adapter_for('ruby', root)
      local _, scala_present = dap.adapter_for('scala', root)
      local ok, err = dap.start({ file = root .. '/index.php',
        root = root, filetype = 'php' })
      local health = table.concat(dap.health_lines(root), '\n')
      vim.env.PATH, vim.env.HOME = old_path, old_home
      return {
        php_present, ruby_present, scala_present, ok,
        err:find('php-debug-adapter no PATH', 1, true) ~= nil,
        err:find('não baixa', 1, true) ~= nil,
        health:find('gem install debug', 1, true) ~= nil,
        health:find('cs install metals', 1, true) ~= nil,
      }
    ]])
    eq({ false, false, false, false, true, true, true, true }, out)
  end)

  it('docker lista containers imagens volumes redes e compose', function()
    local out = lua([[
      local docker = require('grandoj.docker')
      local root = _G.gj35.root
      local containers = docker.containers()
      local images = docker.images()
      local volumes = docker.volumes()
      local networks = docker.networks()
      local services = docker.compose_services(root)
      local logs = docker.logs('web')
      local service_logs = docker.logs('web', { compose_root = root })
      return {
        docker.available(), #containers, containers[1].Names,
        containers[1].State, containers[2].State,
        images[1].Repository, images[1].Tag,
        volumes[1].Name, networks[1].Name,
        #services, services[1].name, services[1].state,
        services[2].name, services[2].state,
        logs[1], logs[2], service_logs[1],
        docker.compose_file(root),
      }
    ]])
    eq({ true, 2, 'web', 'running', 'exited', 'nginx', '1',
      'dados', 'app_default', 2, 'db', 'sem container', 'web',
      'running', 'linha um', 'linha dois', 'log do servico',
      'compose.yml' }, out)
  end)

  it('painel abre com seções e comando/ações exportados', function()
    local out = lua([[
      local docker = require('grandoj.docker')
      docker.setup()
      local win, buf = docker.open(_G.gj35.root)
      local text = table.concat(
        vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      vim.api.nvim_win_close(win, true)
      return {
        vim.fn.exists(':GrandoJDocker'),
        text:find('## Containers', 1, true) ~= nil,
        text:find('web', 1, true) ~= nil,
        text:find('## Imagens', 1, true) ~= nil,
        text:find('## Volumes', 1, true) ~= nil,
        text:find('## Redes', 1, true) ~= nil,
        text:find('## Compose', 1, true) ~= nil,
        type(docker.actions.open), type(docker.actions.compose_up),
        type(docker.actions.remove), type(docker.setup),
      }
    ]])
    eq({ 2, true, true, true, true, true, true, 'function',
      'function', 'function', 'function' }, out)
  end)

  it('start stop restart rm em lista, destrutivo confirmado', function()
    local out = lua([[
      local docker = require('grandoj.docker')
      local yes = function() return true end
      local no = function() return false end
      local results = {
        docker.start('web'), docker.stop('web'),
        docker.restart('web'),
        docker.remove('db', { confirm = no }),
        docker.remove('db', { confirm = yes }),
        docker.remove('web', { confirm = yes, force = true }),
        docker.remove_resource('volume', 'dados', { confirm = no }),
        docker.remove_resource('volume', 'dados', { confirm = yes }),
        docker.start('-f'), docker.start('a b'),
        (docker.logs('--tail')) == nil,
      }
      local log = table.concat(vim.fn.readfile(_G.gj35.log), '\n')
      return {
        results[1], results[2], results[3], results[4],
        results[5], results[6], results[7], results[8],
        results[9], results[10], results[11],
        log:find('start web', 1, true) ~= nil,
        log:find('stop web', 1, true) ~= nil,
        log:find('restart web', 1, true) ~= nil,
        select(2, log:gsub('rm db', '')),
        log:find('rm -f web', 1, true) ~= nil,
        select(2, log:gsub('volume rm dados', '')),
        log:find('start %-f') ~= nil,
      }
    ]])
    eq({ true, true, true, false, true, true, false, true, false,
      false, true, true, true, true, 1, true, 1, false }, out)
  end)

  it('compose up/down confirmado e trust do workspace', function()
    local out = lua([[
      local docker = require('grandoj.docker')
      local root = _G.gj35.root
      local yes = function() return true end
      local no = function() return false end
      local up_no = docker.compose_up(root, { confirm = no })
      local up = docker.compose_up(root, { confirm = yes })
      local down_no = docker.compose_down(root, { confirm = no })
      local down = docker.compose_down(root, { confirm = yes })
      local other = vim.fn.tempname()
      vim.fn.mkdir(other, 'p')
      vim.fn.writefile({ 'services: {}' }, other .. '/compose.yml')
      local services, services_err = docker.compose_services(other)
      local calls = 0
      local up_untrusted, up_err = docker.compose_up(other, {
        confirm = function()
          calls = calls + 1
          return calls == 1 -- confirma o up, nega a confiança
        end,
      })
      local log = table.concat(vim.fn.readfile(_G.gj35.log), '\n')
      return {
        up_no, up, down_no, down,
        select(2, log:gsub('compose %-f compose%.yml up %-d', '')),
        select(2, log:gsub('compose %-f compose%.yml down', '')),
        services == nil,
        services_err:find('confiável', 1, true) ~= nil,
        up_untrusted,
        up_err:find('não confiável', 1, true) ~= nil,
      }
    ]])
    eq({ false, true, false, true, 1, 1, true, true, false, true },
      out)
  end)

  it('daemon fora e CLI ausente são erro honesto', function()
    local out = lua([[
      local docker = require('grandoj.docker')
      vim.env.FAKE_DOCKER_DAEMON = 'down'
      local containers, err = docker.containers()
      local health = table.concat(
        docker.health_lines(_G.gj35.root), '\n')
      vim.env.FAKE_DOCKER_DAEMON = ''
      local empty = vim.fn.tempname()
      vim.fn.mkdir(empty, 'p')
      local old_path = vim.env.PATH
      vim.env.PATH = empty
      local available = docker.available()
      local ok, _, cli_err = docker.run({ 'ps' })
      vim.env.PATH = old_path
      return {
        containers == nil,
        err:find('daemon do Docker não responde', 1, true) ~= nil,
        health:find('daemon:', 1, true) ~= nil,
        available, ok,
        cli_err:find('docker ausente no PATH', 1, true) ~= nil,
      }
    ]])
    eq({ true, true, true, false, false, true }, out)
  end)
end)
