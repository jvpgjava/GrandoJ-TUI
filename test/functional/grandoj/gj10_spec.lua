local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local fake = vim.fn.getcwd() .. '/test/functional/grandoj/fake_lsp.py'

local function make_maven()
  return lua([[
    local root = vim.fn.tempname()
    local main = root .. '/api/src/main/java/com/exemplo'
    local test = root .. '/api/src/test/java/com/exemplo'
    vim.fn.mkdir(main, 'p')
    vim.fn.mkdir(test, 'p')
    vim.fn.mkdir(root .. '/api/src/main/resources', 'p')
    vim.fn.mkdir(root .. '/core/src/main/java/com/exemplo', 'p')
    vim.fn.writefile({
      '<project>',
      '  <parent>',
      '    <groupId>org.springframework.boot</groupId>',
      '    <artifactId>spring-boot-starter-parent</artifactId>',
      '    <version>3.4.1</version>',
      '  </parent>',
      '  <properties><java.version>21</java.version></properties>',
      '  <modules><module>api</module><module>core</module></modules>',
      '</project>',
    }, root .. '/pom.xml')
    vim.fn.writefile({ '#!/bin/sh', 'echo wrapper-rodou "$@"' }, root .. '/mvnw')
    vim.fn.setfperm(root .. '/mvnw', 'rwxr-xr-x')
    vim.fn.writefile({
      'package com.exemplo;',
      '',
      'import org.springframework.boot.autoconfigure.SpringBootApplication;',
      '',
      '@SpringBootApplication',
      'public class App {',
      '    public static void main(String[] args) {',
      '    }',
      '}',
    }, main .. '/App.java')
    vim.fn.writefile({
      'package com.exemplo;',
      '',
      'import org.springframework.web.bind.annotation.GetMapping;',
      'import org.springframework.web.bind.annotation.PostMapping;',
      'import org.springframework.web.bind.annotation.RequestMapping;',
      'import org.springframework.web.bind.annotation.RequestMethod;',
      'import org.springframework.web.bind.annotation.RestController;',
      '',
      '@RestController',
      '@RequestMapping("/cursos")',
      'public class CursoController {',
      '',
      '    @GetMapping',
      '    public String listar() {',
      '        return "[]";',
      '    }',
      '',
      '    @PostMapping("/{id}/matricular")',
      '    public String matricular() {',
      '        return "ok";',
      '    }',
      '',
      '    @RequestMapping(value = "/{id}", method = RequestMethod.DELETE)',
      '    public String remover() {',
      '        return "ok";',
      '    }',
      '}',
    }, main .. '/CursoController.java')
    vim.fn.writefile({
      'package com.exemplo;',
      '',
      'import org.springframework.stereotype.Service;',
      '',
      '@Service',
      'public class CursoService {',
      '}',
    }, main .. '/CursoService.java')
    vim.fn.writefile({
      'package com.exemplo;',
      '',
      'import jakarta.persistence.Entity;',
      '',
      '@Entity',
      'public class Curso {',
      '}',
    }, root .. '/core/src/main/java/com/exemplo/Curso.java')
    vim.fn.writefile({
      'package com.exemplo;',
      '',
      'import org.junit.jupiter.api.Test;',
      '',
      'class CursoControllerTest {',
      '',
      '    @Test',
      '    void deveListar() {',
      '        assert true;',
      '    }',
      '}',
    }, test .. '/CursoControllerTest.java')
    vim.fn.writefile({
      'spring.application.name=demo',
      'server.port=8081',
      'spring.datasource.password=segredo-que-nao-vaza',
    }, root .. '/api/src/main/resources/application.properties')
    vim.fn.writefile({ 'server.port=8082' },
      root .. '/api/src/main/resources/application-dev.properties')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    return root
  ]])
end

local function make_gradle()
  return lua([[
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. '/app/src/main/java/com/exemplo', 'p')
    vim.fn.mkdir(root .. '/app/src/main/resources', 'p')
    vim.fn.writefile({
      'rootProject.name = "demo"',
      'include("app", "lib")',
    }, root .. '/settings.gradle.kts')
    vim.fn.writefile({
      'plugins {',
      '    java',
      '    id("org.springframework.boot") version "3.4.1"',
      '}',
      'java { toolchain { languageVersion = JavaLanguageVersion.of(21) } }',
      'dependencies { implementation("org.springframework.boot:spring-boot-starter-web") }',
    }, root .. '/build.gradle.kts')
    vim.fn.writefile({ '#!/bin/sh', 'echo gradlew-rodou "$@"' }, root .. '/gradlew')
    vim.fn.setfperm(root .. '/gradlew', 'rwxr-xr-x')
    vim.fn.writefile({
      'spring:',
      '  application:',
      '    name: demo',
      'server:',
      '  port: 8080',
    }, root .. '/app/src/main/resources/application.yml')
    vim.fn.writefile({
      'server:',
      '  port: 8083',
    }, root .. '/app/src/main/resources/application-local.yml')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    return root
  ]])
