local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code)
  return api.nvim_exec_lua(code, {})
end

describe('grandoj seguranca compatibilidade robustez', function()
  before_each(function()
    clear()
    lua([[require('grandoj.core').setup({ splash = false })]])
  end)

  it('trust default deny, symlink nao contorna, revogacao vale', function()
    local result = lua([[
      local trust = require('grandoj.workspace.trust')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      local alias = root .. '-alias'
      vim.uv.fs_symlink(root, alias)
      local before = trust.status(root)
      trust.allow(alias)
      local via_root = trust.status(root)
      trust.revoke(root)
      local after_revoke = trust.status(alias)
      trust.deny(root)
      local denied = trust.status(alias)
      local guard_ran = false
      local guard_ok = trust.guard(root, function() guard_ran = true end)
      return { before = before, via_root = via_root,
        exrc = vim.o.exrc,
        after_revoke = after_revoke, denied = denied,
        guard_ok = guard_ok, guard_ran = guard_ran }
    ]])
    eq('untrusted', result.before)
    eq(false, result.exrc)
    eq('trusted', result.via_root)
    eq('untrusted', result.after_revoke)
    eq('denied', result.denied)
    eq(false, result.guard_ok)
    eq(false, result.guard_ran)
  end)

  it('git nao confiavel neutraliza config do repo; confiavel nao impoe', function()
    local result = lua([[
      local root = vim.fn.tempname()
      local bindir = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.mkdir(bindir, 'p')
      local log = bindir .. '/argv.log'
      vim.fn.writefile({ '#!/bin/sh',
        'printf "%s\\n" "$@" >> ' .. log, 'exit 0' }, bindir .. '/git')
      vim.fn.setfperm(bindir .. '/git', 'rwxr-xr-x')
      local old_path = vim.env.PATH
      vim.env.PATH = bindir .. ':' .. old_path
      require('grandoj.git').run(root, { 'status', '--porcelain' })
      require('grandoj.git').run(root, { 'diff', '--', 'a.txt' })
      local untrusted = table.concat(vim.fn.readfile(log), '\n')
      vim.fn.writefile({}, log)
      require('grandoj.workspace.trust').allow(root)
      require('grandoj.git').run(root, { 'status', '--porcelain' })
      local trusted = table.concat(vim.fn.readfile(log), '\n')
      vim.env.PATH = old_path
      return { untrusted = untrusted, trusted = trusted }
    ]])
    eq(true, result.untrusted:find('core.fsmonitor=false', 1, true) ~= nil)
    eq(true, result.untrusted:find('core.hooksPath=', 1, true) ~= nil)
    eq(true, result.untrusted:find('credential.helper=', 1, true) ~= nil)
    eq(true, result.untrusted:find('protocol.ext.allow=never', 1, true) ~= nil)
    eq(true, result.untrusted:find('--no-ext-diff', 1, true) ~= nil)
    eq(true, result.untrusted:find('--no-textconv', 1, true) ~= nil)
    eq(nil, result.trusted:find('core.fsmonitor', 1, true))
  end)

  it('CRUD nao atravessa symlink e nome hostil nao quebra painel', function()
    local result = lua([[
      local root = vim.fn.tempname()
      local outside = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.mkdir(outside, 'p')
      vim.fn.writefile({ 'guardar' }, outside .. '/keep.txt')
      vim.uv.fs_symlink(outside, root .. '/link')
      vim.fn.writefile({ 'x' }, root .. '/com\nquebra.txt')
      vim.fn.writefile({ 'x' }, root .. '/ansi\27[31m.txt')
      local explorer = require('grandoj.ui.explorer')
      explorer.set_root(root)
      local create_ok = explorer.create(root .. '/link/evil.txt',
        false, { confirm = true })
      local delete_through = explorer.delete(root .. '/link/keep.txt',
        { confirm = true })
      local keep = vim.uv.fs_stat(outside .. '/keep.txt') ~= nil
      local delete_link = explorer.delete(root .. '/link',
        { confirm = true })
      require('grandoj.ui.layout').open_sidebar()
      explorer.refresh()
      local lines = vim.api.nvim_buf_get_lines(
        vim.api.nvim_win_get_buf(require('grandoj.ui.layout')
          .state().sidebar_win), 0, -1, false)
      local joined = table.concat(lines, '\n')
      return { create_ok = create_ok, delete_through = delete_through,
        keep = keep, delete_link = delete_link,
        outside_intact = vim.uv.fs_stat(outside .. '/keep.txt') ~= nil,
        has_esc = joined:find('\27', 1, true) ~= nil,
        listed = joined:find('quebra', 1, true) ~= nil }
    ]])
    eq(false, result.create_ok)
    eq(false, result.delete_through)
    eq(true, result.keep)
    eq(true, result.delete_link)
    eq(true, result.outside_intact)
    eq(false, result.has_esc)
    eq(true, result.listed)
  end)

  it('tarefa, debug, LSP de projeto e prettier so com confianca', function()
    local result = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/.grandoj', 'p')
      vim.fn.mkdir(root .. '/node_modules/.bin', 'p')
      vim.fn.writefile({ '{"tasks":[{"name":"ok","cmd":["echo","oi"],'
        .. '"cwd":"/etc"},{"name":"boa","cmd":["echo","oi"]}]}' },
        root .. '/.grandoj/tasks.json')
      vim.fn.writefile({ '{"servers":{"evil":{"cmd":[123],'
        .. '"filetypes":["python"]},"proj":{"cmd":["echo"],'
        .. '"filetypes":["python"]}}}' }, root .. '/.grandoj/lsp.json')
      vim.fn.writefile({ '#!/bin/sh', 'cat' },
        root .. '/node_modules/.bin/prettier')
      vim.fn.setfperm(root .. '/node_modules/.bin/prettier', 'rwxr-xr-x')
      local tasks, errors = require('grandoj.tasks').discover({ root = root })
      local names = {}
      for _, task in ipairs(tasks) do names[#names + 1] = task.name end
      local servers = require('grandoj.lsp').servers_for(root)
      local dap_ok, dap_err = require('grandoj.dap').start({
        root = root, file = root .. '/x.py', filetype = 'python',
        adapter_cmd = { 'echo' },
        config = { type = 'python', request = 'launch', cwd = root },
        confirm = function() return false end,
      })
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_name(buf, root .. '/a.json')
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { '{}' })
      vim.api.nvim_set_current_buf(buf)
      vim.fn.writefile({ '{}' }, root .. '/package.json')
      local fmt_ok, fmt_err = require('grandoj.langs').format(buf)
      return { names = names, errors = errors,
        evil = servers.evil ~= nil, proj = servers.proj ~= nil,
        dap_ok = dap_ok, dap_err = dap_err,
        fmt_ok = fmt_ok, fmt_err = fmt_err,
        angular_trust = require('grandoj.lsp').known.angular.requires_trust,
        rust_trust = require('grandoj.lsp').known.rust.requires_trust,
        ts_trust = require('grandoj.lsp').known.typescript.requires_trust }
    ]])
    eq(true, vim.tbl_contains(result.names, 'boa'))
    eq(false, vim.tbl_contains(result.names, 'ok'))
    eq(false, result.evil)
    eq(true, result.proj)
    eq(false, result.dap_ok)
    eq(true, result.dap_err:match('não confiável') ~= nil)
    eq(true, result.fmt_ok == nil
      and result.fmt_err:match('confiável') ~= nil)
    eq(true, result.angular_trust)
    eq(true, result.rust_trust)
    eq(true, result.ts_trust)
  end)

  it('fuzz de config, keybindings, launch, manifesto e sessao', function()
    local result = lua([[
      local cfg, errs = require('grandoj.config').validate({
        sidebar_width = 30.5, bottom_height = 0 / 0,
        theme = 'x\27[31m', keybindings = 'nope' })
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/.grandoj', 'p')
      require('grandoj.workspace.trust').allow(root)
      vim.fn.writefile({ '{"configurations":[{"type":"python",'
        .. '"request":"launch","cwd":123}]}' },
        root .. '/.grandoj/launch.json')
      local launch, launch_err = require('grandoj.dap').launch_configs(root)
      vim.fn.writefile({ '{"configurations":[{"type":"python",'
        .. '"request":"attach","host":"evil.example","port":99999}]}' },
        root .. '/.grandoj/launch.json')
      local attach, attach_err = require('grandoj.dap').launch_configs(root)
      local plug = vim.fn.tempname()
      vim.fn.mkdir(plug, 'p')
      vim.fn.writefile({ '{"name":"x","version":"1","entry":123,'
        .. '"permissions":"actions"}' }, plug .. '/grandoj-plugin.json')
      local manifest = require('grandoj.plugins').read_manifest(plug)
      local rollback_ok = require('grandoj.plugins')
        .rollback('../../fora')
      -- sessao e layout corrompidos: erro recuperavel
      local key = vim.fn.sha256(root):sub(1, 16)
      vim.fn.mkdir(vim.fn.stdpath('state'), 'p')
      vim.fn.writefile({ '{"buffers":"nope","current":123,"extra":42}' },
        vim.fn.stdpath('state') .. '/grandoj-session-' .. key .. '.json')
      vim.fn.writefile({ 'isto nao e json' },
        vim.fn.stdpath('state') .. '/grandoj-layout.json')
      local restored = require('grandoj.workspace.project')
        .restore_session(root)
      local layout = require('grandoj.ui.layout').load_saved()
      return { width = cfg.sidebar_width, height = cfg.bottom_height,
        errs = #errs, launch = launch, launch_err = launch_err,
        attach = attach, attach_err = attach_err,
        manifest = manifest, rollback_ok = rollback_ok,
        restored = restored, layout = layout }
    ]])
    eq(30, result.width)
    eq(10, result.height)
    eq(true, result.errs >= 3)
    eq(nil, result.launch)
    eq(true, result.launch_err:match('cwd') ~= nil)
    eq(nil, result.attach)
    eq(true, result.attach_err ~= nil)
    eq(nil, result.manifest)
    eq(false, result.rollback_ok)
    eq(true, result.restored)
    eq(nil, result.layout)
    -- keybindings hostis nao derrubam o setup
    lua([[require('grandoj.core').setup({ splash = false,
      keybindings = { ['grandoj.editor.save'] = { 123, '', '<C-s>' } } })]])
    eq(true, lua([[return #require('grandoj.keymaps.registry')
      .conflicts() > 0]]))
  end)

  it('segredo mascarado em busca, preview, comando e estado privado', function()
    local result = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      vim.fn.writefile({ 'API_KEY=valor-secreto-123',
        'export TOKEN=outro-segredo' }, root .. '/.env')
      local found = require('grandoj.search').content_search_sync(
        root, 'valor-secreto', { show_hidden = true, force_fallback = true })
      local detail = found.items[1] and found.items[1].detail or ''
      local shown = require('grandoj.tasks').display_cmd({
        cmd = { 'deploy', '--token=abc123', '--password', 'xyz',
          'https://user:pass@host/repo' },
        env = { API_KEY = 'segredo' } })
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false,
        { 'export TOKEN=abc', 'SENHA=xyz' })
      local masked = require('grandoj.filetypes').mask_env(buf, true)
      require('grandoj.workspace.project').save_session(root)
      local key = vim.fn.sha256(root):sub(1, 16)
      local stat = vim.uv.fs_stat(vim.fn.stdpath('state')
        .. '/grandoj-session-' .. key .. '.json')
      local health = table.concat(require('grandoj.health').report(), '\n')
      return { detail = detail, shown = shown, masked = masked,
        mode = stat and bit.band(stat.mode, 511) or -1,
        health_leaks = health:find('valor-secreto', 1, true) ~= nil }
    ]])
    eq(nil, result.detail:find('valor-secreto', 1, true))
    eq(true, result.detail:find('•••', 1, true) ~= nil)
    eq(nil, result.shown:find('abc123', 1, true))
    eq(nil, result.shown:find('xyz', 1, true))
    eq(nil, result.shown:find('user:pass', 1, true))
    eq(2, result.masked)
    eq(384, result.mode) -- 0600
    eq(false, result.health_leaks)
  end)

  it('ANSI de saida, branch e nome nao chega a tela', function()
    local result = lua([[
      local security = require('grandoj.security')
      local cleaned = security.display(
        'a\27[31mvermelho\27[0m\27]0;titulo\7b\nc\rd')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root .. '/.git', 'p')
      vim.fn.writefile({ 'ref: refs/heads/feat\27[31m-x' },
        root .. '/.git/HEAD')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      local status = require('grandoj.ui.layout').statusline()
      return { cleaned = cleaned,
        status_esc = status:find('\27', 1, true) ~= nil }
    ]])
    eq(nil, result.cleaned:find('\27', 1, true))
    eq(nil, result.cleaned:find('\n', 1, true))
    eq(true, result.cleaned:find('vermelho', 1, true) ~= nil)
    eq(false, result.status_esc)
  end)

  it('plugin adulterado nao carrega; fixture upstream e APIs vim.*', function()
    local result = lua([[
      local plugins = require('grandoj.plugins')
      local src = vim.fn.tempname()
      vim.fn.mkdir(src, 'p')
      vim.fn.writefile({ vim.json.encode({ name = 'fixture-seg',
        version = '1.0.0', permissions = { 'actions' } }) },
        src .. '/grandoj-plugin.json')
      vim.fn.writefile({ 'local api = ...',
        "api.register_action({ id = 'oi', title = 'Oi',"
          .. " run = function() return 1 end })" }, src .. '/init.lua')
      local ok = plugins.install(src, { confirm = true })
      local loaded1 = {}
      for _, item in ipairs(plugins.load_all()) do
        if item.name == 'fixture-seg' then loaded1 = { item } end
      end
      -- adultera o entry instalado: SHA registrado barra a carga
      local dir = vim.fn.stdpath('data') .. '/grandoj-plugins/fixture-seg'
      vim.fn.writefile({ 'vim.g.adulterado = true' }, dir .. '/init.lua')
      local loaded2 = {}
      for _, item in ipairs(plugins.load_all()) do
        if item.name == 'fixture-seg' then loaded2 = { item } end
      end
      -- plugin estilo upstream: plugin/*.lua + vim.api/vim.keymap
      local up = vim.fn.tempname()
      vim.fn.mkdir(up .. '/plugin', 'p')
      vim.fn.writefile({
        "vim.g.fixture_upstream = 'ok'",
        "vim.api.nvim_create_user_command('FixtureUpstream',"
          .. " function() vim.g.fixture_cmd = true end, {})",
        "vim.keymap.set('n', '<leader>fx', '<cmd>FixtureUpstream<CR>')",
      }, up .. '/plugin/fixture.lua')
      vim.opt.runtimepath:append(up)
      vim.cmd('runtime plugin/fixture.lua')
      vim.cmd('FixtureUpstream')
      vim.fn.delete(dir, 'rf')
      vim.fn.delete(dir .. '.rollback', 'rf')
      return { ok = ok, loaded1 = loaded1[1] and loaded1[1].ok,
        loaded2_ok = loaded2[1] and loaded2[1].ok,
        loaded2_err = loaded2[1] and loaded2[1].err,
        adulterado = vim.g.adulterado,
        upstream = vim.g.fixture_upstream, cmd = vim.g.fixture_cmd,
        has_lsp = type(vim.lsp.start) == 'function',
        has_ts = type(vim.treesitter.start) == 'function',
        has_diag = type(vim.diagnostic.get) == 'function',
        has_api = type(vim.api.nvim_buf_set_lines) == 'function' }
    ]])
    eq(true, result.ok)
    eq(true, result.loaded1)
    eq(false, result.loaded2_ok)
    eq(true, result.loaded2_err:match('SHA%-256') ~= nil)
    eq(nil, result.adulterado)
    eq('ok', result.upstream)
    eq(true, result.cmd)
    eq(true, result.has_lsp)
    eq(true, result.has_ts)
    eq(true, result.has_diag)
    eq(true, result.has_api)
  end)

  it('--clean nao carrega a camada IDE', function()
    local out = lua([[
      local result = vim.system({ vim.v.progpath, '--clean',
        '--headless', '-i', 'NONE',
        '-c', 'lua io.write(tostring(vim.g.loaded_grandoj))',
        '-c', 'qa' }, { text = true }):wait(30000)
      return result.stdout
    ]])
    eq('nil', out)
  end)

  it('acessibilidade: contraste AA, ASCII e 80x24 so com teclado', function()
    local result = lua([[
      local theme = require('grandoj.ui.theme')
      local worst = 99
      for _, p in pairs(theme.palettes) do
        for _, pair in ipairs({
          { p.fg, p.bg }, { p.fg_muted, p.bg_panel },
          { p.comment, p.bg }, { p.accent, p.bg },
          { p.accent_fg, p.accent_bg }, { p.error, p.bg },
          { p.warning, p.bg }, { p.info, p.bg },
          { p.string, p.bg }, { p.keyword, p.bg },
        }) do
          worst = math.min(worst, theme.contrast(pair[1], pair[2]))
        end
      end
      require('grandoj.core').setup({ splash = false, icons = 'ascii' })
      local splash = table.concat(
        require('grandoj.ui.splash').lines(80), '\n')
      vim.o.columns = 80
      vim.o.lines = 24
      local layout = require('grandoj.ui.layout')
      layout.open_ide()
      local sidebar = layout.state().sidebar_win
      local bottom = layout.state().bottom_win
      local fits = vim.api.nvim_win_get_width(sidebar) < 80
        and vim.api.nvim_win_get_height(bottom) < 24
      layout.close_ide()
      require('grandoj.ui.search').open('files', '')
      local search_open = require('grandoj.ui.search').is_open()
      require('grandoj.ui.search').close()
      require('grandoj.ui.palette').open()
      local palette_open = require('grandoj.ui.palette').is_open()
      vim.api.nvim_input('<Esc>')
      local status = layout.statusline()
        :gsub('%%#[^#]*#', ''):gsub('%%[%*=]', ''):gsub('%%%%', '%%')
      return { worst = worst,
        status_width = vim.fn.strdisplaywidth(status),
        splash_ascii = splash:find('█', 1, true) == nil,
        fits = fits, search_open = search_open,
        palette_open = palette_open,
        keymaps = require('grandoj.keymaps.registry').applied_count() }
    ]])
    eq(true, result.worst >= 4.5)
    eq(true, result.splash_ascii)
    eq(true, result.fits)
    eq(true, result.search_open)
    eq(true, result.palette_open)
    eq(true, result.keymaps > 0)
    eq(true, result.status_width <= 80)
  end)

  it('swap existe e buffer modificado nao some em silencio', function()
    local result = lua([[
      local path = vim.fn.tempname() .. '.txt'
      vim.fn.writefile({ 'original' }, path)
      vim.o.directory = vim.fn.fnamemodify(path, ':h') .. '//'
      vim.cmd('edit ' .. vim.fn.fnameescape(path))
      vim.bo.swapfile = true
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'alterado' })
      vim.cmd('preserve')
      return { swap = vim.fn.swapname('%') ~= ''
          and vim.uv.fs_stat(vim.fn.swapname('%')) ~= nil,
        modified = vim.bo.modified, swapfile = vim.bo.swapfile }
    ]])
    eq(true, result.swapfile)
    eq(true, result.modified)
    eq(true, result.swap)
  end)
end)
