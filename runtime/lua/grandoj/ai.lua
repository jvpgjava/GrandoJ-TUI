--- IA do GrandoJ: painel ligado por padrão apontando para o
--- CreatingJ, mas uso só com login (email e senha de conta criada
--- pelo dono da instância) e consentimento registrado do que sai
--- da máquina. Sem login nenhuma chamada acontece; nada é enviado
--- ao digitar nem ao abrir projeto. Senha nunca é salva; a sessão
--- fica em arquivo privado 0600 com logout. Alternativa: provedor
--- OpenAI-compatible configurável com chave própria. Lite sem IA.
local M = {}

local defaults = {
  enabled = true,
  provider = 'creatingj',
  base_url = 'https://api-creatingj.jgnx.com.br',
  model = '',
  api_key_env = 'GRANDOJ_AI_API_KEY',
  api_key_file = '',
  timeout_ms = 60000,
  max_context_bytes = 32768,
}

local runtime_enabled = nil ---@type boolean|nil override da sessão
local running = nil ---@type table|nil pedido em andamento
local preview = nil ---@type table|nil proposta aguardando confirmação
local last_usage = nil ---@type table|nil uso do último pedido concluído
local conversation_id = nil ---@type string|nil conversa CreatingJ atual

local function core_config()
  return require('grandoj.core').state().config
end

