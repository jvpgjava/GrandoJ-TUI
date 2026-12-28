--- IA opcional do GrandoJ: desligada por padrão, ligada só por
--- opt-in explícito do usuário na configuração dele (nunca pela
--- configuração do projeto) e com consentimento registrado do que
--- sai da máquina. Nada é enviado ao digitar nem ao abrir projeto:
--- cada pedido nasce de uma ação explícita (explicar, gerar teste,
--- refatorar com preview, completar sob demanda, chat com contexto
--- escolhido). Provedor OpenAI-compatible configurável; a chave vem
--- de variável de ambiente ou de arquivo privado 0600, nunca entra
--- em log, health, argv de processo ou repositório.
local M = {}

local defaults = {
  enabled = false,
  base_url = '',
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

local function consent_path()
  return vim.fn.stdpath('state') .. '/grandoj-ai-consent.json'
end

local function consent_key(cfg)
  return vim.fn.sha256(cfg.base_url .. '\n' .. cfg.model)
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
  return ('Ligar a IA opcional?\n\n'
    .. 'Provedor: %s\nModelo: %s\n\n'
    .. 'O que sai da máquina, somente quando você pedir uma ação: '
    .. 'o texto da sua pergunta e o contexto que você escolher '
    .. '(seleção, arquivo atual ou erro) — nunca o projeto inteiro, '
    .. 'nunca ao digitar, nunca ao abrir o projeto. A chave vai no '
    .. 'cabeçalho de autorização para esse provedor e não é gravada '
    .. 'pelo GrandoJ. O provedor pode cobrar pelo uso e reter os '
    .. 'dados conforme os termos dele.\n\n'
    .. 'Você pode desligar a qualquer momento (:GrandoJAI disable).')
    :format(host, cfg.model)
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
  if cfg.model == '' then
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
  if cfg.model == '' then
    return nil, 'ai.model não configurado'
  end
  if vim.fn.executable('curl') ~= 1 then
    return nil, 'curl não encontrado no PATH (necessário para falar com o provedor)'
  end
  local key, source = M.api_key(cfg)
  if not key then
    return nil, 'chave da IA indisponível: ' .. source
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

--- Pedido em streaming ao provedor OpenAI-compatible.
--- callbacks: on_delta(texto), on_done({text, usage, model}),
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
    return nil, 'já há um pedido de IA em andamento (cancele com x no painel ou :GrandoJAI cancel)'
  end
  local cfg, key = guard(opts)
  if not cfg then
    return nil, key
  end
  local body = vim.json.encode({
    model = cfg.model,
    messages = messages,
    stream = true,
    stream_options = { include_usage = true },
  })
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
    stderr = {}, partial = '',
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
      })
    end
  end

  local function handle_chunk(chunk)
    if type(chunk) ~= 'table' then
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
    'header = "Authorization: Bearer '
      .. key:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"',
    '',
  }, '\n')
  local job = vim.fn.jobstart({
    'curl', '-K', '-', '-D', head_file,
    '--data-binary', '@' .. body_file,
    cfg.base_url .. '/chat/completions',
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
  local messages = { { role = 'system', content = system_prompt } }
  for _, entry in ipairs(opts.history or {}) do
    messages[#messages + 1] = entry
  end
  messages[#messages + 1] = { role = 'user', content = message .. context }
  return M.request(messages,
    vim.tbl_extend('force', opts, { summary = summary }), opts.callbacks)
end

-- Preview ------------------------------------------------------------------

---@return table|nil proposta aguardando confirmação
function M.current_preview()
  return preview
end

---@return string[] linhas do preview (diff na refatoração)
function M.preview_lines()
  if not preview then
    return {}
  end
  if preview.kind == 'refactor' then
    local old = table.concat(preview.old_lines, '\n') .. '\n'
    local new = preview.text .. '\n'
    local diff = vim.diff(old, new, { result_type = 'unified', ctxlen = 3 })
    local lines = { ('— Preview da refatoração (linhas %d-%d) —')
      :format(preview.srow + 1, preview.erow + 1) }
    for _, line in ipairs(vim.split(diff or '', '\n', { plain = true })) do
      if line ~= '' then
        lines[#lines + 1] = line
      end
    end
    if #lines == 1 then
      lines[#lines + 1] = '(sem diferença para o trecho atual)'
    end
    lines[#lines + 1] = 'a aplica · d descarta — nada foi alterado ainda'
    return lines
  end
  local title = preview.kind == 'complete'
    and '— Preview da sugestão (entra no cursor) —'
    or '— Preview do teste gerado (abre em buffer novo) —'
  local lines = { title }
  vim.list_extend(lines, vim.split(preview.text, '\n', { plain = true }))
  lines[#lines + 1] = 'a aplica · d descarta — nada foi alterado ainda'
  return lines
end

--- Aplica o preview confirmado. Se o buffer mudou desde o pedido,
--- recusa: proposta velha não sobrescreve edição nova.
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
    vim.api.nvim_buf_set_lines(p.buf, p.srow, p.erow + 1, false,
      vim.split(p.text, '\n', { plain = true }))
    preview = nil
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
  if cfg.base_url ~= '' or cfg.api_key_file ~= '' then
    key, source = M.api_key(cfg)
  end
  return {
    enabled = M.enabled(),
    lite = M.is_lite(),
    configured = host ~= nil and cfg.model ~= '',
    host = host,
    model = cfg.model ~= '' and cfg.model or nil,
    key_present = key ~= nil,
    key_source = key and source or nil,
    consent = cfg.base_url ~= '' and M.has_consent(cfg) or false,
    running = running ~= nil,
    preview = preview ~= nil,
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
  lines[#lines + 1] = 'IA opcional: ' .. (st.enabled and 'ligada' or 'desligada')
    .. ' (desligada por padrão; nada é enviado ao digitar ou abrir projeto)'
  if st.configured then
    lines[#lines + 1] = ('  provedor: %s · modelo: %s · consentimento: %s')
      :format(st.host, st.model, st.consent and 'registrado' or 'pendente')
    lines[#lines + 1] = '  chave: ' .. (st.key_present
      and ('presente (' .. st.key_source .. ')')
      or 'ausente (defina a variável ou o arquivo privado 0600)')
  else
    lines[#lines + 1] = '  provedor não configurado (ai.base_url/ai.model na sua configuração)'
  end
  if st.running then
    lines[#lines + 1] = '  pedido em andamento (cancele no painel de IA)'
  end
  for _, err in ipairs(st.errors) do
    lines[#lines + 1] = '  - ' .. err
  end
  return lines
end

function M.teardown()
  M.cancel()
  preview = nil
  runtime_enabled = nil
end

return M
