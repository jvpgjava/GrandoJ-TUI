local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local function make_repo()
  return lua([[
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, 'p')
    local function sh(args, cwd)
      local r = vim.system(args, { cwd = cwd or root, text = true }):wait()
      assert(r.code == 0, table.concat(args, ' ') .. ': ' .. (r.stderr or ''))
      return vim.trim(r.stdout or '')
    end
    sh({ 'git', 'init', '-b', 'main' })
    sh({ 'git', 'config', 'user.email', 'joao@exemplo.dev' })
    sh({ 'git', 'config', 'user.name', 'Joao Grando' })
    sh({ 'git', 'config', 'commit.gpgsign', 'false' })
    local base_lines = {}
    for i = 1, 24 do base_lines[i] = 'linha ' .. i end
    vim.fn.writefile(base_lines, root .. '/app.txt')
    vim.fn.mkdir(root .. '/src', 'p')
    vim.fn.writefile({ 'codigo' }, root .. '/src/main.txt')
    sh({ 'git', 'add', '-A' })
    sh({ 'git', 'commit', '-m', 'commit inicial' })
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    require('grandoj.core').setup()
    return root
  ]])
end

describe('grandoj git integrado', function()
  before_each(function()
    clear({ args = { '--clean' } })
    api.nvim_exec_lua("vim.opt.runtimepath:append(vim.fn.getcwd())", {})
  end)

  it('status, stage por arquivo e por hunk, commit e log', function()
    local root = make_repo()
    local result = lua(([[
      local root = %q
      local git = require('grandoj.git')
      local changed = {}
      for i = 1, 24 do changed[i] = 'linha ' .. i end
      changed[1] = 'linha um alterada'
      changed[24] = 'linha vinte e quatro alterada'
      vim.fn.writefile(changed, root .. '/app.txt')
      vim.fn.writefile({ 'novo' }, root .. '/novo.txt')
      local st = git.status(root)
      local entries = {}
      for _, e in ipairs(st.entries) do entries[e.path] = e.code end
      local lines, hunks = git.diff(root, 'app.txt', false)
      local ok_hunk = git.toggle_hunk(root, lines, hunks[1], false)
      local st2 = git.status(root)
      local ok_stage = git.stage_file(root, 'novo.txt')
      local ok_empty, err_empty = git.commit(root, '  \n# so comentario')
      local ok_commit, sha = git.commit(root, 'feat: altera app e adiciona novo')
      local log = git.log(root, 5)
      local st3 = git.status(root)
      return {
        branch = st.branch, app = entries['app.txt'], novo = entries['novo.txt'],
        hunks = #hunks, ok_hunk = ok_hunk,
        staged_after_hunk = st2.staged,  unstaged_after_hunk = st2.unstaged,
        ok_stage = ok_stage, ok_empty = ok_empty, err_empty = err_empty,
        ok_commit = ok_commit, sha = sha,
        log_has = table.concat(log, '\n'):find('feat: altera app') ~= nil,
        clean_staged = st3.staged,
      }
    ]]):format(root))
    eq('main', result.branch)
    eq(' M', result.app)
    eq('??', result.novo)
    eq(true, result.hunks >= 2)
    eq(true, result.ok_hunk)
    eq(1, result.staged_after_hunk)
    eq(1, result.unstaged_after_hunk)
    eq(true, result.ok_stage)
    eq(false, result.ok_empty)
    eq(true, result.err_empty:find('vazia') ~= nil)
    eq(true, result.ok_commit)
    eq(true, result.sha ~= nil and #result.sha >= 7)
    eq(true, result.log_has)
    eq(0, result.clean_staged)
  end)

  it('branches, checkout com arvore suja honesto, stash e blame', function()
    local root = make_repo()
    local result = lua(([[
      local root = %q
      local git = require('grandoj.git')
      local ok_create = git.create_branch(root, 'feature/x', true)
      vim.fn.writefile({ 'da feature' }, root .. '/feature.txt')
      git.stage_file(root, 'feature.txt')
      git.commit(root, 'feat: arquivo da feature')
      local ok_back = git.checkout(root, 'main')
      local branches = git.branches(root)
      local names = {}
      for _, b in ipairs(branches) do names[b.name] = b.current end
      -- arvore suja que conflita com a outra branch: erro honesto
      vim.fn.writefile({ 'conflito local' }, root .. '/feature.txt')
      local ok_dirty, err_dirty = git.checkout(root, 'feature/x')
      vim.fn.delete(root .. '/feature.txt')
      -- stash
      vim.fn.writefile({ 'mudanca guardada' }, root .. '/app.txt')
      local ok_stash = git.stash_push(root, 'guardado', false)
      local stashes = git.stash_list(root)
      local ok_pop_sem = git.stash_pop(root, nil, {})
      local ok_pop = git.stash_pop(root, nil, { confirm = true })
      local blame = git.blame(root, 'src/main.txt')
      local history = git.file_history(root, 'app.txt')
      return {
        ok_create = ok_create, ok_back = ok_back,
        main_current = names['main'], feature_current = names['feature/x'],
        ok_dirty = ok_dirty, err_dirty = err_dirty ~= nil,
        ok_stash = ok_stash, stashes = #stashes,
        ok_pop_sem = ok_pop_sem, ok_pop = ok_pop,
        blame_author = blame and blame[1] and blame[1].author,
        history = history and #history,
      }
    ]]):format(root))
    eq(true, result.ok_create)
    eq(true, result.ok_back)
    eq(true, result.main_current)
    eq(false, result.feature_current)
    eq(false, result.ok_dirty)
    eq(true, result.err_dirty)
    eq(true, result.ok_stash)
    eq(1, result.stashes)
    eq(false, result.ok_pop_sem)
    eq(true, result.ok_pop)
    eq('Joao Grando', result.blame_author)
    eq(true, result.history >= 1)
  end)

  it('descartar exige confirmacao, caminho fora negado, conflito visivel', function()
    local root = make_repo()
    local result = lua(([[
      local root = %q
      local git = require('grandoj.git')
      vim.fn.writefile({ 'alterado' }, root .. '/app.txt')
      local ok_sem = git.discard_file(root, 'app.txt', {})
      local ok_com = git.discard_file(root, 'app.txt', { confirm = true })
      local content = vim.fn.readfile(root .. '/app.txt')[1]
      local rel_fora, err_fora = git.validate_path(root, '../fora.txt')
      local rel_abs, err_abs = git.validate_path(root, '/etc/passwd')
      -- conflito de verdade entre branches
      git.create_branch(root, 'outra', true)
      vim.fn.writefile({ 'versao outra' }, root .. '/app.txt')
      git.stage_file(root, 'app.txt')
      git.commit(root, 'feat: versao outra')
      git.checkout(root, 'main')
      vim.fn.writefile({ 'versao main' }, root .. '/app.txt')
      git.stage_file(root, 'app.txt')
      git.commit(root, 'feat: versao main')
      local ok_merge, merge_lines = git.run(root, { 'merge', 'outra' })
      local st = git.status(root)
      return {
        ok_sem = ok_sem, ok_com = ok_com, content = content,
        rel_fora = rel_fora, err_fora = err_fora ~= nil,
        rel_abs = rel_abs, err_abs = err_abs ~= nil,
        ok_merge = ok_merge, conflicts = st.conflicts,
      }
    ]]):format(root))
    eq(false, result.ok_sem)
    eq(true, result.ok_com)
    eq('linha 1', result.content)
    eq(nil, result.rel_fora)
    eq(true, result.err_fora)
    eq(nil, result.rel_abs)
    eq(true, result.err_abs)
    eq(false, result.ok_merge)
    eq(1, result.conflicts)
  end)

  it('remoto bare local: push, pull, fetch e force-with-lease confirmado', function()
    local root = make_repo()
    local result = lua(([[
      local root = %q
      local git = require('grandoj.git')
      local bare = root .. '-bare.git'
      local function sh(args, cwd)
        local r = vim.system(args, { cwd = cwd or root, text = true }):wait()
        assert(r.code == 0, table.concat(args, ' ') .. ': ' .. (r.stderr or ''))
        return vim.trim(r.stdout or '')
      end
      sh({ 'git', 'init', '--bare', '-b', 'main', bare }, vim.fn.fnamemodify(root, ':h'))
      sh({ 'git', 'remote', 'add', 'origin', bare })
      local ok_push = git.remote(root, 'push')
      local st = git.status(root)
      -- outro clone avanca o remoto; fetch + pull traz
      local clone = root .. '-clone'
      sh({ 'git', 'clone', bare, clone }, vim.fn.fnamemodify(root, ':h'))
      sh({ 'git', 'config', 'user.email', 'joao@exemplo.dev' }, clone)
      sh({ 'git', 'config', 'user.name', 'Joao Grando' }, clone)
      vim.fn.writefile({ 'do clone' }, clone .. '/clone.txt')
      sh({ 'git', 'add', '-A' }, clone)
      sh({ 'git', 'commit', '-m', 'feat: do clone' }, clone)
      sh({ 'git', 'push' }, clone)
      local ok_fetch = git.remote(root, 'fetch')
      local st_fetch = git.status(root)
      local ok_pull = git.remote(root, 'pull')
      local pulled = vim.uv.fs_stat(root .. '/clone.txt') ~= nil
      -- amend + force: sem confirmacao nega, com confirmacao usa lease
      vim.fn.writefile({ 'amend' }, root .. '/amend.txt')
      git.stage_file(root, 'amend.txt')
      git.commit(root, 'feat: antes do amend')
      git.remote(root, 'push')
      vim.fn.writefile({ 'amend 2' }, root .. '/amend.txt')
      git.stage_file(root, 'amend.txt')
      local ok_amend_sem = git.commit(root, 'feat: amend', { amend = true })
      local ok_amend = git.commit(root, 'feat: amend',
        { amend = true, confirm_amend = true })
      local ok_force_sem = git.remote(root, 'push', { force_with_lease = true })
      local ok_force = git.remote(root, 'push',
        { force_with_lease = true, confirm_force = true })
      return {
        ok_push = ok_push, upstream = st.upstream,
        ok_fetch = ok_fetch, behind = st_fetch.behind,
        ok_pull = ok_pull, pulled = pulled,
        ok_amend_sem = ok_amend_sem, ok_amend = ok_amend,
        ok_force_sem = ok_force_sem, ok_force = ok_force,
      }
    ]]):format(root))
    eq(true, result.ok_push)
    eq('origin/main', result.upstream)
    eq(true, result.ok_fetch)
    eq(1, result.behind)
    eq(true, result.ok_pull)
    eq(true, result.pulled)
    eq(false, result.ok_amend_sem)
    eq(true, result.ok_amend)
    eq(false, result.ok_force_sem)
    eq(true, result.ok_force)
  end)

  it('hooks do projeto so rodam em workspace confiavel', function()
    local root = make_repo()
    local result = lua(([[
      local root = %q
      local git = require('grandoj.git')
      local trust = require('grandoj.workspace.trust')
      trust.revoke(root)
      vim.fn.mkdir(root .. '/.git/hooks', 'p')
      vim.fn.writefile({ '#!/bin/sh', 'touch "' .. root .. '/hook-rodou"' },
        root .. '/.git/hooks/post-commit')
      vim.fn.setfperm(root .. '/.git/hooks/post-commit', 'rwxr-xr-x')
      vim.fn.writefile({ 'um' }, root .. '/um.txt')
      git.stage_file(root, 'um.txt')
      local ok1 = git.commit(root, 'feat: sem confianca')
      local hook_sem = vim.uv.fs_stat(root .. '/hook-rodou') ~= nil
      trust.allow(root)
      vim.fn.writefile({ 'dois' }, root .. '/dois.txt')
      git.stage_file(root, 'dois.txt')
      local ok2 = git.commit(root, 'feat: com confianca')
      local health = table.concat(git.health_lines(root), '\n')
      trust.revoke(root)
      return { ok1 = ok1, hook_sem = hook_sem, ok2 = ok2,
        hook_permitido = health:find('hooks do projeto: permitidos') ~= nil }
    ]]):format(root))
    eq(true, result.ok1)
    eq(false, result.hook_sem)
    eq(true, result.ok2)
    eq(true, result.hook_permitido)
  end)

  it('painel, acoes, atalhos e health', function()
    local root = make_repo()
    local result = lua(([[
      local root = %q
      vim.fn.writefile({ 'alterado' }, root .. '/app.txt')
      vim.cmd('GrandoJGit panel')
      local layout = require('grandoj.ui.layout')
      local panel = layout.state().bottom_panel
      local buf = vim.api.nvim_get_current_buf()
      local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      local actions = require('grandoj.core.actions')
      local ids = {}
      for _, a in ipairs(actions.list()) do ids[a.id] = true end
      local health = table.concat(require('grandoj.git').health_lines(root), '\n')
      local help = table.concat(require('grandoj.keymaps.help').lines('intellij'), '\n')
      return {
        panel = panel,
        has_app = text:find('app.txt') ~= nil,
        has_branch = text:find('branch main') ~= nil,
        has_stash = text:find('Stash') ~= nil,
        action_panel = ids['grandoj.git.panel'] == true,
        action_commit = ids['grandoj.git.commit'] == true,
        health_repo = health:find('repositório') ~= nil,
        help_git = help:find('Painel Git') ~= nil,
      }
    ]]):format(root))
    eq('git', result.panel)
    eq(true, result.has_app)
    eq(true, result.has_branch)
    eq(true, result.has_stash)
    eq(true, result.action_panel)
    eq(true, result.action_commit)
    eq(true, result.health_repo)
    eq(true, result.help_git)
  end)
end)
