--- GitHub pelo gh do próprio usuário: PRs, issues, detalhe com
--- comentários, comentar, checkout de PR e status dos checks.
--- O GrandoJ não pede, não guarda e não lê token: autenticação é
--- a do gh (keyring ou ambiente dele, configurada fora do editor
--- com `gh auth login`). Sem gh ou sem login, o erro é honesto e
--- diz o que falta. Comando sempre em lista de argumentos, nunca
--- shell; comentar e checkout exigem confirmação explícita;
--- checkout ainda exige workspace confiável, porque trocar de
--- branch pode disparar hooks do projeto.
local M = {}

local state = { config = nil, buf = nil, root = nil, view = 'prs',
  line_target = {} }

local function echo(msg, level)
  vim.api.nvim_echo({ { require('grandoj.security').display(msg),
    level } }, true, {})
end

---@return boolean
function M.available()
  return vim.fn.executable('gh') == 1
end

--- Executa gh em lista de argumentos dentro do root. O ambiente
--- atravessa como está: quem guarda credencial é o gh, e nada
--- dele é lido, exibido ou registrado aqui.
---@param root string
---@param args string[]
---@param opts table|nil { input=string, timeout_ms=integer }
---@return boolean ok, string stdout, string stderr, integer code
function M.run(root, args, opts)
  opts = opts or {}
  if not M.available() then
    return false, '', 'gh ausente no PATH: instale o GitHub CLI'
      .. ' (https://cli.github.com) para usar o painel GitHub', -1
  end
  local env = vim.fn.environ()
  env.GH_PAGER = 'cat'
  env.PAGER = 'cat'
  env.NO_COLOR = '1'
  env.GH_NO_UPDATE_NOTIFIER = '1'
  local cmd = { 'gh' }
  vim.list_extend(cmd, args)
  local result = vim.system(cmd, {
    text = true, cwd = root, env = env, stdin = opts.input,
  }):wait(opts.timeout_ms or 60000)
  return result.code == 0, result.stdout or '', result.stderr or '',
    result.code
end

local function honest_error(stderr, code)
  local text = vim.trim(stderr or '')
  if text:find('auth login', 1, true)
      or text:find('not logged', 1, true)
      or text:find('authentication', 1, true)
      or text:find('HTTP 401', 1, true) then
    return 'gh sem login: rode `gh auth login` num terminal'
      .. ' (o GrandoJ nunca pede token) e tente de novo'
  end
  if text == '' then
    return 'gh falhou (código ' .. tostring(code)
      .. '; rede ou autenticação do gh)'
  end
  return text
end

---@param root string
---@return boolean ok, string|nil err_ou_conta
function M.auth_status(root)
  local ok, stdout, stderr, code = M.run(root, { 'auth', 'status' })
  if not ok then
    return false, honest_error(stderr ~= '' and stderr or stdout, code)
  end
  local account = (stdout .. stderr):match('account (%S+)')
    or (stdout .. stderr):match('Logged in to %S+ as (%S+)')
  return true, account
end

local function decode_json(stdout, stderr, code)
  local ok, data = pcall(vim.json.decode, stdout)
  if not ok or type(data) ~= 'table' then
    return nil, honest_error(stderr, code)
  end
  return data
end

local function valid_number(number)
  number = tonumber(number)
  if not number or number < 1 or number % 1 ~= 0 then
    return nil
  end
  return number
end

---@param root string
---@param opts table|nil { limit=integer, state='open'|'closed'|'all' }
---@return table[]|nil prs, string|nil err
function M.list_prs(root, opts)
  opts = opts or {}
  local ok, stdout, stderr, code = M.run(root, {
    'pr', 'list', '--limit', tostring(opts.limit or 30),
    '--state', opts.state or 'open',
    '--json', 'number,title,author,state,isDraft,headRefName,'
      .. 'baseRefName,updatedAt,url,reviewDecision',
  })
  if not ok then
    return nil, honest_error(stderr, code)
  end
  return decode_json(stdout, stderr, code)
end

---@param root string
---@param opts table|nil { limit=integer, state='open'|'closed'|'all' }
---@return table[]|nil issues, string|nil err
function M.list_issues(root, opts)
  opts = opts or {}
  local ok, stdout, stderr, code = M.run(root, {
    'issue', 'list', '--limit', tostring(opts.limit or 30),
    '--state', opts.state or 'open',
    '--json', 'number,title,author,state,labels,assignees,'
      .. 'updatedAt,url',
  })
  if not ok then
    return nil, honest_error(stderr, code)
  end
  return decode_json(stdout, stderr, code)
end

local function author_name(item)
  local author = item and item.author
  if type(author) == 'table' then
    return author.login or '?'
  end
  return tostring(author or '?')
end

