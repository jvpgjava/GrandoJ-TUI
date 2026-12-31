--- Projeto: root por marcadores, gitignore, status Git, sessões e
--- recentes. Sessão é dado JSON, nunca script executável.
local M = {}

M.markers = {
  '.git', 'pom.xml', 'build.gradle', 'build.gradle.kts',
  'settings.gradle', 'settings.gradle.kts', 'package.json',
  'angular.json', 'Cargo.toml', 'go.mod', 'go.work', 'pyproject.toml',
  'composer.json', 'Gemfile', 'build.sbt', 'build.sc', 'deno.json',
  'deno.jsonc', 'nx.json', 'CMakeLists.txt', 'meson.build', 'mix.exs',
  'rebar.config', 'stack.yaml', 'cabal.project', 'Pipfile', 'setup.py',
  'requirements.txt', 'manage.py', 'Makefile', 'Dockerfile',
  'Containerfile', 'docker-compose.yml', 'docker-compose.yaml',
  'compose.yml', 'compose.yaml', 'Jenkinsfile', 'pubspec.yaml',
  'Package.swift', '.luarc.json', 'global.json', 'bunfig.toml',
  'pnpm-workspace.yaml', 'tsconfig.json', 'Gemfile.lock', 'artisan',
  'phpunit.xml', 'pytest.ini', 'go.work.sum',
  'build.zig', 'build.zig.zon', 'shard.yml', 'Project.toml',
  'DESCRIPTION', 'cpanfile', 'Makefile.PL', 'dune-project',
  'foundry.toml', 'Chart.yaml', 'kustomization.yaml',
  'kustomization.yml', 'ansible.cfg', 'playbook.yml',
  'playbook.yaml', 'WORKSPACE', 'WORKSPACE.bazel', 'MODULE.bazel',
  'BUILD.bazel', 'flake.nix', 'default.nix', 'buf.yaml', 'buf.yml',
  'graphql.config.yml', 'graphql.config.yaml', 'graphql.config.json',
  'prisma/schema.prisma',
}
-- marcadores por padrão (extensão de arquivo de projeto)
M.marker_globs = { '*.sln', '*.slnx', '*.csproj', '*.fsproj', '*.vbproj',
  '*.cabal', '*.tf', 'vite.config.*', 'webpack.config.*', '*.nimble',
  '*.Rproj', 'hardhat.config.*', 'tailwind.config.*',
  'cypress.config.*' }

local manual_root = nil
local manual_cwd = nil

local function is_dir(path)
  local stat = vim.uv.fs_stat(path)
  return stat ~= nil and stat.type == 'directory'
end

function M.normalize(path)
  path = vim.fn.fnamemodify(path, ':p')
  path = path:gsub('/+$', '')
  return path == '' and '/' or path
end

