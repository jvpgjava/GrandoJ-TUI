--- Banco de dados do GrandoJ: PostgreSQL, MySQL e SQLite pelo
--- cliente de linha de comando que já estiver no PATH (psql,
--- mysql, sqlite3). Nada é baixado nem instalado; cliente ausente
--- é declarado no painel e no :GrandoJHealth, nunca fingido.
---
--- Regras: comando sempre em lista de argumentos (nunca shell);
--- conexões são dados do usuário em arquivo privado 0600 no
--- stdpath('state'), nunca lidas do projeto; senha NUNCA é salva
--- (só o nome da variável de ambiente, ou prompt mascarado na
--- hora, entregue ao cliente por arquivo temporário privado e
--- apagado ao fim); escrita (insert/update/delete/drop/alter/
--- truncate e qualquer comando não reconhecido como leitura)
--- exige confirmação explícita; comandos de cliente (.shell do
--- sqlite3, \! do psql/mysql) são recusados e o sqlite3 roda em
--- -safe, que bloqueia dot-commands e load_extension.
local M = {}

local MAX_ROWS = 1000
local MAX_CELL = 200

local drivers = {
  postgres = { cli = 'psql', label = 'PostgreSQL', port = 5432,
    hint = 'instale o cliente psql (pacote postgresql-client)' },
  mysql = { cli = 'mysql', label = 'MySQL', port = 3306,
    hint = 'instale o cliente mysql (pacote mysql-client/mariadb-client)' },
  sqlite = { cli = 'sqlite3', label = 'SQLite', port = nil,
    hint = 'instale o sqlite3' },
}
local driver_alias = { pg = 'postgres', postgresql = 'postgres',
  sqlite3 = 'sqlite', mariadb = 'mysql' }

local state = {
  config = nil,
  connections_path = nil, -- sobrescrevível no setup (testes/portátil)
  last_result = nil,
  panel_buf = nil,
  panel_win = nil,
  line_connection = {},
}

local function security()
  return require('grandoj.security')
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'GrandoJ' })
end

---@param driver string|nil
---@return string|nil nome canônico
function M.driver_name(driver)
  if type(driver) ~= 'string' then
    return nil
  end
  local name = driver:lower()
  if drivers[name] then
    return name
  end
  return driver_alias[name]
end

--- Clientes detectados no PATH, sem download.
---@return table<string, {cli: string, label: string, found: boolean, hint: string}>
function M.available()
  local out = {}
  for name, info in pairs(drivers) do
    out[name] = { cli = info.cli, label = info.label,
      found = vim.fn.executable(info.cli) == 1, hint = info.hint }
  end
  return out
end