--- Normaliza a tabela `ai` da configuração do usuário. Campo
--- inválido volta ao padrão e entra na lista de erros (health).
---@return table cfg, string[] errors
function M.config()
  local raw = core_config().ai
  local cfg = vim.deepcopy(defaults)
  local errors = {}
  if raw == nil then
    return cfg, errors
  end
  if type(raw) ~= 'table' then
    errors[#errors + 1] = 'ai deve ser uma tabela; IA desligada'
    return cfg, errors
  end
  for key, value in pairs(raw) do
    if defaults[key] == nil then
      errors[#errors + 1] = 'ai.' .. tostring(key) .. ' desconhecido, ignorado'
    elseif type(value) ~= type(defaults[key]) then
      errors[#errors + 1] = ('ai.%s deve ser %s; usando padrão')
        :format(key, type(defaults[key]) == 'boolean' and 'booleano'
          or type(defaults[key]) == 'number' and 'número' or 'texto')
    elseif type(value) == 'string' and value:find('%c') then
      errors[#errors + 1] = 'ai.' .. key .. ' contém caractere de controle; ignorado'
    else
      cfg[key] = value
    end
  end
  cfg.base_url = cfg.base_url:gsub('/+$', '')
  if cfg.provider ~= 'creatingj' and cfg.provider ~= 'openai' then
    errors[#errors + 1] = 'ai.provider deve ser creatingj ou openai; usando creatingj'
    cfg.provider = defaults.provider
  end
  if cfg.timeout_ms < 1000 or cfg.timeout_ms > 600000 then
    errors[#errors + 1] = 'ai.timeout_ms fora de 1000-600000; usando 60000'
    cfg.timeout_ms = defaults.timeout_ms
  end
  if cfg.max_context_bytes < 1024 or cfg.max_context_bytes > 1048576 then
    errors[#errors + 1] = 'ai.max_context_bytes fora de 1024-1048576; usando 32768'
    cfg.max_context_bytes = defaults.max_context_bytes
  end
  if cfg.api_key_env ~= '' and not cfg.api_key_env:match('^[%a_][%w_]*$') then
    errors[#errors + 1] = 'ai.api_key_env inválido; usando GRANDOJ_AI_API_KEY'
    cfg.api_key_env = defaults.api_key_env
  end
  return cfg, errors
end

---@return boolean
function M.is_lite()
  local config = core_config()
  return config.mode == 'lite' or not config.optional_features
end

---@return boolean ligado nesta sessão (configuração ou override)
function M.enabled()
  if M.is_lite() then
    return false
  end
  if runtime_enabled ~= nil then
    return runtime_enabled
  end
  return M.config().enabled == true
end

--- Valida a URL do provedor: https sempre, http só em localhost
--- (a chave não viaja em texto claro), sem credencial embutida.
---@param base_url string
---@return string|nil host, string|nil err
function M.validate_base_url(base_url)
  if base_url == '' then
    return nil, 'ai.base_url não configurado'
  end
  local scheme, host = base_url:match('^(%a[%w+.-]*)://([^/%?#]+)')
  if not scheme then
    return nil, 'ai.base_url inválido (esperado https://host[/caminho])'
  end
  if base_url:find('[%s%?#]') then
    return nil, 'ai.base_url não pode ter espaço, ? ou #'
  end
  if host:find('@', 1, true) then
    return nil, 'ai.base_url não pode embutir credencial; use ai.api_key_env ou ai.api_key_file'
  end
  local hostname = host:match('^%[(.-)%]') or host:match('^([^:]+)')
  local local_host = hostname == 'localhost' or hostname == '127.0.0.1'
    or hostname == '::1'
  if scheme ~= 'https' and not (scheme == 'http' and local_host) then
    return nil, 'ai.base_url precisa ser https (http só em localhost)'
  end
  return host, nil
end

--- Lê a chave da fonte configurada. Arquivo precisa ser privado
--- (0600 ou mais restrito); permissão aberta recusa a leitura.
---@param cfg table
---@return string|nil key, string source
function M.api_key(cfg)
  if cfg.api_key_file ~= '' then
    local path = vim.fn.expand(cfg.api_key_file)
    local stat = vim.uv.fs_stat(path)
    if not stat then
      return nil, 'arquivo de chave não existe: ' .. path
    end
    -- mode inclui o tipo; os 9 bits baixos são as permissões
    if stat.mode % 64 ~= 0 then
      return nil, ('arquivo de chave com permissão aberta (%03o): %s; '
        .. 'restrinja para 0600'):format(stat.mode % 512, path)
    end
    local f = io.open(path, 'r')
    if not f then
      return nil, 'não foi possível ler o arquivo de chave'
    end
    local content = f:read('*a') or ''
    f:close()
    local key = vim.trim(content)
    if key == '' or key:find('%c') then
      return nil, 'arquivo de chave vazio ou inválido'
    end
    return key, 'arquivo privado'
  end
  local key = vim.env[cfg.api_key_env]
  if key == nil or key == '' then
    return nil, 'variável ' .. cfg.api_key_env .. ' não definida'
  end
  if key:find('%c') then
    return nil, 'chave na variável ' .. cfg.api_key_env .. ' inválida'
  end
  return key, 'variável ' .. cfg.api_key_env
end

-- Sessão CreatingJ ---------------------------------------------------------
-- Login email+senha (conta criada pelo dono da instância, sem
-- auto-registro). Senha só vive na memória durante o pedido e vai
-- em arquivo temporário privado; nunca é salva. A sessão (token
-- opaco + expiração + email) fica em arquivo 0600 no state.

local function session_path()
  return vim.fn.stdpath('state') .. '/grandoj-creatingj-session.json'
end

--- JSON síncrono via curl com segredo fora de argv: config e
--- corpo em arquivos temporários privados, apagados ao fim.
---@return integer|nil status, table|nil parsed, string|nil err
local function request_json(method, url, token, payload, timeout_ms)
  local security = require('grandoj.security')
  local body_file, head_file, cfg_file =
    vim.fn.tempname(), vim.fn.tempname(), vim.fn.tempname()
  local lines = {
    'silent', 'show-error',
    'header = "Content-Type: application/json"',
    'header = "Accept: application/json"',
  }
  if token and token ~= '' then
    lines[#lines + 1] = 'header = "Authorization: Bearer '
      .. token:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"'
  end
  local ok = security.write_private(body_file, payload == nil and ''
      or (next(payload) == nil and '{}' or vim.json.encode(payload)))
    and security.write_private(head_file, '')
    and security.write_private(cfg_file, table.concat(lines, '\n') .. '\n')
  if not ok then
    for _, f in ipairs({ body_file, head_file, cfg_file }) do
      vim.uv.fs_unlink(f)
    end
    return nil, nil, 'não consegui preparar o pedido (arquivo temporário)'
  end
  local argv = {
    'curl', '-K', cfg_file, '-D', head_file,
    '--max-time', tostring(math.max(1, math.floor((timeout_ms or 30000) / 1000))),
    '-X', method,
  }
  if payload ~= nil then
    argv[#argv + 1] = '--data-binary'
    argv[#argv + 1] = '@' .. body_file
  end
  argv[#argv + 1] = url
  local out = vim.fn.system(argv)
  local code = vim.v.shell_error
  local head = ''
  local hf = io.open(head_file, 'r')
  if hf then head = hf:read('*a') or '' hf:close() end
  for _, f in ipairs({ body_file, head_file, cfg_file }) do
    vim.uv.fs_unlink(f)
  end
  local status = nil
  for code_text in head:gmatch('HTTP/[%d%.]+ (%d+)') do
    status = tonumber(code_text)
  end
  if code ~= 0 and not status then
    return nil, nil, 'falha de rede ao falar com o CreatingJ'
  end
  local parsed = nil
  if out and out ~= '' then
    local pok, data = pcall(vim.json.decode, out)
    if pok and type(data) == 'table' then parsed = data end
  end
  return status, parsed, nil
end

local function post_json(url, token, payload, timeout_ms)
  return request_json('POST', url, token, payload, timeout_ms)
end

---@param cfg table|nil
---@return table|nil sessão válida { access_token, email, expires_at }
function M.session(cfg)
  cfg = cfg or M.config()
  local f = io.open(session_path(), 'r')
  if not f then return nil end
  local content = f:read('*a') or ''
  f:close()
  if #content > 65536 then return nil end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' then return nil end
  if data.base_url ~= cfg.base_url
      or type(data.access_token) ~= 'string' or data.access_token == '' then
    return nil
  end
  if type(data.expires_at) == 'string' and data.expires_at ~= ''
      and data.expires_at <= os.date('!%Y-%m-%dT%H:%M:%SZ') then
    return nil
  end
  return data
end

--- Login no CreatingJ. A senha é usada só neste pedido.
---@param email string
---@param password string
---@return boolean ok, string message
function M.login(email, password)
  if M.is_lite() then return false, 'modo Lite não tem IA' end
  local cfg = M.config()
  if cfg.provider ~= 'creatingj' then
    return false, 'login só existe no provedor CreatingJ (ai.provider)'
  end
  local _, url_err = M.validate_base_url(cfg.base_url)
  if url_err then return false, url_err end
  if vim.fn.executable('curl') ~= 1 then
    return false, 'curl não encontrado no PATH'
  end
  email = vim.trim(email or '')
  if email == '' or not password or password == '' then
    return false, 'informe email e senha da conta CreatingJ'
  end
  local status, parsed, err = post_json(
    cfg.base_url .. '/api/v1/auth/login', nil,
    { email = email, password = password }, cfg.timeout_ms)
  password = nil
  if not status then return false, err end
  if status == 401 then
    return false, 'email ou senha inválidos, ou conta indisponível'
  end
  if status == 429 then
    return false, 'muitas tentativas de login; aguarde e tente de novo'
  end
  if status >= 400 or not parsed
      or type(parsed.accessToken) ~= 'string' then
    return false, ('login falhou (HTTP %d)'):format(status)
  end
  local session = {
    base_url = cfg.base_url,
    access_token = parsed.accessToken,
    email = parsed.email or email,
    expires_at = parsed.expiresAt or '',
  }
  if not require('grandoj.security').write_private(
      session_path(), vim.json.encode(session)) then
    return false, 'não consegui gravar a sessão privada'
  end
  return true, 'login feito como ' .. session.email
end

--- Logout: revoga no servidor quando possível e apaga a sessão.
---@return boolean havia sessão
function M.logout()
  local cfg = M.config()
  local session = M.session(cfg)
  M.cancel()
  if session then
    post_json(cfg.base_url .. '/api/v1/auth/logout',
      session.access_token, {}, 10000)
  end
  local existed = vim.uv.fs_stat(session_path()) ~= nil
  vim.uv.fs_unlink(session_path())
  conversation_id = nil
  return existed
end

--- Chamada autenticada ao CreatingJ (cota, projetos, agente):
--- mesmo portão do chat — login, consentimento, sem Lite.
---@param method string GET|POST
---@param path string caminho /api/v1/...
---@param payload table|nil
---@return integer|nil status, table|nil parsed, string|nil err
function M.http_json(method, path, payload)
  if M.is_lite() then return nil, nil, 'modo Lite não tem IA' end
  local cfg = M.config()
  if cfg.provider ~= 'creatingj' then
    return nil, nil, 'recurso só existe no provedor CreatingJ (ai.provider)'
  end
  local _, url_err = M.validate_base_url(cfg.base_url)
  if url_err then return nil, nil, url_err end
  if vim.fn.executable('curl') ~= 1 then
    return nil, nil, 'curl não encontrado no PATH'
  end
  local session = M.session(cfg)
  if not session then
    return nil, nil, 'faça login no CreatingJ primeiro '
      .. '(:GrandoJAI login ou tecla L no painel)'
  end
  local ok, err = M.ensure_consent(cfg, {})
  if not ok then return nil, nil, err end
  local status, parsed, rerr = request_json(method,
    cfg.base_url .. path, session.access_token, payload,
    cfg.timeout_ms)
  if status == 401 then
    vim.uv.fs_unlink(session_path())
    conversation_id = nil
    return nil, nil, 'sessão CreatingJ expirada ou revogada; '
      .. 'faça login de novo'
  end
  return status, parsed, rerr
end

local function consent_path()
  return vim.fn.stdpath('state') .. '/grandoj-ai-consent.json'
end

local function consent_key(cfg)
  -- v3: modo do assistente, projeto associado e agente (instrução
  -- + arquivos de contexto escolhidos) entraram no que pode sair
  -- da máquina; quem consentiu antes confirma de novo.
  return vim.fn.sha256('v3-agente\n' .. cfg.provider .. '\n'
    .. cfg.base_url .. '\n' .. cfg.model)
end

local function read_consents()
  local f = io.open(consent_path(), 'r')
  if not f then
    return {}
  end
  local content = f:read('*a') or ''
  f:close()
  if #content > 65536 then
    return {}
  end
  local ok, data = pcall(vim.json.decode, content)
  return ok and type(data) == 'table' and data or {}
end

---@param cfg table
---@return boolean
function M.has_consent(cfg)
  return read_consents()[consent_key(cfg)] ~= nil
end

---@param cfg table
---@return string texto do consentimento (o que sai da máquina)
function M.consent_summary(cfg)
  local host = M.validate_base_url(cfg.base_url) or cfg.base_url
  local provider_name = cfg.provider == 'creatingj'
    and 'CreatingJ' or 'OpenAI-compatible'
  return ('Usar a IA do GrandoJ?\n\n'
    .. 'Provedor: %s (%s)\nModelo: %s\n\n'
    .. 'O que sai da máquina, somente quando você pedir uma ação: '
    .. 'o texto da sua pergunta, o contexto que você escolher '
    .. '(seleção, arquivo atual ou erro) e os arquivos que você '
    .. 'anexar com @ ou pelo botão de anexar (texto e documento '
    .. 'extraído localmente como contexto; imagem png/jpeg/webp/gif '
    .. 'como anexo para o modelo de visão, até 4 de 5 MiB — no '
    .. 'provedor OpenAI-compatible, como image_url) — nunca o '
    .. 'projeto inteiro, nunca ao digitar, nunca ao abrir o '
    .. 'projeto. Arquivo fora do projeto pede confirmação com o '
    .. 'caminho resolvido; segredo (.env, chave, .git) pede '
    .. 'confirmação forte. No CreatingJ também vão: o modo do '
    .. 'assistente (Padrão/Edu/Arquiteto), o projeto que você '
    .. 'associar a este workspace (projectId na mensagem, para '
    .. 'ligar RAG e regras do projeto) e, ao pedir plano ao '
    .. 'agente, a '
    .. 'instrução e os arquivos de contexto que você escolher. '
    .. 'O servidor conversa e planeja, mas não executa comando, '
    .. 'browser, e2e, desktop nem performance por você: proposta '
    .. 'do agente só roda nesta máquina (browser/e2e/desktop '
    .. 'pela CLI local creatingj, se estiver no PATH), com '
    .. 'workspace confiável e '
    .. 'sua confirmação. A chave vai no '
    .. 'cabeçalho de autorização para esse provedor e não é gravada '
    .. 'pelo GrandoJ. No CreatingJ, a conversa fica salva na sua '
    .. 'conta no servidor. O provedor pode cobrar pelo uso e reter os '
    .. 'dados conforme os termos dele.\n\n'
    .. 'Você pode desligar a qualquer momento (:GrandoJAI disable).')
    :format(provider_name, host,
    cfg.model ~= '' and cfg.model or 'padrão do servidor')
end

--- Consentimento explícito, registrado por provedor+modelo em
--- arquivo privado. Trocar provedor ou modelo pede de novo.
---@param cfg table
---@param opts table|nil { confirm?: fun(summary: string): boolean }
---@return boolean ok, string|nil err
function M.ensure_consent(cfg, opts)
  opts = opts or {}
  if M.has_consent(cfg) then
    return true, nil
  end
  local summary = M.consent_summary(cfg)
  local approved
  if opts.confirm then
    approved = opts.confirm(summary) == true
  else
    approved = vim.fn.confirm(summary, '&Ligar a IA\n&Não ligar', 2) == 1
  end
  if not approved then
    return false, 'IA não ligada: consentimento recusado'
  end
  local consents = read_consents()
  consents[consent_key(cfg)] = {
    base_url = cfg.base_url, model = cfg.model, at = os.time(),
  }
  require('grandoj.security').write_private(consent_path(),
    vim.json.encode(consents))
  return true, nil
end

--- Liga/desliga nesta sessão. Ligar exige provedor configurado e
--- consentimento; desligar cancela o pedido em andamento.
---@param on boolean
---@param opts table|nil { confirm?: function }
---@return boolean ok, string|nil err
function M.set_enabled(on, opts)
  if M.is_lite() then
    return false, 'modo Lite não tem IA'
  end
  if not on then
    runtime_enabled = false
    M.cancel()
    return true, nil
  end
  local cfg = M.config()
  local _, url_err = M.validate_base_url(cfg.base_url)
  if url_err then
    return false, url_err
  end
  if cfg.provider ~= 'creatingj' and cfg.model == '' then
    return false, 'ai.model não configurado'
  end
  local ok, err = M.ensure_consent(cfg, opts)
  if not ok then
    return false, err
  end
  runtime_enabled = true
  return true, nil
end

local function scrub(text, key)
  local out = tostring(text or '')
  if key and key ~= '' then
    out = out:gsub(vim.pesc(key), '•••')
  end
  return require('grandoj.security').display(out)
end

--- Portão de todo pedido: ligado, configurado, com chave, com
--- consentimento e — em workspace não confiável — com confirmação
--- explícita deste pedido (nada dispara sozinho num repo estranho).
---@param opts table { summary: string, confirm?: function, confirm_untrusted?: function }
---@return table|nil cfg, string|nil key_or_err
local function guard(opts)
  if M.is_lite() then
    return nil, 'modo Lite não tem IA'
  end
  if not M.enabled() then
    return nil, 'IA desligada (ligue com :GrandoJAI enable)'
  end
  local cfg = M.config()
  local _, url_err = M.validate_base_url(cfg.base_url)
  if url_err then
    return nil, url_err
  end
  if cfg.provider ~= 'creatingj' and cfg.model == '' then
    return nil, 'ai.model não configurado'
  end
  if vim.fn.executable('curl') ~= 1 then
    return nil, 'curl não encontrado no PATH (necessário para falar com o provedor)'
  end
  local key, source
  if cfg.provider == 'creatingj' then
    local session = M.session(cfg)
    if not session then
      return nil, 'faça login no CreatingJ para usar a IA '
        .. '(:GrandoJAI login ou tecla L no painel)'
    end
    key, source = session.access_token, 'sessão CreatingJ'
  else
    key, source = M.api_key(cfg)
    if not key then
      return nil, 'chave da IA indisponível: ' .. source
    end
  end
  local ok, err = M.ensure_consent(cfg, { confirm = opts.confirm })
  if not ok then
    return nil, err
  end
  local trust = require('grandoj.workspace.trust')
  local root = require('grandoj.workspace.project').root()
  if not trust.is_trusted(root) then
    local summary = ('Workspace não confiável. Enviar mesmo assim?\n\n%s')
      :format(opts.summary or 'Pedido de IA')
    local approved
    if opts.confirm_untrusted then
      approved = opts.confirm_untrusted(summary) == true
    else
      approved = vim.fn.confirm(summary, '&Enviar\n&Não enviar', 2) == 1
    end
    if not approved then
      return nil, 'envio cancelado (workspace não confiável)'
    end
  end
  return cfg, key
end

---@return boolean
function M.is_running()
  return running ~= nil
end

--- Cancela o pedido em andamento, se houver.
---@return boolean havia pedido
function M.cancel()
  if running and running.job then
    running.cancelled = true
    pcall(vim.fn.jobstop, running.job)
    return true
  end
  return false
end

local function parse_usage(chunk)
  if type(chunk) ~= 'table' or type(chunk.usage) ~= 'table' then
    return nil
  end
  local u = chunk.usage
  local usage = {
    prompt_tokens = tonumber(u.prompt_tokens),
    completion_tokens = tonumber(u.completion_tokens),
    total_tokens = tonumber(u.total_tokens),
    cost = tonumber(u.cost) or tonumber(u.total_cost),
  }
  if usage.prompt_tokens or usage.completion_tokens
      or usage.total_tokens or usage.cost then
    return usage
  end
  return nil
end

---@param usage table|nil
---@return string
function M.usage_line(usage)
  if not usage then
    return 'uso não informado pelo provedor'
  end
  local parts = {}
  if usage.total_tokens then
    parts[#parts + 1] = ('%d tokens no total'):format(usage.total_tokens)
  end
  if usage.prompt_tokens and usage.completion_tokens then
    parts[#parts + 1] = ('%d de entrada, %d de saída')
      :format(usage.prompt_tokens, usage.completion_tokens)
  end
  if usage.cost then
    parts[#parts + 1] = ('custo informado: %s'):format(tostring(usage.cost))
  end
  return #parts > 0 and ('uso: ' .. table.concat(parts, ' · '))
    or 'uso não informado pelo provedor'
end

--- Corta em no máximo `limit` bytes sem partir caractere UTF-8
--- (byte solto no JSON faz o backend recusar o pedido inteiro).
local function truncate_utf8_bytes(text, limit)
  if #text <= limit then
    return text
  end
  local cut = text:sub(1, limit)
  local i = #cut
  while i > 0 and cut:byte(i) >= 128 and cut:byte(i) < 192 do
    i = i - 1
  end
  if i == 0 then
    return ''
  end
  local lead = cut:byte(i)
  local expected = lead < 128 and 1 or lead < 224 and 2
    or lead < 240 and 3 or 4
  if #cut - i + 1 < expected then
    cut = cut:sub(1, i - 1)
  end
  return cut
end

--- Pedido em streaming ao provedor OpenAI-compatible.
--- callbacks: on_delta(texto), on_done({text, usage, model, provider}),
--- on_error(mensagem, tipo) com tipo cancelled|timeout|http|network.
--- Recusa síncrona (desligado, sem consentimento...) retorna nil+erro
--- sem chamar callback e sem tocar a rede.
---@param messages table[] { role, content }
---@param opts table { summary, timeout_ms?, confirm?, confirm_untrusted? }
---@param callbacks table
---@return table|nil handle { cancel = fun(): boolean }, string|nil err
function M.request(messages, opts, callbacks)
  opts = opts or {}
  callbacks = callbacks or {}
  if running then
    return nil, 'já há um pedido de IA em andamento (cancele com x no chat ou :GrandoJAI cancel)'
  end
  local cfg, key = guard(opts)
  if not cfg then
    return nil, key
  end
  local request_url, body
  if cfg.provider == 'creatingj' then
    -- CreatingJ: cria a conversa na conta do usuário e envia a
    -- mensagem em streaming SSE (generation.*). O histórico fica
    -- salvo no servidor, como declarado no consentimento.
    local cj_attachments = {}
    for _, att in ipairs(opts.attachments or {}) do
      if att.kind == 'image' then
        local attach = require('grandoj.ai_attach')
        if not attach.creatingj_image_mimes[att.mime or ''] then
          return nil, ('imagem %s não vai para o CreatingJ: o '
            .. 'backend aceita png, jpeg, webp e gif (máx. 4, '
            .. '5 MiB cada) e não converte bmp — converta %s '
            .. 'para png ou remova o chip')
            :format(tostring(att.mime), tostring(att.rel))
        end
        if type(att.data) ~= 'string' or att.data == '' then
          return nil, 'imagem anexada sem dados: '
            .. tostring(att.rel)
        end
        if #att.data > 5 * 1024 * 1024 then
          return nil, 'imagem grande demais para o CreatingJ: '
            .. tostring(att.rel) .. ' (limite de 5 MiB)'
        end
        if not (vim.base64 and vim.base64.encode) then
          return nil, 'este build não tem vim.base64 para '
            .. 'enviar imagem'
        end
        cj_attachments[#cj_attachments + 1] = {
          name = att.name or att.rel,
          mime = att.mime,
          dataBase64 = vim.base64.encode(att.data),
        }
      end
    end
    if #cj_attachments > 4 then
      return nil, 'limite de 4 imagens por mensagem no CreatingJ; '
        .. 'remova um chip de imagem'
    end
    local parts = {}
    for _, message in ipairs(messages) do
      if type(message.content) == 'table' then
        -- partes image_url viram attachments; o texto entra normal
        local texts = {}
        for _, part in ipairs(message.content) do
          if part.type == 'text' and type(part.text) == 'string' then
            texts[#texts + 1] = part.text
          end
        end
        message = { role = message.role,
          content = table.concat(texts, '\n') }
      end
      parts[#parts + 1] = (message.role == 'system'
        and 'Instruções:\n' or '') .. tostring(message.content or '')
    end
    local content = table.concat(parts, '\n\n')
    if opts.new_conversation then conversation_id = nil end
    if conversation_id and type(opts.new_content) == 'string'
        and opts.new_content ~= '' then
      -- conversa já salva na conta: manda só a mensagem nova
      content = opts.new_content
    end
    if #content > 16000 then
      if opts.strict_length then
        -- chat com anexo: nada é cortado em silêncio
        return nil, ('mensagem com anexos passou do limite do '
          .. 'CreatingJ: %d bytes para um teto de 16000 '
          .. 'caracteres por mensagem. Remova um chip, anexe um '
          .. 'trecho menor ou encurte a pergunta — nada foi '
          .. 'enviado.'):format(#content)
      end
      content = truncate_utf8_bytes(content, 16000)
    end
    if not conversation_id then
      local payload = { title = 'GrandoJ — ' .. (opts.summary or 'IA') }
      if #payload.title > 160 then
        -- corta em fronteira UTF-8: byte no meio quebra o JSON
        payload.title = truncate_utf8_bytes(payload.title, 160)
      end
      if cfg.model ~= '' then payload.modelId = cfg.model end
      local status, parsed, perr = post_json(
        cfg.base_url .. '/api/v1/conversations', key, payload, cfg.timeout_ms)
      if not status then return nil, perr end
      if status == 401 then
        vim.uv.fs_unlink(session_path())
        conversation_id = nil
        return nil, 'sessão CreatingJ expirada ou revogada; faça login de novo'
      end
      if status >= 400 or not parsed or type(parsed.id) ~= 'string' then
        return nil, ('CreatingJ recusou a conversa (HTTP %d)'):format(status)
      end
      conversation_id = parsed.id
    end
    request_url = cfg.base_url .. '/api/v1/conversations/'
      .. conversation_id .. '/messages/stream'
    local cj = require('grandoj.creatingj')
    local payload = { content = content,
      assistantMode = cj.mode(),
      routingPreference = cj.routing_preference() }
    -- projeto associado ao workspace vai junto (projectId):
    -- é ele que liga RAG e regras do projeto no servidor.
    -- Sem associação, o campo simplesmente não vai.
    local project = cj.project_for(opts.root or vim.fn.getcwd())
    if project then
      payload.projectId = project.id
    end
    if #cj_attachments > 0 then
      payload.attachments = cj_attachments
    end
    body = vim.json.encode(payload)
  else
    request_url = cfg.base_url .. '/chat/completions'
    body = vim.json.encode({
      model = cfg.model,
      messages = messages,
      stream = true,
      stream_options = { include_usage = true },
    })
  end
  local security = require('grandoj.security')
  local body_file = vim.fn.tempname()
  local head_file = vim.fn.tempname()
  if not security.write_private(body_file, body)
      or not security.write_private(head_file, '') then
    vim.uv.fs_unlink(body_file)
    vim.uv.fs_unlink(head_file)
    return nil, 'não consegui preparar o pedido (arquivo temporário)'
  end
  local state = {
    job = nil, cancelled = false, timed_out = false, done = false,
    text = {}, raw = {}, raw_bytes = 0, usage = nil, model = nil,
    provider = nil,
    stderr = {}, partial = '', generation_id = nil, provider_error = nil,
  }
  running = state
  local timeout_ms = opts.timeout_ms or cfg.timeout_ms
  local timer = vim.uv.new_timer()

  local function finish_error(message, kind)
    if state.done then
      return
    end
    state.done = true
    if timer then timer:stop() timer:close() end
    vim.uv.fs_unlink(body_file)
    vim.uv.fs_unlink(head_file)
    if running == state then running = nil end
    if callbacks.on_error then
      callbacks.on_error(scrub(message, key), kind)
    end
  end

  local function finish_ok()
    if state.done then
      return
    end
    state.done = true
    if timer then timer:stop() timer:close() end
    vim.uv.fs_unlink(body_file)
    vim.uv.fs_unlink(head_file)
    if running == state then running = nil end
    last_usage = state.usage
    if callbacks.on_done then
      callbacks.on_done({
        text = table.concat(state.text),
        usage = state.usage,
        model = state.model or cfg.model,
        provider = state.provider,
        -- só o que o servidor informou (nil sem harness)
        model_id = cfg.provider == 'creatingj'
          and state.model or nil,
        provider_id = state.provider,
      })
    end
  end

  local function handle_chunk(chunk)
    if type(chunk) ~= 'table' then
      return
    end
    if cfg.provider == 'creatingj' then
      state.generation_id = chunk.generationId or state.generation_id
      -- opcionais: backend sem harness não manda e nada muda
      if type(chunk.modelId) == 'string'
          and chunk.modelId ~= '' then
        state.model = chunk.modelId
      end
      if type(chunk.providerId) == 'string'
          and chunk.providerId ~= '' then
        state.provider = chunk.providerId
      end
      if chunk.totalTokens or chunk.promptTokens then
        state.usage = {
          prompt_tokens = tonumber(chunk.promptTokens),
          completion_tokens = tonumber(chunk.completionTokens),
          total_tokens = tonumber(chunk.totalTokens),
        }
      end
      if chunk.status ~= 'FAILED' and type(chunk.delta) == 'string'
          and chunk.delta ~= '' then
        state.text[#state.text + 1] = chunk.delta
        if callbacks.on_delta then callbacks.on_delta(chunk.delta) end
      elseif chunk.status == 'FAILED' then
        state.provider_error = 'CreatingJ falhou na geração'
          .. (chunk.errorCode and (' (' .. tostring(chunk.errorCode) .. ')') or '')
      end
      return
    end
    state.model = chunk.model or state.model
    state.usage = parse_usage(chunk) or state.usage
    local choice = type(chunk.choices) == 'table' and chunk.choices[1] or nil
    if type(choice) == 'table' then
      local delta = type(choice.delta) == 'table' and choice.delta.content
        or type(choice.message) == 'table' and choice.message.content
        or choice.text
      if type(delta) == 'string' and delta ~= '' then
        state.text[#state.text + 1] = delta
        if callbacks.on_delta then
          callbacks.on_delta(delta)
        end
      end
    end
  end

  local function handle_line(line)
    line = line:gsub('\r$', '')
    local data = line:match('^data:%s?(.*)$')
    if data then
      if data ~= '[DONE]' and data ~= '' then
        local ok, chunk = pcall(vim.json.decode, data)
        if ok then
          handle_chunk(chunk)
        end
      end
    elseif line ~= '' then
      state.raw[#state.raw + 1] = line
    end
  end

  -- A chave vai na configuração do curl lida do stdin: não aparece
  -- em argv (ps), log nem histórico. O corpo vai em arquivo 0600
  -- temporário, apagado ao fim do pedido.
  local curl_config = table.concat({
    'silent',
    'show-error',
    'no-buffer',
    'header = "Content-Type: application/json"',
    'header = "Accept: text/event-stream"',
    'header = "Authorization: Bearer '
      .. key:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"',
    '',
  }, '\n')
  local job = vim.fn.jobstart({
    'curl', '-K', '-', '-D', head_file,
    '--data-binary', '@' .. body_file,
    request_url,
  }, {
    stdin = 'pipe',
    stdout_buffered = false,
    on_stdout = function(_, data)
      if state.done then
        return
      end
      local chunk = table.concat(data, '\n')
      state.raw_bytes = state.raw_bytes + #chunk
      if state.raw_bytes > 4 * 1024 * 1024 then
        state.overflow = true
        pcall(vim.fn.jobstop, state.job)
        return
      end
      local text = state.partial .. chunk
      local lines = vim.split(text, '\n', { plain = true })
      state.partial = table.remove(lines) or ''
      for _, line in ipairs(lines) do
        handle_line(line)
      end
    end,
    on_stderr = function(_, data)
      for _, line in ipairs(data) do
        if line ~= '' and #state.stderr < 8 then
          state.stderr[#state.stderr + 1] = line
        end
      end
    end,
    on_exit = function(_, code)
      vim.schedule(function()
        if state.partial ~= '' then
          handle_line(state.partial)
          state.partial = ''
        end
        if state.cancelled then
          finish_error('pedido cancelado', 'cancelled')
          return
        end
        if state.timed_out then
          finish_error(('tempo esgotado (%d s) esperando o provedor')
            :format(math.floor(timeout_ms / 1000)), 'timeout')
          return
        end
        if state.overflow then
          finish_error('resposta do provedor grande demais (limite de 4 MiB)', 'http')
          return
        end
        local status = nil
        local hf = io.open(head_file, 'r')
        if hf then
          local head = hf:read('*a') or ''
          hf:close()
          for code_text in head:gmatch('HTTP/[%d%.]+ (%d+)') do
            status = tonumber(code_text)
          end
        end
        if status and status >= 400 then
          local detail = nil
          local raw = table.concat(state.raw, '\n')
          local ok, parsed = pcall(vim.json.decode, raw)
          if ok and type(parsed) == 'table' then
            if type(parsed.error) == 'table' then
              detail = parsed.error.message
            elseif type(parsed.error) == 'string' then
              detail = parsed.error
            end
          end
          if status == 401 and cfg.provider == 'creatingj' then
            vim.uv.fs_unlink(session_path())
            conversation_id = nil
            finish_error('sessão CreatingJ expirada ou revogada; faça login de novo', 'http')
            return
          end
          finish_error(('provedor respondeu HTTP %d%s'):format(status,
            detail and (': ' .. tostring(detail)) or ''), 'http')
          return
        end
        if code ~= 0 then
          local detail = table.concat(state.stderr, ' ')
          finish_error('falha de rede ao falar com o provedor'
            .. (detail ~= '' and (': ' .. detail) or ''), 'network')
          return
        end
        if #state.text == 0 and #state.raw > 0 then
          -- provedor ignorou o streaming e devolveu JSON inteiro
          local ok, parsed = pcall(vim.json.decode,
            table.concat(state.raw, '\n'))
          if ok then
            handle_chunk(parsed)
          end
        end
        if state.provider_error then
          finish_error(state.provider_error, 'http')
          return
        end
        if #state.text == 0 then
          finish_error('provedor respondeu sem conteúdo', 'http')
          return
        end
        finish_ok()
      end)
    end,
  })
  if job <= 0 then
    running = nil
    vim.uv.fs_unlink(body_file)
    vim.uv.fs_unlink(head_file)
    return nil, 'não consegui iniciar o curl'
  end
  state.job = job
  vim.fn.chansend(job, curl_config)
  vim.fn.chanclose(job, 'stdin')
  timer:start(timeout_ms, 0, vim.schedule_wrap(function()
    if not state.done then
      state.timed_out = true
      pcall(vim.fn.jobstop, state.job)
    end
  end))
  return {
    cancel = function()
      if state.done then
        return false
      end
      state.cancelled = true
      pcall(vim.fn.jobstop, state.job)
      return true
    end,
  }, nil
end

-- Contexto escolhido -------------------------------------------------------

---@param buf integer
---@return table|nil { text, srow, erow, lines } linhas 0-based inclusivas
function M.capture_selection(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local mode = vim.api.nvim_get_mode().mode
  local start_pos, end_pos
  if mode == 'v' or mode == 'V' or mode == '\22' then
    start_pos = vim.fn.getpos('v')
    end_pos = vim.fn.getpos('.')
  else
    start_pos = vim.fn.getpos("'<")
    end_pos = vim.fn.getpos("'>")
    if start_pos[2] == 0 then
      return nil
    end
  end
  if start_pos[2] > end_pos[2]
      or (start_pos[2] == end_pos[2] and start_pos[3] > end_pos[3]) then
    start_pos, end_pos = end_pos, start_pos
  end
  local srow, erow = start_pos[2] - 1, end_pos[2] - 1
  local lines = vim.api.nvim_buf_get_lines(buf, srow, erow + 1, false)
  if #lines == 0 then
    return nil
  end
  local region = vim.fn.getregion(start_pos, end_pos, { type = 'v' })
  return {
    buf = buf, srow = srow, erow = erow, lines = lines,
    text = table.concat(region, '\n'),
  }
end

local function truncate_context(text, limit)
  if #text <= limit then
    return text, false
  end
  return text:sub(1, limit), true
end

local function file_label(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  return name ~= '' and vim.fn.fnamemodify(name, ':t') or '(sem nome)'
end

---@param buf integer
---@return table|nil diagnóstico na linha do cursor (ou o primeiro do buffer)
local function diagnostic_at(buf)
  local lnum = vim.api.nvim_win_get_cursor(0)[1] - 1
  local here = vim.diagnostic.get(buf, { lnum = lnum })
  if #here > 0 then
    return here[1]
  end
  local all = vim.diagnostic.get(buf)
  table.sort(all, function(a, b) return a.severity < b.severity end)
  return all[1]
end

local system_prompt = 'Você é o assistente de programação dentro do GrandoJ, '
  .. 'uma IDE de terminal. Responda em português, direto e concreto, '
  .. 'sem inventar API que não esteja no contexto.'

local function strip_fences(text)
  local inner = text:match('^%s*```[%w%+%-]*\n(.-)\n?```%s*$')
  if inner then
    return inner
  end
  -- sem cerca: só o fim é aparado; espaço/indentação inicial da
  -- sugestão é código (completar " + 1", refatorar indentado)
  return (text:gsub('%s+$', ''))
end

-- Ações --------------------------------------------------------------------

--- Explica a seleção ou o erro/diagnóstico atual.
---@param opts table { source?: 'selection'|'error', buf?, selection?, callbacks, confirm?, confirm_untrusted? }
---@return table|nil handle, string|nil err
function M.explain(opts)
  opts = opts or {}
  local buf = opts.buf or vim.api.nvim_get_current_buf()
  local cfg = M.config()
  local source = opts.source
  local selection = opts.selection or M.capture_selection(buf)
  if not source then
    source = selection and 'selection' or 'error'
  end
  local context, summary
  if source == 'selection' then
    if not selection then
      return nil, 'selecione um trecho primeiro (ou use explicar erro)'
    end
    local text, cut = truncate_context(selection.text, cfg.max_context_bytes)
    context = ('Arquivo %s (%s), linhas %d-%d%s:\n```\n%s\n```'):format(
      file_label(buf), vim.bo[buf].filetype, selection.srow + 1,
      selection.erow + 1, cut and ' (contexto cortado no limite)' or '', text)
    summary = ('Explicar seleção de %s (%d bytes) para %s')
      :format(file_label(buf), #text, cfg.model)
  else
    local diag = diagnostic_at(buf)
    if not diag then
      return nil, 'nenhum diagnóstico neste buffer para explicar'
    end
    local line = vim.api.nvim_buf_get_lines(buf, diag.lnum, diag.lnum + 1,
      false)[1] or ''
    context = ('Arquivo %s (%s), linha %d: %s\nMensagem: %s\n'
      .. 'Código da linha:\n```\n%s\n```'):format(
      file_label(buf), vim.bo[buf].filetype, diag.lnum + 1,
      diag.source or 'diagnóstico', diag.message, line)
    summary = ('Explicar erro de %s linha %d para %s')
      :format(file_label(buf), diag.lnum + 1, cfg.model)
  end
  return M.request({
    { role = 'system', content = system_prompt },
    { role = 'user', content = 'Explique isto, o que faz (ou por que '
      .. 'acontece) e o que observar:\n\n' .. context },
  }, vim.tbl_extend('force', opts, { summary = summary }), opts.callbacks)
end

--- Gera teste para a seleção (ou arquivo atual). O resultado é
--- preview no painel; aplicar abre buffer novo, nada é gravado.
function M.generate_test(opts)
  opts = opts or {}
  local buf = opts.buf or vim.api.nvim_get_current_buf()
  local cfg = M.config()
  local selection = opts.selection or M.capture_selection(buf)
  local text, label
  if selection then
    text, label = selection.text,
      ('seleção linhas %d-%d'):format(selection.srow + 1, selection.erow + 1)
  else
    text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    label = 'arquivo inteiro'
  end
  local cut
  text, cut = truncate_context(text, cfg.max_context_bytes)
  local summary = ('Gerar teste a partir de %s de %s (%d bytes) para %s')
    :format(label, file_label(buf), #text, cfg.model)
  local callbacks = vim.tbl_extend('force', opts.callbacks or {}, {
    on_done = function(result)
      preview = {
        kind = 'test', buf = buf, text = strip_fences(result.text),
        changedtick = vim.api.nvim_buf_get_changedtick(buf),
      }
      if opts.callbacks and opts.callbacks.on_done then
        opts.callbacks.on_done(result)
      end
    end,
  })
  return M.request({
    { role = 'system', content = system_prompt },
    { role = 'user', content = ('Escreva testes para o código abaixo '
      .. '(%s, %s). Use o framework de teste mais comum da linguagem '
      .. 'se ele não estiver evidente, e diga qual em um comentário no '
      .. 'topo. Responda somente com o código do teste.\n\n```\n%s\n```%s')
      :format(file_label(buf), vim.bo[buf].filetype, text,
        cut and '\n(contexto cortado no limite)' or '') },
  }, vim.tbl_extend('force', opts, { summary = summary }), callbacks)
end

--- Refatora a seleção: a resposta vira preview com diff e só entra
--- no buffer com confirmação explícita (apply_preview).
function M.refactor(opts)
  opts = opts or {}
  local buf = opts.buf or vim.api.nvim_get_current_buf()
  local cfg = M.config()
  local selection = opts.selection or M.capture_selection(buf)
  if not selection then
    return nil, 'selecione o trecho para refatorar primeiro'
  end
  local instruction = opts.instruction or 'melhore legibilidade e '
    .. 'simplicidade sem mudar o comportamento'
  local text, cut = truncate_context(table.concat(selection.lines, '\n'),
    cfg.max_context_bytes)
  local summary = ('Refatorar linhas %d-%d de %s (%d bytes) com %s')
    :format(selection.srow + 1, selection.erow + 1, file_label(buf),
      #text, cfg.model)
  local callbacks = vim.tbl_extend('force', opts.callbacks or {}, {
    on_done = function(result)
      preview = {
        kind = 'refactor', buf = buf, srow = selection.srow,
        erow = selection.erow, old_lines = selection.lines,
        text = strip_fences(result.text),
        changedtick = vim.api.nvim_buf_get_changedtick(buf),
      }
      if opts.callbacks and opts.callbacks.on_done then
        opts.callbacks.on_done(result)
      end
    end,
  })
  return M.request({
    { role = 'system', content = system_prompt },
    { role = 'user', content = ('Refatore o trecho abaixo (%s, %s): %s. '
      .. 'Responda somente com o código substituto das mesmas linhas, '
      .. 'sem explicação e sem cercas de código.\n\n```\n%s\n```%s')
      :format(file_label(buf), vim.bo[buf].filetype, instruction, text,
        cut and '\n(contexto cortado no limite)' or '') },
  }, vim.tbl_extend('force', opts, { summary = summary }), callbacks)
end

--- Completa sob demanda no cursor: só quando a ação é chamada,
--- nunca ao digitar. A sugestão é preview; aplicar insere no cursor.
function M.complete(opts)
  opts = opts or {}
  local buf = opts.buf or vim.api.nvim_get_current_buf()
  local cfg = M.config()
  local cursor = opts.cursor or vim.api.nvim_win_get_cursor(0)
  local row, col = cursor[1] - 1, cursor[2]
  if not opts.cursor and vim.api.nvim_get_mode().mode == 'n' then
    -- no modo normal o cursor está sobre um caractere: a sugestão
    -- entra depois dele (no fim da linha, no fim mesmo)
    local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ''
    col = math.min(col + 1, #line)
  end
  local before_lines = vim.api.nvim_buf_get_lines(buf,
    math.max(0, row - 60), row + 1, false)
  local after_lines = vim.api.nvim_buf_get_lines(buf,
    row, math.min(vim.api.nvim_buf_line_count(buf), row + 21), false)
  local before = table.concat(before_lines, '\n')
  local after = table.concat(after_lines, '\n')
  before = truncate_context(before:sub(-cfg.max_context_bytes), cfg.max_context_bytes)
  after = truncate_context(after, math.floor(cfg.max_context_bytes / 2))
  local summary = ('Completar em %s linha %d (%d bytes de contexto) com %s')
    :format(file_label(buf), row + 1, #before + #after, cfg.model)
  local callbacks = vim.tbl_extend('force', opts.callbacks or {}, {
    on_done = function(result)
      preview = {
        kind = 'complete', buf = buf, row = row, col = col,
        text = strip_fences(result.text),
        changedtick = vim.api.nvim_buf_get_changedtick(buf),
      }
      if opts.callbacks and opts.callbacks.on_done then
        opts.callbacks.on_done(result)
      end
    end,
  })
  return M.request({
    { role = 'system', content = system_prompt },
    { role = 'user', content = ('Complete o código de %s (%s) no ponto '
      .. 'marcado com <cursor>. Responda somente com o código que entra '
      .. 'no cursor, sem repetir o que já existe, sem explicação e sem '
      .. 'cercas de código.\n\n```\n%s<cursor>\n%s\n```')
      :format(file_label(buf), vim.bo[buf].filetype, before, after) },
  }, vim.tbl_extend('force', opts, { summary = summary }), callbacks)
end

--- Chat com contexto escolhido explicitamente por mensagem:
--- 'none' | 'selection' | 'file' | 'error'. Sem escolha, sem contexto.
--- opts.attachments: anexos de grandoj.ai_attach já lidos e
--- confirmados; texto/documento extraído entra como bloco de
--- contexto e imagem vai como attachment base64 no CreatingJ
--- (png/jpeg/webp/gif, máx. 4 de 5 MiB) ou image_url no
--- provedor OpenAI-compatible.
function M.chat(message, opts)
  opts = opts or {}
  if type(message) ~= 'string' or vim.trim(message) == '' then
    return nil, 'mensagem vazia'
  end
  local buf = opts.buf or vim.api.nvim_get_current_buf()
  local cfg = M.config()
  local context_kind = opts.context or 'none'
  local context, summary = '', nil
  if context_kind == 'selection' then
    local selection = opts.selection or M.capture_selection(buf)
    if not selection then
      return nil, 'contexto "seleção" escolhido, mas nada está selecionado'
    end
    local text, cut = truncate_context(selection.text, cfg.max_context_bytes)
    context = ('\n\nContexto (seleção de %s, linhas %d-%d%s):\n```\n%s\n```')
      :format(file_label(buf), selection.srow + 1, selection.erow + 1,
        cut and ', cortado no limite' or '', text)
    summary = ('Chat com seleção de %s (%d bytes) para %s')
      :format(file_label(buf), #text, cfg.model)
  elseif context_kind == 'file' then
    local text = table.concat(
      vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    local cut
    text, cut = truncate_context(text, cfg.max_context_bytes)
    context = ('\n\nContexto (arquivo %s, %s%s):\n```\n%s\n```')
      :format(file_label(buf), vim.bo[buf].filetype,
        cut and ', cortado no limite' or '', text)
    summary = ('Chat com arquivo %s (%d bytes) para %s')
      :format(file_label(buf), #text, cfg.model)
  elseif context_kind == 'error' then
    local diag = diagnostic_at(buf)
    if not diag then
      return nil, 'contexto "erro" escolhido, mas não há diagnóstico aqui'
    end
    context = ('\n\nContexto (erro em %s linha %d): %s')
      :format(file_label(buf), diag.lnum + 1, diag.message)
    summary = ('Chat com erro de %s para %s'):format(file_label(buf), cfg.model)
  elseif context_kind ~= 'none' then
    return nil, 'contexto desconhecido: ' .. tostring(context_kind)
  else
    summary = ('Chat sem contexto de código para %s'):format(cfg.model)
  end
  local attachments = opts.attachments or {}
  local attach = require('grandoj.ai_attach')
  local limits = attach.limits(cfg.provider)
  if #attachments > limits.max_files then
    return nil, ('limite de %d anexos por mensagem')
      :format(limits.max_files)
  end
  local image_count, attach_labels = 0, {}
  for _, att in ipairs(attachments) do
    if type(att) ~= 'table' or type(att.rel) ~= 'string'
        or (att.kind ~= 'text' and att.kind ~= 'image') then
      return nil, 'anexo inválido (anexe de novo com @)'
    end
    if att.kind == 'image' then
      image_count = image_count + 1
      if cfg.provider == 'creatingj'
          and not attach.creatingj_image_mimes[att.mime or ''] then
        return nil, ('imagem %s não vai para o CreatingJ: o '
          .. 'backend aceita png, jpeg, webp e gif (máx. 4, '
          .. '5 MiB cada) e não converte bmp. Converta %s para '
          .. 'png, remova o chip ou use provedor '
          .. 'OpenAI-compatible com modelo de visão.')
          :format(tostring(att.mime), att.rel)
      end
      if type(att.data) ~= 'string' or att.data == ''
          or type(att.mime) ~= 'string' then
        return nil, 'imagem anexada sem dados: ' .. att.rel
      end
    elseif type(att.content) ~= 'string' then
      return nil, 'anexo texto sem conteúdo: ' .. att.rel
    end
    attach_labels[#attach_labels + 1] = attach.chip_label(att)
  end
  local totals = attach.totals(attachments)
  if totals.text_bytes > limits.max_total_text_bytes
      or totals.image_bytes > limits.max_total_image_bytes then
    return nil, 'anexos passaram do limite total; remova um chip'
  end
  local attach_block = attach.context_block(attachments)
  local full_text = message .. context .. attach_block
  if #attach_labels > 0 then
    summary = summary .. ' · anexos: '
      .. table.concat(attach_labels, ', ')
  end
  if image_count > limits.max_images then
    return nil, ('limite de %d imagens por mensagem; remova um '
      .. 'chip de imagem'):format(limits.max_images)
  end
  local messages = { { role = 'system', content = system_prompt } }
  for _, entry in ipairs(opts.history or {}) do
    messages[#messages + 1] = entry
  end
  if image_count > 0 and cfg.provider == 'openai' then
    if not (vim.base64 and vim.base64.encode) then
      return nil, 'este build não tem vim.base64 para enviar imagem'
    end
    local parts = { { type = 'text', text = full_text } }
    for _, att in ipairs(attachments) do
      if att.kind == 'image' then
        parts[#parts + 1] = {
          type = 'image_url',
          image_url = { url = 'data:' .. att.mime .. ';base64,'
            .. vim.base64.encode(att.data) },
        }
      end
    end
    messages[#messages + 1] = { role = 'user', content = parts }
  else
    messages[#messages + 1] = { role = 'user', content = full_text }
  end
  return M.request(messages, vim.tbl_extend('force', opts, {
    summary = summary, new_content = full_text,
    strict_length = true, image_count = image_count,
    attachments = attachments,
  }), opts.callbacks)
end

-- Preview ------------------------------------------------------------------

---@return table|nil proposta aguardando confirmação
function M.current_preview()
  return preview
end

--- Hunks da refatoração (índices old/new), decisão por hunk.
---@return table[] { old_start, old_count, new_start, new_count, state }
function M.preview_hunks()
  if not preview or preview.kind ~= 'refactor' then return {} end
  if preview.hunks then return preview.hunks end
  local old = table.concat(preview.old_lines, '\n') .. '\n'
  local new = preview.text .. '\n'
  local idx = vim.diff(old, new, { result_type = 'indices' }) or {}
  local hunks = {}
  for _, h in ipairs(idx) do
    hunks[#hunks + 1] = { old_start = h[1], old_count = h[2],
      new_start = h[3], new_count = h[4], state = 'pending' }
  end
  preview.hunks = hunks
  return hunks
end

---@return string[] linhas do preview (diff por hunk na refatoração)
function M.preview_lines()
  if not preview then
    return {}
  end
  if preview.kind == 'refactor' then
    local name = vim.api.nvim_buf_is_valid(preview.buf)
      and vim.fn.fnamemodify(vim.api.nvim_buf_get_name(preview.buf), ':t')
      or 'arquivo'
    local lines = { ('Alterações propostas em %s (linhas %d-%d) — nada aplicado ainda')
      :format(name, preview.srow + 1, preview.erow + 1) }
    local hunks = M.preview_hunks()
    if #hunks == 0 then
      lines[#lines + 1] = '(sem diferença para o trecho atual)'
    end
    local new_lines = vim.split(preview.text, '\n', { plain = true })
    for i, h in ipairs(hunks) do
      lines[#lines + 1] = ('Hunk %d/%d · %s'):format(i, #hunks,
        h.state == 'pending' and 'aguardando decisão'
          or h.state == 'accepted' and 'aceito' or 'rejeitado')
      for j = h.old_start, h.old_start + h.old_count - 1 do
        lines[#lines + 1] = '-' .. (preview.old_lines[j] or '')
      end
      for j = h.new_start, h.new_start + h.new_count - 1 do
        lines[#lines + 1] = '+' .. (new_lines[j] or '')
      end
      if h.state == 'pending' then
        lines[#lines + 1] = ('[Aceitar hunk %d]  [Rejeitar hunk %d]')
          :format(i, i)
      end
    end
    lines[#lines + 1] = '[Aceitar tudo]  [Rejeitar tudo]  (a/d no teclado)'
    return lines
  end
  local title = preview.kind == 'complete'
    and '— Preview da sugestão (entra no cursor) —'
    or '— Preview do teste gerado (abre em buffer novo) —'
  local lines = { title }
  vim.list_extend(lines, vim.split(preview.text, '\n', { plain = true }))
  lines[#lines + 1] = '[Aceitar tudo]  [Rejeitar tudo]  (a/d no teclado)'
  return lines
end

local function preview_decided_all()
  for _, h in ipairs(M.preview_hunks()) do
    if h.state == 'pending' then return false end
  end
  return true
end

--- Aceita um hunk da refatoração no buffer; os demais seguem
--- pendentes com índices ajustados. Buffer alterado por fora
--- desde o pedido recusa (proposta velha não sobrescreve).
---@param index integer
---@return boolean ok, string message
function M.apply_preview_hunk(index)
  if not preview or preview.kind ~= 'refactor' then
    return false, 'nenhum preview de refatoração aguardando'
  end
  local hunk = M.preview_hunks()[index]
  if not hunk then return false, 'hunk inexistente: ' .. tostring(index) end
  if hunk.state ~= 'pending' then
    return false, ('hunk %d já foi %s'):format(index,
      hunk.state == 'accepted' and 'aceito' or 'rejeitado')
  end
  if not vim.api.nvim_buf_is_valid(preview.buf) then
    preview = nil
    return false, 'buffer do preview não existe mais'
  end
  if vim.api.nvim_buf_get_changedtick(preview.buf)
      ~= preview.changedtick then
    return false, 'o buffer mudou desde o pedido; peça de novo para não sobrescrever edição nova'
  end
  local new_lines = vim.split(preview.text, '\n', { plain = true })
  local replacement = {}
  for j = hunk.new_start, hunk.new_start + hunk.new_count - 1 do
    replacement[#replacement + 1] = new_lines[j] or ''
  end
  local first = preview.srow + hunk.old_start - 1
  vim.api.nvim_buf_set_lines(preview.buf, first,
    first + hunk.old_count, false, replacement)
  local delta = hunk.new_count - hunk.old_count
  for _, other in ipairs(preview.hunks) do
    if other.state == 'pending' and other.old_start > hunk.old_start then
      other.old_start = other.old_start + delta
    end
  end
  preview.erow = preview.erow + delta
  hunk.state = 'accepted'
  preview.changedtick = vim.api.nvim_buf_get_changedtick(preview.buf)
  local done = preview_decided_all()
  if done then preview = nil end
  return true, ('hunk %d aceito%s'):format(index,
    done and ' — preview concluído' or '')
end

---@param index integer
---@return boolean ok, string message
function M.reject_preview_hunk(index)
  if not preview or preview.kind ~= 'refactor' then
    return false, 'nenhum preview de refatoração aguardando'
  end
  local hunk = M.preview_hunks()[index]
  if not hunk then return false, 'hunk inexistente: ' .. tostring(index) end
  if hunk.state ~= 'pending' then
    return false, ('hunk %d já foi %s'):format(index,
      hunk.state == 'accepted' and 'aceito' or 'rejeitado')
  end
  hunk.state = 'rejected'
  local done = preview_decided_all()
  if done then preview = nil end
  return true, ('hunk %d rejeitado%s'):format(index,
    done and ' — preview concluído' or '')
end

--- Aplica o preview confirmado (refatoração: todos os hunks
--- pendentes). Se o buffer mudou desde o pedido, recusa.
---@return boolean ok, string|nil err_ou_descricao
function M.apply_preview()
  if not preview then
    return false, 'nenhum preview aguardando'
  end
  local p = preview
  if not vim.api.nvim_buf_is_valid(p.buf) then
    preview = nil
    return false, 'buffer do preview não existe mais'
  end
  if vim.api.nvim_buf_get_changedtick(p.buf) ~= p.changedtick then
    return false, 'o buffer mudou desde o pedido; peça de novo para não sobrescrever edição nova'
  end
  if p.kind == 'refactor' then
    local hunks = M.preview_hunks()
    if #hunks == 0 then
      preview = nil
      return true, 'sem diferença para aplicar'
    end
    for i, h in ipairs(hunks) do
      if h.state == 'pending' then
        local ok, message = M.apply_preview_hunk(i)
        if not ok then return false, message end
      end
    end
    return true, ('refatoração aplicada nas linhas %d-%d')
      :format(p.srow + 1, p.erow + 1)
  elseif p.kind == 'complete' then
    local lines = vim.split(p.text, '\n', { plain = true })
    vim.api.nvim_buf_set_text(p.buf, p.row, p.col, p.row, p.col, lines)
    preview = nil
    return true, 'sugestão inserida no cursor'
  elseif p.kind == 'test' then
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false,
      vim.split(p.text, '\n', { plain = true }))
    vim.bo[buf].filetype = vim.bo[p.buf].filetype
    preview = nil
    return true, 'teste gerado aberto em buffer novo (salve onde quiser): '
      .. tostring(buf)
  end
  return false, 'preview desconhecido'
end

function M.discard_preview()
  local had = preview ~= nil
  preview = nil
  return had
end

-- Estado e diagnóstico ------------------------------------------------------

---@return table
function M.status()
  local cfg, errors = M.config()
  local host = M.validate_base_url(cfg.base_url)
  local key, source = nil, nil
  local session = nil
  if cfg.provider == 'creatingj' then
    session = M.session(cfg)
    if session then key, source = session.access_token, 'sessão CreatingJ' end
  elseif cfg.base_url ~= '' or cfg.api_key_file ~= '' then
    key, source = M.api_key(cfg)
  end
  return {
    enabled = M.enabled(),
    lite = M.is_lite(),
    configured = host ~= nil and (cfg.provider == 'creatingj' or cfg.model ~= ''),
    provider = cfg.provider,
    logged_in = session ~= nil,
    email = session and session.email or nil,
    host = host,
    model = cfg.model ~= '' and cfg.model or nil,
    key_present = key ~= nil,
    key_source = key and source or nil,
    consent = cfg.base_url ~= '' and M.has_consent(cfg) or false,
    running = running ~= nil,
    preview = preview ~= nil,
    attachments = {
      text = true,
      document = true,
      image = true,
      max_images = 4,
      max_image_bytes = 5 * 1024 * 1024,
    },
    last_usage = last_usage,
    errors = errors,
  }
end

---@return string[] sem chave, sem URL completa: só estado
function M.health_lines()
  local st = M.status()
  local lines = {}
  if st.lite then
    lines[#lines + 1] = 'IA opcional: indisponível no modo Lite'
    return lines
  end
  lines[#lines + 1] = 'IA: ' .. (st.enabled and 'ligada' or 'desligada')
    .. ' (nada é enviado ao digitar ou abrir projeto)'
  if st.configured then
    lines[#lines + 1] = ('  provedor: %s (%s) · modelo: %s · consentimento: %s')
      :format(st.provider == 'creatingj' and 'CreatingJ' or 'OpenAI-compatible',
        st.host, st.model or 'padrão do servidor',
        st.consent and 'registrado' or 'pendente')
    if st.provider == 'creatingj' then
      lines[#lines + 1] = '  login: ' .. (st.logged_in
        and ('feito como ' .. tostring(st.email))
        or 'não feito — sem login nenhuma chamada de IA (:GrandoJAI login)')
      lines[#lines + 1] = '  anexos (@/caminho): texto e '
        .. 'documento extraído localmente como contexto; imagem '
        .. 'png/jpeg/webp/gif como attachment (máx. 4, 5 MiB '
        .. 'cada; bmp não)'
      lines[#lines + 1] =
        require('grandoj.creatingj').cli_health_line()
    else
      lines[#lines + 1] = '  chave: ' .. (st.key_present
        and ('presente (' .. st.key_source .. ')')
        or 'ausente (defina a variável ou o arquivo privado 0600)')
      lines[#lines + 1] = '  anexos (@/caminho): texto e '
        .. 'documento extraído localmente como contexto; imagem '
        .. '(inclusive bmp) como image_url (modelo precisa ter '
        .. 'visão)'
    end
  else
    lines[#lines + 1] = '  provedor não configurado (ai.base_url na sua configuração)'
  end
  if st.running then
    lines[#lines + 1] = '  pedido em andamento (cancele no chat de IA)'
  end
  for _, err in ipairs(st.errors) do
    lines[#lines + 1] = '  - ' .. err
  end
  return lines
end

--- Começa conversa nova: próxima mensagem cria outra conversa na
--- conta CreatingJ (a anterior fica salva no servidor).
function M.new_conversation()
  conversation_id = nil
end

---@return string|nil id da conversa CreatingJ atual
function M.conversation_id()
  return conversation_id
end

--- Retoma conversa anterior da conta: próximas mensagens
--- continuam nela no servidor.
---@param id string|nil
function M.set_conversation_id(id)
  conversation_id = (type(id) == 'string' and id ~= '') and id or nil
  return conversation_id
end

function M.teardown()
  M.cancel()
  preview = nil
  runtime_enabled = nil
  conversation_id = nil
end

return M