end

describe('GrandoJ TUI GJ10', function()
  before_each(function()
    clear()
    api.nvim_command('filetype plugin indent on')
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false,
      trust_prompt = false })]])
    lua([[vim.wait(80)]])
    api.nvim_command('enew!')
  end)

  it('modulo Java e lazy: texto e projeto nao-Java nao carregam', function()
    eq(false, lua([[return package.loaded['grandoj.java'] ~= nil ]]))
    local root = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ 'all:', '\t@echo ok' }, root .. '/Makefile')
      vim.fn.writefile({ 'texto simples' }, root .. '/nota.txt')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/nota.txt'))
      local list = require('grandoj.tasks').discover({ root = root })
      return { root = root, tasks = #list }
    ]])
    eq(true, root.tasks >= 1)
    eq(false, lua([[return package.loaded['grandoj.java'] ~= nil ]]))
  end)

  it('deteccao Maven multi-modulo com Spring, wrapper e perfis', function()
    local root = make_maven()
    local info = lua(([[return require('grandoj.java').detect(%q)]]):format(root))
    eq(true, info.is_java)
    eq('maven', info.build_tool)
    eq(root .. '/mvnw', info.wrapper)
    eq('api,core', table.concat(info.modules, ','))
    eq(true, info.spring.detected)
    eq('3.4.1', info.spring.version)
    eq('21', info.declared_java)
    eq('dev', table.concat(info.profiles, ','))
    eq(2, #info.config_files)
    local health = table.concat(
      lua(([[return require('grandoj.java').health_lines(%q)]]):format(root)), '\n')
    eq(true, health:match('Spring Boot: detectado') ~= nil)
    eq(true, health:match('wrapper do projeto') ~= nil)
    eq(true, health:match('JDK:') ~= nil)
    eq(true, health:match('jdtls:') ~= nil)
    if lua([[return vim.fn.executable('jdtls')]]) == 0 then
      eq(true, health:match('jdtls: ausente') ~= nil)
      eq(true, health:match('nada é baixado automaticamente') ~= nil)
    end
    if lua([[return vim.fn.executable('java')]]) == 0 then
      eq(true, health:match('JDK: ausente') ~= nil)
      eq(true, health:match('JAVA_HOME') ~= nil)
    end
  end)

  it('deteccao Gradle Kotlin DSL com Spring, modulos e perfil no env', function()
    local root = make_gradle()
    local info = lua(([[return require('grandoj.java').detect(%q)]]):format(root))
    eq('gradle', info.build_tool)
    eq('kotlin', info.gradle_dsl)
    eq(root .. '/gradlew', info.wrapper)
    eq('app,lib', table.concat(info.modules, ','))
    eq(true, info.spring.detected)
    eq('3.4.1', info.spring.version)
    eq('local', table.concat(info.profiles, ','))
    local out = lua((([[
      local java = require('grandoj.java')
      java.set_profiles(%q, 'local')
      local list = require('grandoj.tasks').discover({ root = %q })
      local ids, run_task = {}, nil
      for _, task in ipairs(list) do
        ids[#ids + 1] = task.id
        if task.id == 'gradle:run' then run_task = task end
      end
      return {
        ids = table.concat(ids, ','),
        env = run_task and run_task.env.SPRING_PROFILES_ACTIVE,
        name = run_task and run_task.name,
        display = run_task and require('grandoj.tasks').display_cmd(run_task),
        active = java.active_profiles(%q),
      }
    ]]):format(root, root, root)))
    for _, id in ipairs({ 'gradle:compile', 'gradle:build', 'gradle:test',
        'gradle:check', 'gradle:run', 'gradle:test:app', 'gradle:compile:lib' }) do
      eq(true, out.ids:find(id, 1, true) ~= nil, id)
    end
    eq('local', out.active)
    eq('local', out.env)
    eq(true, out.name:match('perfil local') ~= nil)
    -- env exibido mascarado: nome da chave sim, valor nao
    eq(true, out.display:match('SPRING_PROFILES_ACTIVE=') ~= nil)
    eq(nil, out.display:match('SPRING_PROFILES_ACTIVE=local'))
  end)

  it('endpoints e beans listados e painel navega', function()
    local root = make_maven()
    local scan = lua(([[return require('grandoj.java').scan(%q)]]):format(root))
    eq(3, #scan.endpoints)
    local by_key = {}
    for _, endpoint in ipairs(scan.endpoints) do
      by_key[endpoint.method .. ' ' .. endpoint.path] = endpoint.handler
    end
    eq('listar', by_key['GET /cursos'])
    eq('matricular', by_key['POST /cursos/{id}/matricular'])
    eq('remover', by_key['DELETE /cursos/{id}'])
    local beans = {}
    for _, bean in ipairs(scan.beans) do
      beans[bean.annotation] = bean.fqcn
    end
    eq('com.exemplo.App', beans['@SpringBootApplication'])
    eq('com.exemplo.CursoController', beans['@RestController'])
    eq('com.exemplo.CursoService', beans['@Service'])
    eq('com.exemplo.Curso', beans['@Entity'])
    -- painel Java lista e Enter pula para o endpoint
    local panel = lua([[
      require('grandoj.ui.layout').open_bottom('java')
      local buf = vim.api.nvim_win_get_buf(require('grandoj.ui.layout').state().bottom_win)
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      local target_line = nil
      for i, line in ipairs(lines) do
        if line:match('GET%s+/cursos%s') then target_line = i end
      end
      local jumped = false
      if target_line then
        jumped = require('grandoj.ui.java').activate(target_line)
      end
      return {
        text = table.concat(lines, '\n'),
        jumped = jumped,
        file = vim.api.nvim_buf_get_name(0),
        lnum = vim.api.nvim_win_get_cursor(0)[1],
      }
    ]])
    eq(true, panel.text:match('Endpoints %(3%)') ~= nil)
    eq(true, panel.text:match('Spring Boot detectado 3%.4%.1') ~= nil)
    eq(true, panel.jumped)
    eq(true, panel.file:match('CursoController%.java$') ~= nil)
    eq(13, panel.lnum)
  end)

  it('classe e teste alternam; criar tipo com pacote e sem sobrescrever', function()
    local root = make_maven()
    local main_file = root .. '/api/src/main/java/com/exemplo/CursoController.java'
    local test_file = root .. '/api/src/test/java/com/exemplo/CursoControllerTest.java'
    api.nvim_command('edit ' .. main_file)
    eq(test_file, lua([[return require('grandoj.java').goto_counterpart()]]))
    eq(main_file, lua([[return require('grandoj.java').goto_counterpart()]]))
    -- criar classe qualificada: pacote vira caminho e declaracao
    local created = lua((([[
      local java = require('grandoj.java')
      local path, err = java.create_type('class', 'com.exemplo.Aluno', {
        root = %q, base_dir = %q .. '/api/src/main/java',
        confirm = function() return true end, open = false,
      })
      local again, again_err = java.create_type('class', 'com.exemplo.Aluno', {
        root = %q, base_dir = %q .. '/api/src/main/java',
        confirm = function() return true end, open = false,
      })
      local bad, bad_err = java.create_type('class', '123Invalida', {
        root = %q, confirm = function() return true end, open = false,
      })
      local record = java.create_type('record', 'Matricula', {
        root = %q, base_dir = %q .. '/api/src/main/java/com/exemplo',
        confirm = function() return true end, open = false,
      })
      local test = java.create_type('test', 'AlunoTest', {
        root = %q, base_dir = %q .. '/api/src/test/java/com/exemplo',
        confirm = function() return true end, open = false,
      })
      return {
        path = path, err = err, again = again, again_err = again_err,
        bad = bad, bad_err = bad_err,
        content = table.concat(vim.fn.readfile(path), '\n'),
        record_content = table.concat(vim.fn.readfile(record), '\n'),
        test_content = table.concat(vim.fn.readfile(test), '\n'),
      }
    ]]):format(root, root, root, root, root, root, root, root, root)))
    eq(root .. '/api/src/main/java/com/exemplo/Aluno.java', created.path)
    eq(true, created.content:match('package com%.exemplo;') ~= nil)
    eq(true, created.content:match('public class Aluno') ~= nil)
    eq(nil, created.again)
    eq(true, created.again_err:match('não sobrescrevo') ~= nil)
    eq(nil, created.bad)
    eq(true, created.bad_err:match('nome inválido') ~= nil)
    eq(true, created.record_content:match('public record Matricula%(%)') ~= nil)
    eq(true, created.test_content:match('org%.junit%.jupiter%.api%.Test') ~= nil)
    -- contrapartida inexistente: oferece criar o teste
    api.nvim_command('edit ' .. root .. '/api/src/main/java/com/exemplo/CursoService.java')
    local made = lua([[
      return require('grandoj.java').goto_counterpart({
        confirm = function() return true end,
      })
    ]])
    eq(root .. '/api/src/test/java/com/exemplo/CursoServiceTest.java', made)
    eq(true, lua([[return vim.api.nvim_buf_get_name(0):match('CursoServiceTest%.java$') ~= nil]]))
  end)

  it('properties: chaves sem valores e completar conhecido', function()
    local root = make_maven()
    local props = root .. '/api/src/main/resources/application.properties'
    local keys = lua(([[return require('grandoj.java').properties_keys_in_file(%q)]])
      :format(props))
    local names = {}
    for _, key in ipairs(keys) do
      names[#names + 1] = key.key
    end
    eq('spring.application.name,server.port,spring.datasource.password',
      table.concat(names, ','))
    api.nvim_command('edit ' .. props)
    eq(true, lua([[return vim.bo.omnifunc:match('complete_properties') ~= nil]]))
    local items = lua([[
      local java = require('grandoj.java')
      local out = {}
      for _, item in ipairs(java.complete_properties(0, 'spring.data')) do
        out[#out + 1] = item.word
      end
      return table.concat(out, ',')
    ]])
    eq(true, items:match('spring%.datasource%.url') ~= nil)
    eq(true, items:match('spring%.data%.redis%.host') ~= nil)
    -- segredo do arquivo nao aparece em health nem no painel
    local health = table.concat(lua([[return require('grandoj.health').report()]]), '\n')
    eq(nil, health:match('segredo%-que%-nao%-vaza'))
  end)

  it('tarefas Java, filtro classe/metodo, parse de erro e imports', function()
    local root = make_maven()
    local ids = lua((([[
      local list = require('grandoj.tasks').discover({ root = %q })
      local out = {}
      for _, task in ipairs(list) do out[#out + 1] = task.id end
      return table.concat(out, ',')
    ]]):format(root)))
    for _, id in ipairs({ 'maven:compile', 'maven:build', 'maven:test',
        'maven:verify', 'maven:run', 'maven:compile:api', 'maven:test:core' }) do
      eq(true, ids:find(id, 1, true) ~= nil, id)
    end
    -- filtro de classe a partir da producao e de metodo no teste
    local test_file = root .. '/api/src/test/java/com/exemplo/CursoControllerTest.java'
    api.nvim_command('edit ' .. test_file)
    lua([[vim.api.nvim_win_set_cursor(0, { 9, 0 })]])
    local filters = lua((([[
      local java = require('grandoj.java')
      local by_method = java.test_filter_task(%q, vim.api.nvim_buf_get_name(0))
      local by_class = java.test_filter_task(%q, vim.api.nvim_buf_get_name(0),
        { method = false })
      return {
        method_cmd = table.concat(by_method.cmd, ' '),
        class_cmd = table.concat(by_class.cmd, ' '),
      }
    ]]):format(root, root)))
    eq(true, filters.method_cmd:match('%-Dtest=CursoControllerTest#deveListar') ~= nil)
    eq(true, filters.class_cmd:match('%-Dtest=CursoControllerTest$') ~= nil)
    -- gradle filtra por fqcn.metodo
    local gradle_root = make_gradle()
    local gradle_filter = lua((([[
      local file = %q .. '/app/src/test/java/com/exemplo/CursoTest.java'
      local task = require('grandoj.java').test_filter_task(%q, file,
        { method = 'deveListar' })
      return table.concat(task.cmd, ' ')
    ]]):format(gradle_root, gradle_root)))
    eq(true, gradle_filter:match('%-%-tests com%.exemplo%.CursoTest%.deveListar') ~= nil)
    -- parse de erro Maven e javac clicavel
    local parsed = lua((([[
      local file = %q .. '/api/src/main/java/com/exemplo/CursoController.java'
      local lines = {
        '[ERROR] ' .. file .. ':[14,9] cannot find symbol',
        file .. ':18: error: incompatible types',
      }
      local errors = require('grandoj.tasks').parse_errors(lines, %q)
      local out = {}
      for _, err in ipairs(errors) do
        out[#out + 1] = err.tool .. ':' .. err.lnum .. ':' .. err.col
      end
      return table.concat(out, ',')
    ]]):format(root, root)))
    eq(true, parsed:match('maven:14:9') ~= nil)
    eq(true, parsed:match('javac:18:1') ~= nil)
    -- organizar imports basico honesto
    local imports = lua([[
      vim.cmd('enew!')
      vim.bo.filetype = 'java'
      vim.api.nvim_buf_set_lines(0, 0, -1, false, {
        'package com.exemplo;',
        '',
        'import java.util.List;',
        'import com.exemplo.NaoUsado;',
        'import java.util.ArrayList;',
        'import java.util.List;',
        'import static org.junit.jupiter.api.Assertions.assertTrue;',
        'import java.util.*;',
        '',
        'public class X {',
        '    List<String> nomes = new ArrayList<>();',
        '}',
      })
      local summary = require('grandoj.java').organize_imports(0)
      return {
        before = summary.before, after = summary.after,
        text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n'),
      }
    ]])
    eq(6, imports.before)
    eq(4, imports.after)
    eq(nil, imports.text:match('NaoUsado'))
    eq(true, imports.text:match('import java%.util%.%*;') ~= nil)
    eq(true, imports.text:match('import static') ~= nil)
    local first_list = imports.text:find('import java.util.ArrayList', 1, true)
    local second_list = imports.text:find('import java.util.List;', 1, true)
    eq(true, first_list < second_list)
  end)

  it('workspace nao confiavel nao executa tarefa nem jdtls; confiavel libera', function()
    local root = make_maven()
    local blocked_task = lua([[
      local task = require('grandoj.tasks').find('maven:compile')
      local run, err = require('grandoj.tasks').run(task)
      return { run = run, err = err, available = task.available }
    ]])
    eq(true, blocked_task.available)
    eq(nil, blocked_task.run)
    eq(true, blocked_task.err:match('não confiável') ~= nil)
    -- jdtls (mesmo ausente) nao inicia sem confianca: importa o projeto
    local main_file = root .. '/api/src/main/java/com/exemplo/App.java'
    api.nvim_command('edit ' .. main_file)
    local state = lua([[local _, s = require('grandoj.lsp').maybe_start(0) return s]])
    eq('bloqueado', state)
    eq(0, lua([[return #vim.lsp.get_clients({ bufnr = 0 })]]))
    local status = lua([[
      for _, item in ipairs(require('grandoj.lsp').statuses()) do
        if item.name == 'jdtls' then return item.state .. '|' .. item.detail end
      end
      return ''
    ]])
    eq(true, status:match('bloqueado') ~= nil)
    eq(true, status:match('GrandoJTrust allow') ~= nil)
    -- configuracao conhecida do jdtls: workspace proprio e settings Java
    local cfg = lua(([[return require('grandoj.java').jdtls_config(%q)]]):format(root))
    eq('jdtls', cfg.cmd[1])
    eq('-data', cfg.cmd[2])
    eq(true, cfg.cmd[3]:match('grandoj%-jdtls') ~= nil)
    eq(true, cfg.settings.java.import.maven.enabled)
    eq(true, cfg.settings.java.import.gradle.enabled)
    -- confianca libera a tarefa (wrapper da fixture) e o servidor falso
    lua(([[require('grandoj.workspace.trust').allow(%q)]]):format(root))
    local done = lua([[
      local task = require('grandoj.tasks').find('maven:compile')
      require('grandoj.tasks').run(task)
      vim.wait(5000, function()
        return require('grandoj.tasks').last_run().status ~= 'running'
      end, 50)
      local last = require('grandoj.tasks').last_run()
      return { status = last.status, output = table.concat(last.lines, '\n') }
    ]])
    eq('success', done.status)
    eq(true, done.output:match('wrapper%-rodou %-B compile') ~= nil)
    lua(([[require('grandoj').setup({
      splash = false, layout_restore = false, trust_prompt = false,
      lsp_servers = { jdtls = { cmd = { 'python3', %q }, filetypes = { 'java' } } },
    })]]):format(fake))
    api.nvim_command('edit ' .. main_file)
    lua([[require('grandoj.lsp').maybe_start(0)]])
    eq(true, lua([[return vim.wait(5000, function()
      return #vim.lsp.get_clients({ bufnr = 0 }) > 0 end, 50)]]))
    eq(true, lua([[return vim.wait(5000, function()
      return #vim.diagnostic.get(0) > 0 end, 50)]]))
    lua([[vim.api.nvim_win_set_cursor(0, { 6, 14 })]])
    local decl = lua([[return require('grandoj.lsp').declaration()]])
    eq(1, decl.lnum)
  end)
end)