---@return string[]
function M.health_lines()
  local lines = { 'banco de dados (cliente do PATH, sem download):' }
  local found = M.available()
  for _, name in ipairs({ 'postgres', 'mysql', 'sqlite' }) do
    local info = found[name]
    lines[#lines + 1] = info.found
      and ('  %s: %s encontrado'):format(info.label, info.cli)
      or ('  %s: %s ausente — %s'):format(info.label, info.cli, info.hint)
  end
  lines[#lines + 1] = '  escrita no banco pede confirmação; senha nunca é salva'
  return lines
end

-- Conexões salvas (dados privados, sem senha) -------------------------------

---@return string
function M.connections_path()
  return state.connections_path
    or (vim.fn.stdpath('state') .. '/grandoj-db-connections.json')
end

local function clean_text(value, max)
  return type(value) == 'string' and value ~= '' and #value <= (max or 255)
    and not value:find('%c') and value or nil
end

--- Valida e normaliza uma conexão. Campo de senha é recusado:
--- senha salva em texto não existe neste módulo.
---@param conn table
---@return table|nil normalizada, string|nil err
function M.validate_connection(conn)
  if type(conn) ~= 'table' then
    return nil, 'conexão deve ser uma tabela'
  end
  if conn.password ~= nil or conn.senha ~= nil then
    return nil, 'senha não é salva: use password_env (nome da variável) '
      .. 'ou o prompt mascarado na hora de conectar'
  end
  local name = clean_text(conn.name, 64)
  if not name or not name:match('^[%w][%w _%.%-]*$') then
    return nil, 'nome de conexão inválido: ' .. vim.inspect(conn.name)
  end
  local driver = M.driver_name(conn.driver)
  if not driver then
    return nil, 'driver inválido (postgres, mysql ou sqlite): '
      .. vim.inspect(conn.driver)
  end
  local out = { name = name, driver = driver }
  if conn.password_env ~= nil and conn.password_env ~= '' then
    if type(conn.password_env) ~= 'string'
        or not conn.password_env:match('^[A-Z_][A-Z0-9_]*$') then
      return nil, 'password_env deve ser o NOME da variável (ex.: DB_PASSWORD)'
    end
    out.password_env = conn.password_env
  end
  if driver == 'sqlite' then
    local path = clean_text(conn.path, 1024)
    if not path then
      return nil, 'SQLite precisa do caminho do arquivo (path)'
    end
    out.path = path
    return out, nil
  end
  out.host = clean_text(conn.host, 255) or 'localhost'
  local port = tonumber(conn.port) or drivers[driver].port
  if port % 1 ~= 0 or port < 1 or port > 65535 then
    return nil, 'porta inválida: ' .. vim.inspect(conn.port)
  end
  out.port = port
  out.database = clean_text(conn.database, 255)
  out.user = clean_text(conn.user, 255)
  if not out.database then
    return nil, drivers[driver].label .. ' precisa do banco (database)'
  end
  if not out.user then
    return nil, drivers[driver].label .. ' precisa do usuário (user)'
  end
  if conn.sslmode ~= nil and conn.sslmode ~= '' then
    local modes = { disable = true, prefer = true, require = true,
      ['verify-ca'] = true, ['verify-full'] = true }
    if driver ~= 'postgres' or not modes[conn.sslmode] then
      return nil, 'sslmode só vale para PostgreSQL: disable|prefer|require|verify-ca|verify-full'
    end
    out.sslmode = conn.sslmode
  end
  return out, nil
end

local function read_store()
  local content = security().read_limited(M.connections_path(), 256 * 1024)
  if not content then
    return { version = 1, connections = {} }
  end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' or type(data.connections) ~= 'table' then
    return { version = 1, connections = {} }
  end
  local store = { version = 1, active = data.active, connections = {} }
  for _, conn in ipairs(data.connections) do
    local valid = M.validate_connection(conn)
    if valid then
      store.connections[#store.connections + 1] = valid
    end
  end
  table.sort(store.connections, function(a, b) return a.name < b.name end)
  return store
end

local function write_store(store)
  local ok, encoded = pcall(vim.json.encode, store)
  if not ok then
    return false, 'não consegui codificar as conexões'
  end
  if not security().write_private(M.connections_path(), encoded) then
    return false, 'não consegui gravar ' .. M.connections_path()
  end
  return true, nil
end

---@return table[] conexões salvas (sem senha, por construção)
function M.list_connections()
  return read_store().connections
end

---@param name string
---@return table|nil
function M.get_connection(name)
  for _, conn in ipairs(read_store().connections) do
    if conn.name == name then
      return conn
    end
  end
  return nil
end

---@param conn table
---@return boolean ok, string|nil err
function M.save_connection(conn)
  local valid, err = M.validate_connection(conn)
  if not valid then
    return false, err
  end
  local store = read_store()
  local replaced = false
  for i, existing in ipairs(store.connections) do
    if existing.name == valid.name then
      store.connections[i] = valid
      replaced = true
    end
  end
  if not replaced then
    store.connections[#store.connections + 1] = valid
  end
  table.sort(store.connections, function(a, b) return a.name < b.name end)
  return write_store(store)
end

---@param name string
---@return boolean ok, string|nil err
function M.remove_connection(name)
  local store = read_store()
  local before = #store.connections
  store.connections = vim.tbl_filter(function(conn)
    return conn.name ~= name
  end, store.connections)
  if #store.connections == before then
    return false, 'conexão não encontrada: ' .. tostring(name)
  end
  if store.active == name then
    store.active = nil
  end
  return write_store(store)
end

---@return table|nil conexão ativa
function M.active()
  local store = read_store()
  if store.active then
    for _, conn in ipairs(store.connections) do
      if conn.name == store.active then
        return conn
      end
    end
  end
  return store.connections[1]
end

---@param name string
---@return table|nil conn, string|nil err
function M.set_active(name)
  local store = read_store()
  for _, conn in ipairs(store.connections) do
    if conn.name == name then
      store.active = name
      local ok, err = write_store(store)
      if not ok then
        return nil, err
      end
      return conn, nil
    end
  end
  return nil, 'conexão não encontrada: ' .. tostring(name)
end

---@param conn table
---@return string resumo exibível, sem segredo
function M.describe(conn)
  local label = drivers[conn.driver].label
  local where
  if conn.driver == 'sqlite' then
    where = conn.path
  else
    where = ('%s@%s:%d/%s'):format(conn.user, conn.host, conn.port,
      conn.database)
  end
  local secret = conn.driver == 'sqlite' and ''
    or (conn.password_env and (' · senha de $' .. conn.password_env)
      or ' · senha por prompt mascarado')
  return ('%s (%s) %s%s'):format(conn.name, label, where, secret)
end

local function resolve(conn)
  if conn == nil then
    local active = M.active()
    if not active then
      return nil, 'nenhuma conexão salva: use :GrandoJDBAdd'
    end
    return active, nil
  end
  if type(conn) == 'string' then
    local found = M.get_connection(conn)
    if not found then
      return nil, 'conexão não encontrada: ' .. conn
    end
    return found, nil
  end
  return M.validate_connection(conn)
end

-- Classificação leitura/escrita ---------------------------------------------

local write_words = { INSERT = true, UPDATE = true, DELETE = true,
  ALTER = true, CREATE = true, REPLACE = true, MERGE = true,
  GRANT = true, REVOKE = true, COPY = true, CALL = true, DO = true,
  VACUUM = true, REINDEX = true, ANALYZE = true, REFRESH = true,
  COMMENT = true, ['LOAD'] = true }
local destructive_words = { DROP = true, TRUNCATE = true }
local read_first = { SELECT = true, WITH = true, EXPLAIN = true,
  SHOW = true, DESCRIBE = true, DESC = true, PRAGMA = true,
  VALUES = true, TABLE = true }

--- Remove strings/comentários para a palavra-chave dentro de um
--- literal não fingir (nem esconder) o tipo do comando.
local function strip_literals(sql)
  local out, i, n = {}, 1, #sql
  while i <= n do
    local c = sql:sub(i, i)
    local two = sql:sub(i, i + 1)
    if two == '--' then
      local nl = sql:find('\n', i, true)
      i = nl and nl or n + 1
      out[#out + 1] = ' '
    elseif two == '/*' then
      local close = sql:find('*/', i + 2, true)
      i = close and close + 2 or n + 1
      out[#out + 1] = ' '
    elseif c == "'" or c == '"' or c == '`' then
      i = i + 1
      while i <= n do
        if sql:sub(i, i) == c then
          if sql:sub(i + 1, i + 1) == c then
            i = i + 2
          else
            i = i + 1
            break
          end
        elseif c == "'" and sql:sub(i, i) == '\\' then
          i = i + 2
        else
          i = i + 1
        end
      end
      out[#out + 1] = ' ? '
    elseif two == '$$' then
      local close = sql:find('$$', i + 2, true)
      i = close and close + 2 or n + 1
      out[#out + 1] = ' ? '
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return table.concat(out)
end

---@param sql string
---@return 'read'|'write'|'destructive'|'unknown'
function M.classify(sql)
  if type(sql) ~= 'string' or vim.trim(sql) == '' then
    return 'unknown'
  end
  local clean = strip_literals(sql)
  local words = {}
  for word in clean:gmatch('[%a_][%w_]*') do
    words[#words + 1] = word:upper()
  end
  if #words == 0 then
    return 'unknown'
  end
  local kind = nil
  for _, word in ipairs(words) do
    if destructive_words[word] then
      return 'destructive'
    elseif write_words[word] then
      kind = 'write'
    end
  end
  if kind then
    return kind
  end
  if words[1] == 'SELECT' then
    for _, word in ipairs(words) do
      if word == 'INTO' then
        return 'write' -- SELECT ... INTO cria tabela
      end
    end
  end
  if words[1] == 'PRAGMA' and clean:find('=', 1, true) then
    return 'write'
  end
  if read_first[words[1]] then
    return 'read'
  end
  return 'unknown'
end

--- Comandos do cliente (dot/backslash) executariam shell ou
--- arquivo local: recusados em qualquer driver. Linha de literal
--- multilinha começando com . ou \ também cai aqui — limitação
--- declarada, a favor da segurança.
---@param sql string
---@return string|nil err
function M.client_command_error(sql)
  for line in (sql .. '\n'):gmatch('([^\n]*)\n') do
    local trimmed = vim.trim(line)
    if trimmed:sub(1, 1) == '.' or trimmed:sub(1, 1) == '\\' then
      return 'comando de cliente não permitido ('
        .. trimmed:sub(1, 12) .. '…): envie só SQL'
    end
    if trimmed:match('^;%s*\\') or trimmed:match('^;%s*%.') then
      return 'comando de cliente não permitido após ;: envie só SQL'
    end
  end
  if strip_literals(sql):lower():find('load_extension%s*%(') then
    return 'load_extension não permitido'
  end
  return nil
end

-- Execução ------------------------------------------------------------------

local function resolve_password(conn, opts)
  if conn.driver == 'sqlite' then
    return nil
  end
  if type(opts.password) == 'string' and opts.password ~= '' then
    return opts.password
  end
  if conn.password_env then
    local value = vim.env[conn.password_env]
    if type(value) == 'string' and value ~= '' then
      return value
    end
  end
  if opts.no_prompt then
    return nil
  end
  local provider = opts.password_provider
    or function(prompt) return vim.fn.inputsecret(prompt) end
  local value = provider(('Senha de %s (não será salva): '):format(conn.name))
  if type(value) == 'string' and value ~= '' then
    return value
  end
  return nil
end

local function pgpass_escape(value)
  return (value:gsub('\\', '\\\\'):gsub(':', '\\:'))
end

--- Monta argv/env do cliente. Senha vai em arquivo temporário
--- privado (pgpass/defaults), nunca em argv, env ou log.
---@return string[] argv, table env, string[] temp_files
local function build_command(conn, sql, kind, password)
  local env = vim.fn.environ()
  local temps = {}
  local argv
  if conn.driver == 'sqlite' then
    argv = { 'sqlite3', '-safe', '-batch', '-bail', '-json' }
    if kind == 'read' and conn.path ~= ':memory:'
        and not conn.path:match('^file:') then
      argv[#argv + 1] = '-readonly'
    end
    argv[#argv + 1] = '--'
    argv[#argv + 1] = conn.path
    local script = sql
    if kind ~= 'read' then
      script = sql:gsub(';%s*$', '')
        .. ';\nSELECT changes() AS __grandoj_changes;'
    end
    argv[#argv + 1] = script
  elseif conn.driver == 'postgres' then
    argv = { 'psql', '-X', '-w', '-q', '--csv',
      '-v', 'ON_ERROR_STOP=1',
      '-h', conn.host, '-p', tostring(conn.port),
      '-U', conn.user, '-d', conn.database }
    env.PGCONNECT_TIMEOUT = '5'
    if conn.sslmode then
      env.PGSSLMODE = conn.sslmode
    end
    env.PGPASSWORD = nil
    if password then
      local tmp = vim.fn.tempname()
      local line = table.concat({
        pgpass_escape(conn.host), tostring(conn.port),
        pgpass_escape(conn.database), pgpass_escape(conn.user),
        pgpass_escape(password) }, ':') .. '\n'
      if security().write_private(tmp, line) then
        env.PGPASSFILE = tmp
        temps[#temps + 1] = tmp
      end
    end
    argv[#argv + 1] = '-c'
    argv[#argv + 1] = sql
  else -- mysql
    argv = { 'mysql' }
    if password then
      local tmp = vim.fn.tempname()
      local content = '[client]\npassword="'
        .. password:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"\n'
      if security().write_private(tmp, content) then
        argv[#argv + 1] = '--defaults-extra-file=' .. tmp
        temps[#temps + 1] = tmp
      end
    end
    vim.list_extend(argv, { '--batch', '--connect-timeout=5',
      '-h', conn.host, '-P', tostring(conn.port),
      '-u', conn.user, '--database=' .. conn.database,
      '-e', sql })
    env.MYSQL_PWD = nil
  end
  return argv, env, temps
end

local function scrub(text, password)
  if password and password ~= '' and text then
    text = text:gsub(vim.pesc(password), '•••')
  end
  return text or ''
end

-- Parsers de saída ----------------------------------------------------------

local function json_column_order(raw)
  local columns = {}
  local first = raw:find('{', 1, true)
  if not first then
    return columns
  end
  local i, depth = first, 0
  while i <= #raw do
    local c = raw:sub(i, i)
    if c == '"' then
      local j = i + 1
      local parts = {}
      while j <= #raw do
        local ch = raw:sub(j, j)
        if ch == '\\' then
          parts[#parts + 1] = raw:sub(j, j + 1)
          j = j + 2
        elseif ch == '"' then
          break
        else
          parts[#parts + 1] = ch
          j = j + 1
        end
      end
      if depth == 1 and raw:sub(j + 1, j + 1) == ':' then
        local ok, key = pcall(vim.json.decode,
          '"' .. table.concat(parts) .. '"')
        columns[#columns + 1] = ok and key or table.concat(parts)
      end
      i = j + 1
    elseif c == '{' or c == '[' then
      depth = depth + 1
      i = i + 1
    elseif c == '}' or c == ']' then
      depth = depth - 1
      if depth == 0 then
        break
      end
      i = i + 1
    else
      i = i + 1
    end
  end
  return columns
end

local function split_json_arrays(raw)
  local chunks, i, n = {}, 1, #raw
  while i <= n do
    local start = raw:find('[', i, true)
    if not start then
      break
    end
    local depth, j, in_string = 0, start, false
    while j <= n do
      local c = raw:sub(j, j)
      if in_string then
        if c == '\\' then
          j = j + 1
        elseif c == '"' then
          in_string = false
        end
      elseif c == '"' then
        in_string = true
      elseif c == '[' or c == '{' then
        depth = depth + 1
      elseif c == ']' or c == '}' then
        depth = depth - 1
        if depth == 0 then
          break
        end
      end
      j = j + 1
    end
    chunks[#chunks + 1] = raw:sub(start, j)
    i = j + 1
  end
  return chunks
end

local function cell_value(value)
  if value == nil or value == vim.NIL then
    return nil
  end
  if type(value) == 'boolean' then
    return value and 'true' or 'false'
  end
  return tostring(value)
end

local function parse_sqlite(raw)
  local result = { columns = {}, rows = {}, message = nil }
  local chunks = split_json_arrays(raw)
  for _, chunk in ipairs(chunks) do
    local ok, data = pcall(vim.json.decode, chunk)
    if ok and type(data) == 'table' then
      local columns = json_column_order(chunk)
      if #columns == 1 and columns[1] == '__grandoj_changes'
          and data[1] then
        local changed = tonumber(data[1].__grandoj_changes) or 0
        result.message = ('comando executado (%d linha(s) afetada(s) '
          .. 'no último comando)'):format(changed)
      elseif #data > 0 or #result.columns == 0 then
        result.columns = columns
        result.rows = {}
        for _, record in ipairs(data) do
          local row = {}
          for idx, column in ipairs(columns) do
            row[idx] = cell_value(record[column])
          end
          result.rows[#result.rows + 1] = row
        end
      end
    end
  end
  return result
end

local function parse_csv(raw)
  local rows, row, field = {}, {}, {}
  local i, n, in_quotes = 1, #raw, false
  local function end_field()
    row[#row + 1] = table.concat(field)
    field = {}
  end
  local function end_row()
    end_field()
    rows[#rows + 1] = row
    row = {}
  end
  while i <= n do
    local c = raw:sub(i, i)
    if in_quotes then
      if c == '"' and raw:sub(i + 1, i + 1) == '"' then
        field[#field + 1] = '"'
        i = i + 2
      elseif c == '"' then
        in_quotes = false
        i = i + 1
      else
        field[#field + 1] = c
        i = i + 1
      end
    elseif c == '"' and #field == 0 then
      in_quotes = true
      i = i + 1
    elseif c == ',' then
      end_field()
      i = i + 1
    elseif c == '\n' then
      end_row()
      i = i + 1
    elseif c == '\r' then
      i = i + 1
    else
      field[#field + 1] = c
      i = i + 1
    end
  end
  if #field > 0 or #row > 0 then
    end_row()
  end
  local result = { columns = {}, rows = {} }
  if #rows == 0 then
    result.message = 'comando executado'
    return result
  end
  -- tag de comando do psql (INSERT 0 1) não é CSV de resultado
  if #rows == 1 and #rows[1] == 1
      and rows[1][1]:match('^%u+ %d+ ?%d*$') then
    result.message = 'comando executado: ' .. rows[1][1]
    return result
  end
  result.columns = rows[1]
  for idx = 2, #rows do
    local values = {}
    for col = 1, #result.columns do
      local value = rows[idx][col]
      values[col] = value ~= '' and value or nil
    end
    result.rows[#result.rows + 1] = values
  end
  return result
end

local mysql_escapes = { ['0'] = '\0', b = '\b', n = '\n', r = '\r',
  t = '\t', Z = '\26', ['\\'] = '\\' }
local function mysql_unescape(value)
  if value == 'NULL' then
    return nil
  end
  return (value:gsub('\\(.)', function(c)
    return mysql_escapes[c] or c
  end))
end

local function parse_mysql(raw)
  local result = { columns = {}, rows = {} }
  local lines = vim.split(raw:gsub('\r\n', '\n'), '\n', { plain = true })
  while #lines > 0 and lines[#lines] == '' do
    lines[#lines] = nil
  end
  if #lines == 0 then
    result.message = 'comando executado'
    return result
  end
  result.columns = vim.split(lines[1], '\t', { plain = true })
  for idx = 2, #lines do
    local fields = vim.split(lines[idx], '\t', { plain = true })
    local row = {}
    for col = 1, #result.columns do
      row[col] = fields[col] ~= nil and mysql_unescape(fields[col]) or nil
    end
    result.rows[#result.rows + 1] = row
  end
  return result
end

local parsers = { sqlite = parse_sqlite, postgres = parse_csv,
  mysql = parse_mysql }

local function confirm_write(conn, sql, kind, opts)
  if opts.confirmed == true or opts.confirm == true then
    return true
  end
  local label = kind == 'destructive' and 'DESTRUTIVO'
    or kind == 'unknown' and 'não reconhecido como leitura' or 'de escrita'
  local preview = security().display(vim.trim(sql)):sub(1, 240)
  local msg = ('Comando %s em %s:\n%s\n\nExecutar?')
    :format(label, M.describe(conn), preview)
  if type(opts.confirm) == 'function' then
    return opts.confirm(msg) == true
  end
  return vim.fn.confirm(msg, '&Executar\n&Cancelar', 2) == 1
end

--- Executa SQL na conexão (nome, tabela ou ativa). Leitura roda
--- direto; escrita/desconhecido pede confirmação (opts.confirmed
--- ou opts.confirm função/true pula o prompt).
---@param conn string|table|nil
---@param sql string
---@param opts table|nil { confirmed, confirm, password,
---  no_prompt, password_provider, timeout_ms }
---@return table|nil result { columns, rows, row_count, kind,
---  message, duration_ms, truncated, connection }
---@return string|nil err
function M.query(conn, sql, opts)
  opts = opts or {}
  local resolved, err = resolve(conn)
  if not resolved then
    return nil, err
  end
  if type(sql) ~= 'string' or vim.trim(sql) == '' then
    return nil, 'SQL vazio'
  end
  local client_err = M.client_command_error(sql)
  if client_err then
    return nil, client_err
  end
  local info = drivers[resolved.driver]
  if vim.fn.executable(info.cli) ~= 1 then
    return nil, ('%s ausente no PATH: %s (nada foi baixado)')
      :format(info.cli, info.hint)
  end
  local kind = M.classify(sql)
  if resolved.driver == 'sqlite' and kind == 'read'
      and resolved.path ~= ':memory:'
      and not resolved.path:match('^file:')
      and vim.uv.fs_stat(vim.fn.expand(resolved.path)) == nil then
    return nil, 'arquivo SQLite não existe: ' .. resolved.path
      .. ' (leitura não cria arquivo; escrita confirmada cria)'
  end
  if kind ~= 'read' and not confirm_write(resolved, sql, kind, opts) then
    return nil, 'cancelado: comando de escrita sem confirmação'
  end
  local password = resolve_password(resolved, opts)
  local argv, env, temps = build_command(resolved, sql, kind, password)
  local started = vim.uv.hrtime()
  local proc = vim.system(argv, { text = true, env = env })
  local timeout = opts.timeout_ms or 30000
  local result = proc:wait(timeout)
  for _, tmp in ipairs(temps) do
    vim.uv.fs_unlink(tmp)
  end
  local duration = math.floor((vim.uv.hrtime() - started) / 1000000)
  if not result then
    return nil, ('tempo esgotado (%d ms) falando com %s')
      :format(timeout, resolved.name)
  end
  local stdout = scrub(result.stdout, password)
  local stderr = scrub(result.stderr, password)
  if result.code ~= 0 then
    local detail = vim.trim(stderr ~= '' and stderr or stdout)
    detail = security().display(detail):sub(1, 500)
    return nil, ('%s falhou (código %d)%s'):format(info.cli, result.code,
      detail ~= '' and (': ' .. detail) or '')
  end
  local parsed = parsers[resolved.driver](stdout)
  parsed.kind = kind
  parsed.duration_ms = duration
  parsed.connection = resolved.name
  parsed.driver = resolved.driver
  parsed.row_count = #parsed.rows
  if #parsed.rows > MAX_ROWS then
    parsed.truncated = #parsed.rows - MAX_ROWS
    parsed.rows = vim.list_slice(parsed.rows, 1, MAX_ROWS)
  end
  if kind ~= 'read' and not parsed.message then
    parsed.message = 'comando executado'
  end
  if kind == 'read' and #parsed.columns == 0 and #parsed.rows == 0
      and not parsed.message then
    parsed.message = 'sem linhas (colunas não reportadas pelo cliente)'
  end
  state.last_result = parsed
  return parsed, nil
end

-- Schema --------------------------------------------------------------------

local schema_queries = {
  postgres = [[SELECT table_schema, table_name, column_name, data_type,
    is_nullable, ordinal_position FROM information_schema.columns
    WHERE table_schema NOT IN ('pg_catalog', 'information_schema')
    ORDER BY table_schema, table_name, ordinal_position]],
  mysql = [[SELECT table_schema, table_name, column_name, column_type,
    is_nullable, ordinal_position FROM information_schema.columns
    WHERE table_schema = DATABASE()
    ORDER BY table_name, ordinal_position]],
}

local function ident_quote(name)
  return '"' .. name:gsub('"', '""') .. '"'
end

--- Tabelas/views e colunas da conexão.
---@param conn string|table|nil
---@param opts table|nil repassado a query (senha/prompt)
---@return table|nil { tables = { { schema, name, type,
---  columns = { { name, type, nullable, pk } } } } }
---@return string|nil err
function M.schema(conn, opts)
  opts = opts or {}
  local resolved, err = resolve(conn)
  if not resolved then
    return nil, err
  end
  local tables = {}
  if resolved.driver == 'sqlite' then
    local listed, qerr = M.query(resolved,
      [[SELECT name, type FROM sqlite_master
        WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%'
        ORDER BY name]], opts)
    if not listed then
      return nil, qerr
    end
    for _, row in ipairs(listed.rows) do
      local entry = { schema = 'main', name = row[1], type = row[2],
        columns = {} }
      local cols, cerr = M.query(resolved,
        'PRAGMA table_info(' .. ident_quote(row[1]) .. ')', opts)
      if not cols then
        return nil, cerr
      end
      for _, col in ipairs(cols.rows) do
        entry.columns[#entry.columns + 1] = {
          name = col[2], type = col[3] ~= '' and col[3] or '—',
          nullable = col[4] == '0', pk = (tonumber(col[6]) or 0) > 0,
        }
      end
      tables[#tables + 1] = entry
    end
    return { connection = resolved.name, tables = tables }, nil
  end
  local listed, qerr = M.query(resolved,
    schema_queries[resolved.driver], opts)
  if not listed then
    return nil, qerr
  end
  local by_key = {}
  for _, row in ipairs(listed.rows) do
    local key = (row[1] or '') .. '.' .. (row[2] or '')
    local entry = by_key[key]
    if not entry then
      entry = { schema = row[1], name = row[2], type = 'table',
        columns = {} }
      by_key[key] = entry
      tables[#tables + 1] = entry
    end
    entry.columns[#entry.columns + 1] = {
      name = row[3], type = row[4],
      nullable = row[5] == 'YES', pk = false,
    }
  end
  return { connection = resolved.name, tables = tables }, nil
end

---@param schema table
---@return string[]
function M.schema_lines(schema)
  local lines = { ('Schema de %s — %d tabela(s)/view(s)')
    :format(schema.connection, #schema.tables) }
  if #schema.tables == 0 then
    lines[#lines + 1] = '  nenhuma tabela encontrada'
  end
  for _, entry in ipairs(schema.tables) do
    lines[#lines + 1] = ('— %s.%s (%s)'):format(entry.schema or 'main',
      entry.name, entry.type or 'table')
    for _, column in ipairs(entry.columns) do
      lines[#lines + 1] = ('    %s %s%s%s'):format(column.name,
        column.type or '—', column.pk and ' PK' or '',
        column.nullable == false and ' NOT NULL' or '')
    end
  end
  return lines
end

-- Resultado: tabela, CSV, JSON ----------------------------------------------

local function display_cell(value)
  if value == nil then
    return 'NULL'
  end
  local text = security().display(tostring(value))
    :gsub('\n', '↵'):gsub('\t', ' ')
  if #text > MAX_CELL then
    text = text:sub(1, MAX_CELL - 1) .. '…'
  end
  return text
end

---@param result table
---@return string[]
function M.format_table(result)
  local lines = {}
  if result.message and #result.columns == 0 then
    lines[#lines + 1] = result.message
  end
  if #result.columns > 0 then
    local widths = {}
    for idx, column in ipairs(result.columns) do
      widths[idx] = vim.fn.strdisplaywidth(display_cell(column))
    end
    local rendered = {}
    for _, row in ipairs(result.rows) do
      local cells = {}
      for idx = 1, #result.columns do
        cells[idx] = display_cell(row[idx])
        widths[idx] = math.max(widths[idx],
          math.min(48, vim.fn.strdisplaywidth(cells[idx])))
      end
      rendered[#rendered + 1] = cells
    end
    local function render(cells)
      local parts = {}
      for idx, cell in ipairs(cells) do
        local clipped = cell
        if vim.fn.strdisplaywidth(clipped) > widths[idx] then
          clipped = clipped:sub(1, widths[idx] - 1) .. '…'
        end
        parts[#parts + 1] = clipped
          .. string.rep(' ', widths[idx] - vim.fn.strdisplaywidth(clipped))
      end
      return '  ' .. table.concat(parts, ' │ ')
    end
    lines[#lines + 1] = render(vim.tbl_map(display_cell, result.columns))
    local separators = {}
    for idx = 1, #result.columns do
      separators[idx] = string.rep('─', widths[idx])
    end
    lines[#lines + 1] = '  ' .. table.concat(separators, '─┼─')
    for _, cells in ipairs(rendered) do
      lines[#lines + 1] = render(cells)
    end
    if #result.rows == 0 then
      lines[#lines + 1] = '  (sem linhas)'
    end
  end
  local footer = ('%d linha(s)'):format(result.row_count or #result.rows)
  if result.truncated then
    footer = footer .. (' · %d omitida(s) na exibição'):format(result.truncated)
  end
  if result.duration_ms then
    footer = footer .. (' · %d ms'):format(result.duration_ms)
  end
  if result.connection then
    footer = footer .. ' · ' .. result.connection
  end
  lines[#lines + 1] = footer
  if result.message and #result.columns > 0 then
    lines[#lines + 1] = result.message
  end
  return lines
end

local function csv_field(value)
  if value == nil then
    return ''
  end
  local text = tostring(value)
  if text:find('[",\n\r]') then
    return '"' .. text:gsub('"', '""') .. '"'
  end
  return text
end

---@param result table
---@return string
function M.to_csv(result)
  local lines = { table.concat(vim.tbl_map(csv_field, result.columns), ',') }
  for _, row in ipairs(result.rows) do
    local fields = {}
    for idx = 1, #result.columns do
      fields[idx] = csv_field(row[idx])
    end
    lines[#lines + 1] = table.concat(fields, ',')
  end
  return table.concat(lines, '\n') .. '\n'
end

---@param result table
---@return string JSON com ordem de colunas preservada; NULL vira null
function M.to_json(result)
  local records = {}
  for _, row in ipairs(result.rows) do
    local fields = {}
    for idx, column in ipairs(result.columns) do
      local value = row[idx]
      fields[#fields + 1] = vim.json.encode(column) .. ': '
        .. (value == nil and 'null' or vim.json.encode(value))
    end
    records[#records + 1] = '  { ' .. table.concat(fields, ', ') .. ' }'
  end
  if #records == 0 then
    return '[]\n'
  end
  return '[\n' .. table.concat(records, ',\n') .. '\n]\n'
end

--- Exporta o resultado (privado 0600: dado de banco pode ser
--- sensível). Não sobrescreve sem opts.overwrite.
---@param result table|nil nil usa o último resultado
---@param format 'csv'|'json'
---@param path string
---@param opts table|nil { overwrite: boolean }
---@return boolean ok, string|nil err
function M.export(result, format, path, opts)
  opts = opts or {}
  result = result or state.last_result
  if not result then
    return false, 'nenhum resultado para exportar: rode uma query antes'
  end
  if format ~= 'csv' and format ~= 'json' then
    return false, 'formato deve ser csv ou json'
  end
  if type(path) ~= 'string' or path == '' or path:find('%c') then
    return false, 'caminho de exportação inválido'
  end
  local expanded = vim.fn.expand(path)
  if vim.uv.fs_stat(expanded) and not opts.overwrite then
    return false, 'arquivo já existe (confirme para sobrescrever): ' .. expanded
  end
  local content = format == 'csv' and M.to_csv(result) or M.to_json(result)
  if not security().write_private(expanded, content) then
    return false, 'não consegui gravar ' .. expanded
  end
  return true, nil
end

---@return table|nil
function M.last_result()
  return state.last_result
end

-- Buffers de resultado/painel ------------------------------------------------

local function scratch_buffer(name, filetype, lines)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = filetype
  pcall(vim.api.nvim_buf_set_name, buf, name)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, security().lines(lines))
  vim.bo[buf].modifiable = false
  vim.keymap.set('n', 'q', function()
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
  end, { buffer = buf, silent = true, desc = 'GrandoJ: fechar' })
  return buf
end

local function open_split(buf, width)
  vim.cmd('botright vertical ' .. (width or 72) .. 'split')
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = 'no'
  vim.wo[win].wrap = false
  vim.wo[win].winhighlight =
    'Normal:GrandoJPanel,NormalNC:GrandoJPanel,EndOfBuffer:GrandoJPanel'
  return win
end

---@param result table
---@param title string|nil
---@return integer buf, integer win
function M.show_result(result, title)
  local lines = { title or ('Resultado — ' .. (result.connection or 'banco')),
    'q fecha · :GrandoJDBExport csv|json [arquivo] exporta', '' }
  vim.list_extend(lines, M.format_table(result))
  local buf = scratch_buffer('grandoj://db-resultado',
    'grandoj-db-result', lines)
  return buf, open_split(buf, 72)
end

---@param conn string|table|nil
---@param opts table|nil
---@return boolean ok, string|nil err
function M.show_schema(conn, opts)
  local schema, err = M.schema(conn, opts)
  if not schema then
    notify(err, vim.log.levels.ERROR)
    return false, err
  end
  local lines = M.schema_lines(schema)
  lines[#lines + 2] = 'q fecha'
  local buf = scratch_buffer('grandoj://db-schema', 'grandoj-db-schema',
    lines)
  open_split(buf, 56)
  return true, nil
end

local function panel_lines()
  local lines = { 'Banco de dados', '' }
  local found = M.available()
  for _, name in ipairs({ 'postgres', 'mysql', 'sqlite' }) do
    local info = found[name]
    lines[#lines + 1] = ('  %s: %s'):format(info.label,
      info.found and (info.cli .. ' encontrado')
        or (info.cli .. ' AUSENTE — ' .. info.hint))
  end
  lines[#lines + 1] = ''
  lines[#lines + 1] = 'Conexões (Enter ativa · v visual · s schema · a nova · x remove · q fecha)'
  local active = M.active()
  local connections = M.list_connections()
  state.line_connection = {}
  if #connections == 0 then
    lines[#lines + 1] = '  nenhuma: aperte a ou :GrandoJDBAdd'
  end
  for _, conn in ipairs(connections) do
    local marker = active and active.name == conn.name and '● ' or '○ '
    lines[#lines + 1] = '  ' .. marker .. M.describe(conn)
    state.line_connection[#lines] = conn.name
  end
  lines[#lines + 1] = ''
  lines[#lines + 1] = 'Query: abra um .sql e :GrandoJDBQuery (seleção ou buffer).'
  lines[#lines + 1] = 'Escrita pede confirmação. Senha nunca é salva.'
  return lines
end

local function refresh_panel()
  local buf = state.panel_buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    security().lines(panel_lines()))
  vim.bo[buf].modifiable = false
end

local function panel_connection_at_cursor()
  local line = vim.api.nvim_win_get_cursor(0)[1]
  return state.line_connection[line]
end

--- Liga o painel a um buffer (integração com tool window).
---@param buf integer
---@param win integer|nil
function M.attach(buf, win)
  state.panel_buf = buf
  state.panel_win = win
  vim.bo[buf].filetype = 'grandoj-db'
  local opts = { buffer = buf, silent = true, nowait = true }
  vim.keymap.set('n', '<CR>', function()
    local name = panel_connection_at_cursor()
    if name then
      local conn, err = M.set_active(name)
      notify(conn and ('conexão ativa: ' .. name) or err,
        conn and nil or vim.log.levels.ERROR)
      refresh_panel()
    end
  end, opts)
  vim.keymap.set('n', 's', function()
    local name = panel_connection_at_cursor()
    if name then
      M.set_active(name)
      M.show_schema(name)
    end
  end, opts)
  vim.keymap.set('n', 'v', function()
    local name = panel_connection_at_cursor()
    if name then
      M.set_active(name)
    end
    require('grandoj.db_visual').open(name)
  end, opts)
  vim.keymap.set('n', 'a', function() M.add_connection_prompt() end, opts)
  vim.keymap.set('n', 'x', function()
    local name = panel_connection_at_cursor()
    if name and vim.fn.confirm('Remover conexão ' .. name .. '?',
        '&Remover\n&Cancelar', 2) == 1 then
      local ok, err = M.remove_connection(name)
      notify(ok and ('conexão removida: ' .. name) or err,
        ok and nil or vim.log.levels.ERROR)
      refresh_panel()
    end
  end, opts)
  vim.keymap.set('n', 'R', refresh_panel, opts)
  vim.keymap.set('n', 'q', function() M.close_panel() end, opts)
  refresh_panel()
end

---@param pos table getmousepos()
function M.click(pos)
  if pos.line > 0 and state.panel_buf
      and vim.api.nvim_buf_is_valid(state.panel_buf)
      and pos.line <= vim.api.nvim_buf_line_count(state.panel_buf) then
    if vim.api.nvim_win_is_valid(pos.winid) then
      vim.api.nvim_set_current_win(pos.winid)
      vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
    end
    local name = state.line_connection[pos.line]
    if name then
      M.set_active(name)
      refresh_panel()
    end
  end
end

---@return integer win
function M.open_panel()
  if state.panel_win and vim.api.nvim_win_is_valid(state.panel_win) then
    vim.api.nvim_set_current_win(state.panel_win)
    refresh_panel()
    return state.panel_win
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'hide'
  vim.bo[buf].swapfile = false
  pcall(vim.api.nvim_buf_set_name, buf, 'grandoj://banco-de-dados')
  local win = open_split(buf, 52)
  vim.wo[win].winfixwidth = true
  vim.wo[win].winbar = '%#GrandoJPanelTitle# Banco de dados %*%=%940006@v:lua.grandoj_close_click@%#GrandoJTabClose# [×] %*%X'
  M.attach(buf, win)
  return win
end

function M.close_panel()
  if state.panel_win and vim.api.nvim_win_is_valid(state.panel_win) then
    vim.api.nvim_win_close(state.panel_win, false)
  end
  state.panel_win = nil
end

---@return boolean aberto
function M.toggle_panel()
  if state.panel_win and vim.api.nvim_win_is_valid(state.panel_win) then
    M.close_panel()
    return false
  end
  M.open_panel()
  return true
end

---@return table
function M.state()
  local active = M.active()
  return {
    panel_open = state.panel_win ~= nil
      and vim.api.nvim_win_is_valid(state.panel_win),
    panel_buf = state.panel_buf,
    panel_win = state.panel_win,
    active = active and active.name or nil,
    connections = vim.tbl_map(function(c) return c.name end,
      M.list_connections()),
    available = M.available(),
    has_result = state.last_result ~= nil,
  }
end

-- SQL do buffer/seleção -----------------------------------------------------

---@param buf integer|nil
---@return string
function M.buffer_sql(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
end

---@return string|nil seleção visual (marcas '< '>) ou nil
function M.selection_sql()
  local start = vim.fn.getpos("'<")
  local finish = vim.fn.getpos("'>")
  if start[2] == 0 or finish[2] == 0 then
    return nil
  end
  local lines = vim.api.nvim_buf_get_lines(0, start[2] - 1, finish[2],
    false)
  if #lines == 0 then
    return nil
  end
  lines[#lines] = lines[#lines]:sub(1, finish[3])
  lines[1] = lines[1]:sub(start[3])
  local sql = vim.trim(table.concat(lines, '\n'))
  return sql ~= '' and sql or nil
end

--- Roda o SQL (argumento, seleção ou buffer) e mostra o resultado.
---@param sql string|nil
---@param conn string|table|nil
---@param opts table|nil
---@return table|nil result, string|nil err
function M.run_and_show(sql, conn, opts)
  sql = sql or M.selection_sql() or M.buffer_sql()
  local result, err = M.query(conn, sql, opts)
  if not result then
    notify(err, vim.log.levels.ERROR)
    return nil, err
  end
  M.show_result(result)
  return result, nil
end

-- Cadastro interativo --------------------------------------------------------

--- Pergunta os dados da conexão. Senha não é pedida para salvar:
--- só o nome da variável de ambiente (opcional).
function M.add_connection_prompt()
  local function ask(prompt, default, callback)
    vim.ui.input({ prompt = prompt, default = default or '' },
      function(value)
        if value == nil then
          notify('cadastro de conexão cancelado', vim.log.levels.WARN)
          return
        end
        callback(vim.trim(value))
      end)
  end
  vim.ui.select({ 'postgres', 'mysql', 'sqlite' }, {
    prompt = 'Banco:',
    format_item = function(name) return drivers[name].label end,
  }, function(driver)
    if not driver then
      return
    end
    ask('Nome da conexão: ', '', function(name)
      if driver == 'sqlite' then
        ask('Arquivo SQLite: ', '', function(path)
          local ok, err = M.save_connection(
            { name = name, driver = driver, path = path })
          if ok then
            M.set_active(name)
          end
          notify(ok and ('conexão salva: ' .. name) or err,
            ok and nil or vim.log.levels.ERROR)
          refresh_panel()
        end)
        return
      end
      ask('Host: ', 'localhost', function(host)
        ask('Porta: ', tostring(drivers[driver].port), function(port)
          ask('Banco (database): ', '', function(database)
            ask('Usuário: ', '', function(user)
              ask('Variável da senha (nome, vazio = prompt): ', '',
                function(password_env)
                  local ok, err = M.save_connection({
                    name = name, driver = driver, host = host,
                    port = tonumber(port), database = database,
                    user = user,
                    password_env = password_env ~= '' and password_env
                      or nil,
                  })
                  if ok then
                    M.set_active(name)
                  end
                  notify(ok and ('conexão salva: ' .. name) or err,
                    ok and nil or vim.log.levels.ERROR)
                  refresh_panel()
                end)
            end)
          end)
        end)
      end)
    end)
  end)
end

-- Comandos e ações -----------------------------------------------------------

---@return table[] definições para o registro de ações (integração)
function M.actions()
  return {
    { id = 'grandoj.db.panel', optional = true,
      description = 'Banco de dados: painel de conexões',
      callback = function() return M.toggle_panel() end },
    { id = 'grandoj.db.add', optional = true,
      description = 'Banco de dados: nova conexão (sem salvar senha)',
      callback = function() return M.add_connection_prompt() end },
    { id = 'grandoj.db.schema', optional = true,
      description = 'Banco de dados: schema da conexão ativa',
      callback = function() return M.show_schema() end },
    { id = 'grandoj.db.query', optional = true,
      description = 'Banco de dados: executar SQL da seleção/buffer',
      callback = function() return M.run_and_show() end },
    { id = 'grandoj.db.export_csv', optional = true,
      description = 'Banco de dados: exportar resultado em CSV',
      callback = function(path)
        return M.export(nil, 'csv', path or 'resultado.csv')
      end },
    { id = 'grandoj.db.export_json', optional = true,
      description = 'Banco de dados: exportar resultado em JSON',
      callback = function(path)
        return M.export(nil, 'json', path or 'resultado.json')
      end },
  }
end

local function create_commands()
  vim.api.nvim_create_user_command('GrandoJDB', function(cmd)
    local sub = cmd.fargs[1] or 'panel'
    if sub == 'panel' then
      M.toggle_panel()
    elseif sub == 'add' then
      M.add_connection_prompt()
    elseif sub == 'visual' then
      require('grandoj.db_visual').open(cmd.fargs[2])
    elseif sub == 'schema' then
      M.show_schema(cmd.fargs[2])
    elseif sub == 'query' then
      local sql = nil
      if cmd.range > 0 then
        sql = table.concat(vim.api.nvim_buf_get_lines(0,
          cmd.line1 - 1, cmd.line2, false), '\n')
      end
      M.run_and_show(sql, cmd.fargs[2])
    elseif sub == 'connect' then
      local name = cmd.fargs[2]
      if name then
        local conn, err = M.set_active(name)
        notify(conn and ('conexão ativa: ' .. name) or err,
          conn and nil or vim.log.levels.ERROR)
      else
        M.open_panel()
      end
    elseif sub == 'remove' and cmd.fargs[2] then
      if vim.fn.confirm('Remover conexão ' .. cmd.fargs[2] .. '?',
          '&Remover\n&Cancelar', 2) == 1 then
        local ok, err = M.remove_connection(cmd.fargs[2])
        notify(ok and 'conexão removida' or err,
          ok and nil or vim.log.levels.ERROR)
      end
    elseif sub == 'export' then
      M.export_command(cmd.fargs[2], cmd.fargs[3])
    elseif sub == 'health' then
      notify(table.concat(M.health_lines(), '\n'))
    else
      notify('Uso: :GrandoJDB [panel|add|connect NOME|remove NOME|'
        .. 'visual [NOME]|schema [NOME]|query [NOME]|export csv|json [arquivo]|health]',
        vim.log.levels.ERROR)
    end
  end, {
    nargs = '*', range = true,
    complete = function()
      return { 'panel', 'add', 'connect', 'remove', 'visual', 'schema', 'query',
        'export', 'health' }
    end,
    desc = 'Banco de dados do GrandoJ (PostgreSQL/MySQL/SQLite via CLI)',
  })
  vim.api.nvim_create_user_command('GrandoJDBVisual', function(cmd)
    require('grandoj.db_visual').open(
      cmd.args ~= '' and cmd.args or nil)
  end, { nargs = '?',
    desc = 'Banco visual: tabelas, relacionamentos e grade editável' })
  vim.api.nvim_create_user_command('GrandoJDBAdd', function()
    M.add_connection_prompt()
  end, { desc = 'Nova conexão de banco (senha nunca é salva)' })
  vim.api.nvim_create_user_command('GrandoJDBConnect', function(cmd)
    if cmd.args ~= '' then
      local conn, err = M.set_active(cmd.args)
      notify(conn and ('conexão ativa: ' .. cmd.args) or err,
        conn and nil or vim.log.levels.ERROR)
    else
      M.open_panel()
    end
  end, { nargs = '?', desc = 'Ativar conexão de banco' })
  vim.api.nvim_create_user_command('GrandoJDBSchema', function(cmd)
    M.show_schema(cmd.args ~= '' and cmd.args or nil)
  end, { nargs = '?', desc = 'Schema (tabelas e colunas) da conexão' })
  vim.api.nvim_create_user_command('GrandoJDBQuery', function(cmd)
    local sql = nil
    if cmd.range > 0 then
      sql = table.concat(vim.api.nvim_buf_get_lines(0,
        cmd.line1 - 1, cmd.line2, false), '\n')
    end
    M.run_and_show(sql, cmd.args ~= '' and cmd.args or nil)
  end, { nargs = '?', range = true,
    desc = 'Executar SQL da seleção/buffer (escrita pede confirmação)' })
  vim.api.nvim_create_user_command('GrandoJDBExport', function(cmd)
    M.export_command(cmd.fargs[1], cmd.fargs[2])
  end, { nargs = '*',
    complete = function() return { 'csv', 'json' } end,
    desc = 'Exportar último resultado do banco em CSV ou JSON' })
end

---@param format string|nil
---@param path string|nil
function M.export_command(format, path)
  format = format or 'csv'
  path = path or ('resultado.' .. format)
  local ok, err = M.export(nil, format, path)
  if not ok and err and err:match('já existe')
      and vim.fn.confirm(err .. '\nSobrescrever?',
        '&Sobrescrever\n&Cancelar', 2) == 1 then
    ok, err = M.export(nil, format, path, { overwrite = true })
  end
  notify(ok and ('exportado: ' .. path) or err,
    ok and nil or vim.log.levels.ERROR)
  return ok, err
end

---@param config table|nil { connections_path?: string }
function M.setup(config)
  state.config = config
  if config and config.connections_path then
    state.connections_path = config.connections_path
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
  M.close_panel()
  state.last_result = nil
  for _, cmd in ipairs({ 'GrandoJDB', 'GrandoJDBAdd', 'GrandoJDBConnect',
      'GrandoJDBSchema', 'GrandoJDBQuery', 'GrandoJDBExport', 'GrandoJDBVisual' }) do
    pcall(vim.api.nvim_del_user_command, cmd)
  end
end

return M
