--- Cliente HTTP do GrandoJ: arquivos .http/.rest e coleções em
--- arquivos texto versionáveis no projeto (.bru, formato de
--- coleção compatível com o Bruno — princípios, sem marca nem
--- assets), ambientes com variáveis mascaradas, envio pelo curl
--- do PATH (sem download) e histórico sem segredo.
---
--- Regras: curl sempre em lista de argumentos; URL, headers e
--- corpo vão em arquivos temporários privados 0600, nunca em
--- argv/log; variável secreta (token/senha/chave) é mascarada em
--- exibição, curl exportado e histórico; método de escrita
--- (POST/PUT/PATCH/DELETE) para fora de localhost pede
--- confirmação explícita — GET/HEAD/OPTIONS e qualquer método
--- para localhost/loopback não pedem. Scripts de coleção
--- (pre-request/testes do .bru) são preservados no arquivo, mas
--- NUNCA executados: abrir uma coleção não roda código do projeto.
local M = {}

local MAX_BODY_BYTES = 2 * 1024 * 1024
local MAX_HISTORY = 100
local WRITE_METHODS = { POST = true, PUT = true, PATCH = true,
  DELETE = true }
local METHODS = { GET = true, POST = true, PUT = true, PATCH = true,
  DELETE = true, HEAD = true, OPTIONS = true, TRACE = true }

local state = {
  config = nil,
  history_path = nil,
  last_response = nil,
  last_imported = nil,
}

local function security()
  return require('grandoj.security')
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'GrandoJ' })
end

---@return boolean
function M.available()
  return vim.fn.executable('curl') == 1
end

---@return string[]
function M.health_lines()
  return {
    'cliente HTTP (curl do PATH, sem download):',
    M.available() and '  curl: encontrado'
      or '  curl: AUSENTE — instale o curl para enviar requisições',
    '  escrita fora de localhost pede confirmação; segredo mascarado',
    '  coleções .bru/.http versionáveis; scripts de coleção não executam',
  }
end

-- Variáveis e máscara ---------------------------------------------------------

local secret_words = { 'token', 'password', 'passwd', 'secret',
  'api_key', 'api-key', 'apikey', 'auth', 'credential', 'private' }

---@param name string
---@return boolean
function M.is_secret_name(name)
  local lower = tostring(name):lower()
  for _, word in ipairs(secret_words) do
    if lower:find(word, 1, true) then
      return true
    end
  end
  return false
end

--- Normaliza variáveis: { nome = 'valor' } ou
--- { nome = { value = '...', secret = true } }.
---@param input table|nil
---@return table<string, {value: string, secret: boolean}>
function M.normalize_vars(input)
  local out = {}
  for name, entry in pairs(input or {}) do
    if type(entry) == 'table' then
      out[name] = { value = tostring(entry.value or ''),
        secret = entry.secret == true or M.is_secret_name(name) }
    elseif entry ~= nil then
      out[name] = { value = tostring(entry),
        secret = M.is_secret_name(name) }
    end
  end
  return out
end

---@param base table|nil
---@param overlay table|nil vence sobre base
---@return table
function M.merge_vars(base, overlay)
  local out = M.normalize_vars(base)
  for name, entry in pairs(M.normalize_vars(overlay)) do
    out[name] = entry
  end
  return out
end

local function var_lookup(name, vars)
  local env_name = name:match('^%$env%.([%w_]+)$')
    or name:match('^process%.env%.([%w_]+)$')
  if env_name then
    local value = vim.env[env_name]
    if type(value) == 'string' then
      return { value = value, secret = true }
    end
    return nil
  end
  return vars[name]
end

