local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local function make_angular()
  return lua([[
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. '/src/app/cursos', 'p')
    vim.fn.mkdir(root .. '/projects/admin/src/app', 'p')
    vim.fn.writefile({
      '{"version":1,"projects":{',
      ' "app":{"projectType":"application","root":"","sourceRoot":"src","prefix":"app"},',
      ' "admin":{"projectType":"application","root":"projects/admin",',
      '   "sourceRoot":"projects/admin/src","prefix":"app"}}}',
    }, root .. '/angular.json')
    vim.fn.writefile({
      '{"name":"demo","scripts":{"start":"ng serve","test":"ng test"},',
      ' "dependencies":{"@angular/core":"^19.0.0"},',
      ' "devDependencies":{"typescript":"~5.6.0",',
      '   "@angular/language-service":"^19.0.0"}}',
    }, root .. '/package.json')
    vim.fn.writefile({ '' }, root .. '/pnpm-lock.yaml')
    vim.fn.writefile({
      '{ // tsconfig com comentario',
      '  "compilerOptions": { "baseUrl": ".",',
      '    "paths": { "@app/*": ["src/app/*"], } }',
      '}',
    }, root .. '/tsconfig.json')
    vim.fn.writefile({
      "import { Component } from '@angular/core';",
      '@Component({',
      "  selector: 'app-cursos',",
      '  standalone: true,',
      "  templateUrl: './cursos.component.html',",
      "  styleUrl: './cursos.component.scss',",
      '})',
      'export class CursosComponent {}',
    }, root .. '/src/app/cursos/cursos.component.ts')
    vim.fn.writefile({ '<p>cursos</p>' }, root .. '/src/app/cursos/cursos.component.html')
    vim.fn.writefile({ '' }, root .. '/src/app/cursos/cursos.component.scss')
    vim.fn.writefile({ "describe('CursosComponent', () => {});" },
      root .. '/src/app/cursos/cursos.component.spec.ts')
    vim.fn.writefile({
      "import { Routes } from '@angular/router';",
      'export const routes: Routes = [',
      "  { path: 'cursos', loadComponent: () => import('./cursos/cursos.component') },",
      "  { path: '', redirectTo: 'cursos', pathMatch: 'full' },",
      '];',
    }, root .. '/src/app/app.routes.ts')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    return root
  ]])
end

local function make_kotlin()
  return lua([[
    local root = vim.fn.tempname()
    for _, set in ipairs({ 'commonMain', 'commonTest', 'jvmMain', 'jvmTest',
        'androidMain', 'iosMain' }) do
      vim.fn.mkdir(root .. '/shared/src/' .. set .. '/kotlin/com/exemplo', 'p')
    end
    vim.fn.writefile({ 'rootProject.name = "demo"', 'include(":shared")' },
      root .. '/settings.gradle.kts')
    vim.fn.writefile({
      'plugins {',
      '    kotlin("multiplatform") version "2.1.0"',
      '}',
      'kotlin { jvm(); androidTarget(); iosArm64() }',
    }, root .. '/shared/build.gradle.kts')
    vim.fn.writefile({ '#!/bin/sh', 'echo gradlew-rodou "$@"' }, root .. '/gradlew')
    vim.fn.setfperm(root .. '/gradlew', 'rwxr-xr-x')
    vim.fn.writefile({ 'package com.exemplo', '', 'class Curso(val nome: String)' },
      root .. '/shared/src/commonMain/kotlin/com/exemplo/Curso.kt')
    vim.fn.writefile({ 'package com.exemplo', '', 'class CursoTest {}' },
      root .. '/shared/src/commonTest/kotlin/com/exemplo/CursoTest.kt')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    return root
  ]])
end

