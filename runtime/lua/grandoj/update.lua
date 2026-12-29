--- Aviso de release nova: opt-in, sem telemetria, sem download
--- automático. A checagem é um GET anônimo à API pública de
--- releases do GitHub via curl do usuário — nenhum dado da
--- máquina, do projeto ou de uso sai daqui; o User-Agent leva só
--- nome e versão do GrandoJ, como a API pede. Automática só com
--- update.enabled + update.auto ligados na configuração e fora
--- do modo Lite; manual é o comando explícito :GrandoJUpdate.
--- O aviso é uma linha discreta com o link, uma vez por versão.
local M = {}

M.defaults = {
  enabled = false, -- opt-in: nada de rede sem o usuário ligar
  auto = false, -- checagem automática (exige enabled)
  interval_hours = 24, -- intervalo mínimo entre automáticas
  repo = 'jvpgjava/GrandoJ-TUI',
}

local state = { config = vim.deepcopy(M.defaults), mode = 'default',
  timer = nil, last_result = nil }

local function echo(msg, level)
  vim.api.nvim_echo({ { require('grandoj.security').display(msg),
    level } }, true, {})
end

---@param opts table|nil sub-tabela `update` da configuração
---@return table config, string[] errors
function M.validate(opts)
  local config = vim.deepcopy(M.defaults)
  local errors = {}
  if opts == nil then
    return config, errors
  end
  if type(opts) ~= 'table' then
    return config, { 'update deve ser uma tabela' }
  end
  for key, value in pairs(opts) do
    if key == 'enabled' or key == 'auto' then
      if type(value) == 'boolean' then
        config[key] = value
      else
        errors[#errors + 1] = 'update.' .. key
          .. ' deve ser booleano; usando padrão'
      end
    elseif key == 'interval_hours' then
      if type(value) == 'number' and value >= 1
          and value <= 24 * 30 then
        config.interval_hours = value
      else
        errors[#errors + 1] = 'update.interval_hours fora de'
          .. ' 1..720; usando padrão'
      end
    elseif key == 'repo' then
      if type(value) == 'string'
          and value:match('^[%w_%.%-]+/[%w_%.%-]+$') then
        config.repo = value
      else
        errors[#errors + 1] = 'update.repo inválido'
          .. ' (esperado dono/repo); usando padrão'
      end
    else
      errors[#errors + 1] = 'opção desconhecida ignorada: update.'
        .. tostring(key)
    end
  end
  return config, errors
end

---@return string
function M.current_version()
  return require('grandoj').version
end

local function parse_version(version)
  local text = tostring(version or ''):gsub('^v', '')
  local core, pre = text:match('^([%d%.]+)%-(.+)$')
  core = core or text
  local parts = {}
  for part in core:gmatch('%d+') do
    parts[#parts + 1] = tonumber(part)
  end
  if #parts == 0 then
    return nil
  end
  return { parts = parts, pre = pre }
end

--- Compara versões: -1 se a<b, 0 se iguais, 1 se a>b.
--- Pré-release (-dev, -dev.30) é menor que a release do mesmo
--- núcleo; número no pré-release compara numericamente.
---@return integer|nil nil se alguma não parseia
function M.compare_versions(a, b)
  local va, vb = parse_version(a), parse_version(b)
  if not va or not vb then
    return nil
  end
  for i = 1, math.max(#va.parts, #vb.parts) do
    local x, y = va.parts[i] or 0, vb.parts[i] or 0
    if x ~= y then
      return x < y and -1 or 1
    end
  end
  if va.pre == vb.pre then
    return 0
  end
  if not va.pre then return 1 end
  if not vb.pre then return -1 end
  local function pre_parts(pre)
    local out = {}
    for part in pre:gmatch('[^%.]+') do
      out[#out + 1] = tonumber(part) or part
    end
    return out
  end
  local pa, pb = pre_parts(va.pre), pre_parts(vb.pre)
  for i = 1, math.max(#pa, #pb) do
    local x, y = pa[i], pb[i]
    if x == nil then return -1 end
    if y == nil then return 1 end
    if x ~= y then
      if type(x) == 'number' and type(y) == 'number' then
        return x < y and -1 or 1
      end
      return tostring(x) < tostring(y) and -1 or 1
    end
  end
  return 0
end

---@return boolean
function M.curl_available()
  return vim.fn.executable('curl') == 1
end

local function state_path()
  return vim.fn.stdpath('state') .. '/grandoj-update.json'
end

---@return table { last_check=integer|nil, notified=string|nil }
function M.read_state()
  local content = require('grandoj.security')
    .read_limited(state_path(), 65536)
  if not content then
    return {}
  end
  local ok, data = pcall(vim.json.decode, content)
  return ok and type(data) == 'table' and data or {}
end

local function write_state(data)
  require('grandoj.security').write_private(
    state_path(), vim.json.encode(data))
end

--- Checagem síncrona (manual e testes). Só GET público, sem
--- autenticação e sem nenhum dado do usuário ou do projeto.
---@param opts table|nil { repo=string, current=string,
---   timeout_s=integer }
---@return table|nil result { current, latest, url, name,
---   published_at, update_available }, string|nil err
function M.check(opts)
  opts = opts or {}
  local config = M.validate({ repo = opts.repo or state.config.repo })
  if not M.curl_available() then
    return nil, 'curl ausente no PATH: sem ele não há checagem'
      .. ' de release (nada foi acessado na rede)'
  end
  local url = 'https://api.github.com/repos/' .. config.repo
    .. '/releases/latest'
  local result = vim.system({
    'curl', '-fsSL', '--max-time',
    tostring(opts.timeout_s or 10),
    '-H', 'Accept: application/vnd.github+json',
    '-H', 'User-Agent: GrandoJ/' .. M.current_version(),
    url,
  }, { text = true }):wait((opts.timeout_s or 10) * 1000 + 5000)
  if result.code ~= 0 then
    return nil, 'checagem de release falhou (curl código '
      .. result.code .. '; rede ou limite da API pública)'
  end
  local ok, data = pcall(vim.json.decode, result.stdout or '')
  if not ok or type(data) ~= 'table' or not data.tag_name then
    return nil, 'resposta da API de releases não reconhecida'
  end
  local current = opts.current or M.current_version()
  local cmp = M.compare_versions(data.tag_name, current)
  local release_url = data.html_url
  if type(release_url) ~= 'string'
      or not release_url:match('^https://github%.com/') then
    release_url = 'https://github.com/' .. config.repo
      .. '/releases/latest'
  end
  local out = {
    current = current,
    latest = data.tag_name,
    name = data.name,
    url = release_url,
    published_at = data.published_at,
    update_available = cmp ~= nil and cmp > 0,
    prerelease = data.prerelease == true,
  }
  state.last_result = out
  local saved = M.read_state()
  saved.last_check = os.time()
  saved.latest_seen = data.tag_name
  write_state(saved)
  return out
end

---@param result table de check()
---@return string linha discreta do aviso
function M.notice_line(result)
  if result.update_available then
    return ('GrandoJ %s disponível (você está na %s): %s')
      :format(result.latest, result.current, result.url)
  end
  return ('GrandoJ %s é a release mais recente (%s)')
    :format(result.current, result.url)
end

--- Avisa uma vez por versão nova; repetir a checagem não repete
--- o aviso da mesma versão.
---@param result table
---@return boolean notified
function M.notify_once(result)
  if not result.update_available then
    return false
  end
  local saved = M.read_state()
  if saved.notified == result.latest then
    return false
  end
  saved.notified = result.latest
  write_state(saved)
  local ok, layout = pcall(require, 'grandoj.ui.layout')
  if ok and layout.notify then
    layout.notify(M.notice_line(result))
  else
    echo(M.notice_line(result))
  end
  return true
end

--- A automática pode rodar agora? Opt-in duplo, fora do Lite e
--- respeitando o intervalo desde a última checagem registrada.
---@param now integer|nil epoch (testes)
---@return boolean allowed, string reason
function M.auto_allowed(now)
  if state.mode == 'lite' then
    return false, 'modo Lite: checagem automática desligada'
  end
  if not state.config.enabled then
    return false, 'update.enabled desligado (opt-in)'
  end
  if not state.config.auto then
    return false, 'update.auto desligado'
  end
  local last = M.read_state().last_check
  local interval = state.config.interval_hours * 3600
  if last and (now or os.time()) - last < interval then
    return false, 'dentro do intervalo configurado'
  end
  return true, 'permitida'
end

--- Checagem automática assíncrona: não trava a abertura, falha
--- em silêncio (rede fora não vira erro na tela) e só avisa se
--- houver versão nova ainda não avisada.
---@return boolean started
function M.maybe_auto_check()
  local allowed = M.auto_allowed()
  if not allowed or not M.curl_available() then
    return false
  end
  local url = 'https://api.github.com/repos/'
    .. state.config.repo .. '/releases/latest'
  vim.system({
    'curl', '-fsSL', '--max-time', '10',
    '-H', 'Accept: application/vnd.github+json',
    '-H', 'User-Agent: GrandoJ/' .. M.current_version(),
    url,
  }, { text = true }, function(result)
    vim.schedule(function()
      -- registra a tentativa mesmo se a rede falhou: o intervalo
      -- vale para tentativas, não só para sucessos
      local saved = M.read_state()
      saved.last_check = os.time()
      write_state(saved)
      if result.code ~= 0 then
        return
      end
      local ok, data = pcall(vim.json.decode, result.stdout or '')
      if not ok or type(data) ~= 'table' or not data.tag_name then
        return
      end
      local current = M.current_version()
      local cmp = M.compare_versions(data.tag_name, current)
      local release_url = data.html_url
      if type(release_url) ~= 'string'
          or not release_url:match('^https://github%.com/') then
        release_url = 'https://github.com/' .. state.config.repo
          .. '/releases/latest'
      end
      M.notify_once({
        current = current, latest = data.tag_name,
        url = release_url,
        update_available = cmp ~= nil and cmp > 0,
      })
    end)
  end)
  return true
end

---@return string[]
function M.health_lines()
  local saved = M.read_state()
  local lines = {
    ('update: %s · automática %s · intervalo %dh · repo %s')
      :format(state.config.enabled and 'ligado (opt-in)'
        or 'desligado (opt-in)',
        state.config.auto and 'ligada' or 'desligada',
        state.config.interval_hours, state.config.repo),
    'update: sem telemetria — só GET público de releases via curl'
      .. (M.curl_available() and '' or ' (curl ausente no PATH)'),
  }
  if state.mode == 'lite' then
    lines[#lines + 1] = 'update: modo Lite nunca checa sozinho'
  end
  if saved.last_check then
    lines[#lines + 1] = 'última checagem: '
      .. os.date('%Y-%m-%d %H:%M', saved.last_check)
      .. (saved.latest_seen
        and (' · mais recente vista: ' .. saved.latest_seen) or '')
  else
    lines[#lines + 1] = 'última checagem: nunca'
  end
  lines[#lines + 1] = 'versão atual: ' .. M.current_version()
  return lines
end

M.actions = {
  { id = 'grandoj.update.check',
    description = 'Verificar release nova do GrandoJ',
    callback = function()
      local result, err = M.check()
      echo(result and M.notice_line(result) or tostring(err),
        result and nil or 'WarningMsg')
    end },
  { id = 'grandoj.update.status',
    description = 'Estado da checagem de release',
    callback = function()
      require('grandoj.ui.float').open('Update', M.health_lines())
    end },
}

--- config é a configuração do núcleo: lê config.update (sub-
--- tabela validada aqui) e config.mode (Lite desliga a
--- automática). Aceita também a sub-tabela direto.
---@param config table|nil
---@return table module, string[] errors
function M.setup(config)
  config = config or {}
  local sub = config.update ~= nil and config.update or config
  local validated, errors = M.validate(
    type(sub) == 'table' and sub or nil)
  -- só adota a sub-tabela se ela tinha cara de config de update;
  -- config do núcleo sem `update` mantém o opt-in desligado
  if config.update ~= nil or sub.enabled ~= nil
      or sub.auto ~= nil or sub.repo ~= nil
      or sub.interval_hours ~= nil then
    state.config = validated
  end
  state.mode = config.mode or 'default'
  vim.api.nvim_create_user_command('GrandoJUpdate', function(cmd)
    local sub_cmd = cmd.fargs[1] or 'check'
    if sub_cmd == 'check' then
      -- manual é ação explícita do usuário: vale mesmo com a
      -- automática desligada, e é a única rede que ele pediu
      local result, err = M.check()
      if result then
        echo(M.notice_line(result))
        local saved = M.read_state()
        if result.update_available then
          saved.notified = result.latest
          write_state(saved)
        end
      else
        echo(tostring(err), 'WarningMsg')
      end
    elseif sub_cmd == 'status' then
      require('grandoj.ui.float').open('Update', M.health_lines())
    else
      echo('Uso: :GrandoJUpdate [check|status]', 'ErrorMsg')
    end
  end, { nargs = '?', desc = 'Aviso de release do GrandoJ',
    complete = function() return { 'check', 'status' } end })
  local ok, registry = pcall(require, 'grandoj.core.actions')
  if ok then
    for _, action in ipairs(M.actions) do
      registry.register(action)
    end
  end
  if state.timer then
    state.timer:stop()
    state.timer:close()
    state.timer = nil
  end
  local allowed = M.auto_allowed()
  if allowed then
    M.maybe_auto_check()
  end
  if state.config.enabled and state.config.auto
      and state.mode ~= 'lite' then
    -- reavalia no intervalo enquanto o editor viver; o timer não
    -- segura o processo aberto
    state.timer = vim.uv.new_timer()
    local interval_ms = state.config.interval_hours * 3600 * 1000
    state.timer:start(interval_ms, interval_ms, function()
      vim.schedule(M.maybe_auto_check)
    end)
    state.timer:unref()
  end
  return M, errors
end

function M.teardown()
  if state.timer then
    state.timer:stop()
    state.timer:close()
    state.timer = nil
  end
end

---@return table cópia da configuração vigente
function M.config()
  return vim.deepcopy(state.config)
end

return M