---@param start string|nil arquivo ou diretório de partida
---@return string root, boolean detected
function M.find_root(start)
  local dir = start and start ~= '' and start or vim.fn.getcwd()
  if manual_root then
    local probe = M.normalize(vim.fn.getcwd())
    if probe == manual_root
        or probe:sub(1, #manual_root + 1) == manual_root .. '/'
        or probe == manual_cwd then
      return manual_root, true
    end
    manual_root, manual_cwd = nil, nil
  end
  if not is_dir(dir) then
    dir = vim.fn.fnamemodify(dir, ':h')
  end
  dir = M.normalize(dir)
  local current = dir
  while true do
    for _, marker in ipairs(M.markers) do
      if vim.uv.fs_stat(current .. '/' .. marker) then
        return current, true
      end
    end
    for _, pattern in ipairs(M.marker_globs) do
      if #vim.fn.glob(current .. '/' .. pattern, false, true) > 0 then
        return current, true
      end
    end
    local parent = vim.fn.fnamemodify(current, ':h')
    if parent == current then
      break
    end
    current = parent
  end
  return M.normalize(vim.fn.getcwd()), false
end

---@param root string|nil nil volta à detecção automática
function M.set_root(root)
  manual_root = root and M.normalize(root) or nil
  manual_cwd = manual_root and M.normalize(vim.fn.getcwd()) or nil
  return M.find_root()
end

function M.root()
  local current = vim.api.nvim_buf_get_name(0)
  return (M.find_root(current ~= '' and current or nil))
end

-- Gitignore (parser próprio, padrões comuns) -----------------------------

local function pattern_to_lua(pat)
  local out = { '^' }
  local i = 1
  while i <= #pat do
    local c = pat:sub(i, i)
    if c == '*' then
      if pat:sub(i + 1, i + 1) == '*' then
        out[#out + 1] = '.*'
        i = i + 2
        if pat:sub(i, i) == '/' then
          i = i + 1
        end
      else
        out[#out + 1] = '[^/]*'
        i = i + 1
      end
    elseif c == '?' then
      out[#out + 1] = '[^/]'
      i = i + 1
    elseif c:match('[%.%+%-%(%)%$%^%%]') then
      out[#out + 1] = '%' .. c
      i = i + 1
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  out[#out + 1] = '$'
  return table.concat(out)
end

---@param root string
---@return table[] rules
function M.gitignore_rules(root)
  local rules = {}
  for _, file in ipairs({ root .. '/.gitignore', root .. '/.git/info/exclude' }) do
    local f = io.open(file, 'r')
    if f then
      for line in f:lines() do
        line = line:gsub('%s+$', '')
        if line ~= '' and not line:match('^#') then
          local negate = line:sub(1, 1) == '!'
          if negate then
            line = line:sub(2)
          end
          local dir_only = line:sub(-1) == '/'
          if dir_only then
            line = line:sub(1, -2)
          end
          local anchored = line:find('/', 1, true) ~= nil
          line = line:gsub('^/', '')
          if line ~= '' then
            rules[#rules + 1] = {
              negate = negate,
              dir_only = dir_only,
              anchored = anchored,
              lua = pattern_to_lua(line),
            }
          end
        end
      end
      f:close()
    end
  end
  return rules
end

---@param rules table[]
---@param rel string caminho relativo ao root, sem barra inicial
---@param is_directory boolean
---@return boolean
function M.is_ignored(rules, rel, is_directory)
  local ignored = false
  local base = rel:match('[^/]+$') or rel
  for _, rule in ipairs(rules) do
    if not rule.dir_only or is_directory then
      local target = rule.anchored and rel or base
      local matched = target:match(rule.lua) ~= nil
      if not matched and rule.anchored then
        -- padrão de diretório cobre o conteúdo abaixo dele
        local prefix = rel:match('^(.-)/')
        while prefix and not matched do
          matched = prefix:match(rule.lua) ~= nil
          prefix = prefix:match('^(.-)/[^/]+$')
        end
      end
      if matched then
        ignored = not rule.negate
      end
    end
  end
  return ignored
end

-- Status Git sem shell concatenado ---------------------------------------

---@param root string
---@return table<string,string> caminho absoluto -> código porcelain
function M.git_status(root)
  local status = {}
  if vim.fn.executable('git') ~= 1 or not vim.uv.fs_stat(root .. '/.git') then
    return status
  end
  -- status automático em repo não confiável não pode executar
  -- fsmonitor/hooks/pager apontados pelo .git/config do projeto
  local trusted = require('grandoj.workspace.trust').is_trusted(root)
  local cmd = { 'git', '-C', root }
  vim.list_extend(cmd, require('grandoj.security').git_safe_args(trusted))
  vim.list_extend(cmd, { 'status', '--porcelain' })
  local result = vim.system(cmd, { text = true }):wait(2000)
  if result.code ~= 0 then
    return status
  end
  local seen = 0
  for line in (result.stdout or ''):gmatch('[^\n]+') do
    seen = seen + 1
    if seen > 5000 then
      break -- status é enfeite do explorador, não vale travar por ele
    end
    local code, path = line:sub(1, 2), line:sub(4)
    path = path:match('.* %-> (.+)$') or path
    path = path:gsub('^"', ''):gsub('"$', '')
    if path ~= '' then
      status[M.normalize(root .. '/' .. path)] = code
    end
  end
  return status
end

-- Recentes e sessões (somente dados) --------------------------------------

local function state_file(name)
  return vim.fn.stdpath('state') .. '/' .. name
end

local function read_json(path)
  local content = require('grandoj.security').read_limited(path)
  if not content then
    return nil
  end
  local ok, data = pcall(vim.json.decode, content)
  return ok and type(data) == 'table' and data or nil
end

local function write_json(path, data)
  local ok, encoded = pcall(vim.json.encode, data)
  if not ok then
    return false
  end
  return require('grandoj.security').write_private(path, encoded)
end

function M.recents()
  local data = read_json(state_file('grandoj-recents.json')) or {}
  local function strings(list)
    local out = {}
    if type(list) == 'table' then
      for _, item in ipairs(list) do
        if type(item) == 'string' and item ~= '' and #out < 20 then
          out[#out + 1] = item
        end
      end
    end
    return out
  end
  return strings(data.files), strings(data.roots)
end

---@param file string|nil
---@param root string|nil
function M.record_recent(file, root)
  local files, roots = M.recents()
  local function push(list, value)
    if not value or value == '' then
      return list
    end
    local out = { value }
    for _, item in ipairs(list) do
      if item ~= value and #out < 20 then
        out[#out + 1] = item
      end
    end
    return out
  end
  write_json(state_file('grandoj-recents.json'), {
    files = push(files, file),
    roots = push(roots, root),
  })
end

local function session_path(root)
  local key = vim.fn.sha256(root):sub(1, 16)
  return state_file('grandoj-session-' .. key .. '.json')
end

---@param root string
---@param extra table|nil layout/expandidos vindos da interface
---@return boolean
function M.save_session(root, extra)
  local buffers = {}
  for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
    if info.name ~= '' and vim.bo[info.bufnr].buftype == '' then
      local cursor = { 1, 0 }
      for _, win in ipairs(vim.fn.win_findbuf(info.bufnr)) do
        cursor = vim.api.nvim_win_get_cursor(win)
        break
      end
      buffers[#buffers + 1] = { path = info.name, cursor = cursor }
    end
  end
  local data = {
    root = root,
    buffers = buffers,
    current = vim.api.nvim_buf_get_name(0),
    extra = extra or {},
  }
  M.record_recent(nil, root)
  return write_json(session_path(root), data)
end

---@param root string
---@return table|nil session
function M.load_session(root)
  return read_json(session_path(root))
end

---@param root string
---@return boolean restored
function M.restore_session(root)
  local session = M.load_session(root)
  if not session then
    return false
  end
  -- Confiança da GJ03: restaurar só abre arquivos, nunca executa
  -- código do projeto.
  local trust = require('grandoj.workspace.trust').status(root)
  session.trust_status = trust
  local buffers = type(session.buffers) == 'table' and session.buffers or {}
  for _, buffer in ipairs(buffers) do
    if type(buffer) == 'table' and type(buffer.path) == 'string'
        and vim.fn.filereadable(buffer.path) == 1 then
      vim.cmd('edit ' .. vim.fn.fnameescape(buffer.path))
      if type(buffer.cursor) == 'table'
          and type(buffer.cursor[1]) == 'number'
          and type(buffer.cursor[2]) == 'number' then
        pcall(vim.api.nvim_win_set_cursor, 0,
          { math.max(1, math.floor(buffer.cursor[1])),
            math.max(0, math.floor(buffer.cursor[2])) })
      end
    end
  end
  if type(session.current) == 'string'
      and vim.fn.filereadable(session.current) == 1 then
    vim.cmd('edit ' .. vim.fn.fnameescape(session.current))
  end
  M.record_recent(nil, root)
  return true
end

return M
