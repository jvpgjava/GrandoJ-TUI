--- Painel Git: status, diff por arquivo/hunk, stage, commit,
--- branches, stash, log, blame e remoto por ação explícita.
--- Enter abre/diff, s alterna stage, d diff, x descarta com
--- confirmação, c commit, C amend, b branch, n nova branch,
--- f fetch, p pull, P push, z stash, Z pop, R atualiza, q volta.
local M = {}

local state = {
  buf = nil,
  root = nil,
  view = 'status', -- status | diff | log | blame | history
  line_target = {},
  diff = nil, -- { path, staged, lines, hunks }
  message = nil,
}

local function git()
  return require('grandoj.git')
end

local function notify(msg, level)
  vim.api.nvim_echo({ { msg, level } }, true, {})
end

local function set_lines(lines)
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.bo[buf].filetype = state.view == 'diff' and 'diff' or 'grandoj-git'
  vim.b[buf].grandoj_panel = 'git'
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[buf].modifiable = false
end

local function confirm(prompt, strong)
  local choice = vim.fn.confirm(
    require('grandoj.security').display(prompt),
    strong and '&Descartar\n&Cancelar' or '&Sim\n&Não', 2)
  return choice == 1
end

function M.root()
  if state.root and vim.uv.fs_stat(state.root) then
    return state.root
  end
  local project_root = require('grandoj.workspace.project').root()
  state.root = git().repo_root(project_root) or git().repo_root(vim.fn.getcwd())
  return state.root
end

local function refresh_explorer()
  pcall(function()
    require('grandoj.ui.layout').refresh_sidebar()
  end)
end

