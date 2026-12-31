--- Painel Docker do GrandoJ: containers, imagens, volumes,
--- redes e serviços do compose do projeto, com logs e ações
--- start/stop/restart/rm e compose up/down.
--- Regras: CLI detectada no PATH (nunca baixada), comando sempre
--- em lista de argumentos (nunca shell), id validado antes de
--- virar argumento, destrutivo só com confirmação explícita,
--- compose (arquivo do projeto) só em workspace confiável e
--- daemon fora do ar é erro declarado, não painel vazio fingido.
local M = {}

local COMPOSE_FILES = {
  'compose.yml', 'compose.yaml', 'docker-compose.yml', 'docker-compose.yaml',
}

---@return boolean
function M.available()
  return vim.fn.executable('docker') == 1
end

---@param root string
---@return string|nil arquivo compose do projeto
function M.compose_file(root)
  for _, name in ipairs(COMPOSE_FILES) do
    if vim.uv.fs_stat(root .. '/' .. name) then
      return name
    end
  end
  return nil
end

--- Id/nome que pode virar argumento: sem espaço, sem controle e
--- sem começar com '-' (não vira flag do docker).
---@param id any
---@return boolean
function M.valid_id(id)
  return type(id) == 'string' and #id <= 255
    and id:match('^[%w][%w_%.%-/:@]*$') ~= nil
end

local function daemon_error(text)
  local lower = (text or ''):lower()
  return lower:find('cannot connect to the docker daemon', 1, true)
    or lower:find('is the docker daemon running', 1, true)
    or lower:find('docker daemon is not running', 1, true)
    or lower:find('error during connect', 1, true)
end

