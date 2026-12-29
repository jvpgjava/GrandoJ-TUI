--- Angular/TypeScript do GrandoJ (GJ11), carregado sob demanda:
--- projeto sem angular.json não carrega este módulo nem varre nada.
--- Detecção lê arquivos do projeto, sem executar código dele;
--- rotas/módulos são reconhecimento textual com limite declarado
--- (quem resolve de verdade é o Angular Language Service).
local M = {}

local MAX_SCAN = 2000

local function exists(path)
  return vim.uv.fs_stat(path) ~= nil
end

local function read_file(path)
  local f = io.open(path, 'r')
  if not f then return nil end
  local content = f:read('*a')
  f:close()
  return content
end

--- JSON com comentários e vírgula final (tsconfig): remoção
--- conservadora fora de strings para o decode não quebrar.
local function decode_jsonc(content)
  local out, i, in_str, esc = {}, 1, false, false
  while i <= #content do
    local c = content:sub(i, i)
    local nxt = content:sub(i + 1, i + 1)
    if in_str then
      out[#out + 1] = c
      if esc then esc = false
      elseif c == '\\' then esc = true
      elseif c == '"' then in_str = false end
      i = i + 1
    elseif c == '"' then
      in_str = true
      out[#out + 1] = c
      i = i + 1
    elseif c == '/' and nxt == '/' then
      local nl = content:find('\n', i, true)
      i = nl or (#content + 1)
    elseif c == '/' and nxt == '*' then
      local close = content:find('*/', i + 2, true)
      i = close and (close + 2) or (#content + 1)
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  local cleaned = table.concat(out):gsub(',%s*([%]}])', '%1')
  local ok, data = pcall(vim.json.decode, cleaned)
  return ok and type(data) == 'table' and data or nil
end
M._decode_jsonc = decode_jsonc

local function manager_of(root)
  if exists(root .. '/pnpm-lock.yaml') then return 'pnpm' end
  if exists(root .. '/yarn.lock') then return 'yarn' end
  if exists(root .. '/bun.lockb') or exists(root .. '/bun.lock') then return 'bun' end
  return 'npm'
end

---@param root string
---@return table info
function M.detect(root)
  local info = { root = root, angular = false, projects = {}, manager = manager_of(root) }
  local pkg = decode_jsonc(read_file(root .. '/package.json') or '')
  if pkg then
    local deps = vim.tbl_extend('force',
      type(pkg.dependencies) == 'table' and pkg.dependencies or {},
      type(pkg.devDependencies) == 'table' and pkg.devDependencies or {})
    info.angular_version = deps['@angular/core']
    info.typescript_version = deps['typescript']
    info.has_language_service = deps['@angular/language-service'] ~= nil
      or exists(root .. '/node_modules/@angular/language-service')
    info.scripts = type(pkg.scripts) == 'table' and pkg.scripts or {}
  end
  local ng = decode_jsonc(read_file(root .. '/angular.json') or '')
  if ng and type(ng.projects) == 'table' then
    info.angular = true
    local names = vim.tbl_keys(ng.projects)
    table.sort(names)
    for _, name in ipairs(names) do
      local proj = ng.projects[name]
      if type(proj) == 'table' then
        local proj_root = type(proj.root) == 'string' and proj.root or ''
        info.projects[#info.projects + 1] = {
          name = name,
          root = proj_root,
          source_root = type(proj.sourceRoot) == 'string'
            and proj.sourceRoot or (proj_root .. '/src'),
          project_type = type(proj.projectType) == 'string'
            and proj.projectType or 'application',
          targets = type(proj.architect) == 'table'
            and vim.tbl_keys(proj.architect) or nil,
          prefix = type(proj.prefix) == 'string' and proj.prefix or nil,
        }
      end
    end
    info.default_project = type(ng.defaultProject) == 'string'
      and ng.defaultProject or nil
    if not info.default_project then
      for _, proj in ipairs(info.projects) do
        if proj.root == '' then info.default_project = proj.name break end
      end
      info.default_project = info.default_project
        or (info.projects[1] and info.projects[1].name)
    end
  end
  local tsconfig = decode_jsonc(read_file(root .. '/tsconfig.json') or '')
    or decode_jsonc(read_file(root .. '/tsconfig.base.json') or '')
  if tsconfig and type(tsconfig.compilerOptions) == 'table' then
    info.ts_paths = tsconfig.compilerOptions.paths or {}
    info.ts_base_url = tsconfig.compilerOptions.baseUrl
  end
  info.ng_local = exists(root .. '/node_modules/.bin/ng')
    and (root .. '/node_modules/.bin/ng') or nil
  info.ng = info.ng_local or (vim.fn.executable('ng') == 1 and 'ng' or nil)
  info.node_modules = exists(root .. '/node_modules')
  return info
end

local function scan_files(root, pattern)
  local out = {}
  local dirs = { root .. '/src', root .. '/projects', root .. '/apps', root .. '/libs' }
  for _, dir in ipairs(dirs) do
    if exists(dir) then
      for _, file in ipairs(vim.fn.glob(dir .. '/**/' .. pattern, false, true)) do
        if not file:find('/node_modules/', 1, true) then
          out[#out + 1] = file
          if #out >= MAX_SCAN then return out end
        end
      end
    end
  end
  table.sort(out)
  return out
end

--- Componentes com template/estilo/teste associados.
---@param root string
---@return table[]
function M.components(root)
  local out = {}
  for _, file in ipairs(scan_files(root, '*.component.ts')) do
    local content = read_file(file) or ''
    local dir = vim.fn.fnamemodify(file, ':h')
    local function resolve(rel)
      if not rel then return nil end
      local path = vim.fs.normalize(dir .. '/' .. rel)
      return exists(path) and path or nil
    end
    local styles = {}
    local style_block = content:match('styleUrls?%s*:%s*%[(.-)%]')
    if style_block then
      for rel in style_block:gmatch("['\"]([^'\"]+)['\"]") do
        local path = resolve(rel)
        if path then styles[#styles + 1] = path end
      end
    end
    local single_style = content:match("styleUrl%s*:%s*['\"]([^'\"]+)['\"]")
    if single_style then
      local path = resolve(single_style)
      if path then styles[#styles + 1] = path end
    end
    local spec = file:gsub('%.component%.ts$', '.component.spec.ts')
    out[#out + 1] = {
      file = file,
      selector = content:match("selector%s*:%s*['\"]([^'\"]+)['\"]"),
      standalone = content:match('standalone%s*:%s*true') ~= nil,
      template = resolve(content:match("templateUrl%s*:%s*['\"]([^'\"]+)['\"]")),
      inline_template = content:match('template%s*:%s*`') ~= nil
        or content:match("template%s*:%s*['\"]") ~= nil,
      styles = styles,
      spec = exists(spec) and spec or nil,
    }
  end
  return out
end

--- Rotas e módulos reconhecidos textualmente (limite declarado:
--- constantes, spreads e rotas montadas em runtime quem resolve
--- é o servidor de linguagem).
---@param root string
---@return table routes, table modules
function M.routes_and_modules(root)
  local routes, modules = {}, {}
  local files = scan_files(root, '*.ts')
  for _, file in ipairs(files) do
    local content = read_file(file) or ''
    if content:find('Routes', 1, true) or content:find('RouterModule', 1, true)
        or file:match('%.routes%.ts$') or file:match('%-routing%.module%.ts$') then
      for path in content:gmatch("path%s*:%s*'([^']*)'") do
        routes[#routes + 1] = { path = path, file = file }
      end
      for path in content:gmatch('path%s*:%s*"([^"]*)"') do
        routes[#routes + 1] = { path = path, file = file }
      end
    end
    if content:find('@NgModule', 1, true) then
      modules[#modules + 1] = { file = file, kind = 'NgModule' }
    elseif content:match('standalone%s*:%s*true') then
      modules[#modules + 1] = { file = file, kind = 'standalone' }
    end
  end
  return routes, modules
end

--- Arquivos relacionados ao atual: componente, template, estilo, teste.
---@param file string|nil
---@return string[]
function M.related(file)
  file = file or vim.api.nvim_buf_get_name(0)
  if file == '' then return {} end
  local base = file:gsub('%.component%.spec%.ts$', '')
    :gsub('%.component%.ts$', ''):gsub('%.component%.html$', '')
    :gsub('%.component%.s?css$', ''):gsub('%.component%.less$', '')
  if base == file then
    -- serviço/diretiva/pipe: teste ao lado
    local stem = file:gsub('%.ts$', '')
    local out = {}
    for _, cand in ipairs({ stem .. '.ts', stem .. '.spec.ts' }) do
      if exists(cand) then out[#out + 1] = cand end
    end
    return out
  end
  local out = {}
  for _, cand in ipairs({
    base .. '.component.ts', base .. '.component.html',
    base .. '.component.scss', base .. '.component.css',
    base .. '.component.less', base .. '.component.spec.ts',
  }) do
    if exists(cand) then out[#out + 1] = cand end
  end
  return out
end

---@param kind string|nil template|style|spec|next
---@return string|nil path, string|nil err
function M.goto_related(kind)
  local current = vim.api.nvim_buf_get_name(0)
  local related = M.related(current)
  if #related == 0 then
    return nil, 'nenhum arquivo relacionado (componente/template/estilo/teste)'
  end
  local target = nil
  if kind and kind ~= 'next' then
    local suffix = { template = '.component.html',
      spec = '.component.spec.ts', component = '.component.ts' }
    for _, path in ipairs(related) do
      local matches = kind == 'style'
        and path:match('%.component%.(scss|css|less|sass)$')
        or path:find(suffix[kind] or kind, 1, true)
      if matches and path ~= current then
        target = path
        break
      end
    end
    if not target then
      return nil, 'relacionado "' .. kind .. '" não existe para este componente'
    end
  else
    for i, path in ipairs(related) do
      if path == current then
        target = related[i % #related + 1]
        break
      end
    end
    target = target or related[1]
  end
  vim.cmd('edit ' .. vim.fn.fnameescape(target))
  return target
end

--- Tarefas Angular pela infra da GJ09 (ng local preferido).
---@param root string
---@return table[]
function M.tasks(root)
  local info = M.detect(root)
  if not info.angular then return {} end
  local ng = info.ng or 'ng'
  local out = {}
  local function add(id, name, kind, args)
    local cmd = { ng }
    vim.list_extend(cmd, args)
    out[#out + 1] = { id = id, name = name, source = 'angular', root = root,
      kind = kind, cmd = cmd }
  end
  for _, proj in ipairs(info.projects) do
    local suffix = #info.projects > 1 and (' ' .. proj.name) or ''
    if proj.project_type == 'application' then
      add('angular:serve:' .. proj.name, 'Angular: serve' .. suffix, 'run',
        { 'serve', proj.name })
    end
    local function has_target(name)
      return not proj.targets or vim.tbl_contains(proj.targets, name)
    end
    if has_target('build') then
      add('angular:build:' .. proj.name, 'Angular: build' .. suffix, 'build',
        { 'build', proj.name })
    end
    if has_target('test') then
      add('angular:test:' .. proj.name, 'Angular: test' .. suffix, 'test',
        { 'test', proj.name, '--watch=false' })
    end
    if has_target('lint') then
      add('angular:lint:' .. proj.name, 'Angular: lint' .. suffix, 'test',
        { 'lint', proj.name })
    end
  end
  return out
end

local function pascal(name)
  return (name:gsub('[-_](%w)', function(c) return c:upper() end)
    :gsub('^%w', string.upper))
end

--- Criar componente/serviço: ng generate só com confirmação e
--- workspace confiável; sem ng, template de dados declarado.
---@param kind string component|service
---@param name string nome kebab (pode ter caminho)
---@param opts table|nil { root, confirm }
---@return table|string|nil result, string|nil err
function M.generate(kind, name, opts)
  opts = opts or {}
  local root = opts.root or require('grandoj.workspace.project').root()
  if not require('grandoj.workspace.trust').is_trusted(root) then
    return nil, 'workspace não confiável: gerar código do projeto exige '
      .. ':GrandoJTrust allow antes'
  end
  if kind ~= 'component' and kind ~= 'service' then
    return nil, 'tipo não suportado: ' .. tostring(kind) .. ' (component|service)'
  end
  if not name or not name:match('^[%w][%w%-%_/]*$') or name:find('%.%.') then
    return nil, 'nome inválido para gerar: ' .. tostring(name)
  end
  local info = M.detect(root)
  if info.ng then
    if not opts.confirm then
      return nil, 'confirmação necessária: ng generate ' .. kind .. ' ' .. name
    end
    return { id = 'angular:generate', name = 'Angular: generate ' .. kind .. ' ' .. name,
      source = 'angular', root = root, kind = 'other',
      cmd = { info.ng, 'generate', kind, name } }
  end
  -- sem ng: template de dados, declarado como tal
  local proj = nil
  for _, candidate in ipairs(info.projects) do
    if candidate.name == info.default_project then proj = candidate break end
  end
  proj = proj or info.projects[1]
  local src = root .. '/' .. ((proj and proj.source_root) or 'src')
  if not require('grandoj.security').inside_root(root, src) then
    return nil, 'sourceRoot fora do projeto no angular.json; geração recusada'
  end
  local dir = src .. '/app/' .. name
  local base = vim.fn.fnamemodify(name, ':t')
  local class = pascal(base) .. (kind == 'component' and 'Component' or 'Service')
  local files = {}
  if kind == 'component' then
    files = {
      [base .. '.component.ts'] = {
        "import { Component } from '@angular/core';",
        '',
        '@Component({',
        "  selector: 'app-" .. base .. "',",
        '  standalone: true,',
        "  templateUrl: './" .. base .. ".component.html',",
        "  styleUrl: './" .. base .. ".component.scss',",
        '})',
        'export class ' .. class .. ' {}',
      },
      [base .. '.component.html'] = { '<p>' .. base .. ' works!</p>' },
      [base .. '.component.scss'] = { '' },
      [base .. '.component.spec.ts'] = {
        "import { ComponentFixture, TestBed } from '@angular/core/testing';",
        '',
        "import { " .. class .. " } from './" .. base .. ".component';",
        '',
        "describe('" .. class .. "', () => {",
        '  let component: ' .. class .. ';',
        '  let fixture: ComponentFixture<' .. class .. '>;',
        '',
        '  beforeEach(async () => {',
        '    await TestBed.configureTestingModule({',
        '      imports: [' .. class .. '],',
        '    }).compileComponents();',
        '',
        '    fixture = TestBed.createComponent(' .. class .. ');',
        '    component = fixture.componentInstance;',
        '    fixture.detectChanges();',
        '  });',
        '',
        "  it('should create', () => {",
        '    expect(component).toBeTruthy();',
        '  });',
        '});',
      },
    }
  else
    dir = src .. '/app'
    files = {
      [base .. '.service.ts'] = {
        "import { Injectable } from '@angular/core';",
        '',
        '@Injectable({',
        "  providedIn: 'root',",
        '})',
        'export class ' .. class .. ' {',
        '  constructor() {}',
        '}',
      },
    }
  end
  for fname in pairs(files) do
    if exists(dir .. '/' .. fname) then
      return nil, 'já existe: ' .. dir .. '/' .. fname
    end
  end
  vim.fn.mkdir(dir, 'p')
  local created = {}
  for fname, lines in pairs(files) do
    vim.fn.writefile(lines, dir .. '/' .. fname)
    created[#created + 1] = dir .. '/' .. fname
  end
  table.sort(created)
  return created
end

--- Configuração do Angular Language Service para o registro da
--- GJ08: probe locations do próprio projeto, sem download.
---@param root string
---@return table|nil
function M.server_config(root)
  local info = M.detect(root)
  if not info.angular then return nil end
  local cmd = { 'ngserver', '--stdio',
    '--tsProbeLocations', root .. '/node_modules',
    '--ngProbeLocations', root .. '/node_modules/@angular/language-service' }
  local local_bin = root .. '/node_modules/.bin/ngserver'
  if exists(local_bin) then cmd[1] = local_bin end
  -- probe locations carregam código do node_modules do projeto
  -- e o binário pode ser o do projeto: só com confiança
  return { cmd = cmd, requires_trust = true }
end

---@param root string|nil
---@return string[]
function M.health_lines(root)
  root = root or require('grandoj.workspace.project').root()
  local info = M.detect(root)
  if not info.angular and not info.angular_version then
    return { 'angular/typescript: nenhum angular.json neste projeto' }
  end
  local lines = { 'angular/typescript:' }
  lines[#lines + 1] = '  @angular/core: ' .. tostring(info.angular_version or 'não declarado')
  lines[#lines + 1] = '  typescript: ' .. tostring(info.typescript_version or 'não declarado')
  lines[#lines + 1] = '  gerenciador (lockfile): ' .. info.manager
  lines[#lines + 1] = '  node_modules: ' .. (info.node_modules and 'presente'
    or 'ausente — rode a instalação do gerenciador você mesmo; nada é instalado sozinho')
  lines[#lines + 1] = '  ng: ' .. (info.ng or 'ausente — instale @angular/cli ou rode a instalação do projeto')
  lines[#lines + 1] = '  angular language service: '
    .. (info.has_language_service and 'declarado/presente'
      or 'ausente — instale @angular/language-service no projeto para templates')
  for _, proj in ipairs(info.projects) do
    lines[#lines + 1] = ('  projeto %s (%s) em %s'):format(
      proj.name, proj.project_type, proj.root ~= '' and proj.root or '.')
  end
  if info.ts_paths and next(info.ts_paths) then
    local aliases = vim.tbl_keys(info.ts_paths)
    table.sort(aliases)
    lines[#lines + 1] = '  tsconfig paths: ' .. table.concat(aliases, ', ')
  end
  return lines
end

---@param root string|nil
---@return string[]
function M.info_lines(root)
  root = root or require('grandoj.workspace.project').root()
  local lines = M.health_lines(root)
  local components = M.components(root)
  lines[#lines + 1] = ('componentes (%d):'):format(#components)
  for _, comp in ipairs(components) do
    lines[#lines + 1] = ('  %s%s%s'):format(
      comp.selector or vim.fn.fnamemodify(comp.file, ':t'),
      comp.standalone and ' [standalone]' or '',
      comp.template and ' template' or (comp.inline_template and ' template inline' or ''))
  end
  local routes, modules = M.routes_and_modules(root)
  lines[#lines + 1] = ('rotas reconhecidas textualmente (%d):'):format(#routes)
  for _, route in ipairs(routes) do
    lines[#lines + 1] = ('  /%s  (%s)'):format(route.path,
      vim.fn.fnamemodify(route.file, ':t'))
  end
  lines[#lines + 1] = ('módulos/standalone (%d):'):format(#modules)
  for _, mod in ipairs(modules) do
    lines[#lines + 1] = ('  %s %s'):format(mod.kind, vim.fn.fnamemodify(mod.file, ':t'))
  end
  lines[#lines + 1] = 'limite: reconhecimento textual; constantes e rotas '
    .. 'montadas em runtime quem resolve é o Angular Language Service'
  return lines
end

return M