function M.refresh()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if state.view == 'diff' and state.diff then
    return M.show_diff(state.diff.path, state.diff.staged)
  elseif state.view == 'log' then
    return M.show_log()
  end
  state.view = 'status'
  local root = M.root()
  local lines = {}
  state.line_target = {}
  local function push(line, target)
    lines[#lines + 1] = line
    if target then
      state.line_target[#lines] = target
    end
  end
  if not git().available() then
    push('Git ausente no PATH.')
    push('Instale o Git para usar o painel de versão.')
    return set_lines(lines)
  end
  if not root then
    push('Nenhum repositório Git a partir de '
      .. require('grandoj.workspace.project').root())
    push('Abra um projeto versionado ou inicialize um com git init no terminal.')
    return set_lines(lines)
  end
  local st, err = git().status(root)
  if not st then
    push('git status falhou: ' .. tostring(err))
    return set_lines(lines)
  end
  push(('Git de %s (confiança: %s)'):format(root, st.trust))
  push(('branch %s%s%s%s'):format(
    st.branch or '?',
    st.upstream and (' → ' .. st.upstream) or ' (sem upstream)',
    st.ahead > 0 and (' · ahead ' .. st.ahead) or '',
    st.behind > 0 and (' · behind ' .. st.behind) or ''))
  push('Enter diff · s stage/unstage · d diff · x descartar · c commit · C amend')
  push('b branch · n nova · f fetch · p pull · P push · z stash · Z pop · l log · R atualiza')
  if state.message then
    push('— ' .. state.message)
    state.message = nil
  end
  local function section(title, entries)
    push(('— %s (%d) —'):format(title, #entries))
    if #entries == 0 then
      push('  nenhum')
    end
    for _, entry in ipairs(entries) do
      push(('  %s %s%s'):format(entry.code, entry.path,
        entry.orig and (' (de ' .. entry.orig .. ')') or ''),
        { kind = 'entry', entry = entry })
    end
  end
  local staged, unstaged, untracked, conflicts = {}, {}, {}, {}
  for _, entry in ipairs(st.entries) do
    if entry.conflict then
      conflicts[#conflicts + 1] = entry
    elseif entry.untracked then
      untracked[#untracked + 1] = entry
    else
      if entry.staged then staged[#staged + 1] = entry end
      if entry.unstaged then unstaged[#unstaged + 1] = entry end
    end
  end
  if #conflicts > 0 then
    section('Conflitos', conflicts)
  end
  section('Staged (vai no commit)', staged)
  section('Modificados', unstaged)
  section('Não rastreados', untracked)
  local branches = git().branches(root)
  push(('— Branches (%d) — Enter troca, n cria'):format(#branches))
  for _, branch in ipairs(branches) do
    push(('  %s %s%s%s'):format(branch.current and '*' or ' ', branch.name,
      branch.remote and ' (remota)' or '',
      branch.upstream and (' → ' .. branch.upstream) or ''),
      { kind = 'branch', branch = branch })
  end
  local stashes = git().stash_list(root)
  push(('— Stash (%d) — z guarda, Z pop com confirmação'):format(#stashes))
  for _, stash in ipairs(stashes) do
    push(('  %s %s'):format(stash.ref, stash.description),
      { kind = 'stash', stash = stash })
  end
  push('Remoto só por ação explícita (f/p/P); nada é buscado ao abrir.')
  if st.trust ~= 'trusted' then
    push('Hooks do projeto desligados até confiar no workspace (:GrandoJTrust allow).')
  end
  set_lines(lines)
  require('grandoj.ui.layout').update_winbar()
end

---@param path string
---@param staged boolean
function M.show_diff(path, staged)
  local root = M.root()
  if not root then
    return
  end
  local lines, hunks, err = git().diff(root, path, staged)
  state.view = 'diff'
  state.diff = { path = path, staged = staged, lines = lines, hunks = hunks }
  state.line_target = {}
  local out = {
    ('Diff %s de %s'):format(staged and '(staged)' or '(worktree)', path),
    'clique em [Stage hunk] ou s alterna o hunk · Enter abre o arquivo · q volta',
  }
  if err then
    out[#out + 1] = tostring(err)
  elseif #lines == 0 then
    out[#out + 1] = 'sem diferença'
  end
  for i, line in ipairs(lines) do
    for h, hunk in ipairs(hunks) do
      if i == hunk.first then
        out[#out + 1] = ('  [%s hunk %d/%d]  (clique ou s)')
          :format(staged and 'Retirar do stage' or 'Stage', h, #hunks)
        state.line_target[#out] =
          { kind = 'hunk_action', hunk = hunk, index = h }
      end
    end
    out[#out + 1] = line
    for h, hunk in ipairs(hunks) do
      if i >= hunk.first and i <= hunk.last then
        state.line_target[#out] = { kind = 'hunk', hunk = hunk, index = h }
      end
    end
  end
  set_lines(out)
end

function M.show_log()
  local root = M.root()
  if not root then
    return
  end
  state.view = 'log'
  state.line_target = {}
  local out = { 'Histórico (q volta ao status)' }
  vim.list_extend(out, git().log(root, 40))
  set_lines(out)
end

---@param path string
function M.show_blame(path)
  local root = M.root()
  if not root then
    return
  end
  local blame, err = git().blame(root, path)
  state.view = 'blame'
  state.line_target = {}
  local out = { ('Blame de %s (q volta)'):format(path) }
  if not blame then
    out[#out + 1] = tostring(err)
  else
    for _, item in ipairs(blame) do
      out[#out + 1] = ('%s %s %-16s %s'):format(
        item.sha, item.date or '????-??-??',
        (item.author or '?'):sub(1, 16), item.text or '')
    end
  end
  set_lines(out)
end

---@param path string
function M.show_history(path)
  local root = M.root()
  if not root then
    return
  end
  local lines, err = git().file_history(root, path)
  state.view = 'history'
  state.line_target = {}
  local out = { ('Histórico de %s (q volta)'):format(path) }
  if not lines then
    out[#out + 1] = tostring(err)
  elseif #lines == 0 then
    out[#out + 1] = 'sem commits para este arquivo'
  else
    vim.list_extend(out, lines)
  end
  set_lines(out)
end

local function current_target()
  return state.line_target[vim.api.nvim_win_get_cursor(0)[1]]
end

local function after(action_ok, err, success_msg)
  if action_ok then
    state.message = success_msg
  else
    notify(tostring(err), vim.log.levels.WARN)
    state.message = tostring(err)
  end
  refresh_explorer()
  M.refresh()
  return action_ok
end

function M.toggle_stage()
  local root = M.root()
  if not root then return false end
  if state.view == 'diff' and state.diff then
    local target = current_target()
    if not target or (target.kind ~= 'hunk'
        and target.kind ~= 'hunk_action') then
      notify('posicione o cursor num hunk do diff', vim.log.levels.WARN)
      return false
    end
    local ok, err = git().toggle_hunk(root, state.diff.lines,
      target.hunk, state.diff.staged)
    if ok then
      state.message = state.diff.staged and 'hunk retirado do stage'
        or 'hunk no stage'
      refresh_explorer()
      M.show_diff(state.diff.path, state.diff.staged)
    else
      notify(tostring(err), vim.log.levels.WARN)
    end
    return ok
  end
  local target = current_target()
  if not target or target.kind ~= 'entry' then
    return false
  end
  local entry = target.entry
  local ok, err
  if entry.staged and not entry.unstaged and not entry.untracked then
    ok, err = git().unstage_file(root, entry.path)
    return after(ok, err, 'fora do stage: ' .. entry.path)
  end
  ok, err = git().stage_file(root, entry.path)
  return after(ok, err, 'no stage: ' .. entry.path)
end

function M.discard()
  local root = M.root()
  local target = current_target()
  if not root or not target or target.kind ~= 'entry' then
    return false
  end
  local entry = target.entry
  local prompt = entry.untracked
    and ('Excluir arquivo não rastreado %s? Não há como desfazer.'):format(entry.path)
    or ('Descartar alterações de %s? Não há como desfazer.'):format(entry.path)
  if not confirm(prompt, true) then
    return false
  end
  local ok, err = git().discard_file(root, entry.path, { confirm = true })
  return after(ok, err, 'descartado: ' .. entry.path)
end

--- Editor de mensagem de commit: :w confirma, fechar cancela.
---@param amend boolean
function M.commit_editor(amend)
  local root = M.root()
  if not root then
    notify('nenhum repositório Git aqui', vim.log.levels.WARN)
    return false
  end
  if amend and not confirm(
      'Amend reescreve o último commit. Continuar?', false) then
    return false
  end
  local st = git().status(root)
  if st and st.staged == 0 and not amend then
    notify('nada no stage: use s num arquivo antes do commit',
      vim.log.levels.WARN)
    return false
  end
  require('grandoj.ui.layout').focus_editor()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_win_set_buf(0, buf)
  vim.bo[buf].buftype = 'acwrite'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].filetype = 'gitcommit'
  pcall(vim.api.nvim_buf_set_name, buf, 'grandoj://git-commit')
  local template = { '', '' }
  if amend then
    local _, last = git().run(root, { 'log', '-1', '--pretty=%B' })
    template = last
    template[#template + 1] = ''
  end
  template[#template + 1] = '# Escreva a mensagem e salve com :w para commitar.'
  template[#template + 1] = '# Fechar sem salvar cancela. Linhas com # são ignoradas.'
  if st then
    template[#template + 1] = ('# Branch %s · %d arquivo(s) no stage')
      :format(st.branch or '?', st.staged)
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, template)
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  vim.api.nvim_create_autocmd('BufWriteCmd', {
    buffer = buf,
    callback = function()
      local message = table.concat(
        vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      local ok, result = git().commit(root, message,
        { amend = amend, confirm_amend = amend })
      if ok then
        notify(('commit %s criado'):format(tostring(result)))
        vim.bo[buf].modified = false
        vim.api.nvim_buf_delete(buf, { force = true })
        refresh_explorer()
        if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
          state.view = 'status'
          M.refresh()
        end
      else
        notify(tostring(result), vim.log.levels.WARN)
      end
    end,
  })
  return true
end

function M.checkout_or_create()
  local root = M.root()
  local target = current_target()
  if not root then return false end
  if target and target.kind == 'branch' then
    local name = target.branch.name
    if target.branch.current then
      notify('já está na branch ' .. name)
      return true
    end
    if target.branch.remote then
      name = name:match('^[^/]+/(.+)$') or name
    end
    local ok, err = git().checkout(root, name)
    return after(ok, err, 'branch atual: ' .. name)
  end
  return false
end

function M.new_branch()
  local root = M.root()
  if not root then return false end
  vim.ui.input({ prompt = 'Nova branch: ' }, function(name)
    if not name or name == '' then
      return
    end
    local ok, err = git().create_branch(root, name, true)
    after(ok, err, 'branch criada e atual: ' .. name)
  end)
  return true
end

---@param action 'fetch'|'pull'|'push'
---@param force boolean|nil
function M.remote(action, force)
  local root = M.root()
  if not root then return false end
  if force and not confirm(
      'Force push com --force-with-lease reescreve a branch remota. Continuar?',
      true) then
    return false
  end
  notify('git ' .. action .. '...')
  local ok, lines = git().remote(root, action,
    { force_with_lease = force, confirm_force = force })
  local summary = #lines > 0 and lines[#lines] or action
  return after(ok, table.concat(lines, '\n'),
    ('git %s ok: %s'):format(action, summary))
end

function M.stash_push()
  local root = M.root()
  if not root then return false end
  vim.ui.input({ prompt = 'Mensagem do stash (opcional): ' }, function(msg)
    local ok, err = git().stash_push(root, msg, false)
    after(ok, err, 'alterações guardadas no stash')
  end)
  return true
end

function M.stash_pop()
  local root = M.root()
  local target = current_target()
  if not root then return false end
  local ref = target and target.kind == 'stash' and target.stash.ref or nil
  if not confirm(('Aplicar %s e removê-lo do stash?')
      :format(ref or 'o stash mais recente'), false) then
    return false
  end
  local ok, err = git().stash_pop(root, ref, { confirm = true })
  return after(ok, err, 'stash aplicado')
end

function M.activate()
  local target = current_target()
  if state.view == 'diff' and state.diff then
    require('grandoj.ui.layout').focus_editor()
    vim.cmd('edit ' .. vim.fn.fnameescape(
      M.root() .. '/' .. state.diff.path))
    return true
  end
  if not target then
    return false
  end
  if target.kind == 'entry' then
    M.show_diff(target.entry.path,
      target.entry.staged and not target.entry.unstaged)
    return true
  elseif target.kind == 'branch' then
    return M.checkout_or_create()
  elseif target.kind == 'stash' then
    return M.stash_pop()
  end
  return false
end

---@param pos table getmousepos()
function M.click(pos)
  if pos.line > 0 and state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and pos.line <= vim.api.nvim_buf_line_count(state.buf) then
    if vim.api.nvim_win_is_valid(pos.winid) then
      vim.api.nvim_set_current_win(pos.winid)
      vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
    end
    local target = state.line_target[pos.line]
    if state.view == 'diff' and target
        and target.kind == 'hunk_action' then
      M.toggle_stage()
    else
      M.activate()
    end
  end
end

---@param buf integer
function M.attach(buf)
  state.buf = buf
  state.view = 'status'
  local opts = { buffer = buf, silent = true, nowait = true }
  local function map(key, fn, desc)
    vim.keymap.set('n', key, fn,
      vim.tbl_extend('force', opts, { desc = desc }))
  end
  map('<CR>', function() M.activate() end, 'GrandoJ Git: abrir/diff/trocar')
  -- clique: roteador central em ui/mouse.lua (primeiro clique age)
  map('s', function() M.toggle_stage() end, 'GrandoJ Git: stage/unstage')
  map('S', function()
    local root = M.root()
    if root then
      local ok, err = git().stage_all(root)
      after(ok, err, 'tudo no stage')
    end
  end, 'GrandoJ Git: stage de tudo')
  map('d', function()
    local target = current_target()
    if target and target.kind == 'entry' then
      M.show_diff(target.entry.path,
        target.entry.staged and not target.entry.unstaged)
    end
  end, 'GrandoJ Git: diff')
  map('x', function() M.discard() end, 'GrandoJ Git: descartar')
  map('c', function() M.commit_editor(false) end, 'GrandoJ Git: commit')
  map('C', function() M.commit_editor(true) end, 'GrandoJ Git: amend')
  map('b', function() M.checkout_or_create() end, 'GrandoJ Git: trocar branch')
  map('n', function() M.new_branch() end, 'GrandoJ Git: nova branch')
  map('f', function() M.remote('fetch') end, 'GrandoJ Git: fetch')
  map('p', function() M.remote('pull') end, 'GrandoJ Git: pull')
  map('P', function() M.remote('push') end, 'GrandoJ Git: push')
  map('F', function() M.remote('push', true) end,
    'GrandoJ Git: force-with-lease')
  map('z', function() M.stash_push() end, 'GrandoJ Git: stash push')
  map('Z', function() M.stash_pop() end, 'GrandoJ Git: stash pop')
  map('l', function() M.show_log() end, 'GrandoJ Git: log')
  map('R', function()
    state.root = nil
    state.view = 'status'
    M.refresh()
  end, 'GrandoJ Git: atualizar')
  map('q', function()
    if state.view ~= 'status' then
      state.view = 'status'
      M.refresh()
    else
      require('grandoj.ui.layout').close_bottom()
    end
  end, 'GrandoJ Git: voltar/fechar')
end

---@return table estado para testes
function M.state()
  return {
    view = state.view, root = state.root,
    line_target = state.line_target, diff = state.diff,
  }
end

function M.teardown()
  state.buf = nil
  state.line_target = {}
  state.diff = nil
  state.view = 'status'
end

return M