--- Executa docker em lista de argumentos. Sem shell.
---@param args string[]
---@param opts table|nil { cwd=string, timeout=integer }
---@return boolean ok, string[] lines, string|nil err
function M.run(args, opts)
  opts = opts or {}
  if not M.available() then
    return false, {}, 'docker ausente no PATH: instale o Docker '
      .. 'para usar o painel (o GrandoJ não baixa nada)'
  end
  local cmd = { 'docker' }
  vim.list_extend(cmd, args)
  local env = vim.fn.environ()
  env.NO_COLOR = '1'
  local result = vim.system(cmd, {
    text = true, env = env, cwd = opts.cwd,
  }):wait(opts.timeout or 60000)
  local out = result.stdout or ''
  if result.code ~= 0 then
    local err_text = (result.stderr or '') .. out
    if daemon_error(err_text) then
      return false, {}, 'daemon do Docker não responde: inicie o '
        .. 'Docker (serviço/Docker Desktop) e tente de novo; '
        .. 'sem daemon não há containers para mostrar'
    end
    local first = vim.trim(err_text:match('^[^\n]*') or '')
    if first == '' then
      first = 'docker ' .. table.concat(args, ' ')
        .. ' falhou (código ' .. tostring(result.code) .. ')'
    end
    return false, {}, require('grandoj.security').display(first)
  end
  local lines = {}
  for line in (out .. '\n'):gmatch('([^\n]*)\n') do
    if line ~= '' then
      lines[#lines + 1] = line
    end
  end
  return true, lines, nil
end

--- `--format {{json .}}` sai um JSON por linha; compose ps pode
--- sair como array JSON único. Aceita os dois, ignora linha
--- quebrada sem derrubar a lista inteira.
---@param lines string[]
---@return table[]
local function parse_json_lines(lines)
  local items = {}
  local joined = table.concat(lines, '\n')
  if vim.trim(joined):sub(1, 1) == '[' then
    local ok, data = pcall(vim.json.decode, joined)
    if ok and type(data) == 'table' then
      return data
    end
  end
  for _, line in ipairs(lines) do
    local ok, data = pcall(vim.json.decode, line)
    if ok and type(data) == 'table' then
      items[#items + 1] = data
    end
  end
  return items
end

---@param args string[]
---@param opts table|nil
---@return table[]|nil items, string|nil err
local function list_json(args, opts)
  local ok, lines, err = M.run(args, opts)
  if not ok then
    return nil, err
  end
  return parse_json_lines(lines), nil
end

---@return table[]|nil, string|nil err
function M.containers()
  return list_json({ 'ps', '-a', '--format', '{{json .}}' })
end

---@return table[]|nil, string|nil err
function M.images()
  return list_json({ 'images', '--format', '{{json .}}' })
end

---@return table[]|nil, string|nil err
function M.volumes()
  return list_json({ 'volume', 'ls', '--format', '{{json .}}' })
end

---@return table[]|nil, string|nil err
function M.networks()
  return list_json({ 'network', 'ls', '--format', '{{json .}}' })
end

-- `docker compose` (plugin) ou `docker-compose` (legado),
-- detectado uma vez por sessão executando só `version`.
local compose_cmd_cache = nil
---@return string[]|nil prefixo do compose, se presente
function M.compose_command()
  if compose_cmd_cache ~= nil then
    return compose_cmd_cache or nil
  end
  compose_cmd_cache = false
  if M.available() then
    local ok = M.run({ 'compose', 'version' }, { timeout = 10000 })
    if ok then
      compose_cmd_cache = { 'compose' }
    elseif vim.fn.executable('docker-compose') == 1 then
      compose_cmd_cache = { 'docker-compose' }
    end
  end
  return compose_cmd_cache or nil
end

---@param root string
---@return string[]|nil prefixo completo (com -f), string|nil err
local function compose_prefix(root)
  local file = M.compose_file(root)
  if not file then
    return nil, 'sem arquivo compose no projeto (compose.yml ou '
      .. 'docker-compose.yml em ' .. root .. ')'
  end
  local prefix = M.compose_command()
  if not prefix then
    return nil, 'docker compose ausente: instale o plugin compose '
      .. 'do Docker (o GrandoJ não baixa nada)'
  end
  local out = vim.deepcopy(prefix)
  out[#out + 1] = '-f'
  out[#out + 1] = file
  return out, nil
end

--- Serviços do compose: definidos no arquivo, com estado do
--- `compose ps` quando houver container. Ler a lista não executa
--- o projeto; up/down exigem confiança (ver abaixo).
---@param root string
---@return table[]|nil services { name, state, status }, string|nil err
function M.compose_services(root)
  if not require('grandoj.workspace.trust').is_trusted(root) then
    return nil, 'serviços do compose só em workspace confiável '
      .. '(:GrandoJTrust allow); containers/imagens seguem visíveis'
  end
  local prefix, err = compose_prefix(root)
  if not prefix then
    return nil, err
  end
  local defined_args = vim.list_extend(vim.deepcopy(prefix),
    { 'config', '--services' })
  local ok, defined, run_err = M.run(defined_args, { cwd = root })
  if not ok then
    return nil, run_err
  end
  local ps_args = vim.list_extend(vim.deepcopy(prefix),
    { 'ps', '-a', '--format', 'json' })
  local ps_ok, ps_lines = M.run(ps_args, { cwd = root })
  local by_service = {}
  if ps_ok then
    for _, item in ipairs(parse_json_lines(ps_lines)) do
      if item.Service then
        by_service[item.Service] = item
      end
    end
  end
  local services = {}
  for _, name in ipairs(defined) do
    local item = by_service[name] or {}
    services[#services + 1] = {
      name = name,
      state = item.State or 'sem container',
      status = item.Status or '',
      id = item.ID,
    }
  end
  table.sort(services, function(a, b) return a.name < b.name end)
  return services, nil
end

---@param id string container ou serviço (opts.compose_root)
---@param opts table|nil { tail=integer, compose_root=string }
---@return string[]|nil lines, string|nil err
function M.logs(id, opts)
  opts = opts or {}
  if not M.valid_id(id) then
    return nil, 'id inválido para logs: ' .. tostring(id)
  end
  local tail = tostring(math.max(1, math.min(2000, opts.tail or 200)))
  if opts.compose_root then
    if not require('grandoj.workspace.trust')
        .is_trusted(opts.compose_root) then
      return nil, 'logs do compose só em workspace confiável '
        .. '(:GrandoJTrust allow)'
    end
    local prefix, err = compose_prefix(opts.compose_root)
    if not prefix then
      return nil, err
    end
    local args = vim.list_extend(prefix,
      { 'logs', '--no-color', '--tail', tail, id })
    local ok, lines, run_err = M.run(args, { cwd = opts.compose_root })
    return ok and lines or nil, run_err
  end
  local ok, lines, err = M.run(
    { 'logs', '--tail', tail, id }, { timeout = 30000 })
  -- log de container vai para stdout e stderr do processo; o
  -- docker logs mistura os dois na saída do CLI
  return ok and lines or nil, err
end

local function confirm(opts, message)
  if opts and opts.confirm then
    return opts.confirm(message) == true
  end
  local display = require('grandoj.security').display
  return vim.fn.confirm(display(message), '&Sim\n&Não', 2) == 1
end

local function container_action(verb, id, opts)
  opts = opts or {}
  if not M.valid_id(id) then
    return false, 'id de container inválido: ' .. tostring(id)
  end
  local args = { verb }
  if verb == 'rm' then
    if not confirm(opts, ('Remover o container %s? '
        .. 'Isso apaga o container (volumes nomeados ficam).')
        :format(id)) then
      return false, 'remoção cancelada'
    end
    if opts.force then
      args[#args + 1] = '-f'
    end
  elseif verb == 'stop' or verb == 'restart' then
    if opts.confirm_destructive
        and not confirm(opts, ('%s o container %s?')
          :format(verb == 'stop' and 'Parar' or 'Reiniciar', id)) then
      return false, 'ação cancelada'
    end
  end
  args[#args + 1] = id
  local ok, _, err = M.run(args, { timeout = 120000 })
  return ok, err
end

function M.start(id, opts) return container_action('start', id, opts) end
function M.stop(id, opts) return container_action('stop', id, opts) end
function M.restart(id, opts) return container_action('restart', id, opts) end
--- Remoção sempre confirmada; opts.force = rm -f (container rodando).
function M.remove(id, opts) return container_action('rm', id, opts) end

--- rm de imagem/volume/rede: também destrutivo, também confirmado.
---@param kind 'image'|'volume'|'network'
---@param id string
---@param opts table|nil { confirm=function }
---@return boolean ok, string|nil err
function M.remove_resource(kind, id, opts)
  opts = opts or {}
  if not M.valid_id(id) then
    return false, 'id inválido: ' .. tostring(id)
  end
  local verbs = {
    image = { 'rmi' }, volume = { 'volume', 'rm' },
    network = { 'network', 'rm' },
  }
  local labels = { image = 'a imagem', volume = 'o volume',
    network = 'a rede' }
  if not verbs[kind] then
    return false, 'tipo desconhecido: ' .. tostring(kind)
  end
  if not confirm(opts, ('Remover %s %s?'):format(labels[kind], id)) then
    return false, 'remoção cancelada'
  end
  local args = vim.deepcopy(verbs[kind])
  args[#args + 1] = id
  local ok, _, err = M.run(args, { timeout = 120000 })
  return ok, err
end

--- Compose executa o que o arquivo do projeto define (mounts,
--- env, imagem): mesma confiança das tarefas/debug, e up/down
--- sempre confirmados mesmo em workspace confiável.
---@param root string
---@param verb 'up'|'down'
---@param opts table|nil { confirm=function, service=string }
---@return boolean ok, string|nil err
local function compose_action(root, verb, opts)
  opts = opts or {}
  local prefix, err = compose_prefix(root)
  if not prefix then
    return false, err
  end
  if opts.service and not M.valid_id(opts.service) then
    return false, 'serviço inválido: ' .. tostring(opts.service)
  end
  local what = verb == 'up'
    and 'Subir os serviços do compose (executa o que o arquivo '
      .. 'do projeto define)?'
    or 'Derrubar os serviços do compose (para e remove os '
      .. 'containers do projeto; volumes nomeados ficam)?'
  if not confirm(opts, what) then
    return false, 'compose ' .. verb .. ' cancelado'
  end
  local trust = require('grandoj.workspace.trust')
  if not trust.is_trusted(root) then
    local allowed
    if opts.confirm then
      allowed = opts.confirm(('Workspace não confiável: %s\n'
        .. 'Compose executa o arquivo do projeto. Confiar e continuar?')
        :format(root)) == true
      if allowed then
        trust.allow(root)
      end
    else
      allowed = trust.confirm_and_run(root, function() return true end,
        'o docker compose ' .. verb .. ' (executa o arquivo do projeto)')
    end
    if not allowed then
      return false, 'compose não executado: workspace não confiável'
    end
  end
  local args = vim.deepcopy(prefix)
  args[#args + 1] = verb
  if verb == 'up' then
    args[#args + 1] = '-d'
  end
  if opts.service then
    args[#args + 1] = opts.service
  end
  local ok, _, run_err = M.run(args, { cwd = root, timeout = 600000 })
  return ok, run_err
end

function M.compose_up(root, opts) return compose_action(root, 'up', opts) end
function M.compose_down(root, opts)
  return compose_action(root, 'down', opts)
end

---@param root string|nil
---@return string[]
function M.health_lines(root)
  root = root or require('grandoj.workspace.project').root()
  if not M.available() then
    return { 'docker: ausente no PATH — instale o Docker para o '
      .. 'painel (sem download automático)' }
  end
  local lines = { 'docker: CLI presente no PATH' }
  local ok, version, err = M.run({ 'version', '--format',
    '{{.Server.Version}}' }, { timeout = 10000 })
  if ok and version[1] then
    lines[#lines + 1] = '  daemon: respondendo (servidor '
      .. version[1] .. ')'
  else
    lines[#lines + 1] = '  daemon: ' .. tostring(err)
  end
  lines[#lines + 1] = '  compose: '
    .. (M.compose_command() and 'presente' or 'ausente (plugin compose)')
  local file = root and M.compose_file(root)
  lines[#lines + 1] = '  arquivo compose do projeto: '
    .. (file or 'nenhum')
  return lines
end

-- Painel -------------------------------------------------------------------

local panel = nil -- { buf, win, root, entries = { [line]=entry } }

local function entry_lines(root)
  local lines, entries = {}, {}
  local function add(line, entry)
    lines[#lines + 1] = line
    entries[#lines] = entry
  end
  local display = require('grandoj.security').display
  add('Docker — ' .. display(root))
  add('l logs · s start · x stop · R restart · d remover (confirma) · '
    .. 'u compose up · D compose down · r atualizar · q fechar')
  if not M.available() then
    add('')
    add('  docker ausente no PATH: instale o Docker para usar o '
      .. 'painel (o GrandoJ não baixa nada)')
    return lines, entries
  end
  local sections = {
    { title = 'Containers', kind = 'container', fetch = M.containers,
      format = function(item)
        return ('%s  %s  %s  %s'):format(item.Names or item.ID or '?',
          item.Image or '', item.State or '', item.Status or ''),
          item.Names or item.ID
      end },
    { title = 'Imagens', kind = 'image', fetch = M.images,
      format = function(item)
        local name = (item.Repository or '?') .. ':'
          .. (item.Tag or '?')
        return ('%s  %s  %s'):format(name, item.Size or '',
          item.ID or ''), name
      end },
    { title = 'Volumes', kind = 'volume', fetch = M.volumes,
      format = function(item)
        return ('%s  %s'):format(item.Name or '?',
          item.Driver or ''), item.Name
      end },
    { title = 'Redes', kind = 'network', fetch = M.networks,
      format = function(item)
        return ('%s  %s  %s'):format(item.Name or '?',
          item.Driver or '', item.Scope or ''), item.Name
      end },
  }
  for _, section in ipairs(sections) do
    add('')
    add('## ' .. section.title)
    local items, err = section.fetch()
    if not items then
      add('  ' .. tostring(err))
    elseif #items == 0 then
      add('  (nenhum)')
    else
      for _, item in ipairs(items) do
        local text, id = section.format(item)
        add('  ' .. display(text),
          { kind = section.kind, id = id, item = item })
      end
    end
  end
  add('')
  add('## Compose')
  if M.compose_file(root) then
    local services, err = M.compose_services(root)
    if not services then
      add('  ' .. tostring(err))
    elseif #services == 0 then
      add('  (nenhum serviço definido)')
    else
      for _, service in ipairs(services) do
        add(('  %s  %s  %s'):format(display(service.name),
          service.state, display(service.status)),
          { kind = 'service', id = service.name, item = service })
      end
    end
  else
    add('  sem arquivo compose neste projeto')
  end
  return lines, entries
end

local function echo(message, warning)
  vim.api.nvim_echo({ { message, warning and 'WarningMsg' or nil } },
    true, {})
end

local function panel_refresh()
  if not panel or not vim.api.nvim_buf_is_valid(panel.buf) then
    return
  end
  local lines, entries = entry_lines(panel.root)
  panel.entries = entries
  vim.bo[panel.buf].modifiable = true
  vim.api.nvim_buf_set_lines(panel.buf, 0, -1, false,
    require('grandoj.ui.float').truncate_lines(lines, panel.width))
  vim.bo[panel.buf].modifiable = false
end

local function panel_entry()
  if not panel then
    return nil
  end
  local line = vim.api.nvim_win_get_cursor(panel.win)[1]
  return panel.entries[line]
end

local function panel_action(verb)
  local entry = panel_entry()
  if verb == 'compose_up' or verb == 'compose_down' then
    local service = entry and entry.kind == 'service'
      and entry.id or nil
    local ok, err = M[verb](panel.root, { service = service })
    echo(ok and ('compose ' .. verb:sub(9) .. ' concluído')
      or tostring(err), not ok)
    panel_refresh()
    return
  end
  if not entry or not entry.id then
    echo('selecione um item do painel', true)
    return
  end
  if verb == 'logs' then
    local opts = entry.kind == 'service'
      and { compose_root = panel.root } or {}
    if entry.kind ~= 'container' and entry.kind ~= 'service' then
      echo('logs só para container/serviço', true)
      return
    end
    local lines, err = M.logs(entry.id, opts)
    if not lines then
      echo(tostring(err), true)
      return
    end
    require('grandoj.ui.float').open(
      'Logs — ' .. entry.id,
      #lines > 0 and lines or { '(sem logs)' })
    return
  end
  local ok, err
  if entry.kind == 'container' then
    local running = entry.item.State == 'running'
    ok, err = M[verb](entry.id, { force = verb == 'remove' and running })
  elseif verb == 'remove' then
    ok, err = M.remove_resource(entry.kind, entry.id)
  else
    echo(verb .. ' só para container (serviço: u/D do compose)', true)
    return
  end
  echo(ok and (verb .. ' ' .. entry.id .. ' concluído')
    or tostring(err), not ok)
  panel_refresh()
end

---@param root string|nil
---@return integer win, integer buf
function M.open(root)
  root = root or require('grandoj.workspace.project').root()
  local lines, entries = entry_lines(root)
  local float = require('grandoj.ui.float')
  local width = math.min(110, math.max(40, vim.o.columns - 4))
  local height = math.min(math.max(#lines, 5),
    math.max(5, vim.o.lines - 6))
  width, height = float.geometry(width, height)
  local _, _, row, col = float.geometry(width, height)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    float.truncate_lines(lines, width))
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'grandoj-docker'
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor', width = width, height = height,
    row = row, col = col, style = 'minimal', border = 'rounded',
    title = ' Docker · [×] fecha ', title_pos = 'center',
  })
  float.attach_close(win, 'Docker')
  vim.wo[win].wrap = false
  vim.wo[win].cursorline = true
  panel = { buf = buf, win = win, root = root, entries = entries,
    width = width }
  local keys = {
    q = '<cmd>close<CR>', ['<Esc>'] = '<cmd>close<CR>',
    r = function() panel_refresh() end,
    l = function() panel_action('logs') end,
    ['<CR>'] = function() panel_action('logs') end,
    ['<2-LeftMouse>'] = function() panel_action('logs') end,
    s = function() panel_action('start') end,
    x = function() panel_action('stop') end,
    R = function() panel_action('restart') end,
    d = function() panel_action('remove') end,
    u = function() panel_action('compose_up') end,
    D = function() panel_action('compose_down') end,
  }
  for key, action in pairs(keys) do
    vim.keymap.set('n', key, action, { buffer = buf, silent = true })
  end
  return win, buf
end

--- Ações exportadas (paleta/menus/testes chamam o mesmo caminho).
M.actions = {
  open = function(root) return M.open(root) end,
  containers = M.containers,
  images = M.images,
  volumes = M.volumes,
  networks = M.networks,
  compose_services = M.compose_services,
  logs = M.logs,
  start = M.start,
  stop = M.stop,
  restart = M.restart,
  remove = M.remove,
  remove_resource = M.remove_resource,
  compose_up = M.compose_up,
  compose_down = M.compose_down,
  health_lines = M.health_lines,
}

local setup_done = false

function M.setup()
  -- comando recriado sempre (teardown pode tê-lo removido);
  -- ações registram uma vez só
  local first = not setup_done
  setup_done = true
  local ok, actions = pcall(require, 'grandoj.core.actions')
  if ok and first then
    actions.register({
      id = 'grandoj.docker.panel',
      description = 'Abrir painel Docker',
      callback = function(root) return M.open(root) end,
    })
    actions.register({
      id = 'grandoj.docker.compose-up',
      description = 'Docker Compose: subir serviços (confirmado)',
      context = 'workspace',
      callback = function(root)
        return M.compose_up(
          root or require('grandoj.workspace.project').root())
      end,
    })
    actions.register({
      id = 'grandoj.docker.compose-down',
      description = 'Docker Compose: derrubar serviços (confirmado)',
      context = 'workspace',
      callback = function(root)
        return M.compose_down(
          root or require('grandoj.workspace.project').root())
      end,
    })
  end
  vim.api.nvim_create_user_command('GrandoJDocker', function(cmd)
    local root = require('grandoj.workspace.project').root()
    local sub = cmd.fargs[1] or 'panel'
    local id = cmd.fargs[2]
    if sub == 'panel' then
      M.open(root)
    elseif sub == 'logs' and id then
      local lines, err = M.logs(id)
      if lines then
        require('grandoj.ui.float').open('Logs — ' .. id,
          #lines > 0 and lines or { '(sem logs)' })
      else
        echo(tostring(err), true)
      end
    elseif (sub == 'start' or sub == 'stop' or sub == 'restart'
        or sub == 'rm') and id then
      local verb = sub == 'rm' and 'remove' or sub
      local ok2, err = M[verb](id)
      echo(ok2 and (sub .. ' ' .. id .. ' concluído')
        or tostring(err), not ok2)
    elseif sub == 'up' or sub == 'down' then
      local ok2, err = M['compose_' .. sub](root, { service = id })
      echo(ok2 and ('compose ' .. sub .. ' concluído')
        or tostring(err), not ok2)
    elseif sub == 'health' then
      require('grandoj.ui.float').open('Docker', M.health_lines(root))
    else
      echo('Uso: :GrandoJDocker [panel|logs <id>|start|stop|restart|'
        .. 'rm <id>|up|down [serviço]|health]', 'ErrorMsg')
    end
  end, {
    nargs = '*',
    desc = 'Painel Docker do GrandoJ',
    complete = function()
      return { 'panel', 'logs', 'start', 'stop', 'restart', 'rm',
        'up', 'down', 'health' }
    end,
  })
end

return M