---@param kind 'pr'|'issue'
---@param root string
---@param number integer
---@return table|nil detail, string|nil err
function M.detail(root, kind, number)
  number = valid_number(number)
  if not number then
    return nil, 'número inválido: ' .. tostring(number)
  end
  local fields = kind == 'pr'
    and 'number,title,body,author,state,isDraft,headRefName,'
      .. 'baseRefName,url,reviewDecision,comments,additions,'
      .. 'deletions,changedFiles'
    or 'number,title,body,author,state,labels,url,comments'
  local ok, stdout, stderr, code = M.run(root, {
    kind, 'view', tostring(number), '--json', fields,
  })
  if not ok then
    return nil, honest_error(stderr, code)
  end
  return decode_json(stdout, stderr, code)
end

---@param kind 'pr'|'issue'
---@param detail table
---@return string[]
function M.format_detail(kind, detail)
  local lines = {}
  local function push(line)
    lines[#lines + 1] = line
  end
  push(('%s #%d · %s%s'):format(kind == 'pr' and 'PR' or 'Issue',
    detail.number or 0, detail.title or '',
    detail.isDraft and ' (rascunho)' or ''))
  push(('estado: %s · autor: %s'):format(
    tostring(detail.state or '?'):lower(), author_name(detail)))
  if kind == 'pr' then
    push(('branch: %s → %s · +%d -%d em %d arquivo(s)%s'):format(
      detail.headRefName or '?', detail.baseRefName or '?',
      detail.additions or 0, detail.deletions or 0,
      detail.changedFiles or 0,
      detail.reviewDecision and detail.reviewDecision ~= ''
        and (' · revisão: ' .. detail.reviewDecision:lower()) or ''))
  end
  if detail.url then
    push(detail.url)
  end
  push('')
  local body = vim.trim(detail.body or '')
  if body == '' then
    push('(sem descrição)')
  else
    vim.list_extend(lines, vim.split(body, '\n'))
  end
  local comments = detail.comments or {}
  push('')
  push(('── comentários (%d) ──'):format(#comments))
  for _, comment in ipairs(comments) do
    push('')
    push(('@%s · %s'):format(author_name(comment),
      (comment.createdAt or ''):sub(1, 10)))
    vim.list_extend(lines,
      vim.split(vim.trim(comment.body or ''), '\n'))
  end
  return require('grandoj.security').lines(lines)
end

--- Status dos checks de um PR. `gh pr checks` sai com código
--- diferente de zero quando há check falhando ou pendente: o
--- JSON do stdout continua válido e é o que importa aqui.
---@param root string
---@param number integer
---@return table[]|nil checks, string|nil err
function M.checks(root, number)
  number = valid_number(number)
  if not number then
    return nil, 'número de PR inválido'
  end
  local _, stdout, stderr, code = M.run(root, {
    'pr', 'checks', tostring(number),
    '--json', 'name,state,bucket,link,workflow',
  })
  if vim.trim(stdout) == '' then
    return nil, honest_error(stderr, code)
  end
  return decode_json(stdout, stderr, code)
end

---@param checks table[]
---@return string[] lines, table summary
function M.format_checks(checks)
  local summary = { pass = 0, fail = 0, pending = 0, other = 0 }
  local lines = {}
  local marks = { pass = '✓', fail = '✗', pending = '…',
    skipping = '–', cancel = '⊘' }
  for _, check in ipairs(checks) do
    local bucket = check.bucket or 'other'
    if summary[bucket] ~= nil then
      summary[bucket] = summary[bucket] + 1
    else
      summary.other = summary.other + 1
    end
    lines[#lines + 1] = ('%s %s%s · %s'):format(
      marks[bucket] or '?', check.name or '?',
      check.workflow and check.workflow ~= ''
        and (' (' .. check.workflow .. ')') or '',
      (check.state or bucket):lower())
  end
  if #lines == 0 then
    lines = { '(nenhum check neste PR)' }
  end
  return require('grandoj.security').lines(lines), summary
end

local function confirmed(opts, prompt)
  if opts and opts.confirm == true then
    return true
  end
  if opts and type(opts.confirm) == 'function' then
    return opts.confirm(prompt) == true
  end
  return vim.fn.confirm(
    require('grandoj.security').display(prompt),
    '&Sim\n&Não', 2) == 1
end

--- Comenta num PR ou issue. Publicar é ação externa: exige
--- confirmação explícita (opts.confirm=true ou função; sem isso
--- pergunta, com "Não" como padrão). Corpo vai por stdin.
---@param kind 'pr'|'issue'
---@param opts table|nil { confirm=boolean|function }
---@return boolean ok, string|nil err
function M.comment(root, kind, number, body, opts)
  number = valid_number(number)
  if not number then
    return false, 'número inválido'
  end
  body = vim.trim(body or '')
  if body == '' then
    return false, 'comentário vazio: nada publicado'
  end
  if not confirmed(opts, ('Publicar comentário no %s #%d?')
      :format(kind == 'pr' and 'PR' or 'issue', number)) then
    return false, 'comentário cancelado'
  end
  local ok, _, stderr, code = M.run(root, {
    kind, 'comment', tostring(number), '--body-file', '-',
  }, { input = body .. '\n' })
  return ok, not ok and honest_error(stderr, code) or nil
end

--- Checkout local da branch de um PR: mexe na árvore de trabalho
--- e pode disparar hooks do projeto, então exige confirmação E
--- workspace confiável. Árvore suja que conflita volta como erro
--- do gh/git, sem stash automático nem descarte silencioso.
---@param opts table|nil { confirm=boolean|function }
---@return boolean ok, string|nil err
function M.checkout_pr(root, number, opts)
  number = valid_number(number)
  if not number then
    return false, 'número de PR inválido'
  end
  if not require('grandoj.workspace.trust').is_trusted(root) then
    return false, 'checkout de PR exige workspace confiável'
      .. ' (hooks do projeto); confie com :GrandoJTrust'
  end
  if not confirmed(opts, ('Fazer checkout local do PR #%d?')
      :format(number)) then
    return false, 'checkout cancelado'
  end
  local ok, stdout, stderr, code = M.run(root, {
    'pr', 'checkout', tostring(number),
  })
  if not ok then
    return false, honest_error(stderr ~= '' and stderr or stdout, code)
  end
  return true
end

---@param root string|nil
---@return string[]
function M.health_lines(root)
  if not M.available() then
    return { 'github: gh ausente no PATH — instale o GitHub CLI'
      .. ' para PRs/issues (:GrandoJGitHub)' }
  end
  root = root or vim.fn.getcwd()
  local ok, info = M.auth_status(root)
  if not ok then
    return { 'github: gh presente, sem login — ' .. tostring(info) }
  end
  return { ('github: gh presente e logado%s'
    .. ' (credencial é do gh; o GrandoJ não guarda token)')
    :format(info and (' como ' .. info) or '') }
end

local function root_or_cwd()
  local ok, project = pcall(require, 'grandoj.workspace.project')
  local start = ok and project.root() or vim.fn.getcwd()
  return require('grandoj.git').repo_root(start) or start
end

local function show_float(title, lines)
  return require('grandoj.ui.float').open(title, lines)
end

---@param kind 'pr'|'issue'
---@param items table[]
---@return string[] lines, table line_target
function M.format_list(kind, items)
  local lines, targets = {}, {}
  if #items == 0 then
    return { ('(nenhum %s aberto)'):format(
      kind == 'pr' and 'PR' or 'issue') }, targets
  end
  for _, item in ipairs(items) do
    local extra = ''
    if kind == 'pr' then
      extra = (' · %s → %s%s'):format(item.headRefName or '?',
        item.baseRefName or '?', item.isDraft and ' · rascunho' or '')
    elseif item.labels and #item.labels > 0 then
      local names = {}
      for _, label in ipairs(item.labels) do
        names[#names + 1] = label.name
      end
      extra = ' · ' .. table.concat(names, ', ')
    end
    lines[#lines + 1] = ('#%d %s — @%s%s'):format(
      item.number or 0, item.title or '', author_name(item), extra)
    targets[#lines] = { kind = kind, number = item.number }
  end
  return require('grandoj.security').lines(lines), targets
end

--- Painel: lista PRs (p) ou issues (i); Enter abre detalhe com
--- comentários, c comenta confirmado, o faz checkout do PR
--- confirmado, k mostra checks, q fecha.
---@param view 'prs'|'issues'|nil
---@param root string|nil
function M.open_panel(view, root)
  state.root = root or root_or_cwd()
  state.view = view or state.view or 'prs'
  local kind = state.view == 'issues' and 'issue' or 'pr'
  local items, err
  if kind == 'pr' then
    items, err = M.list_prs(state.root)
  else
    items, err = M.list_issues(state.root)
  end
  local lines
  if not items then
    lines, state.line_target = { tostring(err) }, {}
  else
    lines, state.line_target = M.format_list(kind, items)
  end
  local _, buf = show_float(
    kind == 'pr' and 'GitHub · PRs' or 'GitHub · issues', lines)
  state.buf = buf
  local function map(key, fn)
    vim.keymap.set('n', key, fn, { buffer = buf, nowait = true })
  end
  local function target()
    return state.line_target[vim.api.nvim_win_get_cursor(0)[1]]
  end
  map('q', function() vim.api.nvim_win_close(0, true) end)
  map('p', function() M.open_panel('prs', state.root) end)
  map('i', function() M.open_panel('issues', state.root) end)
  map('<CR>', function()
    local t = target()
    if t then M.open_detail(t.kind, t.number, state.root) end
  end)
  map('k', function()
    local t = target()
    if t and t.kind == 'pr' then M.open_checks(t.number, state.root) end
  end)
  map('o', function()
    local t = target()
    if t and t.kind == 'pr' then
      local ok, cerr = M.checkout_pr(state.root, t.number)
      echo(ok and ('checkout do PR #' .. t.number .. ' feito')
        or tostring(cerr), ok and nil or 'WarningMsg')
    end
  end)
  map('c', function()
    local t = target()
    if not t then return end
    local body = vim.fn.input('Comentário: ')
    local ok, cerr = M.comment(state.root, t.kind, t.number, body)
    echo(ok and 'comentário publicado' or tostring(cerr),
      ok and nil or 'WarningMsg')
  end)
  return buf
end

function M.open_detail(kind, number, root)
  root = root or root_or_cwd()
  local detail, err = M.detail(root, kind, number)
  if not detail then
    echo(tostring(err), 'WarningMsg')
    return nil
  end
  local _, buf = show_float(
    (kind == 'pr' and 'PR #' or 'Issue #') .. tostring(number),
    M.format_detail(kind, detail))
  vim.keymap.set('n', 'q', function()
    vim.api.nvim_win_close(0, true)
  end, { buffer = buf, nowait = true })
  return buf
end

function M.open_checks(number, root)
  root = root or root_or_cwd()
  local checks, err = M.checks(root, number)
  if not checks then
    echo(tostring(err), 'WarningMsg')
    return nil
  end
  local lines, summary = M.format_checks(checks)
  table.insert(lines, 1, ('checks do PR #%d · ✓ %d · ✗ %d · … %d')
    :format(number, summary.pass, summary.fail, summary.pending))
  local _, buf = show_float('Checks · PR #' .. tostring(number), lines)
  vim.keymap.set('n', 'q', function()
    vim.api.nvim_win_close(0, true)
  end, { buffer = buf, nowait = true })
  return buf
end

M.actions = {
  { id = 'grandoj.github.prs',
    description = 'GitHub: listar PRs',
    callback = function() M.open_panel('prs') end },
  { id = 'grandoj.github.issues',
    description = 'GitHub: listar issues',
    callback = function() M.open_panel('issues') end },
  { id = 'grandoj.github.status',
    description = 'GitHub: estado do gh e do login',
    callback = function()
      show_float('GitHub', M.health_lines())
    end },
}

---@param config table|nil configuração do núcleo (opcional)
function M.setup(config)
  state.config = config
  vim.api.nvim_create_user_command('GrandoJGitHub', function(cmd)
    local sub = cmd.fargs[1] or 'prs'
    local root = root_or_cwd()
    if sub == 'prs' or sub == 'issues' then
      M.open_panel(sub, root)
    elseif sub == 'pr' or sub == 'issue' then
      M.open_detail(sub, tonumber(cmd.fargs[2]), root)
    elseif sub == 'checks' then
      M.open_checks(tonumber(cmd.fargs[2]), root)
    elseif sub == 'checkout' then
      local ok, err = M.checkout_pr(root, tonumber(cmd.fargs[2]))
      echo(ok and 'checkout feito' or tostring(err),
        ok and nil or 'WarningMsg')
    elseif sub == 'comment' then
      local kind, number = cmd.fargs[2], tonumber(cmd.fargs[3])
      local body = table.concat(cmd.fargs, ' ', 4)
      if kind ~= 'pr' and kind ~= 'issue' then
        echo('Uso: :GrandoJGitHub comment pr|issue <n> <texto>',
          'ErrorMsg')
        return
      end
      local ok, err = M.comment(root, kind, number, body)
      echo(ok and 'comentário publicado' or tostring(err),
        ok and nil or 'WarningMsg')
    elseif sub == 'status' then
      show_float('GitHub', M.health_lines(root))
    else
      echo('Uso: :GrandoJGitHub [prs|issues|pr <n>|issue <n>|'
        .. 'checks <n>|checkout <n>|comment pr|issue <n> <texto>|'
        .. 'status]', 'ErrorMsg')
    end
  end, { nargs = '*', desc = 'GitHub (gh) do GrandoJ',
    complete = function()
      return { 'prs', 'issues', 'pr', 'issue', 'checks',
        'checkout', 'comment', 'status' }
    end })
  local ok, registry = pcall(require, 'grandoj.core.actions')
  if ok then
    for _, action in ipairs(M.actions) do
      registry.register(action) -- já registrada: erro ignorado
    end
  end
  return M
end

return M
