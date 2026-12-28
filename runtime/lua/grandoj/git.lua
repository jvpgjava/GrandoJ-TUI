--- Git integrado do GrandoJ: status, diff, stage por arquivo e por
--- hunk, commit, branches, stash, blame, histórico e remoto.
--- Regras: comando sempre em lista de argumentos (nunca shell),
--- caminho validado dentro do repositório, nada destrutivo sem
--- confirmação explícita de quem chama, hooks do projeto só rodam
--- em workspace confiável, credencial é do Git do usuário (o
--- GrandoJ nunca pede nem guarda senha) e segredo fora de log.
local M = {}

local function normalize(path)
  path = vim.fn.fnamemodify(path, ':p')
  path = path:gsub('/+$', '')
  return path == '' and '/' or path
end

---@return boolean
function M.available()
  return vim.fn.executable('git') == 1
end

-- Drivers nomeados no config do repo (filter/diff/merge/
-- credential/remote) não têm nome conhecido de antemão: em
-- workspace não confiável eles são enumerados pela leitura do
-- config (ler config não executa nada) e neutralizados um a um.
-- Sem isso, stage/checkout/diff executariam o comando que o
-- .git/config do projeto apontasse. Cache curto por root+mtime.
local driver_cache = {}

local function driver_overrides(root, base_args, env)
  local config_stat = vim.uv.fs_stat(root .. '/.git/config')
  local stamp = config_stat and (config_stat.mtime.sec .. ':' .. config_stat.size) or 'sem-config'
  local cached = driver_cache[root]
  if cached and cached.stamp == stamp
      and vim.uv.now() - cached.at < 5000 then
    return cached.args
  end
  local cmd = { 'git', '-C', root }
  vim.list_extend(cmd, base_args)
  vim.list_extend(cmd, { 'config', '--null', '--get-regexp',
    '^(filter|diff|merge|credential|remote)\\..*\\.(clean|smudge|process|textconv|command|driver|helper|uploadpack|receivepack)$' })
  local result = vim.system(cmd, { text = true, env = env }):wait(5000)
  local args = {}
  if result.code == 0 and result.stdout then
    local seen = {}
    for entry in result.stdout:gmatch('[^%z]+') do
      local key = entry:match('^([^\n]+)')
      if key and not seen[key] then
        seen[key] = true
        local neutral = nil
        local section, _, leaf = key:match('^(%w+)%.(.*)%.([%w]+)$')
        if section == 'filter'
            and (leaf == 'clean' or leaf == 'smudge' or leaf == 'process') then
          neutral = 'cat' -- conteúdo cru; LFS/filtro só com confiança
        elseif section == 'diff' and leaf == 'textconv' then
          neutral = 'cat'
        elseif section == 'diff' and leaf == 'command' then
          neutral = 'true'
        elseif section == 'merge' and leaf == 'driver' then
          neutral = 'false'
        elseif section == 'credential' and leaf == 'helper' then
          neutral = ''
        elseif section == 'remote' and leaf == 'uploadpack' then
          neutral = 'git-upload-pack'
        elseif section == 'remote' and leaf == 'receivepack' then
          neutral = 'git-receive-pack'
        end
        -- chave de config válida: sem espaço, sem controle, sem =
        if neutral ~= nil and key:match('^[%w_.-]+$') then
          args[#args + 1] = '-c'
          args[#args + 1] = key .. '=' .. neutral
        end
      end
    end
  end
  driver_cache[root] = { stamp = stamp, at = vim.uv.now(), args = args }
  return args
end

--- Executa git em lista de argumentos. Sem shell, sem concatenação.
---@param root string
---@param args string[]
---@param opts table|nil { input=string, hooks=boolean }
---@return boolean ok, string[] lines, integer code
function M.run(root, args, opts)
  opts = opts or {}
  if not M.available() then
    return false, { 'git ausente no PATH: instale o Git para usar o painel' }, -1
  end
  local trusted = require('grandoj.workspace.trust').is_trusted(root)
  local env = vim.fn.environ()
  -- credencial é do Git do usuário (helper/SSH agent); sem prompt
  -- de senha dentro do editor. Variáveis que redirecionam o repo
  -- ou injetam config não atravessam para o processo filho.
  env.GIT_TERMINAL_PROMPT = '0'
  env.GIT_PAGER = 'cat'
  env.PAGER = 'cat'
  env.GIT_EDITOR = 'true'
  for _, name in ipairs({ 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE',
      'GIT_OBJECT_DIRECTORY', 'GIT_ALTERNATE_OBJECT_DIRECTORIES',
      'GIT_CONFIG', 'GIT_CONFIG_GLOBAL', 'GIT_CONFIG_SYSTEM',
      'GIT_CONFIG_COUNT', 'GIT_CEILING_DIRECTORIES',
      'GIT_DISCOVERY_ACROSS_FILESYSTEM' }) do
    env[name] = nil
  end
  for name in pairs(env) do
    if name:match('^GIT_CONFIG_(KEY|VALUE)_') then
      env[name] = nil
    end
  end
  local cmd = { 'git', '-C', root }
  local safe = require('grandoj.security').git_safe_args(trusted)
  vim.list_extend(cmd, safe)
  if not trusted and args[1] ~= 'config' then
    vim.list_extend(cmd, driver_overrides(root, safe, env))
  end
  if opts.hooks == false and trusted then
    -- hooks desligados por pedido explícito mesmo com confiança
    cmd[#cmd + 1] = '-c'
    cmd[#cmd + 1] = 'core.hooksPath=/dev/null/grandoj-sem-hooks'
  end
  if not trusted and args[1] == 'diff' then
    -- diff externo/textconv do config não executa sem confiança
    -- (diff.external='' quebraria o diff: flags são o caminho)
    args = vim.list_extend({ 'diff', '--no-ext-diff', '--no-textconv' },
      vim.list_slice(args, 2))
  end
  vim.list_extend(cmd, args)
  local result = vim.system(cmd, {
    text = true,
    env = env,
    stdin = opts.input,
  }):wait(120000)
  -- stdout e a saida parseavel; stderr so entra em erro, senao
  -- warning de locale/hook contamina status/diff/log
  local out = result.stdout or ''
  if result.code ~= 0 then
    out = out .. (result.stderr or '')
  end
  local lines = {}
  for line in (out .. '\n'):gmatch('([^\n]*)\n') do
    lines[#lines + 1] = line
  end
  while #lines > 0 and lines[#lines] == '' do
    lines[#lines] = nil
  end
  return result.code == 0, lines, result.code
end

local function hooks_allowed(root)
  return require('grandoj.workspace.trust').is_trusted(root)
end

---@param start string|nil arquivo ou diretório de partida
---@return string|nil root, string|nil err
function M.repo_root(start)
  local dir = start and start ~= '' and start or vim.fn.getcwd()
  if not (vim.uv.fs_stat(dir) and vim.uv.fs_stat(dir).type == 'directory') then
    dir = vim.fn.fnamemodify(dir, ':h')
  end
  local ok, lines = M.run(dir, { 'rev-parse', '--show-toplevel' })
  if not ok or not lines[1] then
    return nil, 'não é um repositório Git: ' .. dir
  end
  return normalize(lines[1])
end

---@param root string
---@param path string relativo ou absoluto
---@return string|nil rel, string|nil err
function M.validate_path(root, path)
  if type(path) ~= 'string' or path == '' or path:find('%c') then
    return nil, 'caminho inválido'
  end
  local abs = path:sub(1, 1) == '/' and normalize(path) or normalize(root .. '/' .. path)
  local base = normalize(root)
  if abs ~= base and abs:sub(1, #base + 1) ~= base .. '/' then
    return nil, 'caminho fora do repositório: ' .. path
  end
  -- symlink que escapa do repo também é negado quando o alvo existe
  local real = vim.uv.fs_realpath(abs)
  if real then
    local real_base = vim.uv.fs_realpath(base) or base
    real = normalize(real)
    if real ~= real_base and real:sub(1, #real_base + 1) ~= real_base .. '/' then
      return nil, 'caminho fora do repositório (symlink): ' .. path
    end
  end
  if abs == base then
    return '.', nil
  end
  return abs:sub(#base + 2), nil
end

local conflict_codes = { DD = true, AU = true, UD = true, UA = true,
  DU = true, AA = true, UU = true }

---@param root string
---@return table|nil status, string|nil err
function M.status(root)
  local ok, lines, code = M.run(root,
    { 'status', '--porcelain=v1', '--branch', '--untracked-files=all' })
  if not ok then
    return nil, table.concat(lines, '\n') ~= '' and table.concat(lines, '\n')
      or ('git status falhou (código ' .. code .. ')')
  end
  local status = {
    root = root, branch = nil, upstream = nil, ahead = 0, behind = 0,
    entries = {}, staged = 0, unstaged = 0, untracked = 0, conflicts = 0,
    trust = require('grandoj.workspace.trust').status(root),
  }
  for _, line in ipairs(lines) do
    if line:sub(1, 3) == '## ' then
      local rest = line:sub(4)
      local branch, upstream = rest:match('^([^%.%s]+)%.%.%.(%S+)')
      status.branch = branch or rest:match('^([^%s]+)') or rest
      status.upstream = upstream
      status.ahead = tonumber(rest:match('ahead (%d+)')) or 0
      status.behind = tonumber(rest:match('behind (%d+)')) or 0
      if rest:match('^No commits yet on ') then
        status.branch = rest:match('^No commits yet on (.+)$')
        status.no_commits = true
      end
    elseif #line >= 4 then
      local code2, path = line:sub(1, 2), line:sub(4)
      local orig = nil
      local from, to = path:match('^(.-) %-> (.+)$')
      if from then
        orig, path = from, to
      end
      path = path:gsub('^"', ''):gsub('"$', '')
      local entry = {
        code = code2, index = code2:sub(1, 1), worktree = code2:sub(2, 2),
        path = path, orig = orig,
        untracked = code2 == '??',
        conflict = conflict_codes[code2] == true,
      }
      entry.staged = not entry.untracked and entry.index ~= ' ' and entry.index ~= '?'
      entry.unstaged = entry.worktree ~= ' ' and entry.worktree ~= '?'
      status.entries[#status.entries + 1] = entry
      if entry.staged then status.staged = status.staged + 1 end
      if entry.unstaged then status.unstaged = status.unstaged + 1 end
      if entry.untracked then status.untracked = status.untracked + 1 end
      if entry.conflict then status.conflicts = status.conflicts + 1 end
    end
  end
  return status
end

---@param root string
---@param path string
---@param staged boolean
---@return string[] lines, table[] hunks, string|nil err
function M.diff(root, path, staged)
  local rel, err = M.validate_path(root, path)
  if not rel then
    return {}, {}, err
  end
  local args = { 'diff', '--no-color' }
  if staged then
    args[#args + 1] = '--cached'
  end
  args[#args + 1] = '--'
  args[#args + 1] = rel
  local ok, lines = M.run(root, args)
  if not ok then
    return {}, {}, table.concat(lines, '\n')
  end
  -- arquivo novo não rastreado: diff contra /dev/null, sem indexar
  if #lines == 0 and not staged then
    local st = M.status(root)
    for _, entry in ipairs(st and st.entries or {}) do
      if entry.path == rel and entry.untracked then
        local ok2, lines2 = M.run(root,
          { 'diff', '--no-color', '--no-index', '--', '/dev/null', rel })
        if ok2 or #lines2 > 0 then
          lines = lines2
        end
        break
      end
    end
  end
  local hunks = {}
  local current = nil
  for i, line in ipairs(lines) do
    if line:sub(1, 3) == '@@ ' then
      current = { header = line, first = i, last = i }
      hunks[#hunks + 1] = current
    elseif current then
      current.last = i
    end
  end
  return lines, hunks
end

local function apply_patch(root, patch_lines, reverse)
  local args = { 'apply', '--cached', '--unidiff-zero' }
  if reverse then
    args[#args + 1] = '--reverse'
  end
  args[#args + 1] = '-'
  local ok, lines = M.run(root, args,
    { input = table.concat(patch_lines, '\n') .. '\n' })
  if not ok then
    return false, table.concat(lines, '\n')
  end
  return true
end

--- Stage ou unstage de um hunk do diff exibido.
---@param root string
---@param diff_lines string[]
---@param hunk table { first, last }
---@param staged boolean true = diff era do index (unstage), false = stage
---@return boolean ok, string|nil err
function M.toggle_hunk(root, diff_lines, hunk, staged)
  local patch = {}
  for i = 1, #diff_lines do
    local line = diff_lines[i]
    if line:sub(1, 3) == '@@ ' then
      break
    end
    patch[#patch + 1] = line
  end
  for i = hunk.first, hunk.last do
    patch[#patch + 1] = diff_lines[i]
  end
  return apply_patch(root, patch, staged)
end

---@return boolean ok, string|nil err
function M.stage_file(root, path)
  local rel, err = M.validate_path(root, path)
  if not rel then return false, err end
  local ok, lines = M.run(root, { 'add', '--', rel })
  return ok, not ok and table.concat(lines, '\n') or nil
end

---@return boolean ok, string|nil err
function M.unstage_file(root, path)
  local rel, err = M.validate_path(root, path)
  if not rel then return false, err end
  local ok, lines = M.run(root, { 'restore', '--staged', '--', rel })
  if not ok then
    -- repositório sem commit ainda: restore --staged não tem HEAD
    ok, lines = M.run(root, { 'rm', '--cached', '-r', '--', rel })
  end
  return ok, not ok and table.concat(lines, '\n') or nil
end

---@return boolean ok, string|nil err
function M.stage_all(root)
  local ok, lines = M.run(root, { 'add', '-A', '--', '.' })
  return ok, not ok and table.concat(lines, '\n') or nil
end

--- Descartar alteração: destrutivo, exige confirmação de quem chama.
---@param opts table { confirm=true }
---@return boolean ok, string|nil err
function M.discard_file(root, path, opts)
  if not (opts and opts.confirm) then
    return false, 'descartar exige confirmação explícita'
  end
  local rel, err = M.validate_path(root, path)
  if not rel then return false, err end
  local st = M.status(root)
  local entry = nil
  for _, e in ipairs(st and st.entries or {}) do
    if e.path == rel then entry = e break end
  end
  if entry and entry.untracked then
    local abs = normalize(root .. '/' .. rel)
    local ok, rm_err = vim.uv.fs_unlink(abs)
    if not ok then
      return false, 'não consegui excluir ' .. rel .. ': ' .. tostring(rm_err)
    end
    return true
  end
  local ok, lines = M.run(root, { 'restore', '--worktree', '--', rel })
  return ok, not ok and table.concat(lines, '\n') or nil
end

local function clean_message(message)
  local kept = {}
  for line in (message .. '\n'):gmatch('([^\n]*)\n') do
    if line:sub(1, 1) ~= '#' then
      kept[#kept + 1] = line
    end
  end
  local text = table.concat(kept, '\n'):gsub('^%s+', ''):gsub('%s+$', '')
  return text
end

--- Commit da área staged. Mensagem vazia é recusada.
---@param opts table|nil { amend=boolean, confirm_amend=true }
---@return boolean ok, string|nil err_or_sha
function M.commit(root, message, opts)
  opts = opts or {}
  local text = clean_message(message or '')
  if text == '' then
    return false, 'mensagem de commit vazia: commit cancelado'
  end
  if opts.amend and not opts.confirm_amend then
    return false, 'amend reescreve o último commit e exige confirmação explícita'
  end
  local args = { 'commit', '-F', '-' }
  if opts.amend then
    args[#args + 1] = '--amend'
  end
  local ok, lines = M.run(root, args,
    { input = text .. '\n', hooks = hooks_allowed(root) })
  if not ok then
    return false, table.concat(lines, '\n')
  end
  local _, sha = M.run(root, { 'rev-parse', '--short', 'HEAD' })
  return true, sha[1]
end

---@param root string
---@param limit integer|nil
---@return string[] lines
function M.log(root, limit)
  local ok, lines = M.run(root, {
    'log', '--graph', '--oneline', '--decorate', '--all',
    '-n', tostring(limit or 30),
  })
  if not ok then
    return { table.concat(lines, '\n') }
  end
  return lines
end

---@param root string
---@return table[] branches { name, current, upstream, remote }
function M.branches(root)
  local ok, lines = M.run(root, {
    'for-each-ref', '--format=%(refname:short)%09%(HEAD)%09%(upstream:short)',
    'refs/heads', 'refs/remotes',
  })
  local out = {}
  if not ok then
    return out
  end
  for _, line in ipairs(lines) do
    local name, head, upstream = line:match('^([^\t]+)\t([^\t]*)\t?(.*)$')
    if name and not name:match('/HEAD$') then
      out[#out + 1] = {
        name = name,
        current = head == '*',
        upstream = upstream ~= '' and upstream or nil,
        remote = name:find('/', 1, true) ~= nil
          and vim.uv.fs_stat(root .. '/.git/refs/heads/' .. name) == nil
          and not name:match('^[^/]+$'),
      }
    end
  end
  -- remoto de verdade: refs/remotes têm prefixo do remote; a lista
  -- acima mistura, então marca pela existência da ref local
  local local_ok, local_lines = M.run(root,
    { 'for-each-ref', '--format=%(refname:short)', 'refs/heads' })
  local locals = {}
  if local_ok then
    for _, name in ipairs(local_lines) do
      locals[name] = true
    end
  end
  for _, branch in ipairs(out) do
    branch.remote = not locals[branch.name]
  end
  return out
end

local function valid_branch_name(name)
  return type(name) == 'string' and name ~= ''
    and not name:find('[%s~^:?*%[%\\]') and not name:find('%.%.')
    and name:sub(1, 1) ~= '-' and name:sub(1, 1) ~= '/'
    and name:sub(-1) ~= '/' and name:sub(-5) ~= '.lock'
end

--- Checkout honesto: árvore suja que conflita volta como erro do
--- Git, sem stash automático nem descarte silencioso.
---@return boolean ok, string|nil err
function M.checkout(root, name)
  if not valid_branch_name(name) then
    return false, 'nome de branch inválido: ' .. tostring(name)
  end
  local ok, lines = M.run(root, { 'checkout', name },
    { hooks = hooks_allowed(root) })
  return ok, not ok and table.concat(lines, '\n') or nil
end

---@return boolean ok, string|nil err
function M.create_branch(root, name, checkout)
  if not valid_branch_name(name) then
    return false, 'nome de branch inválido: ' .. tostring(name)
  end
  local args = checkout and { 'checkout', '-b', name } or { 'branch', name }
  local ok, lines = M.run(root, args, { hooks = hooks_allowed(root) })
  return ok, not ok and table.concat(lines, '\n') or nil
end

---@param root string
---@return table[] stashes { ref, description }
function M.stash_list(root)
  local ok, lines = M.run(root, { 'stash', 'list' })
  local out = {}
  if not ok then
    return out
  end
  for _, line in ipairs(lines) do
    local ref, desc = line:match('^(stash@{%d+}):%s*(.*)$')
    if ref then
      out[#out + 1] = { ref = ref, description = desc }
    end
  end
  return out
end

---@return boolean ok, string|nil err
function M.stash_push(root, message, include_untracked)
  local args = { 'stash', 'push' }
  if include_untracked then
    args[#args + 1] = '--include-untracked'
  end
  if message and message ~= '' then
    args[#args + 1] = '-m'
    args[#args + 1] = message
  end
  local ok, lines = M.run(root, args, { hooks = hooks_allowed(root) })
  return ok, not ok and table.concat(lines, '\n') or nil
end

---@param opts table { confirm=true }
---@return boolean ok, string|nil err
function M.stash_pop(root, ref, opts)
  if not (opts and opts.confirm) then
    return false, 'stash pop exige confirmação explícita'
  end
  if ref and not ref:match('^stash@{%d+}$') then
    return false, 'referência de stash inválida: ' .. tostring(ref)
  end
  local args = { 'stash', 'pop' }
  if ref then
    args[#args + 1] = ref
  end
  local ok, lines = M.run(root, args, { hooks = hooks_allowed(root) })
  return ok, not ok and table.concat(lines, '\n') or nil
end

---@param opts table { confirm=true }
---@return boolean ok, string|nil err
function M.stash_drop(root, ref, opts)
  if not (opts and opts.confirm) then
    return false, 'stash drop exige confirmação explícita'
  end
  if not (ref and ref:match('^stash@{%d+}$')) then
    return false, 'referência de stash inválida: ' .. tostring(ref)
  end
  local ok, lines = M.run(root, { 'stash', 'drop', ref })
  return ok, not ok and table.concat(lines, '\n') or nil
end

---@param root string
---@param path string
---@return table[]|nil blame, string|nil err
function M.blame(root, path)
  local rel, err = M.validate_path(root, path)
  if not rel then
    return nil, err
  end
  local ok, lines = M.run(root,
    { 'blame', '--line-porcelain', '--', rel })
  if not ok then
    return nil, table.concat(lines, '\n')
  end
  local out, current = {}, nil
  for _, line in ipairs(lines) do
    local sha, lnum = line:match('^(%x+) %d+ (%d+) %d+$')
    if sha then
      current = { sha = sha:sub(1, 7), lnum = tonumber(lnum) }
      out[#out + 1] = current
    elseif current then
      local author = line:match('^author (.+)$')
      local time = line:match('^author%-time (%d+)$')
      local summary = line:match('^summary (.+)$')
      if author then current.author = author end
      if time then
        current.date = os.date('%Y-%m-%d', tonumber(time))
      end
      if summary then current.summary = summary end
      if line:sub(1, 1) == '\t' then
        current.text = line:sub(2)
      end
    end
  end
  return out
end

---@param root string
---@param path string
---@return string[]|nil lines, string|nil err
function M.file_history(root, path)
  local rel, err = M.validate_path(root, path)
  if not rel then
    return nil, err
  end
  local ok, lines = M.run(root, {
    'log', '--follow', '--oneline', '--decorate', '-n', '30', '--', rel,
  })
  if not ok then
    return nil, table.concat(lines, '\n')
  end
  return lines
end

local function remote_args(root, action, opts)
  opts = opts or {}
  local remote = opts.remote or 'origin'
  if not remote:match('^[%w%._%-]+$') then
    return nil, 'nome de remoto inválido: ' .. tostring(remote)
  end
  local args = { action, remote }
  if action == 'push' then
    if opts.force_with_lease then
      if not opts.confirm_force then
        return nil, 'force push exige confirmação forte explícita'
      end
      args[#args + 1] = '--force-with-lease'
    end
    local st = M.status(root)
    if st and st.branch and not st.upstream then
      args[#args + 1] = '--set-upstream'
      args[#args + 1] = st.branch
    elseif opts.branch then
      if not valid_branch_name(opts.branch) then
        return nil, 'nome de branch inválido: ' .. tostring(opts.branch)
      end
      args[#args + 1] = opts.branch
    end
  end
  return args
end

--- Remoto só por ação explícita de quem chama; nunca automático.
---@param action 'fetch'|'pull'|'push'
---@param opts table|nil { remote, branch, force_with_lease, confirm_force }
---@return boolean ok, string[] lines
function M.remote(root, action, opts)
  if action ~= 'fetch' and action ~= 'pull' and action ~= 'push' then
    return false, { 'ação remota desconhecida: ' .. tostring(action) }
  end
  local args, err = remote_args(root, action, opts)
  if not args then
    return false, { err }
  end
  local ok, lines = M.run(root, args, { hooks = hooks_allowed(root) })
  if not ok and #lines == 0 then
    lines = { ('git %s falhou (rede ou autenticação;'
      .. ' credencial é do Git do usuário)'):format(action) }
  end
  return ok, lines
end

---@param root string|nil
---@return string[]
function M.health_lines(root)
  if not M.available() then
    return { 'git: ausente no PATH — instale o Git para o painel de versão' }
  end
  local lines = { 'git: presente (painel :GrandoJGit; remoto só por ação explícita)' }
  root = root or vim.fn.getcwd()
  local repo = M.repo_root(root)
  if repo then
    local st = M.status(repo)
    if st then
      lines[#lines + 1] = ('repositório: %s · branch %s%s · staged %d ·'
        .. ' modificados %d · não rastreados %d · conflitos %d'):format(
        repo, st.branch or '?',
        st.upstream and (' → ' .. st.upstream) or ' (sem upstream)',
        st.staged, st.unstaged, st.untracked, st.conflicts)
      if st.ahead > 0 or st.behind > 0 then
        lines[#lines + 1] = ('  ahead %d · behind %d (sem fetch automático)')
          :format(st.ahead, st.behind)
      end
    end
    lines[#lines + 1] = 'hooks do projeto: '
      .. (hooks_allowed(repo) and 'permitidos (workspace confiável)'
        or 'desligados (workspace não confiável)')
  else
    lines[#lines + 1] = 'repositório: nenhum a partir de ' .. root
  end
  return lines
end

return M