describe('GrandoJ TUI GJ11', function()
  before_each(function()
    clear()
    api.nvim_command('filetype plugin indent on')
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false,
      trust_prompt = false })]])
    lua([[vim.wait(80)]])
    api.nvim_command('enew!')
  end)

  it('modulos de linguagem sao lazy: Java nao carrega Angular e vice-versa', function()
    local root = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ '<project></project>' }, root .. '/pom.xml')
      vim.fn.writefile({ 'class App {}' }, root .. '/App.java')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/App.java'))
      require('grandoj.tasks').discover({ root = root })
      return root
    ]])
    eq(true, lua([[return package.loaded['grandoj.java'] ~= nil]]))
    eq(false, lua([[return package.loaded['grandoj.angular'] ~= nil]]))
    eq(false, lua([[return package.loaded['grandoj.kotlin'] ~= nil]]))
    eq(false, lua([[return package.loaded['grandoj.langs'] ~= nil]]))
    local _ = root
  end)

  it('angular: deteccao, projetos, paths, componente e rotas', function()
    local root = make_angular()
    local info = lua(([[return require('grandoj.angular').detect(%q)]]):format(root))
    eq(true, info.angular)
    eq('^19.0.0', info.angular_version)
    eq('pnpm', info.manager)
    eq(2, #info.projects)
    eq(true, info.ts_paths['@app/*'] ~= nil)
    local comps = lua(([[return require('grandoj.angular').components(%q)]]):format(root))
    eq(1, #comps)
    eq('app-cursos', comps[1].selector)
    eq(true, comps[1].standalone)
    eq(true, comps[1].template:match('cursos%.component%.html$') ~= nil)
    eq(1, #comps[1].styles)
    eq(true, comps[1].spec:match('spec%.ts$') ~= nil)
    local out = lua((([[
      local routes, modules = require('grandoj.angular').routes_and_modules(%q)
      local paths = {}
      for _, r in ipairs(routes) do paths[#paths + 1] = r.path end
      return { paths = table.concat(paths, ','), modules = #modules }
    ]]):format(root)))
    eq(true, out.paths:find('cursos', 1, true) ~= nil)
    eq(true, out.modules >= 1)
    -- relacionado: componente -> template -> estilo -> teste
    local rel = lua((([[
      vim.cmd('edit ' .. vim.fn.fnameescape(%q))
      local a = require('grandoj.angular')
      local first = a.goto_related('template')
      local second = a.goto_related('spec')
      return { first = first, second = second }
    ]]):format(root .. '/src/app/cursos/cursos.component.ts')))
    eq(true, rel.first:match('%.html$') ~= nil)
    eq(true, rel.second:match('%.spec%.ts$') ~= nil)
    eq(false, lua([[return package.loaded['grandoj.java'] ~= nil]]))
  end)

  it('angular: tarefas ng, servidor ausente diagnosticado e trust no generate', function()
    local root = make_angular()
    local out = lua((([[
      local list = require('grandoj.tasks').discover({ root = %q })
      local ids = {}
      for _, task in ipairs(list) do ids[#ids + 1] = task.id end
      local health = table.concat(
        require('grandoj.angular').health_lines(%q), '\n')
      local _, err = require('grandoj.angular').generate(
        'component', 'turmas', { root = %q, confirm = true })
      return { ids = table.concat(ids, ','), health = health, err = err }
    ]]):format(root, root, root)))
    for _, id in ipairs({ 'angular:serve:app', 'angular:build:app',
        'angular:test:app', 'angular:lint:admin' }) do
      eq(true, out.ids:find(id, 1, true) ~= nil, id)
    end
    eq(true, out.health:match('gerenciador %(lockfile%): pnpm') ~= nil)
    eq(true, out.err:match('não confiável') ~= nil)
    -- confiável e sem ng: template de dados declarado cria os arquivos
    local created = lua((([[
      require('grandoj.workspace.trust').allow(%q)
      local result, err = require('grandoj.angular').generate(
        'component', 'turmas', { root = %q, confirm = true })
      return { result = result, err = err,
        exists = vim.fn.filereadable(
          %q .. '/src/app/turmas/turmas.component.ts') }
    ]]):format(root, root, root)))
    if lua([[return vim.fn.executable('ng')]]) == 0 then
      eq(1, created.exists, tostring(created.err))
      eq(4, #created.result)
    end
  end)

  it('kotlin/kmp: source sets, classe-teste e tarefas gradle', function()
    local root = make_kotlin()
    local info = lua(([[return require('grandoj.kotlin').detect(%q)]]):format(root))
    eq(true, info.kotlin)
    eq(true, info.kmp)
    eq('2.1.0', info.kotlin_version)
    eq(6, #info.source_sets)
    local out = lua((([[
      local file = %q .. '/shared/src/commonMain/kotlin/com/exemplo/Curso.kt'
      vim.cmd('edit ' .. vim.fn.fnameescape(file))
      local target = require('grandoj.kotlin').goto_counterpart()
      local list = require('grandoj.tasks').discover({ root = %q })
      local ids = {}
      for _, task in ipairs(list) do ids[#ids + 1] = task.id end
      local health = table.concat(
        require('grandoj.kotlin').health_lines(%q), '\n')
      return { target = target, ids = table.concat(ids, ','), health = health }
    ]]):format(root, root, root)))
    eq(true, out.target:match('commonTest.*CursoTest%.kt$') ~= nil)
    for _, id in ipairs({ 'kotlin:build', 'kotlin:test', 'kotlin:jvm-test' }) do
      eq(true, out.ids:find(id, 1, true) ~= nil, id)
    end
    eq(true, out.health:match('source sets:') ~= nil)
    eq(true, out.health:match('commonMain') ~= nil)
    eq(true, out.health:match('macOS') ~= nil)
    eq(false, lua([[return package.loaded['grandoj.angular'] ~= nil]]))
  end)

  it('demais linguagens: deteccao, tarefas e health honesto', function()
    local root = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/.venv/bin', 'p')
      vim.fn.writefile({ '#!/bin/sh' }, root .. '/.venv/bin/python')
      vim.fn.setfperm(root .. '/.venv/bin/python', 'rwxr-xr-x')
      vim.fn.writefile({ 'module exemplo.com/demo', '', 'go 1.23' }, root .. '/go.mod')
      vim.fn.writefile({ '[project]', 'name = "demo"', '[tool.pytest.ini_options]' },
        root .. '/pyproject.toml')
      vim.fn.writefile({ '[package]', 'name = "demo"', 'version = "0.1.0"' },
        root .. '/Cargo.toml')
      vim.fn.writefile({ 'cmake_minimum_required(VERSION 3.20)' },
        root .. '/CMakeLists.txt')
      vim.fn.writefile({ '{"name":"exemplo/demo","scripts":{"test":"phpunit"}}' },
        root .. '/composer.json')
      vim.fn.writefile({ "source 'https://rubygems.org'" }, root .. '/Gemfile')
      vim.fn.mkdir(root .. '/spec', 'p')
      vim.fn.writefile({ 'scalaVersion := "3.5.0"' }, root .. '/build.sbt')
      vim.fn.writefile({ '<Project></Project>' }, root .. '/Demo.csproj')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      return root
    ]])
    local out = lua((([[
      local info = require('grandoj.langs').detect(%q)
      local list = require('grandoj.tasks').discover({ root = %q })
      local ids, pytest_cmd = {}, nil
      for _, task in ipairs(list) do
        ids[#ids + 1] = task.id
        if task.id == 'python:pytest' then pytest_cmd = task.cmd[1] end
      end
      return {
        go = info.go and info.go.module, gov = info.go and info.go.version,
        venv = info.python and info.python.venv,
        rust = info.rust and info.rust.package,
        scala = info.scala and info.scala.version,
        ids = table.concat(ids, ','), pytest_cmd = pytest_cmd,
        health = table.concat(require('grandoj.langs').health_lines(%q), '\n'),
      }
    ]]):format(root, root, root)))
    eq('exemplo.com/demo', out.go)
    eq('1.23', out.gov)
    eq(root .. '/.venv', out.venv)
    eq(root .. '/.venv/bin/python', out.pytest_cmd)
    eq('demo', out.rust)
    eq('3.5.0', out.scala)
    for _, id in ipairs({ 'go:test', 'python:pytest', 'cargo:test',
        'cmake:build', 'dotnet:test', 'php:composer-test', 'ruby:rspec',
        'scala:test' }) do
      eq(true, out.ids:find(id, 1, true) ~= nil, id)
    end
    eq(true, out.health:match('go: projeto detectado') ~= nil)
    eq(true, out.health:match('compile_commands') ~= nil)
  end)

  it('json/yaml: validar com linha do erro e formatar honesto', function()
    local out = lua([[
      local langs = require('grandoj.langs')
      vim.cmd('enew!')
      vim.bo.filetype = 'json'
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { '{', '  "a": 1,', '  "b": }', '}' })
      local json_err = langs.validate(0)
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { '{"a": 1}' })
      local json_ok = langs.validate(0)
      vim.bo.filetype = 'yaml'
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'nome: demo', '\tidade: 3' })
      local yaml_err = langs.validate(0)
      vim.api.nvim_buf_set_lines(0, 0, -1, false,
        { 'nome: demo', 'turmas:', '  - java', '  - angular' })
      local yaml_ok = langs.validate(0)
      local _, format_err = langs.format(0)
      return {
        json_lnum = json_err and json_err.lnum, json_ok = json_ok == nil,
        yaml_lnum = yaml_err and yaml_err.lnum, yaml_ok = yaml_ok == nil,
        format_err = format_err,
        prettier = vim.fn.executable('prettier'),
      }
    ]])
    eq(true, out.json_lnum >= 3)
    eq(true, out.json_ok)
    eq(2, out.yaml_lnum)
    eq(true, out.yaml_ok)
    if out.prettier == 0 then
      eq(true, out.format_err:match('prettier ausente') ~= nil)
    end
  end)

  it('comandos e acoes da GJ11 existem sem carregar modulos no setup', function()
    eq(false, lua([[return package.loaded['grandoj.angular'] ~= nil]]))
    local out = lua([[
      local actions = require('grandoj.core.actions')
      local ids = {}
      for _, action in ipairs(actions.list()) do ids[action.id] = true end
      return {
        angular = vim.fn.exists(':GrandoJAngular'),
        kotlin = vim.fn.exists(':GrandoJKotlin'),
        lang = vim.fn.exists(':GrandoJLang'),
        related = ids['grandoj.angular.related'] == true,
        goto_test = ids['grandoj.kotlin.goto_test'] == true,
        validate = ids['grandoj.lang.validate'] == true,
      }
    ]])
    eq(2, out.angular)
    eq(2, out.kotlin)
    eq(2, out.lang)
    eq(true, out.related)
    eq(true, out.goto_test)
    eq(true, out.validate)
  end)
end)