--- Substitui {{nome}}, {{$env.NOME}} e {{process.env.NOME}}.
---@param text string
---@param vars table|nil normalizadas ou cruas
---@param opts table|nil { masked: boolean }
---@return string|nil, string[]|nil faltando
function M.substitute(text, vars, opts)
  opts = opts or {}
  vars = M.normalize_vars(vars)
  local missing = {}
  local out = tostring(text):gsub('{{%s*([^{}]+)%s*}}', function(raw)
    local name = vim.trim(raw)
    local entry = var_lookup(name, vars)
    if not entry then
      missing[#missing + 1] = name
      return '{{' .. name .. '}}'
    end
    if opts.masked and entry.secret then
      return '•••'
    end
    return entry.value
  end)
  if #missing > 0 and not opts.masked then
    return nil, missing
  end
  return out, nil
end

--- Mascara valores secretos conhecidos e padrões de credencial.
---@param text string
---@param vars table|nil
---@return string
function M.mask_text(text, vars)
  local out = tostring(text or '')
  for _, entry in pairs(M.normalize_vars(vars)) do
    if entry.secret and #entry.value >= 3 then
      out = out:gsub(vim.pesc(entry.value), '•••')
    end
  end
  out = out:gsub('([Aa]uthorization%s*:%s*)%S+%s+%S+', '%1•••')
  out = out:gsub('([Bb]earer%s+)[%w%._%-]+', '%1•••')
  out = out:gsub('(%a[%w+.-]*://)[^/@%s]+@', '%1•••@')
  out = out:gsub('([?&][%w_-]*[Tt]oken[%w_-]*=)[^&%s]+', '%1•••')
  out = out:gsub('([?&][%w_-]*[Kk]ey[%w_-]*=)[^&%s]+', '%1•••')
  return security().display(out)
end

--- Percent-encoding de componente (query/form), preservando {{vars}}.
---@param text string
---@return string
function M.url_encode(text)
  local parts, i = {}, 1
  text = tostring(text or '')
  while i <= #text do
    local var = text:match('^{{[%w_.-]+}}', i)
    if var then
      parts[#parts + 1] = var
      i = i + #var
    else
      local c = text:sub(i, i)
      if c:match('[%w%-%._~]') then
        parts[#parts + 1] = c
      elseif c == ' ' then
        parts[#parts + 1] = '+'
      else
        parts[#parts + 1] = ('%%%02X'):format(c:byte())
      end
      i = i + 1
    end
  end
  return table.concat(parts)
end

local function is_secret_header(name)
  local lower = name:lower()
  return lower == 'authorization' or lower == 'cookie'
    or lower == 'x-api-key' or M.is_secret_name(lower)
end

-- Modelo de requisição --------------------------------------------------------

local function new_request(fields)
  fields = fields or {}
  fields.method = (fields.method or 'GET'):upper()
  fields.url = fields.url or ''
  fields.headers = fields.headers or {}
  fields.body = fields.body or ''
  fields.auth = fields.auth or { type = 'none' }
  fields.name = fields.name or (fields.method .. ' ' .. fields.url)
  return fields
end

---@param req table
---@param name string
---@return string|nil
function M.header_get(req, name)
  for _, header in ipairs(req.headers or {}) do
    if header.enabled ~= false
        and header.name:lower() == name:lower() then
      return header.value
    end
  end
  return nil
end

---@param req table
---@param name string
---@param value string
function M.header_set(req, name, value)
  req.headers = req.headers or {}
  for _, header in ipairs(req.headers) do
    if header.name:lower() == name:lower() then
      header.value = value
      header.enabled = true
      return
    end
  end
  req.headers[#req.headers + 1] = { name = name, value = value,
    enabled = true }
end

--- Resolve variáveis da requisição (URL, headers, corpo, auth).
---@param req table
---@param vars table|nil
---@return table|nil resolvida, string|nil err
function M.resolve(req, vars)
  local merged = M.merge_vars(req.vars, vars)
  local missing_all = {}
  local function sub(text)
    local value, missing = M.substitute(text or '', merged)
    if missing then
      vim.list_extend(missing_all, missing)
      return text or ''
    end
    return value
  end
  local out = vim.deepcopy(req)
  out.method = (req.method or 'GET'):upper()
  out.url = sub(req.url)
  out.body = sub(req.body)
  out.headers = {}
  for _, header in ipairs(req.headers or {}) do
    if header.enabled ~= false then
      out.headers[#out.headers + 1] = { name = header.name,
        value = sub(header.value), enabled = true }
    end
  end
  out.auth = vim.deepcopy(req.auth or { type = 'none' })
  for _, field in ipairs({ 'token', 'username', 'password', 'value',
      'header', 'placement' }) do
    if out.auth[field] then
      out.auth[field] = sub(out.auth[field])
    end
  end
  if out.form then
    for _, field in ipairs(out.form) do
      field.value = sub(field.value)
    end
  end
  if #missing_all > 0 then
    local seen, names = {}, {}
    for _, name in ipairs(missing_all) do
      if not seen[name] then
        seen[name] = true
        names[#names + 1] = name
      end
    end
    return nil, 'variável não definida: ' .. table.concat(names, ', ')
      .. ' (defina no ambiente ou no arquivo)'
  end
  out._vars = merged
  return out, nil
end

---@param req table
---@param vars table|nil
---@return string exibição mascarada, sem segredo
function M.display_request(req, vars)
  local merged = M.merge_vars(req.vars, vars)
  local url = M.substitute(req.url or '', merged, { masked = true })
  local lines = { ('%s %s'):format((req.method or 'GET'):upper(),
    M.mask_text(url, merged)) }
  for _, header in ipairs(req.headers or {}) do
    if header.enabled ~= false then
      local value = is_secret_header(header.name) and '•••'
        or M.mask_text(M.substitute(header.value, merged,
          { masked = true }), merged)
      lines[#lines + 1] = header.name .. ': ' .. value
    end
  end
  local auth = req.auth or {}
  if auth.type == 'bearer' then
    lines[#lines + 1] = 'Authorization: Bearer •••'
  elseif auth.type == 'basic' then
    lines[#lines + 1] = 'Authorization: Basic ••• ('
      .. M.mask_text(M.substitute(auth.username or '', merged,
        { masked = true }), merged) .. ')'
  elseif auth.type == 'apikey' and auth.placement ~= 'query' then
    lines[#lines + 1] = (auth.header or 'X-API-Key') .. ': •••'
  end
  if req.body and req.body ~= '' then
    lines[#lines + 1] = ''
    local body = M.mask_text(M.substitute(req.body, merged,
      { masked = true }), merged)
    lines[#lines + 1] = #body > 500 and (body:sub(1, 500) .. '…') or body
  end
  return table.concat(lines, '\n')
end

---@param url string
---@return table|nil { scheme, host, port, path }
function M.parse_url(url)
  local scheme, rest = tostring(url):match('^(%a[%w+.-]*)://(.+)$')
  if not scheme then
    return nil
  end
  rest = rest:gsub('^[^/@]+@', '')
  local hostport, path = rest:match('^([^/]+)(/.*)$')
  if not hostport then
    hostport, path = rest, '/'
  end
  local host, port = hostport:match('^%[(.-)%]:(%d+)$')
  if not host then
    host = hostport:match('^%[(.-)%]$')
  end
  if not host then
    host, port = hostport:match('^([^:]+):(%d+)$')
    host = host or hostport
  end
  return { scheme = scheme:lower(), host = host:lower(),
    port = tonumber(port), path = path }
end

---@param url string
---@return boolean
function M.is_local_url(url)
  local parsed = M.parse_url(url)
  if not parsed then
    return false
  end
  local host = parsed.host
  return host == 'localhost' or host == '::1' or host == '0.0.0.0'
    or host:match('^127%.%d+%.%d+%.%d+$') ~= nil
end

--- Política declarada: escrita fora de localhost confirma.
---@param req table resolvida
---@return boolean
function M.needs_confirmation(req)
  return WRITE_METHODS[(req.method or 'GET'):upper()] == true
    and not M.is_local_url(req.url or '')
end

---@param url string
---@return string|nil err
function M.validate_url(url)
  if type(url) ~= 'string' or url == '' or url:find('%c')
      or url:find('%s') then
    return 'URL inválida: ' .. M.mask_text(tostring(url))
  end
  local parsed = M.parse_url(url)
  if not parsed then
    return 'URL sem esquema/host (esperado http:// ou https://): '
      .. M.mask_text(url)
  end
  if parsed.scheme ~= 'http' and parsed.scheme ~= 'https' then
    return 'só http/https são enviados (recebido ' .. parsed.scheme
      .. '://)'
  end
  if parsed.host == '' then
    return 'URL sem host: ' .. M.mask_text(url)
  end
  return nil
end

-- Parse .http/.rest -----------------------------------------------------------

--- Formato .http: ### separa requisições, @var = valor define
--- variável, método/URL, headers, linha em branco, corpo.
--- Corpo "< arquivo" lê arquivo dentro de opts.base_dir.
---@param text string
---@param opts table|nil { base_dir: string }
---@return table { requests, vars, errors }
function M.parse_http(text, opts)
  opts = opts or {}
  local requests, errors = {}, {}
  local global_vars = {}
  local current = nil
  local phase = 'pre' -- pre | headers | body
  local body_lines = {}
  local line_no = 0

  local function finish()
    if not current then
      return
    end
    if phase == 'body' then
      while #body_lines > 0 and vim.trim(body_lines[#body_lines]) == '' do
        body_lines[#body_lines] = nil
      end
      local body = table.concat(body_lines, '\n')
      local include = body:match('^<%s+(.+)$')
      if include and opts.base_dir then
        local target = vim.fn.fnamemodify(
          opts.base_dir .. '/' .. vim.trim(include), ':p')
        local inside = security().inside_root(opts.base_dir, target)
        local content = inside
          and security().read_limited(target, MAX_BODY_BYTES)
        if content then
          body = content
        else
          errors[#errors + 1] = 'corpo de arquivo não lido (fora da '
            .. 'pasta ou ausente): ' .. vim.trim(include)
          body = ''
        end
      elseif include then
        errors[#errors + 1] = 'corpo "< arquivo" sem pasta base conhecida'
        body = ''
      end
      current.body = body
    end
    if current.url and current.url ~= '' then
      current.vars = vim.tbl_extend('force', {}, global_vars,
        current.vars or {})
      if not current.name or current.name == '' then
        current.name = current.method .. ' ' .. current.url
      end
      current._line_end = line_no
      requests[#requests + 1] = new_request(current)
    end
    current, phase, body_lines = nil, 'pre', {}
  end

  for line in (text .. '\n'):gmatch('([^\n]*)\n') do
    line_no = line_no + 1
    local title = line:match('^###%s*(.-)%s*$')
    if title ~= nil then
      finish()
      current = { name = title ~= '' and title or nil, headers = {},
        vars = {}, _line_start = line_no }
      phase = 'pre'
    elseif phase == 'body' then
      body_lines[#body_lines + 1] = line
    else
      local trimmed = vim.trim(line)
      local var_name, var_value = trimmed:match('^@([%w_.-]+)%s*=%s*(.-)%s*$')
      local annotation = trimmed:match('^#%s*@name%s+(.+)$')
        or trimmed:match('^//%s*@name%s+(.+)$')
      if var_name then
        local entry = { value = var_value,
          secret = M.is_secret_name(var_name) }
        if current and current.url then
          current.vars[var_name] = entry
        elseif current then
          current.vars[var_name] = entry
          global_vars[var_name] = entry
        else
          global_vars[var_name] = entry
        end
      elseif annotation then
        current = current or { headers = {}, vars = {},
          _line_start = line_no }
        current.name = vim.trim(annotation)
      elseif trimmed == '' then
        if current and current.url then
          phase = 'body'
        end
      elseif trimmed:sub(1, 1) == '#' or trimmed:sub(1, 2) == '//' then
        -- comentário fora do corpo
      elseif current and current.url and phase == 'headers' then
        local name, value = line:match('^([%w-]+)%s*:%s*(.-)%s*$')
        if name then
          current.headers[#current.headers + 1] =
            { name = name, value = value, enabled = true }
        else
          errors[#errors + 1] = ('linha %d ignorada (header inválido): %s')
            :format(line_no, security().display(trimmed):sub(1, 80))
        end
      else
        local method, url = trimmed:match('^(%u+)%s+(%S+)%s*HTTP/[%d.]+$')
        if not method then
          method, url = trimmed:match('^(%u+)%s+(%S+)$')
        end
        if method and METHODS[method] then
          current = current or { headers = {}, vars = {},
            _line_start = line_no }
          current.method, current.url = method, url
          phase = 'headers'
        elseif trimmed:match('^https?://') or trimmed:match('^{{') then
          current = current or { headers = {}, vars = {},
            _line_start = line_no }
          current.method, current.url = 'GET', trimmed
          phase = 'headers'
        elseif trimmed ~= '' then
          errors[#errors + 1] = ('linha %d não reconhecida: %s')
            :format(line_no, security().display(trimmed):sub(1, 80))
        end
      end
    end
  end
  finish()
  return { requests = requests, vars = global_vars, errors = errors }
end

---@param req table
---@param opts table|nil { masked: boolean, vars: table }
---@return string
function M.to_http(req, opts)
  opts = opts or {}
  local lines = { '### ' .. (req.name or 'requisição') }
  local vars = M.merge_vars(req.vars, opts.vars)
  local names = vim.tbl_keys(vars)
  table.sort(names)
  for _, name in ipairs(names) do
    local entry = vars[name]
    lines[#lines + 1] = '@' .. name .. ' = '
      .. (opts.masked ~= false and entry.secret and '•••' or entry.value)
  end
  if #names > 0 then
    lines[#lines + 1] = ''
  end
  local masked = opts.masked ~= false
  local function show(text, secret)
    if masked and secret then
      return '•••'
    end
    local value = M.substitute(text or '', vars, { masked = masked })
    return masked and M.mask_text(value, vars) or value
  end
  lines[#lines + 1] = (req.method or 'GET'):upper() .. ' '
    .. show(req.url)
  for _, header in ipairs(req.headers or {}) do
    if header.enabled ~= false then
      lines[#lines + 1] = header.name .. ': '
        .. show(header.value, is_secret_header(header.name))
    end
  end
  local auth = req.auth or {}
  if auth.type == 'bearer' then
    lines[#lines + 1] = 'Authorization: Bearer ' .. show(auth.token, true)
  elseif auth.type == 'apikey' and auth.placement ~= 'query' then
    lines[#lines + 1] = (auth.header or 'X-API-Key') .. ': '
      .. show(auth.value, true)
  end
  if req.body and req.body ~= '' then
    lines[#lines + 1] = ''
    local body = opts.masked == false and req.body
      or M.mask_text(M.substitute(req.body, vars, { masked = true }), vars)
    vim.list_extend(lines, vim.split(body, '\n', { plain = true }))
  end
  return table.concat(lines, '\n') .. '\n'
end

-- Parse .bru ------------------------------------------------------------------

local bru_text_blocks = { ['body:json'] = true, ['body:text'] = true,
  ['body:xml'] = true, ['body:graphql'] = true, docs = true }

local function parse_bru_blocks(text)
  local blocks, errors = {}, {}
  local i, n = 1, #text
  while i <= n do
    local name, open = text:match('([%w][%w:%-]*)%s*([{%[])', i)
    if not name then
      break
    end
    local start = text:find(name, i, true)
    local brace = text:find(open, start, true)
    local close_char = open == '{' and '}' or ']'
    local depth, j, in_string, quote = 0, brace, false, nil
    while j <= n do
      local c = text:sub(j, j)
      if in_string then
        if c == '\\' then
          j = j + 1
        elseif c == quote then
          in_string = false
        end
      elseif c == '"' or c == "'" or c == '`' then
        in_string, quote = true, c
      elseif c == open then
        depth = depth + 1
      elseif c == close_char then
        depth = depth - 1
        if depth == 0 then
          break
        end
      end
      j = j + 1
    end
    if depth ~= 0 then
      errors[#errors + 1] = 'bloco .bru sem fechar: ' .. name
      break
    end
    blocks[#blocks + 1] = { name = name,
      content = text:sub(brace + 1, j - 1) }
    i = j + 1
  end
  return blocks, errors
end

local function parse_bru_dict(content)
  local entries = {}
  for line in (content .. '\n'):gmatch('([^\n]*)\n') do
    local trimmed = vim.trim(line)
    if trimmed ~= '' then
      local disabled = false
      if trimmed:sub(1, 1) == '~' then
        disabled = true
        trimmed = vim.trim(trimmed:sub(2))
      end
      local key, value = trimmed:match('^([^:]+):%s*(.-)%s*$')
      if key then
        entries[#entries + 1] = { key = vim.trim(key), value = value,
          enabled = not disabled }
      end
    end
  end
  return entries
end

local function dict_get(entries, key)
  for _, entry in ipairs(entries) do
    if entry.enabled and entry.key == key then
      return entry.value
    end
  end
  return nil
end

--- Lê uma requisição .bru. Blocos desconhecidos (script:pre-request,
--- tests, docs) são guardados crus para reescrita fiel e nunca
--- executados.
---@param text string
---@return table|nil req, string[] errors
function M.parse_bru(text)
  local blocks, errors = parse_bru_blocks(text)
  local req = new_request({ headers = {}, vars = {}, extra_blocks = {} })
  local query_params, path_params = {}, {}
  local found_method = false
  for _, block in ipairs(blocks) do
    local name = block.name
    if name == 'meta' then
      local entries = parse_bru_dict(block.content)
      req.name = dict_get(entries, 'name') or req.name
      req.seq = tonumber(dict_get(entries, 'seq') or '')
    elseif METHODS[name:upper()] then
      local entries = parse_bru_dict(block.content)
      req.method = name:upper()
      req.url = dict_get(entries, 'url') or ''
      req.body_type = dict_get(entries, 'body') or 'none'
      req.auth_type = dict_get(entries, 'auth') or 'none'
      found_method = true
    elseif name == 'headers' then
      for _, entry in ipairs(parse_bru_dict(block.content)) do
        req.headers[#req.headers + 1] = { name = entry.key,
          value = entry.value, enabled = entry.enabled }
      end
    elseif name == 'params:query' then
      query_params = parse_bru_dict(block.content)
    elseif name == 'params:path' then
      path_params = parse_bru_dict(block.content)
    elseif bru_text_blocks[name] then
      if name == 'docs' then
        req.extra_blocks[#req.extra_blocks + 1] = block
      else
        req.body = vim.trim(block.content)
        req.body_type = name:sub(6)
      end
    elseif name == 'body:form-urlencoded'
        or name == 'body:multipart-form' then
      local fields = {}
      for _, entry in ipairs(parse_bru_dict(block.content)) do
        if entry.enabled then
          fields[#fields + 1] = { name = entry.key, value = entry.value }
        end
      end
      req.body_type = name:sub(6)
      if name == 'body:multipart-form' then
        for _, field in ipairs(fields) do
          local file = field.value:match('^@file%((.+)%)$')
          if file then
            field.value = '@' .. file
          end
        end
        req.form = fields
      else
        local parts = {}
        for _, field in ipairs(fields) do
          parts[#parts + 1] = M.url_encode(field.name) .. '='
            .. M.url_encode(field.value)
        end
        req.body = table.concat(parts, '&')
        if not M.header_get(req, 'Content-Type') then
          M.header_set(req, 'Content-Type',
            'application/x-www-form-urlencoded')
        end
      end
    elseif name == 'auth:bearer' then
      local entries = parse_bru_dict(block.content)
      req.auth = { type = 'bearer',
        token = dict_get(entries, 'token') or '' }
    elseif name == 'auth:basic' then
      local entries = parse_bru_dict(block.content)
      req.auth = { type = 'basic',
        username = dict_get(entries, 'username') or '',
        password = dict_get(entries, 'password') or '' }
    elseif name == 'auth:apikey' then
      local entries = parse_bru_dict(block.content)
      local placement = dict_get(entries, 'placement') or 'header'
      req.auth = { type = 'apikey',
        header = dict_get(entries, 'key') or 'X-API-Key',
        value = dict_get(entries, 'value') or '',
        placement = placement == 'queryparams' and 'query'
          or placement }
    elseif name == 'vars:pre-request' or name == 'vars' then
      for _, entry in ipairs(parse_bru_dict(block.content)) do
        if entry.enabled then
          req.vars[entry.key] = { value = entry.value,
            secret = M.is_secret_name(entry.key) }
        end
      end
    else
      req.extra_blocks[#req.extra_blocks + 1] = block
    end
  end
  if not found_method then
    errors[#errors + 1] = 'arquivo .bru sem bloco de método (get/post/…)'
    return nil, errors
  end
  for _, param in ipairs(path_params) do
    if param.enabled then
      req.url = req.url:gsub(':' .. vim.pesc(param.key) .. '%f[%W]',
        (param.value:gsub('%%', '%%%%')))
    end
  end
  local query = {}
  for _, param in ipairs(query_params) do
    if param.enabled then
      query[#query + 1] = M.url_encode(param.key) .. '='
        .. M.url_encode(param.value)
    end
  end
  if #query > 0 then
    req.url = req.url .. (req.url:find('?', 1, true) and '&' or '?')
      .. table.concat(query, '&')
  end
  if req.auth_type and req.auth_type ~= 'none'
      and req.auth.type == 'none' then
    req.auth = { type = req.auth_type }
  end
  if not req.name or req.name == '' then
    req.name = req.method .. ' ' .. req.url
  end
  return req, errors
end

local function bru_dict_block(name, entries)
  local lines = { name .. ' {' }
  for _, entry in ipairs(entries) do
    lines[#lines + 1] = '  ' .. (entry.enabled == false and '~' or '')
      .. entry.key .. ': ' .. tostring(entry.value):gsub('\n', ' ')
  end
  lines[#lines + 1] = '}'
  return table.concat(lines, '\n')
end

---@param req table
---@return string texto .bru (valores como estão: segredo deve ser {{var}})
function M.to_bru(req)
  local blocks = {}
  local meta = { { key = 'name', value = req.name or 'requisição' },
    { key = 'type', value = 'http' } }
  if req.seq then
    meta[#meta + 1] = { key = 'seq', value = tostring(req.seq) }
  end
  blocks[#blocks + 1] = bru_dict_block('meta', meta)
  local body_type = req.body_type
  if not body_type or body_type == '' then
    if req.form then
      body_type = 'multipart-form'
    elseif req.body and req.body ~= '' then
      body_type = vim.trim(req.body):match('^[%{%[]') and 'json' or 'text'
    else
      body_type = 'none'
    end
  end
  local auth = req.auth or { type = 'none' }
  blocks[#blocks + 1] = bru_dict_block((req.method or 'GET'):lower(), {
    { key = 'url', value = req.url or '' },
    { key = 'body', value = body_type },
    { key = 'auth', value = auth.type or 'none' },
  })
  if req.headers and #req.headers > 0 then
    local entries = {}
    for _, header in ipairs(req.headers) do
      entries[#entries + 1] = { key = header.name, value = header.value,
        enabled = header.enabled }
    end
    blocks[#blocks + 1] = bru_dict_block('headers', entries)
  end
  if auth.type == 'bearer' then
    blocks[#blocks + 1] = bru_dict_block('auth:bearer',
      { { key = 'token', value = auth.token or '{{token}}' } })
  elseif auth.type == 'basic' then
    blocks[#blocks + 1] = bru_dict_block('auth:basic', {
      { key = 'username', value = auth.username or '' },
      { key = 'password', value = auth.password or '{{password}}' },
    })
  elseif auth.type == 'apikey' then
    blocks[#blocks + 1] = bru_dict_block('auth:apikey', {
      { key = 'key', value = auth.header or 'X-API-Key' },
      { key = 'value', value = auth.value or '{{apiKey}}' },
      { key = 'placement', value = auth.placement == 'query'
        and 'queryparams' or 'header' },
    })
  end
  if body_type == 'multipart-form' and req.form then
    local entries = {}
    for _, field in ipairs(req.form) do
      local value = field.value
      if value:sub(1, 1) == '@' then
        value = '@file(' .. value:sub(2) .. ')'
      end
      entries[#entries + 1] = { key = field.name, value = value }
    end
    blocks[#blocks + 1] = bru_dict_block('body:multipart-form', entries)
  elseif body_type == 'form-urlencoded' and req.body ~= '' then
    local entries = {}
    for pair in (req.body .. '&'):gmatch('([^&]*)&') do
      local key, value = pair:match('^([^=]+)=(.*)$')
      if key then
        entries[#entries + 1] = { key = key, value = value }
      end
    end
    blocks[#blocks + 1] = bru_dict_block('body:form-urlencoded', entries)
  elseif body_type ~= 'none' and req.body and req.body ~= '' then
    blocks[#blocks + 1] = 'body:' .. body_type .. ' {\n'
      .. req.body .. '\n}'
  end
  for _, block in ipairs(req.extra_blocks or {}) do
    blocks[#blocks + 1] = block.name .. ' {' .. block.content .. '}'
  end
  return table.concat(blocks, '\n\n') .. '\n'
end

--- Ambiente .bru: vars { } + vars:secret [ nomes ]. Valor de
--- variável secreta não é reescrito no arquivo do projeto.
---@param text string
---@return table vars normalizadas, string[] errors
function M.parse_bru_env(text)
  local blocks, errors = parse_bru_blocks(text)
  local vars, secret_names = {}, {}
  for _, block in ipairs(blocks) do
    if block.name == 'vars' then
      for _, entry in ipairs(parse_bru_dict(block.content)) do
        if entry.enabled then
          vars[entry.key] = { value = entry.value,
            secret = M.is_secret_name(entry.key) }
        end
      end
    elseif block.name == 'vars:secret' then
      for name in block.content:gmatch('[%w_.-]+') do
        secret_names[name] = true
      end
    end
  end
  for name in pairs(secret_names) do
    if vars[name] then
      vars[name].secret = true
    else
      vars[name] = { value = '', secret = true }
    end
  end
  return vars, errors
end

---@param vars table
---@return string
function M.to_bru_env(vars)
  local normalized = M.normalize_vars(vars)
  local names = vim.tbl_keys(normalized)
  table.sort(names)
  local plain, secret = {}, {}
  for _, name in ipairs(names) do
    if normalized[name].secret then
      secret[#secret + 1] = name
    else
      plain[#plain + 1] = { key = name, value = normalized[name].value }
    end
  end
  local blocks = { bru_dict_block('vars', plain) }
  if #secret > 0 then
    blocks[#blocks + 1] = 'vars:secret [\n  '
      .. table.concat(secret, ',\n  ') .. '\n]'
  end
  return table.concat(blocks, '\n\n') .. '\n'
end

-- Curl importar/exportar ------------------------------------------------------

local function shell_tokens(text)
  local tokens, i, n = {}, 1, #text
  text = text:gsub('\\\n', ' ')
  n = #text
  while i <= n do
    local c = text:sub(i, i)
    if c:match('%s') then
      i = i + 1
    elseif c == "'" or c == '"' then
      local close = text:find(c, i + 1, true)
      if not close then
        return nil, 'aspas sem fechar no comando curl'
      end
      local value = text:sub(i + 1, close - 1)
      if c == '"' then
        value = value:gsub('\\(["\\$`])', '%1')
      end
      tokens[#tokens + 1] = value
      i = close + 1
    else
      local parts = {}
      while i <= n and not text:sub(i, i):match('%s') do
        local ch = text:sub(i, i)
        if ch == '\\' and i < n then
          parts[#parts + 1] = text:sub(i + 1, i + 1)
          i = i + 2
        elseif ch == "'" or ch == '"' then
          local close = text:find(ch, i + 1, true)
          if not close then
            return nil, 'aspas sem fechar no comando curl'
          end
          parts[#parts + 1] = text:sub(i + 1, close - 1)
          i = close + 1
        else
          parts[#parts + 1] = ch
          i = i + 1
        end
      end
      tokens[#tokens + 1] = table.concat(parts)
    end
  end
  return tokens, nil
end

---@param text string comando curl colado
---@return table|nil req, string[] errors/avisos
function M.parse_curl(text)
  local tokens, err = shell_tokens(vim.trim(text or ''))
  if not tokens then
    return nil, { err }
  end
  if tokens[1] == '$' then
    table.remove(tokens, 1)
  end
  if not tokens[1] or not tokens[1]:match('curl$') then
    return nil, { 'o texto não começa com curl' }
  end
  local req = new_request({ headers = {}, vars = {} })
  local errors, data_parts = {}, {}
  local get_mode, explicit_method = false, false
  local i = 2
  local function next_value(flag)
    i = i + 1
    if not tokens[i] then
      errors[#errors + 1] = 'flag sem valor: ' .. flag
      return ''
    end
    return tokens[i]
  end
  while i <= #tokens do
    local token = tokens[i]
    local flag, inline = token:match('^(%-%-[%w-]+)=(.*)$')
    if not flag then
      flag = token
    end
    local function value()
      if inline ~= nil then
        return inline
      end
      return next_value(flag)
    end
    if flag == '-X' or flag == '--request' then
      req.method = value():upper()
      explicit_method = true
    elseif flag == '-H' or flag == '--header' then
      local header = value()
      local name, header_value = header:match('^([%w-]+)%s*:%s*(.-)%s*$')
      if name then
        req.headers[#req.headers + 1] = { name = name,
          value = header_value, enabled = true }
        if name:lower() == 'authorization' then
          local bearer = header_value:match('^[Bb]earer%s+(.+)$')
          if bearer then
            req.auth = { type = 'bearer', token = bearer }
            req.headers[#req.headers] = nil
          end
        end
      else
        errors[#errors + 1] = 'header ignorado: '
          .. M.mask_text(header):sub(1, 60)
      end
    elseif flag == '--data-urlencode' then
      local data = value()
      local name, field_value = data:match('^([^=]+)=(.*)$')
      if name then
        data = M.url_encode(name) .. '=' .. M.url_encode(field_value)
      else
        data = M.url_encode(data)
      end
      data_parts[#data_parts + 1] = data
    elseif flag == '-d' or flag == '--data' or flag == '--data-raw'
        or flag == '--data-binary' or flag == '--data-ascii' then
      data_parts[#data_parts + 1] = value()
    elseif flag == '--json' then
      data_parts[#data_parts + 1] = value()
      M.header_set(req, 'Content-Type', 'application/json')
      M.header_set(req, 'Accept', 'application/json')
    elseif flag == '-F' or flag == '--form' then
      local field = value()
      local name, field_value = field:match('^([^=]+)=(.*)$')
      req.form = req.form or {}
      if name then
        req.form[#req.form + 1] = { name = name, value = field_value }
      end
    elseif flag == '-u' or flag == '--user' then
      local user, password = value():match('^([^:]*):?(.*)$')
      req.auth = { type = 'basic', username = user or '',
        password = password or '' }
    elseif flag == '-b' or flag == '--cookie' then
      M.header_set(req, 'Cookie', value())
    elseif flag == '--url' then
      req.url = value()
    elseif flag == '-G' or flag == '--get' then
      get_mode = true
    elseif flag == '-I' or flag == '--head' then
      req.method = 'HEAD'
      explicit_method = true
    elseif flag == '-L' or flag == '--location' then
      req.follow = true
    elseif flag == '-k' or flag == '--insecure' then
      errors[#errors + 1] = 'aviso: -k/--insecure não é importado '
        .. '(verificação TLS continua ligada)'
    elseif flag == '-s' or flag == '-S' or flag == '-v'
        or flag == '-i' or flag == '--silent' or flag == '--show-error'
        or flag == '--compressed' or flag == '--http1.1'
        or flag == '--http2' then
      -- apresentação/transporte: sem efeito na requisição salva
    elseif token:sub(1, 1) == '-' and token ~= '-' then
      errors[#errors + 1] = 'flag curl não importada: ' .. flag
    elseif req.url == '' then
      req.url = token
    else
      errors[#errors + 1] = 'argumento extra ignorado: '
        .. M.mask_text(token):sub(1, 60)
    end
    i = i + 1
  end
  if #data_parts > 0 then
    local data = table.concat(data_parts, '&')
    if get_mode then
      req.url = req.url .. (req.url:find('?', 1, true) and '&' or '?')
        .. data
    else
      req.body = data
      if not explicit_method then
        req.method = 'POST'
      end
    end
  end
  if req.url == '' then
    errors[#errors + 1] = 'curl sem URL'
    return nil, errors
  end
  if not METHODS[req.method] then
    errors[#errors + 1] = 'método não suportado: ' .. req.method
    return nil, errors
  end
  req.name = req.method .. ' ' .. (M.parse_url(req.url)
    and M.parse_url(req.url).path or req.url)
  return req, errors
end

local function shell_quote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

---@param req table
---@param opts table|nil { masked: boolean (padrão true), vars: table }
---@return string comando curl (mascarado por padrão)
function M.to_curl(req, opts)
  opts = opts or {}
  local masked = opts.masked ~= false
  local vars = M.merge_vars(req.vars, opts.vars)
  local function show(text, secret)
    if masked and secret then
      return '•••'
    end
    local value = M.substitute(text or '', vars, { masked = masked })
    return masked and M.mask_text(value, vars) or value
  end
  local parts = { 'curl' }
  local method = (req.method or 'GET'):upper()
  if method ~= 'GET' or (req.body and req.body ~= '') then
    parts[#parts + 1] = '-X ' .. method
  end
  local export_url = show(req.url)
  local export_auth = req.auth or {}
  if export_auth.type == 'apikey'
      and export_auth.placement == 'query' then
    export_url = export_url
      .. (export_url:find('?', 1, true) and '&' or '?')
      .. M.url_encode(export_auth.header or 'api_key') .. '='
      .. show(export_auth.value, true)
  end
  parts[#parts + 1] = shell_quote(export_url)
  for _, header in ipairs(req.headers or {}) do
    if header.enabled ~= false then
      parts[#parts + 1] = '-H ' .. shell_quote(header.name .. ': '
        .. show(header.value, is_secret_header(header.name)))
    end
  end
  local auth = req.auth or {}
  if auth.type == 'bearer' then
    parts[#parts + 1] = '-H ' .. shell_quote('Authorization: Bearer '
      .. show(auth.token, true))
  elseif auth.type == 'basic' then
    parts[#parts + 1] = '-u ' .. shell_quote(show(auth.username)
      .. ':' .. show(auth.password, true))
  elseif auth.type == 'apikey' and auth.placement ~= 'query' then
    parts[#parts + 1] = '-H ' .. shell_quote(
      (auth.header or 'X-API-Key') .. ': ' .. show(auth.value, true))
  end
  for _, field in ipairs(req.form or {}) do
    parts[#parts + 1] = '-F ' .. shell_quote(field.name .. '='
      .. show(field.value, M.is_secret_name(field.name)))
  end
  if req.body and req.body ~= '' then
    parts[#parts + 1] = '--data-raw ' .. shell_quote(show(req.body))
  end
  if req.follow then
    parts[#parts + 1] = '-L'
  end
  return table.concat(parts, ' \\\n  ')
end

-- OpenAPI (JSON) --------------------------------------------------------------

local function schema_example(schema, root, depth, seen)
  if type(schema) ~= 'table' or depth > 6 then
    return nil
  end
  if schema.example ~= nil then
    return schema.example
  end
  if schema.default ~= nil then
    return schema.default
  end
  if type(schema['$ref']) == 'string' then
    local name = schema['$ref']:match('^#/components/schemas/(.+)$')
    local target = name and root.components and root.components.schemas
      and root.components.schemas[name]
    if target and not seen[name] then
      seen[name] = true
      return schema_example(target, root, depth + 1, seen)
    end
    return {}
  end
  if type(schema.enum) == 'table' and schema.enum[1] ~= nil then
    return schema.enum[1]
  end
  local kind = schema.type
  if kind == 'object' or schema.properties then
    local out = {}
    for key, property in pairs(schema.properties or {}) do
      out[key] = schema_example(property, root, depth + 1, seen)
    end
    return out
  elseif kind == 'array' then
    return { schema_example(schema.items, root, depth + 1, seen) }
  elseif kind == 'integer' or kind == 'number' then
    return 0
  elseif kind == 'boolean' then
    return false
  end
  return ''
end

local function pretty_json(value, indent)
  indent = indent or ''
  if type(value) ~= 'table' then
    return vim.json.encode(value)
  end
  local is_array = #value > 0
  if not is_array then
    for key in pairs(value) do
      if type(key) ~= 'number' then
        is_array = false
        break
      end
    end
  end
  if next(value) == nil then
    return '{}'
  end
  local inner = indent .. '  '
  local parts = {}
  if is_array then
    for _, item in ipairs(value) do
      parts[#parts + 1] = inner .. pretty_json(item, inner)
    end
    return '[\n' .. table.concat(parts, ',\n') .. '\n' .. indent .. ']'
  end
  local keys = vim.tbl_keys(value)
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for _, key in ipairs(keys) do
    parts[#parts + 1] = inner .. vim.json.encode(tostring(key)) .. ': '
      .. pretty_json(value[key], inner)
  end
  return '{\n' .. table.concat(parts, ',\n') .. '\n' .. indent .. '}'
end
M.pretty_json = pretty_json

--- Importa OpenAPI 3 em JSON (YAML não é lido: exporte JSON).
---@param input string|table
---@return table[] requests, string[] errors
function M.parse_openapi(input)
  local spec = input
  if type(input) == 'string' then
    if not vim.trim(input):match('^{') then
      return {}, { 'OpenAPI em YAML não é importado: exporte o JSON '
        .. 'da especificação' }
    end
    local ok, decoded = pcall(vim.json.decode, input)
    if not ok or type(decoded) ~= 'table' then
      return {}, { 'JSON da especificação OpenAPI inválido' }
    end
    spec = decoded
  end
  if type(spec) ~= 'table' or type(spec.paths) ~= 'table' then
    return {}, { 'especificação sem paths (não parece OpenAPI)' }
  end
  local base = '{{baseUrl}}'
  if type(spec.servers) == 'table' and spec.servers[1]
      and type(spec.servers[1].url) == 'string' then
    base = spec.servers[1].url:gsub('{([%w_]+)}', function(name)
      local variable = spec.servers[1].variables
        and spec.servers[1].variables[name]
      return variable and variable.default or ('{{' .. name .. '}}')
    end)
    base = base:gsub('/+$', '')
  end
  local requests, errors = {}, {}
  local paths = vim.tbl_keys(spec.paths)
  table.sort(paths)
  for _, path in ipairs(paths) do
    local item = spec.paths[path]
    if type(item) == 'table' then
      for _, method in ipairs({ 'get', 'post', 'put', 'patch', 'delete',
          'head', 'options' }) do
        local operation = item[method]
        if type(operation) == 'table' then
          local req = new_request({ method = method:upper(),
            headers = {}, vars = {},
            name = operation.summary or operation.operationId
              or (method:upper() .. ' ' .. path) })
          local url_path = path:gsub('{([%w_]+)}', '{{%1}}')
          local query = {}
          local parameters = {}
          vim.list_extend(parameters, item.parameters or {})
          vim.list_extend(parameters, operation.parameters or {})
          for _, parameter in ipairs(parameters) do
            if type(parameter) == 'table' and parameter.name then
              if parameter['in'] == 'query' and parameter.required then
                query[#query + 1] = parameter.name
                  .. '={{' .. parameter.name .. '}}'
              elseif parameter['in'] == 'header' then
                req.headers[#req.headers + 1] = { name = parameter.name,
                  value = '{{' .. parameter.name .. '}}', enabled = true }
              end
            end
          end
          req.url = base .. url_path
            .. (#query > 0 and ('?' .. table.concat(query, '&')) or '')
          local body = operation.requestBody
          local content = type(body) == 'table' and body.content
          local json = type(content) == 'table'
            and content['application/json']
          if type(json) == 'table' then
            M.header_set(req, 'Content-Type', 'application/json')
            local example = json.example
              or schema_example(json.schema, spec, 0, {})
            req.body = example ~= nil and pretty_json(example) or '{}'
            req.body_type = 'json'
          end
          local security_req = operation.security or spec.security
          if type(security_req) == 'table' and security_req[1] then
            for scheme_name in pairs(security_req[1]) do
              local scheme = spec.components
                and spec.components.securitySchemes
                and spec.components.securitySchemes[scheme_name]
              if type(scheme) == 'table' then
                if scheme.scheme == 'bearer' then
                  req.auth = { type = 'bearer', token = '{{token}}' }
                elseif scheme.scheme == 'basic' then
                  req.auth = { type = 'basic',
                    username = '{{username}}',
                    password = '{{password}}' }
                elseif scheme.type == 'apiKey' then
                  req.auth = { type = 'apikey',
                    header = scheme.name or 'X-API-Key',
                    value = '{{apiKey}}',
                    placement = scheme['in'] == 'query' and 'query'
                      or 'header' }
                end
              end
            end
          end
          requests[#requests + 1] = req
        end
      end
    end
  end
  if #requests == 0 then
    errors[#errors + 1] = 'nenhuma operação encontrada nos paths'
  end
  return requests, errors
end

--- Exporta requisições como OpenAPI 3 JSON. Segredo nunca vai:
--- auth vira securityScheme e variável {{...}} some da URL/corpo
--- mascarado.
---@param requests table[]
---@param opts table|nil { title: string, server: string }
---@return string JSON
function M.to_openapi(requests, opts)
  opts = opts or {}
  local paths, schemes = {}, {}
  local server = opts.server
  for _, req in ipairs(requests or {}) do
    local parsed = M.parse_url(req.url or '')
    local path = parsed and parsed.path or '/'
    path = path:gsub('%?.*$', ''):gsub('{{%s*([%w_.-]+)%s*}}', '{%1}')
    if not server and parsed then
      server = parsed.scheme .. '://' .. parsed.host
        .. (parsed.port and (':' .. parsed.port) or '')
    end
    local operation = { summary = req.name or ((req.method or 'GET')
      .. ' ' .. path), responses = { ['200'] = {
      description = 'Resposta' } } }
    local parameters = {}
    for name in path:gmatch('{([%w_.-]+)}') do
      parameters[#parameters + 1] = { name = name, ['in'] = 'path',
        required = true, schema = { type = 'string' } }
    end
    local query = (req.url or ''):match('%?(.*)$')
    if query then
      for pair in (query .. '&'):gmatch('([^&]*)&') do
        local name = pair:match('^([^=]+)')
        if name and name ~= '' then
          parameters[#parameters + 1] = { name = name,
            ['in'] = 'query', schema = { type = 'string' } }
        end
      end
    end
    for _, header in ipairs(req.headers or {}) do
      if header.enabled ~= false
          and not is_secret_header(header.name)
          and header.name:lower() ~= 'content-type' then
        parameters[#parameters + 1] = { name = header.name,
          ['in'] = 'header', schema = { type = 'string' } }
      end
    end
    if #parameters > 0 then
      operation.parameters = parameters
    end
    local auth = req.auth or {}
    if auth.type == 'bearer' then
      schemes.bearerAuth = { type = 'http', scheme = 'bearer' }
      operation.security = { { bearerAuth = {} } }
    elseif auth.type == 'basic' then
      schemes.basicAuth = { type = 'http', scheme = 'basic' }
      operation.security = { { basicAuth = {} } }
    elseif auth.type == 'apikey' then
      schemes.apiKeyAuth = { type = 'apiKey',
        name = auth.header or 'X-API-Key',
        ['in'] = auth.placement == 'query' and 'query' or 'header' }
      operation.security = { { apiKeyAuth = {} } }
    end
    if req.form and #req.form > 0 then
      local properties = {}
      for _, field in ipairs(req.form) do
        properties[field.name] = { type = 'string' }
      end
      operation.requestBody = { content = {
        ['multipart/form-data'] = { schema = { type = 'object',
          properties = properties } } } }
    elseif req.body and req.body ~= '' then
      local content_type = M.header_get(req, 'Content-Type')
        or 'application/json'
      local example = M.mask_text(M.substitute(req.body, req.vars,
        { masked = true }), req.vars)
      example = example:gsub(
        '("[%w_-]*[Tt]oken[%w_-]*"%s*:%s*")[^"]*(")', '%1•••%2')
        :gsub('("[%w_-]*[Pp]assword[%w_-]*"%s*:%s*")[^"]*(")',
          '%1•••%2')
        :gsub('("[%w_-]*[Ss]ecret[%w_-]*"%s*:%s*")[^"]*(")', '%1•••%2')
        :gsub('("[%w_-]*[Aa]pi[_-]?[Kk]ey[%w_-]*"%s*:%s*")[^"]*(")',
          '%1•••%2')
      local ok, decoded = pcall(vim.json.decode, example)
      operation.requestBody = { content = { [content_type] = {
        example = ok and decoded or example } } }
    end
    paths[path] = paths[path] or {}
    paths[path][(req.method or 'GET'):lower()] = operation
  end
  local spec = { openapi = '3.0.3',
    info = { title = opts.title or 'Coleção GrandoJ',
      version = '1.0.0' },
    paths = paths }
  if server then
    spec.servers = { { url = server } }
  end
  if next(schemes) then
    spec.components = { securitySchemes = schemes }
  end
  return pretty_json(spec) .. '\n'
end

-- Coleção no projeto ----------------------------------------------------------

local function read_limited(path)
  return security().read_limited(path, 512 * 1024)
end

---@param path string
---@param index integer|nil requisição dentro de .http com várias
---@return table|nil req, string[] errors
function M.read_request_file(path, index)
  local content, err = read_limited(path)
  if not content then
    return nil, { err }
  end
  if path:match('%.bru$') then
    local req, errors = M.parse_bru(content)
    if req then
      req.source = path
    end
    return req, errors
  end
  local parsed = M.parse_http(content,
    { base_dir = vim.fn.fnamemodify(path, ':h') })
  local req = parsed.requests[index or 1]
  if req then
    req.source = path
    req.index = index or 1
  end
  return req, parsed.errors
end

--- Descobre coleção: .bru/.http/.rest em pastas (versionável),
--- environments/*.bru como ambientes. Limites declarados.
---@param root string
---@return table { root, name, requests, environments, errors }
function M.discover_collection(root)
  root = vim.fn.fnamemodify(root or vim.fn.getcwd(), ':p'):gsub('/+$', '')
  local collection = { root = root, name = vim.fn.fnamemodify(root, ':t'),
    requests = {}, environments = {}, errors = {} }
  local marker = read_limited(root .. '/bruno.json')
  if marker then
    local ok, data = pcall(vim.json.decode, marker)
    if ok and type(data) == 'table' and type(data.name) == 'string' then
      collection.name = data.name
    end
  end
  local files, truncated = {}, false
  local function walk(dir, depth)
    if depth > 6 or truncated then
      return
    end
    local handle = vim.uv.fs_scandir(dir)
    if not handle then
      return
    end
    local entries = {}
    while true do
      local name, kind = vim.uv.fs_scandir_next(handle)
      if not name then
        break
      end
      entries[#entries + 1] = { name = name, kind = kind }
    end
    table.sort(entries, function(a, b) return a.name < b.name end)
    for _, entry in ipairs(entries) do
      if entry.name ~= '.git' and entry.name ~= 'node_modules'
          and entry.name:sub(1, 1) ~= '.' then
        local path = dir .. '/' .. entry.name
        local stat = vim.uv.fs_stat(path)
        local kind = entry.kind or (stat and stat.type)
        if kind == 'directory' then
          walk(path, depth + 1)
        elseif kind == 'file' and (entry.name:match('%.bru$')
            or entry.name:match('%.http$')
            or entry.name:match('%.rest$')) then
          files[#files + 1] = path
          if #files >= 1000 then
            truncated = true
            return
          end
        end
      end
    end
  end
  walk(root, 0)
  if truncated then
    collection.errors[#collection.errors + 1] =
      'coleção cortada em 1000 arquivos'
  end
  for _, path in ipairs(files) do
    local rel = path:sub(#root + 2)
    local folder = vim.fn.fnamemodify(rel, ':h')
    folder = folder == '.' and '' or folder
    local is_env = path:match('%.bru$')
      and (folder == 'environments' or folder == 'env'
        or folder:match('/environments$') or folder:match('/env$'))
    if is_env then
      collection.environments[#collection.environments + 1] = {
        name = vim.fn.fnamemodify(path, ':t:r'), path = path }
    elseif path:match('%.bru$') then
      local req, errors = M.read_request_file(path)
      vim.list_extend(collection.errors, errors)
      if req then
        collection.requests[#collection.requests + 1] = {
          path = path, rel = rel, folder = folder, name = req.name,
          method = req.method, seq = req.seq, index = 1 }
      end
    else
      local content = read_limited(path)
      if content then
        local parsed = M.parse_http(content,
          { base_dir = vim.fn.fnamemodify(path, ':h') })
        for idx, req in ipairs(parsed.requests) do
          collection.requests[#collection.requests + 1] = {
            path = path, rel = rel, folder = folder, name = req.name,
            method = req.method, index = idx }
        end
      end
    end
  end
  table.sort(collection.requests, function(a, b)
    if a.folder ~= b.folder then
      return a.folder < b.folder
    end
    if (a.seq or 999) ~= (b.seq or 999) then
      return (a.seq or 999) < (b.seq or 999)
    end
    return a.name < b.name
  end)
  table.sort(collection.environments, function(a, b)
    return a.name < b.name
  end)
  return collection
end

---@param name string
---@return string nome de arquivo seguro
function M.sanitize_filename(name)
  local clean = tostring(name):gsub('[^%w _%.%-]', '-')
    :gsub('%s+', '-'):gsub('%-+', '-'):gsub('^%-+', ''):gsub('%-+$', '')
  return clean ~= '' and clean or 'requisicao'
end

--- Escreve requisições como coleção .bru (+ bruno.json se faltar).
--- Não sobrescreve sem opts.overwrite.
---@param dir string
---@param requests table[]
---@param opts table|nil { name, overwrite }
---@return string[] escritos, string[] errors
function M.write_collection(dir, requests, opts)
  opts = opts or {}
  vim.fn.mkdir(dir, 'p')
  local written, errors = {}, {}
  local marker = dir .. '/bruno.json'
  if vim.uv.fs_stat(marker) == nil then
    local content = pretty_json({ version = '1',
      name = opts.name or vim.fn.fnamemodify(dir, ':t'),
      type = 'collection' }) .. '\n'
    local f = io.open(marker, 'w')
    if f then
      f:write(content)
      f:close()
      written[#written + 1] = marker
    else
      errors[#errors + 1] = 'não consegui gravar ' .. marker
    end
  end
  local used = {}
  for _, req in ipairs(requests) do
    local base = M.sanitize_filename(req.name)
    local filename, suffix = base .. '.bru', 2
    while used[filename] do
      filename = base .. '-' .. suffix .. '.bru'
      suffix = suffix + 1
    end
    used[filename] = true
    local path = dir .. '/' .. filename
    if vim.uv.fs_stat(path) and not opts.overwrite then
      errors[#errors + 1] = 'já existe, mantido: ' .. filename
    else
      local f = io.open(path, 'w')
      if f then
        f:write(M.to_bru(req))
        f:close()
        written[#written + 1] = path
      else
        errors[#errors + 1] = 'não consegui gravar ' .. path
      end
    end
  end
  return written, errors
end

-- Histórico sem segredo -------------------------------------------------------

---@return string
function M.history_path()
  return state.history_path
    or (vim.fn.stdpath('state') .. '/grandoj-http-history.json')
end

---@return table[] mais recente primeiro
function M.history()
  local content = security().read_limited(M.history_path(), 256 * 1024)
  if not content then
    return {}
  end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' then
    return {}
  end
  local out = {}
  for i = #data, 1, -1 do
    out[#out + 1] = data[i]
  end
  return out
end

local function record_history(entry)
  local entries = {}
  local content = security().read_limited(M.history_path(), 256 * 1024)
  if content then
    local ok, data = pcall(vim.json.decode, content)
    if ok and type(data) == 'table' then
      entries = data
    end
  end
  entries[#entries + 1] = entry
  while #entries > MAX_HISTORY do
    table.remove(entries, 1)
  end
  local ok, encoded = pcall(vim.json.encode, entries)
  if ok then
    security().write_private(M.history_path(), encoded)
  end
end

---@return boolean
function M.clear_history()
  return vim.uv.fs_unlink(M.history_path()) ~= nil
end

-- Envio via curl --------------------------------------------------------------

local function cfg_escape(value)
  return '"' .. tostring(value):gsub('\\', '\\\\'):gsub('"', '\\"')
    :gsub('\n', '\\n'):gsub('\r', '\\r') .. '"'
end

local function prepare(req, opts)
  if not M.available() then
    return nil, 'curl ausente no PATH: instale o curl '
      .. '(nada foi baixado)'
  end
  local resolved, err = M.resolve(req, opts.vars)
  if not resolved then
    return nil, err
  end
  if not METHODS[resolved.method] then
    return nil, 'método não suportado: ' .. resolved.method
  end
  local url_err = M.validate_url(resolved.url)
  if url_err then
    return nil, url_err
  end
  for _, header in ipairs(resolved.headers) do
    if header.name:find('[^%w-]') or header.value:find('[\r\n]') then
      return nil, 'header inválido: ' .. header.name
    end
  end
  if M.needs_confirmation(resolved)
      and opts.confirmed ~= true and opts.confirm ~= true then
    local msg = ('Método de escrita fora de localhost:\n%s\n\nEnviar?')
      :format(M.display_request(resolved))
    local allowed
    if type(opts.confirm) == 'function' then
      allowed = opts.confirm(msg) == true
    else
      allowed = vim.fn.confirm(msg, '&Enviar\n&Cancelar', 2) == 1
    end
    if not allowed then
      return nil, 'cancelado: escrita fora de localhost sem confirmação'
    end
  end
  return resolved, nil
end

local function build_curl(resolved, opts)
  local cfg_file, head_file, body_file =
    vim.fn.tempname(), vim.fn.tempname(), vim.fn.tempname()
  local send_url = resolved.url
  local send_auth = resolved.auth or {}
  if send_auth.type == 'apikey' and send_auth.placement == 'query'
      and send_auth.value and send_auth.value ~= '' then
    send_url = send_url
      .. (send_url:find('?', 1, true) and '&' or '?')
      .. M.url_encode(send_auth.header or 'api_key') .. '='
      .. M.url_encode(send_auth.value)
  end
  local lines = { 'silent', 'show-error',
    'url = ' .. cfg_escape(send_url) }
  local headers = vim.deepcopy(resolved.headers)
  local auth = resolved.auth or {}
  if auth.type == 'bearer' and auth.token and auth.token ~= ''
      and not M.header_get(resolved, 'Authorization') then
    headers[#headers + 1] = { name = 'Authorization',
      value = 'Bearer ' .. auth.token }
  elseif auth.type == 'apikey' and auth.placement ~= 'query'
      and auth.value and auth.value ~= '' then
    headers[#headers + 1] = { name = auth.header or 'X-API-Key',
      value = auth.value }
  end
  for _, header in ipairs(headers) do
    lines[#lines + 1] = 'header = '
      .. cfg_escape(header.name .. ': ' .. header.value)
  end
  if auth.type == 'basic' then
    lines[#lines + 1] = 'user = ' .. cfg_escape(
      (auth.username or '') .. ':' .. (auth.password or ''))
  end
  for _, field in ipairs(resolved.form or {}) do
    lines[#lines + 1] = 'form = '
      .. cfg_escape(field.name .. '=' .. field.value)
  end
  local has_body = resolved.body and resolved.body ~= ''
  local ok = security().write_private(cfg_file,
      table.concat(lines, '\n') .. '\n')
    and security().write_private(head_file, '')
    and security().write_private(body_file, '')
  local data_file = nil
  if has_body then
    data_file = vim.fn.tempname()
    ok = ok and security().write_private(data_file, resolved.body)
  end
  if not ok then
    for _, file in ipairs({ cfg_file, head_file, body_file, data_file }) do
      if file then
        vim.uv.fs_unlink(file)
      end
    end
    return nil, 'não consegui preparar o envio (arquivo temporário)'
  end
  local timeout_s = math.max(1,
    math.floor((opts.timeout_ms or 30000) / 1000))
  local argv = { 'curl', '-K', cfg_file, '-D', head_file,
    '-o', body_file, '-w', '%{http_code} %{time_total} %{size_download}',
    '--max-time', tostring(timeout_s), '--connect-timeout', '10',
    '-X', resolved.method }
  if opts.follow or resolved.follow then
    argv[#argv + 1] = '-L'
    argv[#argv + 1] = '--max-redirs'
    argv[#argv + 1] = '10'
  end
  if data_file then
    argv[#argv + 1] = '--data-binary'
    argv[#argv + 1] = '@' .. data_file
  end
  return { argv = argv, cfg_file = cfg_file, head_file = head_file,
    body_file = body_file, data_file = data_file,
    timeout_ms = opts.timeout_ms or 30000 }
end

local curl_errors = { [6] = 'host não resolvido (DNS)',
  [7] = 'não conectou ao servidor', [28] = 'tempo esgotado',
  [47] = 'redirecionamentos demais', [60] = 'certificado TLS inválido' }

local function finish(resolved, built, result, started, opts)
  local head, body = '', ''
  local head_handle = io.open(built.head_file, 'r')
  if head_handle then
    head = head_handle:read('*a') or ''
    head_handle:close()
  end
  local stat = vim.uv.fs_stat(built.body_file)
  local size = stat and stat.size or 0
  local body_handle = io.open(built.body_file, 'rb')
  if body_handle then
    body = body_handle:read(MAX_BODY_BYTES + 1) or ''
    body_handle:close()
  end
  for _, file in ipairs({ built.cfg_file, built.head_file,
      built.body_file, built.data_file }) do
    if file then
      vim.uv.fs_unlink(file)
    end
  end
  local status, status_text, headers = nil, '', {}
  for block in (head .. '\r\n\r\n'):gmatch('(.-)\r\n\r\n') do
    local code, text = block:match('^HTTP/[%d.]+ (%d+)%s*(.-)%s*\r?\n')
    if not code then
      code, text = block:match('^HTTP/[%d.]+ (%d+)%s*(.-)%s*$')
    end
    if code then
      status, status_text, headers = tonumber(code), text or '', {}
      for line in block:gmatch('[^\r\n]+') do
        local name, value = line:match('^([%w-]+)%s*:%s*(.-)%s*$')
        if name then
          headers[#headers + 1] = { name = name, value = value }
        end
      end
    end
  end
  local stdout = result and result.stdout or ''
  local write_status, time_total, size_download =
    stdout:match('^(%d+) ([%d.]+) (%d+)')
  status = status or tonumber(write_status)
  if status == 0 then
    status = nil
  end
  if not result or (result.code ~= 0 and not status) then
    local code = result and result.code or -1
    local detail = curl_errors[code]
      or ('curl falhou (código %d)'):format(code)
    local stderr = result and vim.trim(result.stderr or '') or ''
    if stderr ~= '' then
      detail = detail .. ': ' .. M.mask_text(stderr, resolved._vars)
        :sub(1, 200)
    end
    return nil, detail .. ' — ' .. M.mask_text(resolved.url,
      resolved._vars)
  end
  local duration = time_total and math.floor(tonumber(time_total) * 1000)
    or math.floor((vim.uv.hrtime() - started) / 1000000)
  local response = {
    status = status, status_text = status_text, headers = headers,
    body = body:sub(1, MAX_BODY_BYTES),
    body_truncated = size > MAX_BODY_BYTES,
    duration_ms = duration,
    size_bytes = tonumber(size_download) or size,
    method = resolved.method,
    url = M.mask_text(resolved.url, resolved._vars),
    request_display = M.display_request(resolved),
  }
  response.body_display = M.mask_text(response.body, resolved._vars)
  state.last_response = response
  if opts.record ~= false then
    record_history({
      time = os.date('%Y-%m-%dT%H:%M:%S'),
      method = resolved.method, url = response.url,
      status = status, duration_ms = duration,
      size_bytes = response.size_bytes,
    })
  end
  return response, nil
end

--- Envia (síncrono). Escrita fora de localhost confirma antes.
---@param req table
---@param opts table|nil { vars, confirmed, confirm, timeout_ms, follow, record }
---@return table|nil response, string|nil err
function M.send(req, opts)
  opts = opts or {}
  local resolved, err = prepare(req, opts)
  if not resolved then
    return nil, err
  end
  local built, build_err = build_curl(resolved, opts)
  if not built then
    return nil, build_err
  end
  local started = vim.uv.hrtime()
  local result = vim.system(built.argv, { text = true })
    :wait(built.timeout_ms + 5000)
  return finish(resolved, built, result, started, opts)
end

--- Envia sem travar a interface; callback(response, err).
---@param req table
---@param opts table|nil
---@param callback fun(response: table|nil, err: string|nil)
function M.send_async(req, opts, callback)
  opts = opts or {}
  local resolved, err = prepare(req, opts)
  if not resolved then
    callback(nil, err)
    return
  end
  local built, build_err = build_curl(resolved, opts)
  if not built then
    callback(nil, build_err)
    return
  end
  local started = vim.uv.hrtime()
  vim.system(built.argv, { text = true }, function(result)
    vim.schedule(function()
      callback(finish(resolved, built, result, started, opts))
    end)
  end)
end

---@return table|nil
function M.last_response()
  return state.last_response
end

-- Resposta em buffer ------------------------------------------------------------

---@param response table
---@return string[]
function M.format_response(response)
  local lines = {
    ('%s %s'):format(response.method, response.url),
    ('HTTP %s %s · %d ms · %d bytes'):format(
      tostring(response.status), response.status_text or '',
      response.duration_ms or 0, response.size_bytes or 0),
    '',
    '— Headers —',
  }
  for _, header in ipairs(response.headers or {}) do
    local value = is_secret_header(header.name) and '•••'
      or security().display(header.value)
    lines[#lines + 1] = header.name .. ': ' .. value
  end
  lines[#lines + 1] = ''
  lines[#lines + 1] = '— Corpo —'
  local body = response.body_display or response.body or ''
  local ok, decoded = pcall(vim.json.decode, body)
  if ok and type(decoded) == 'table' then
    body = pretty_json(decoded)
  end
  local body_lines = vim.split(body, '\n', { plain = true })
  local cap = 500
  for idx = 1, math.min(#body_lines, cap) do
    lines[#lines + 1] = body_lines[idx]
  end
  if #body_lines > cap then
    lines[#lines + 1] = ('… (%d linhas omitidas)')
      :format(#body_lines - cap)
  end
  if response.body_truncated then
    lines[#lines + 1] = '… corpo cortado em 2 MiB na exibição'
  end
  return security().lines(lines)
end

---@param response table
---@return integer buf, integer win
function M.show_response(response)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'grandoj-http-response'
  pcall(vim.api.nvim_buf_set_name, buf, 'grandoj://http-resposta')
  local lines = M.format_response(response)
  table.insert(lines, 3, 'q fecha')
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.keymap.set('n', 'q', function()
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
  end, { buffer = buf, silent = true, desc = 'GrandoJ: fechar' })
  vim.cmd('botright vertical 72split')
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = 'no'
  vim.wo[win].wrap = false
  vim.wo[win].winhighlight =
    'Normal:GrandoJPanel,NormalNC:GrandoJPanel,EndOfBuffer:GrandoJPanel'
  return buf, win
end

--- Requisição do buffer atual (.http na posição do cursor, ou .bru).
---@param buf integer|nil
---@return table|nil req, string[] errors
function M.request_at_cursor(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype ~= ''
      or not name:match('%.http$') and not name:match('%.rest$')
        and not name:match('%.bru$') then
    return nil, { 'abra um arquivo .http, .rest ou .bru para '
      .. 'enviar (o painel não é uma requisição)' }
  end
  local text = table.concat(
    vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
  if name:match('%.bru$') then
    local req, errors = M.parse_bru(text)
    if req then
      req.source = name
    end
    return req, errors
  end
  local parsed = M.parse_http(text,
    { base_dir = name ~= '' and vim.fn.fnamemodify(name, ':h') or nil })
  local cursor = vim.api.nvim_win_get_cursor(0)[1]
  local chosen = parsed.requests[1]
  for _, req in ipairs(parsed.requests) do
    if (req._line_start or 1) <= cursor then
      chosen = req
    end
  end
  if chosen then
    chosen.source = name
  end
  return chosen, parsed.errors
end

---@param opts table|nil
---@return table|nil response, string|nil err
function M.send_buffer(opts)
  opts = opts or {}
  local req, errors = M.request_at_cursor()
  if not req then
    local err = errors[1] or 'nenhuma requisição neste buffer'
    notify(err, vim.log.levels.ERROR)
    return nil, err
  end
  local response, err = M.send(req, opts)
  if not response then
    notify(err, vim.log.levels.ERROR)
    return nil, err
  end
  M.show_response(response)
  return response, nil
end

-- Comandos e ações --------------------------------------------------------------

---@return table[]
function M.actions()
  return {
    { id = 'grandoj.http.panel', optional = true,
      description = 'API: painel lateral de coleções e requisições',
      callback = function()
        return require('grandoj.ui.http_panel').toggle()
      end },
    { id = 'grandoj.http.send', optional = true,
      description = 'API: enviar requisição do buffer (.http/.bru)',
      callback = function() return M.send_buffer() end },
    { id = 'grandoj.http.history', optional = true,
      description = 'API: histórico de envios (sem segredo)',
      callback = function() return M.show_history() end },
    { id = 'grandoj.http.export_curl', optional = true,
      description = 'API: exportar requisição como curl (mascarado)',
      callback = function() return M.export_curl_buffer() end },
    { id = 'grandoj.http.import_curl', optional = true,
      description = 'API: importar comando curl do registro',
      callback = function() return M.import_curl_register() end },
  }
end

function M.show_history()
  local lines = { 'Histórico HTTP (sem headers, corpo nem segredo)',
    'q fecha · c limpa', '' }
  local entries = M.history()
  if #entries == 0 then
    lines[#lines + 1] = '  nenhum envio ainda'
  end
  for _, entry in ipairs(entries) do
    lines[#lines + 1] = ('  %s %s %s → %s · %d ms · %d bytes'):format(
      entry.time or '', entry.method or '', entry.url or '',
      tostring(entry.status), entry.duration_ms or 0,
      entry.size_bytes or 0)
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'grandoj-http-history'
  pcall(vim.api.nvim_buf_set_name, buf, 'grandoj://http-historico')
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, security().lines(lines))
  vim.bo[buf].modifiable = false
  vim.keymap.set('n', 'q', function()
    vim.api.nvim_buf_delete(buf, { force = true })
  end, { buffer = buf, silent = true })
  vim.keymap.set('n', 'c', function()
    if vim.fn.confirm('Limpar histórico HTTP?', '&Limpar\n&Cancelar',
        2) == 1 then
      M.clear_history()
      notify('histórico HTTP limpo')
      vim.api.nvim_buf_delete(buf, { force = true })
    end
  end, { buffer = buf, silent = true })
  vim.cmd('botright vertical 72split')
  vim.api.nvim_win_set_buf(vim.api.nvim_get_current_win(), buf)
  return buf
end

function M.export_curl_buffer()
  local req, errors = M.request_at_cursor()
  if not req then
    notify(errors[1] or 'nenhuma requisição neste buffer',
      vim.log.levels.ERROR)
    return nil
  end
  local command = M.to_curl(req)
  vim.fn.setreg('"', command)
  notify('curl mascarado copiado para o registro:\n' .. command)
  return command
end

---@param text string|nil nil usa o registro sem nome
---@return table|nil req, string[] errors
function M.import_curl_register(text)
  text = text or vim.fn.getreg('"')
  local req, errors = M.parse_curl(text)
  if not req then
    notify(errors[1] or 'curl inválido', vim.log.levels.ERROR)
    return nil, errors
  end
  state.last_imported = req
  local buf = vim.api.nvim_create_buf(true, false)
  vim.bo[buf].filetype = 'bru'
  pcall(vim.api.nvim_buf_set_name, buf,
    M.sanitize_filename(req.name) .. '.bru')
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    vim.split(M.to_bru(req), '\n', { plain = true }))
  vim.api.nvim_set_current_buf(buf)
  for _, warning in ipairs(errors) do
    notify(warning, vim.log.levels.WARN)
  end
  notify('curl importado como .bru (salve onde quiser; '
    .. 'segredo vira {{variável}} antes de versionar)')
  return req, errors
end

local function create_commands()
  vim.api.nvim_create_user_command('GrandoJHttp', function(cmd)
    local sub = cmd.fargs[1] or 'panel'
    if sub == 'panel' then
      require('grandoj.ui.http_panel').toggle(cmd.fargs[2])
    elseif sub == 'send' then
      M.send_buffer()
    elseif sub == 'history' then
      M.show_history()
    elseif sub == 'export-curl' then
      M.export_curl_buffer()
    elseif sub == 'import-curl' then
      local text = table.concat(vim.list_slice(cmd.fargs, 2), ' ')
      M.import_curl_register(text ~= '' and text or nil)
    elseif sub == 'health' then
      notify(table.concat(M.health_lines(), '\n'))
    else
      notify('Uso: :GrandoJHttp [panel [pasta]|send|history|'
        .. 'import-curl|export-curl|health]', vim.log.levels.ERROR)
    end
  end, {
    nargs = '*',
    complete = function()
      return { 'panel', 'send', 'history', 'import-curl',
        'export-curl', 'health' }
    end,
    desc = 'Cliente HTTP do GrandoJ (coleções .bru/.http, curl)',
  })
  vim.api.nvim_create_user_command('GrandoJHttpPanel', function(cmd)
    require('grandoj.ui.http_panel').toggle(
      cmd.args ~= '' and cmd.args or nil)
  end, { nargs = '?', complete = 'dir',
    desc = 'Painel lateral de API (coleções, ambientes, resposta)' })
  vim.api.nvim_create_user_command('GrandoJHttpSend', function()
    M.send_buffer()
  end, { desc = 'Enviar requisição .http/.bru do buffer' })
  vim.api.nvim_create_user_command('GrandoJHttpHistory', function()
    M.show_history()
  end, { desc = 'Histórico HTTP sem segredo' })
end

---@param config table|nil { history_path?: string }
function M.setup(config)
  state.config = config
  if config and config.history_path then
    state.history_path = config.history_path
  end
  create_commands()
  local ok, actions = pcall(require, 'grandoj.core.actions')
  if ok then
    for _, action in ipairs(M.actions()) do
      local registered, err = actions.register(action)
      if not registered and not tostring(err):match('já registrada') then
        error(err)
      end
    end
  end
  return M
end

function M.teardown()
  state.last_response = nil
  for _, cmd in ipairs({ 'GrandoJHttp', 'GrandoJHttpPanel',
      'GrandoJHttpSend', 'GrandoJHttpHistory' }) do
    pcall(vim.api.nvim_del_user_command, cmd)
  end
end

return M
