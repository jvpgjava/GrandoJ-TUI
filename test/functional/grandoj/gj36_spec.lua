local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code) return api.nvim_exec_lua(code, {}) end

-- Fakes de gh/curl/mmdc/interpretador num bindir temporário na
-- frente do PATH: nenhuma rede, nenhum token, nenhum Chromium.
local FAKE_SETUP = [===[
  local bindir = vim.fn.tempname()
  vim.fn.mkdir(bindir, 'p')
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, 'p')
  local log = bindir .. '/argv.log'
  local function fake(name, lines)
    vim.fn.writefile(lines, bindir .. '/' .. name)
    vim.fn.setfperm(bindir .. '/' .. name, 'rwxr-xr-x')
  end
  fake('gh', {
    '#!/bin/sh',
    'echo "gh $*" >> ' .. log,
    'if [ "$FAKE_GH_AUTH" = "fail" ]; then',
    '  echo "You are not logged into any GitHub hosts.'
      .. ' Run gh auth login" >&2',
    '  exit 1',
    'fi',
    'case "$1 $2" in',
    '  "auth status") echo "Logged in to github.com account joao" ;;',
    [[  "pr list") echo '[{"number":7,"title":"Corrige login",]]
      .. [["author":{"login":"maria"},"state":"OPEN",]]
      .. [["isDraft":false,"headRefName":"fix/login",]]
      .. [["baseRefName":"main","url":"https://github.com/x/y/pull/7"}]' ;;]],
    [[  "issue list") echo '[{"number":3,"title":"Bug no painel",]]
      .. [["author":{"login":"joao"},"state":"OPEN",]]
      .. [["labels":[{"name":"bug"}]}]' ;;]],
    [[  "pr view") echo '{"number":7,"title":"Corrige login",]]
      .. [["body":"Descricao do PR","author":{"login":"maria"},]]
      .. [["state":"OPEN","headRefName":"fix/login",]]
      .. [["baseRefName":"main","additions":10,"deletions":2,]]
      .. [["changedFiles":3,"comments":[{"author":{"login":"joao"},]]
      .. [["createdAt":"2026-12-29T10:00:00Z","body":"Boa!"}]}' ;;]],
    [[  "issue view") echo '{"number":3,"title":"Bug no painel",]]
      .. [["body":"Detalhe","author":{"login":"joao"},]]
      .. [["state":"OPEN","comments":[]}' ;;]],
    [[  "pr checks") echo '[{"name":"testes","state":"SUCCESS",]]
      .. [["bucket":"pass","workflow":"CI"},]]
      .. [[{"name":"lint","state":"FAILURE","bucket":"fail",]]
      .. [["workflow":"CI"}]'; exit 1 ;;]],
    '  "pr comment"|"issue comment") cat >> ' .. log .. '.body ;;',
    '  "pr checkout") echo "checkout $3" >> ' .. log .. '.checkout ;;',
    '  *) echo "fake gh: comando inesperado $*" >&2; exit 2 ;;',
    'esac',
  })
  fake('curl', {
    '#!/bin/sh',
    'echo "curl $*" >> ' .. log,
    [[echo '{"tag_name":"v9.9.9","name":"Release 9.9.9",]]
      .. [["html_url":"https://github.com/jvpgjava/GrandoJ-TUI]]
      .. [[/releases/tag/v9.9.9","published_at":"2026-12-29T00:00:00Z",]]
      .. [["prerelease":false}']],
  })
  fake('mmdc', {
    '#!/bin/sh',
    'echo "mmdc $*" >> ' .. log,
    'while [ $# -gt 0 ]; do',
    '  if [ "$1" = "-o" ]; then printf "PNGFAKE" > "$2"; fi',
    '  shift',
    'done',
  })
  fake('python3', {
    '#!/bin/sh',
    'while IFS= read -r line; do echo "REPL:$line"; done',
  })
  local old_path = vim.env.PATH
  vim.env.PATH = bindir .. ':' .. old_path
  return { bindir = bindir, root = root, log = log,
    old_path = old_path }
]===]

describe('grandoj github preview repl update', function()
  before_each(function()
    clear()
    lua([[require('grandoj').setup({})]])
  end)

  it('github lista, detalhe, checks e erros honestos', function()
    local out = lua(([==[
      local env = (function() %s end)()
      local gh = require('grandoj.github')
      local prs = gh.list_prs(env.root)
      local issues = gh.list_issues(env.root)
      local detail = gh.detail(env.root, 'pr', 7)
      local detail_lines = table.concat(
        gh.format_detail('pr', detail), '\n')
      local checks = gh.checks(env.root, 7)
      local check_lines, summary = gh.format_checks(checks)
      local auth_ok, account = gh.auth_status(env.root)
      vim.env.FAKE_GH_AUTH = 'fail'
      local bad_auth_ok, bad_auth_err = gh.auth_status(env.root)
      local bad_prs, bad_prs_err = gh.list_prs(env.root)
      vim.env.FAKE_GH_AUTH = nil
      local empty = vim.fn.tempname()
      vim.fn.mkdir(empty, 'p')
      vim.env.PATH = empty
      local no_gh = gh.available()
      local _, no_gh_err = gh.list_prs(env.root)
      vim.env.PATH = env.bindir .. ':' .. env.old_path
      return {
        pr_title = prs[1].title, pr_author = prs[1].author.login,
        issue_label = issues[1].labels[1].name,
        detail_has_body = detail_lines:find('Descricao do PR', 1, true) ~= nil,
        detail_has_comment = detail_lines:find('Boa!', 1, true) ~= nil,
        detail_has_branch = detail_lines:find('fix/login', 1, true) ~= nil,
        checks_n = #checks, pass = summary.pass, fail = summary.fail,
        auth_ok = auth_ok, account = account,
        bad_auth_ok = bad_auth_ok,
        bad_auth_hint = bad_auth_err:find('gh auth login', 1, true) ~= nil,
        bad_prs_nil = bad_prs == nil,
        bad_prs_hint = bad_prs_err:find('nunca pede token', 1, true) ~= nil,
        no_gh = no_gh,
        no_gh_hint = no_gh_err:find('gh ausente', 1, true) ~= nil,
      }
    ]==]):format(FAKE_SETUP))
    eq('Corrige login', out.pr_title)
    eq('maria', out.pr_author)
    eq('bug', out.issue_label)
    eq(true, out.detail_has_body)
    eq(true, out.detail_has_comment)
    eq(true, out.detail_has_branch)
    eq(2, out.checks_n) -- exit 1 do gh nao esconde o JSON
    eq(1, out.pass)
    eq(1, out.fail)
    eq(true, out.auth_ok)
    eq('joao', out.account)
    eq(false, out.bad_auth_ok)
    eq(true, out.bad_auth_hint)
    eq(true, out.bad_prs_nil)
    eq(true, out.bad_prs_hint)
    eq(false, out.no_gh)
    eq(true, out.no_gh_hint)
  end)

  it('github comentar e checkout exigem confirmacao e confianca',
    function()
      local out = lua(([==[
        local env = (function() %s end)()
        local gh = require('grandoj.github')
        local denied = gh.comment(env.root, 'pr', 7, 'oi',
          { confirm = function() return false end })
        local body_before = vim.fn.filereadable(env.log .. '.body')
        local untrusted_checkout, untrusted_err =
          gh.checkout_pr(env.root, 7, { confirm = true })
        require('grandoj.workspace.trust').allow(env.root)
        local commented = gh.comment(env.root, 'pr', 7, 'Boa, mergeando',
          { confirm = true })
        local checked = gh.checkout_pr(env.root, 7,
          { confirm = true })
        local empty_comment = gh.comment(env.root, 'issue', 3, '  ',
          { confirm = true })
        return {
          denied = denied, body_before = body_before,
          untrusted_checkout = untrusted_checkout,
          untrusted_hint = untrusted_err:find('confiável', 1, true) ~= nil,
          commented = commented, checked = checked,
          empty_comment = empty_comment,
          body = table.concat(vim.fn.readfile(env.log .. '.body'), '\n'),
          checkout_log = table.concat(
            vim.fn.readfile(env.log .. '.checkout'), '\n'),
        }
      ]==]):format(FAKE_SETUP))
      eq(false, out.denied)
      eq(0, out.body_before)
      eq(false, out.untrusted_checkout)
      eq(true, out.untrusted_hint)
      eq(true, out.commented)
      eq(true, out.checked)
      eq(false, out.empty_comment)
      eq('Boa, mergeando', out.body)
      eq('checkout 7', out.checkout_log)
    end)

  it('preview detecta protocolo, metadados, ascii e escapes',
    function()
      local out = lua([==[
        local preview = require('grandoj.preview')
        local dir = vim.fn.tempname()
        vim.fn.mkdir(dir, 'p')
        -- PNG 4x3 so cabecalho (IHDR) basta para metadados/kitty
        local png = dir .. '/a.png'
        local f = io.open(png, 'wb')
        f:write('\137PNG\r\n\26\n' .. string.char(0,0,0,13) .. 'IHDR'
          .. string.char(0,0,0,4, 0,0,0,3) .. string.char(8,2,0,0,0)
          .. 'crc!')
        f:close()
        -- PPM 2x2 preto/branco para ASCII e sixel
        local ppm = dir .. '/b.ppm'
        f = io.open(ppm, 'wb')
        f:write('P6\n2 2\n255\n' .. string.char(
          0,0,0, 255,255,255, 255,255,255, 0,0,0))
        f:close()
        local info = preview.image_info(png)
        local kitty = preview.detect_protocol(
          { TERM = 'xterm-kitty' })
        local iterm = preview.detect_protocol(
          { TERM_PROGRAM = 'iTerm.app' })
        local sixel = preview.detect_protocol(
          { TERM = 'xterm-sixel' })
        local none, none_why = preview.detect_protocol(
          { TERM = 'xterm-256color' })
        local kitty_seq = preview.escape_sequence(png, 'kitty')
        local iterm_seq = preview.escape_sequence(png, 'iterm')
        local sixel_seq = preview.escape_sequence(ppm, 'sixel')
        local kitty_ppm, kitty_ppm_err =
          preview.escape_sequence(ppm, 'kitty')
        local ascii = preview.ascii_preview(ppm, 8)
        local fallback = preview.image_preview(png,
          { env = { TERM = 'xterm-256color' } })
        local ascii_mode = preview.image_preview(ppm,
          { env = { TERM = 'xterm-256color' } })
        return {
          format = info.format, width = info.width,
          height = info.height,
          kitty = kitty, iterm = iterm, sixel = sixel,
          none = none, none_honest =
            none_why:find('nenhum protocolo', 1, true) ~= nil,
          kitty_seq = kitty_seq:sub(1, 8),
          iterm_seq = iterm_seq:find('1337;File=', 1, true) ~= nil,
          sixel_seq = sixel_seq:sub(1, 3),
          kitty_ppm_nil = kitty_ppm == nil,
          kitty_ppm_err = kitty_ppm_err:find('PNG', 1, true) ~= nil,
          ascii_rows = #ascii,
          fallback_mode = fallback.mode,
          fallback_honest = table.concat(fallback.lines, '\n')
            :find('só metadados', 1, true) ~= nil,
          ascii_mode = ascii_mode.mode,
        }
      ]==])
      eq('png', out.format)
      eq(4, out.width)
      eq(3, out.height)
      eq('kitty', out.kitty)
      eq('iterm', out.iterm)
      eq('sixel', out.sixel)
      eq(nil, out.none)
      eq(true, out.none_honest)
      eq('\27_Gf=100', out.kitty_seq)
      eq(true, out.iterm_seq)
      eq('\27Pq', out.sixel_seq)
      eq(true, out.kitty_ppm_nil)
      eq(true, out.kitty_ppm_err)
      eq(true, out.ascii_rows >= 1)
      eq('metadados', out.fallback_mode)
      eq(true, out.fallback_honest)
      eq('ascii', out.ascii_mode)
    end)

  it('mermaid texto proprio, bloco extraido e mmdc declarado',
    function()
      local out = lua(([==[
        local env = (function() %s end)()
        local preview = require('grandoj.preview')
        local blocks = preview.extract_mermaid_blocks({
          '# doc', '```mermaid', 'flowchart TD',
          '  A[Inicio] --> B{Decide}', '  B -- sim --> C[Fim]',
          '```', 'texto',
        })
        local text = table.concat(
          preview.render_mermaid_text(blocks[1].lines), '\n')
        local seq = table.concat(preview.render_mermaid_text({
          'sequenceDiagram', 'participant A as Alice',
          'participant B as Bob', 'A->>B: oi',
        }), '\n')
        local untrusted = preview.render_mermaid(blocks[1].lines,
          { root = env.root })
        require('grandoj.workspace.trust').allow(env.root)
        local with_mmdc = preview.render_mermaid(blocks[1].lines,
          { root = env.root })
        return {
          blocks = #blocks,
          has_node = text:find('Inicio', 1, true) ~= nil,
          has_edge = text:find('Decide', 1, true) ~= nil
            and text:find('sim', 1, true) ~= nil,
          seq_msg = seq:find('Alice', 1, true) ~= nil
            and seq:find('oi', 1, true) ~= nil,
          untrusted_mode = untrusted.mode,
          untrusted_note = untrusted.note:find('não confiável', 1, true) ~= nil,
          mmdc_mode = with_mmdc.mode,
          mmdc_png = with_mmdc.png ~= nil
            and vim.fn.filereadable(with_mmdc.png) == 1,
        }
      ]==]):format(FAKE_SETUP))
      eq(1, out.blocks)
      eq(true, out.has_node)
      eq(true, out.has_edge)
      eq(true, out.seq_msg)
      eq('texto', out.untrusted_mode)
      eq(true, out.untrusted_note)
      eq('mmdc', out.mmdc_mode)
      eq(true, out.mmdc_png)
    end)

  it('repl detecta, exige confianca e envia linha selecao arquivo',
    function()
      local out = lua(([==[
        local env = (function() %s end)()
        local repl = require('grandoj.repl')
        local detected = {}
        for _, lang in ipairs(repl.detect()) do
          detected[lang.id] = lang.available
        end
        local denied, denied_err = repl.start('python',
          { root = env.root, show = false,
            confirm = function() return false end })
        require('grandoj.workspace.trust').allow(env.root)
        local buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_set_current_buf(buf)
        vim.bo[buf].filetype = 'python'
        vim.api.nvim_buf_set_lines(buf, 0, -1, false,
          { 'print(1+1)', 'x = 40', 'print(x+2)' })
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        local sent_line = repl.send_line(
          { root = env.root, show = false })
        local sent_sel = repl.send_selection(
          { root = env.root, show = false, first = 2, last = 3 })
        local sent_file = repl.send_file(
          { root = env.root, show = false })
        local session = repl.session('python')
        local seen = vim.wait(5000, function()
          local lines = vim.api.nvim_buf_get_lines(
            session.buf, 0, -1, false)
          local text = table.concat(lines, '\n')
          return text:find('REPL:print(1+1)', 1, true) ~= nil
            and text:find('REPL:print(x+2)', 1, true) ~= nil
        end, 50)
        local stopped = repl.stop('python')
        local unknown, unknown_err = repl.start('cobol',
          { root = env.root, show = false })
        return {
          python_available = detected.python,
          julia_known = detected.julia ~= nil,
          for_ft = repl.for_buffer('python'),
          for_ext = repl.for_buffer(nil, '/p/main.rb'),
          denied = denied == nil,
          denied_hint = denied_err:find('não confiável', 1, true) ~= nil,
          sent_line = sent_line, sent_sel = sent_sel,
          sent_file = sent_file, seen = seen,
          stopped = stopped,
          unknown = unknown == nil,
          unknown_hint = unknown_err:find('desconhecida', 1, true) ~= nil,
        }
      ]==]):format(FAKE_SETUP))
      eq(true, out.python_available)
      eq(true, out.julia_known)
      eq('python', out.for_ft)
      eq('ruby', out.for_ext)
      eq(true, out.denied)
      eq(true, out.denied_hint)
      eq(true, out.sent_line)
      eq(true, out.sent_sel)
      eq(true, out.sent_file)
      eq(true, out.seen)
      eq(true, out.stopped)
      eq(true, out.unknown)
      eq(true, out.unknown_hint)
    end)

  it('update opt-in, versao, curl fake, aviso unico e lite',
    function()
      local out = lua(([==[
        local env = (function() %s end)()
        local update = require('grandoj.update')
        vim.fn.delete(vim.fn.stdpath('state')
          .. '/grandoj-update.json')
        local cmp = {
          update.compare_versions('v0.2.0', '0.1.0-dev'),
          update.compare_versions('0.1.0', '0.1.0-dev'),
          update.compare_versions('0.1.0-dev.30', '0.1.0-dev.9'),
          update.compare_versions('0.1.0', '0.1.0'),
          update.compare_versions('lixo', '0.1.0'),
        }
        local bad_cfg, bad_errs = update.validate(
          { repo = 'sem-barra', interval_hours = 0, auto = 'sim' })
        local result = update.check()
        local older = update.check({ current = '99.0.0' })
        local notice1 = update.notify_once(result)
        local notice2 = update.notify_once(result)
        local log = table.concat(vim.fn.readfile(env.log), '\n')
        -- opt-in desligado: automatica nao roda
        update.setup({ mode = 'default', update = {} })
        local off_allowed = update.auto_allowed()
        -- lite: automatica desligada mesmo com opt-in
        update.setup({ mode = 'lite',
          update = { enabled = true, auto = true } })
        local lite_allowed, lite_reason = update.auto_allowed()
        -- opt-in ligado e intervalo vencido: automatica roda
        vim.fn.delete(vim.fn.stdpath('state')
          .. '/grandoj-update.json')
        vim.fn.writefile({}, env.log)
        update.setup({ mode = 'default',
          update = { enabled = true, auto = true,
            interval_hours = 24 } })
        local auto_ran = vim.wait(5000, function()
          return table.concat(vim.fn.readfile(env.log), '\n')
            :find('releases/latest', 1, true) ~= nil
            and update.read_state().last_check ~= nil
        end, 50)
        local again_allowed = update.auto_allowed()
        update.teardown()
        return {
          cmp = cmp, bad_repo = bad_cfg.repo,
          bad_errs = #bad_errs,
          latest = result.latest,
          available = result.update_available,
          url = result.url,
          older_available = older.update_available,
          notice1 = notice1, notice2 = notice2,
          log_url = log:find('api.github.com/repos/'
            .. 'jvpgjava/GrandoJ-TUI/releases/latest', 1, true) ~= nil,
          log_no_token = log:find('Authorization', 1, true) == nil,
          off_allowed = off_allowed,
          lite_allowed = lite_allowed,
          lite_hint = lite_reason:find('Lite', 1, true) ~= nil,
          auto_ran = auto_ran, again_allowed = again_allowed,
        }
      ]==]):format(FAKE_SETUP))
      eq({ 1, 1, 1, 0 }, { out.cmp[1], out.cmp[2], out.cmp[3],
        out.cmp[4] })
      eq(nil, out.cmp[5])
      eq('jvpgjava/GrandoJ-TUI', out.bad_repo)
      eq(3, out.bad_errs)
      eq('v9.9.9', out.latest)
      eq(true, out.available)
      eq('https://github.com/jvpgjava/GrandoJ-TUI/releases/tag/v9.9.9',
        out.url)
      eq(false, out.older_available)
      eq(true, out.notice1)
      eq(false, out.notice2)
      eq(true, out.log_url)
      eq(true, out.log_no_token)
      eq(false, out.off_allowed)
      eq(false, out.lite_allowed)
      eq(true, out.lite_hint)
      eq(true, out.auto_ran)
      eq(false, out.again_allowed)
    end)

  it('comandos e acoes exportados pelos quatro modulos', function()
    local out = lua(([==[
      local env = (function() %s end)()
      local github = require('grandoj.github').setup({})
      local preview = require('grandoj.preview').setup({})
      local repl = require('grandoj.repl').setup({})
      local update = require('grandoj.update')
      update.setup({ mode = 'default', update = {} })
      local ids = {}
      for _, mod in ipairs({ github, preview, repl, update }) do
        for _, action in ipairs(mod.actions) do
          ids[#ids + 1] = action.id
        end
      end
      table.sort(ids)
      -- painel de PRs pelo comando, com o gh fake
      vim.cmd('cd ' .. env.root)
      vim.cmd('GrandoJGitHub prs')
      local panel = table.concat(
        vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
      vim.cmd('close')
      -- preview do bloco mermaid do buffer pelo comando
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_set_current_buf(buf)
      vim.bo[buf].filetype = 'markdown'
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
        '```mermaid', 'flowchart LR', 'A[Um] --> B[Dois]', '```' })
      vim.cmd('GrandoJPreview')
      local mermaid_panel = table.concat(
        vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
      return {
        commands = {
          vim.fn.exists(':GrandoJGitHub'),
          vim.fn.exists(':GrandoJPreview'),
          vim.fn.exists(':GrandoJREPL'),
          vim.fn.exists(':GrandoJUpdate'),
        },
        ids = ids,
        panel_has_pr = panel:find('#7 Corrige login', 1, true) ~= nil,
        mermaid_has_edge =
          mermaid_panel:find('Um', 1, true) ~= nil
          and mermaid_panel:find('Dois', 1, true) ~= nil,
        health = {
          #github.health_lines(env.root),
          #preview.health_lines(),
          #repl.health_lines(),
          #update.health_lines(),
        },
      }
    ]==]):format(FAKE_SETUP))
    eq({ 2, 2, 2, 2 }, out.commands)
    eq(true, vim.tbl_contains(out.ids, 'grandoj.github.prs'))
    eq(true, vim.tbl_contains(out.ids, 'grandoj.preview.open'))
    eq(true, vim.tbl_contains(out.ids, 'grandoj.repl.send-line'))
    eq(true, vim.tbl_contains(out.ids, 'grandoj.update.check'))
    eq(true, out.panel_has_pr)
    eq(true, out.mermaid_has_edge)
    for _, count in ipairs(out.health) do
      eq(true, count >= 1)
    end
  end)
end)
