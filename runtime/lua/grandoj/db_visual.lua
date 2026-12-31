--- Banco visual do GrandoJ: diagrama de tabelas e relacionamentos
--- (ERD em texto clicável) e grade de dados paginada com edição
--- visual — editar célula, inserir e apagar sempre com preview do
--- SQL e confirmação explícita antes de executar.
---
--- Reusa grandoj.db para tudo que toca o banco: cliente do PATH
--- (psql/mysql/sqlite3, nada baixado), senha nunca salva, escrita
--- só confirmada. Identificadores são citados por driver e valores
--- escapados; filtro/busca/ordenação só aceitam coluna do schema.
--- Tabela sem PK: SQLite usa rowid; PostgreSQL/MySQL recusam
--- editar/apagar pela grade (sem chave não há WHERE seguro).
local M = {}

local PAGE_SIZE = 20
local MAX_COL_WIDTH = 26

local state = {
  buf = nil,
  win = nil,
  view = nil, -- 'erd' | 'grid'
  conn = nil, -- nome da conexão
  schema = nil, -- { connection, tables = {...} } com fks
  table_entry = nil,
  page = 1,
  total = 0,
  rows = {},
  columns = {}, -- nomes exibidos
  filter = nil, -- { column, value }
  search = nil,
  order = nil, -- { column, desc }
  line_table = {}, -- linha -> nome da tabela (ERD)
  line_row = {}, -- linha -> índice da linha de dados (grade)
  header_line = nil,
  col_ranges = {}, -- { {start_byte, end_byte}, ... }
  buttons = {}, -- linha -> { {s, e, action}, ... }
  opts = {},
}

local function db()
  return require('grandoj.db')
end

local function security()
  return require('grandoj.security')
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'GrandoJ' })
end

-- SQL seguro ---------------------------------------------------------------

---@param driver string
---@param name string
---@return string identificador citado
function M.quote_ident(driver, name)
  if driver == 'mysql' then
    return '`' .. name:gsub('`', '``') .. '`'
  end
  return '"' .. name:gsub('"', '""') .. '"'
end

---@param driver string
---@param value string|nil nil vira NULL
---@return string literal SQL
function M.quote_value(driver, value)
  if value == nil then
    return 'NULL'
  end
  local text = tostring(value)
  if driver == 'mysql' then
    text = text:gsub('\\', '\\\\'):gsub("'", "\\'")
  else
    text = text:gsub("'", "''")
  end
  return "'" .. text .. "'"
end

local function qualified(driver, entry)
  if driver == 'sqlite' or not entry.schema then
    return M.quote_ident(driver, entry.name)
  end
  return M.quote_ident(driver, entry.schema) .. '.'
    .. M.quote_ident(driver, entry.name)
end

local function pk_columns(entry)
  local out = {}
  for _, column in ipairs(entry.columns) do
    if column.pk then
      out[#out + 1] = column.name
    end
  end
  return out
end

--- WHERE pela chave primária (ou rowid no SQLite sem PK).
---@return string|nil where, string|nil err
local function key_where(driver, entry, row, columns)
  local index = {}
  for i, name in ipairs(columns) do
    index[name] = i
  end
  local pks = pk_columns(entry)
  if #pks == 0 and driver == 'sqlite' and index.__grandoj_rowid then
    local value = row[index.__grandoj_rowid]
    if value == nil then
      return nil, 'linha sem rowid: não dá para editar com segurança'
    end
    return 'rowid = ' .. M.quote_value(driver, value), nil
  end
  if #pks == 0 then
    return nil, 'tabela sem chave primária: editar/apagar pela grade '
      .. 'não é seguro aqui; use SQL com WHERE explícito'
  end
  local parts = {}
  for _, name in ipairs(pks) do
    local value = row[index[name]]
    if value == nil then
      return nil, 'chave primária NULL na linha: edição recusada'
    end
    parts[#parts + 1] = M.quote_ident(driver, name) .. ' = '
      .. M.quote_value(driver, value)
  end
  return table.concat(parts, ' AND '), nil
end

---@param driver string
---@param entry table tabela do schema
---@param row table valores atuais
---@param columns string[]
---@param column string
---@param value string|nil novo valor (nil = NULL)
---@return string|nil sql, string|nil err
function M.build_update(driver, entry, row, columns, column, value)
  if entry.type == 'view' then
    return nil, 'view é somente leitura na grade'
  end
  local where, err = key_where(driver, entry, row, columns)
  if not where then
    return nil, err
  end
  return ('UPDATE %s SET %s = %s WHERE %s'):format(
    qualified(driver, entry), M.quote_ident(driver, column),
    M.quote_value(driver, value), where), nil
end

---@param driver string
---@param entry table
---@param values table<string, string|nil> coluna -> valor
---@return string|nil sql, string|nil err
function M.build_insert(driver, entry, values)
  if entry.type == 'view' then
    return nil, 'view é somente leitura na grade'
  end
  local names, literals = {}, {}
  for _, column in ipairs(entry.columns) do
    if values[column.name] ~= nil then
      names[#names + 1] = M.quote_ident(driver, column.name)
      literals[#literals + 1] = M.quote_value(driver, values[column.name])
    end
  end
  if #names == 0 then
    return nil, 'nenhum valor informado para inserir'
  end
  return ('INSERT INTO %s (%s) VALUES (%s)'):format(
    qualified(driver, entry), table.concat(names, ', '),
    table.concat(literals, ', ')), nil
end

---@param driver string
---@param entry table
---@param row table
---@param columns string[]
---@return string|nil sql, string|nil err
function M.build_delete(driver, entry, row, columns)
  if entry.type == 'view' then
    return nil, 'view é somente leitura na grade'
  end
  local where, err = key_where(driver, entry, row, columns)
  if not where then
    return nil, err
  end
  return ('DELETE FROM %s WHERE %s'):format(
    qualified(driver, entry), where), nil
end

-- Schema com relacionamentos ----------------------------------------------

local fk_queries = {
  postgres = [[SELECT tc.table_name, kcu.column_name,
      ccu.table_name, ccu.column_name
    FROM information_schema.table_constraints tc
    JOIN information_schema.key_column_usage kcu
      ON tc.constraint_name = kcu.constraint_name
     AND tc.table_schema = kcu.table_schema
    JOIN information_schema.constraint_column_usage ccu
      ON ccu.constraint_name = tc.constraint_name
    WHERE tc.constraint_type = 'FOREIGN KEY']],
  mysql = [[SELECT table_name, column_name, referenced_table_name,
      referenced_column_name
    FROM information_schema.key_column_usage
    WHERE table_schema = DATABASE()
      AND referenced_table_name IS NOT NULL]],
}

local pk_queries = {
  postgres = [[SELECT tc.table_name, kcu.column_name
    FROM information_schema.table_constraints tc
    JOIN information_schema.key_column_usage kcu
      ON tc.constraint_name = kcu.constraint_name
     AND tc.table_schema = kcu.table_schema
    WHERE tc.constraint_type = 'PRIMARY KEY']],
  mysql = [[SELECT table_name, column_name
    FROM information_schema.key_column_usage
    WHERE table_schema = DATABASE() AND constraint_name = 'PRIMARY']],
}

--- Schema enriquecido: PK (pg/mysql) e FKs de todas as tabelas.
---@param conn string|table|nil
---@param opts table|nil
---@return table|nil schema, string|nil err
function M.load_schema(conn, opts)
  opts = opts or {}
  local schema, err = db().schema(conn, opts)
  if not schema then
    return nil, err
  end
  local resolved = db().get_connection(schema.connection)
    or db().active()
  local driver = resolved and resolved.driver or 'sqlite'
  schema.driver = driver
  local by_name = {}
  for _, entry in ipairs(schema.tables) do
    entry.fks = {}
    by_name[entry.name] = entry
  end
  if driver == 'sqlite' then
    for _, entry in ipairs(schema.tables) do
      if entry.type == 'table' then
        local fks, ferr = db().query(resolved,
          'PRAGMA foreign_key_list('
            .. M.quote_ident(driver, entry.name) .. ')', opts)
        if not fks then
          return nil, ferr
        end
        for _, row in ipairs(fks.rows) do
          -- id, seq, table, from, to, on_update, on_delete, match
          entry.fks[#entry.fks + 1] = { column = row[4],
            ref_table = row[3], ref_column = row[5] }
        end
      end
    end
  else
    local pks, perr = db().query(resolved, pk_queries[driver], opts)
    if not pks then
      return nil, perr
    end
    for _, row in ipairs(pks.rows) do
      local entry = by_name[row[1]]
      if entry then
        for _, column in ipairs(entry.columns) do
          if column.name == row[2] then
            column.pk = true
          end
        end
      end
    end
    local fks, ferr = db().query(resolved, fk_queries[driver], opts)
    if not fks then
      return nil, ferr
    end
    for _, row in ipairs(fks.rows) do
      local entry = by_name[row[1]]
      if entry then
        entry.fks[#entry.fks + 1] = { column = row[2],
          ref_table = row[3], ref_column = row[4] }
      end
    end
  end
  -- marca coluna FK para o desenho
  for _, entry in ipairs(schema.tables) do
    local fk_cols = {}
    for _, fk in ipairs(entry.fks) do
      fk_cols[fk.column] = fk
    end
    for _, column in ipairs(entry.columns) do
      column.fk = fk_cols[column.name]
    end
  end
  return schema, nil
end

-- ERD em texto ---------------------------------------------------------------

---@param schema table
---@return string[] linhas, table line_table linha -> tabela
function M.erd_lines(schema)
  local lines = {}
  local line_table = {}
  lines[#lines + 1] = ('Banco visual — %s · %d tabela(s)/view(s)')
    :format(schema.connection, #schema.tables)
  lines[#lines + 1] = 'Enter ou clique numa tabela abre os dados · '
    .. 'q fecha'
  lines[#lines + 1] = ''
  if #schema.tables == 0 then
    lines[#lines + 1] = '  nenhuma tabela encontrada'
  end
  for _, entry in ipairs(schema.tables) do
    local title = (' %s%s '):format(entry.name,
      entry.type == 'view' and ' (view)' or '')
    local body = {}
    local width = vim.fn.strdisplaywidth(title)
    for _, column in ipairs(entry.columns) do
      local marks = {}
      if column.pk then
        marks[#marks + 1] = 'PK'
      end
      if column.fk then
        marks[#marks + 1] = 'FK→' .. column.fk.ref_table
      end
      local text = (' %s %s%s%s '):format(column.name,
        column.type or '—',
        #marks > 0 and (' [' .. table.concat(marks, ' ') .. ']') or '',
        column.nullable == false and ' NOT NULL' or '')
      body[#body + 1] = text
      width = math.max(width, vim.fn.strdisplaywidth(text))
    end
    local function pad(text)
      return text .. string.rep(' ',
        width - vim.fn.strdisplaywidth(text))
    end
    lines[#lines + 1] = '┌' .. string.rep('─', width) .. '┐'
    line_table[#lines] = entry.name
    lines[#lines + 1] = '│' .. pad(title) .. '│'
    line_table[#lines] = entry.name
    lines[#lines + 1] = '├' .. string.rep('─', width) .. '┤'
    line_table[#lines] = entry.name
    for _, text in ipairs(body) do
      lines[#lines + 1] = '│' .. pad(text) .. '│'
      line_table[#lines] = entry.name
    end
    lines[#lines + 1] = '└' .. string.rep('─', width) .. '┘'
    line_table[#lines] = entry.name
    lines[#lines + 1] = ''
  end
  local relations = {}
  for _, entry in ipairs(schema.tables) do
    for _, fk in ipairs(entry.fks or {}) do
      relations[#relations + 1] = ('  %s.%s ──▶ %s.%s'):format(
        entry.name, fk.column, fk.ref_table, fk.ref_column or '?')
    end
  end
  if #relations > 0 then
    lines[#lines + 1] = 'Relacionamentos'
    vim.list_extend(lines, relations)
  end
  return lines, line_table
end

-- Grade de dados -------------------------------------------------------------

local function like_escape(value)
  return (value:gsub('[%%_\\]', '\\%0'))
end

local function where_clause(driver, entry)
  local parts = {}
  local valid = {}
  for _, column in ipairs(entry.columns) do
    valid[column.name] = true
  end
  if state.filter and valid[state.filter.column] then
    parts[#parts + 1] = M.quote_ident(driver, state.filter.column)
      .. " LIKE " .. M.quote_value(driver,
        '%' .. like_escape(state.filter.value) .. '%')
      .. (driver == 'mysql' and '' or " ESCAPE '\\'")
  end
  if state.search and state.search ~= '' then
    local cast = driver == 'mysql' and 'CHAR' or 'TEXT'
    local ors = {}
    for _, column in ipairs(entry.columns) do
      ors[#ors + 1] = ('CAST(%s AS %s) LIKE %s'):format(
        M.quote_ident(driver, column.name), cast,
        M.quote_value(driver,
          '%' .. like_escape(state.search) .. '%'))
    end
    parts[#parts + 1] = '(' .. table.concat(ors, ' OR ') .. ')'
  end
  return #parts > 0 and (' WHERE ' .. table.concat(parts, ' AND ')) or ''
end

---@param entry table
---@param opts table|nil { page_size }
---@return boolean ok, string|nil err
function M.load_page(entry, opts)
  opts = opts or state.opts
  local driver = state.schema.driver
  local page_size = opts.page_size or PAGE_SIZE
  local where = where_clause(driver, entry)
  local conn = db().get_connection(state.conn) or state.conn
  local counted, cerr = db().query(conn,
    ('SELECT COUNT(*) AS total FROM %s%s'):format(
      qualified(driver, entry), where), opts)
  if not counted then
    return false, cerr
  end
  state.total = tonumber(counted.rows[1] and counted.rows[1][1]) or 0
  local pages = math.max(1, math.ceil(state.total / page_size))
  state.page = math.min(math.max(1, state.page), pages)
  local select_cols = {}
  if driver == 'sqlite' and #pk_columns(entry) == 0
      and entry.type == 'table' then
    select_cols[#select_cols + 1] = 'rowid AS __grandoj_rowid'
  end
  for _, column in ipairs(entry.columns) do
    select_cols[#select_cols + 1] = M.quote_ident(driver, column.name)
  end
  local order = ''
  if state.order then
    order = ' ORDER BY ' .. M.quote_ident(driver, state.order.column)
      .. (state.order.desc and ' DESC' or ' ASC')
  end
  local result, err = db().query(conn,
    ('SELECT %s FROM %s%s%s LIMIT %d OFFSET %d'):format(
      table.concat(select_cols, ', '), qualified(driver, entry),
      where, order, page_size, (state.page - 1) * page_size), opts)
  if not result then
    return false, err
  end
  state.columns = result.columns
  state.rows = result.rows
  state.table_entry = entry
  return true, nil
end

local function display_cell(value)
  if value == nil then
    return 'NULL'
  end
  local text = security().display(tostring(value))
    :gsub('\n', '↵'):gsub('\t', ' ')
  if vim.fn.strdisplaywidth(text) > MAX_COL_WIDTH then
    text = text:sub(1, MAX_COL_WIDTH - 1) .. '…'
  end
  return text
end

local function visible_columns()
  local out = {}
  for i, name in ipairs(state.columns) do
    if name ~= '__grandoj_rowid' then
      out[#out + 1] = { name = name, index = i }
    end
  end
  return out
end

local function grid_lines()
  local entry = state.table_entry
  local page_size = state.opts.page_size or PAGE_SIZE
  local pages = math.max(1, math.ceil(state.total / page_size))
  local lines = {}
  state.line_row = {}
  state.buttons = {}
  local function button_line(items)
    local parts, ranges, pos = {}, {}, 3 -- '  ' inicial (bytes)
    for _, item in ipairs(items) do
      local label = '[' .. item[1] .. ']'
      ranges[#ranges + 1] = { s = pos, e = pos + #label - 1,
        action = item[2] }
      parts[#parts + 1] = label
      pos = pos + #label + 1
    end
    lines[#lines + 1] = '  ' .. table.concat(parts, ' ')
    state.buttons[#lines] = ranges
  end
  lines[#lines + 1] = ('%s · %s · página %d/%d · %d linha(s)%s%s')
    :format(entry.name, state.conn, state.page, pages, state.total,
      state.filter and (' · filtro ' .. state.filter.column
        .. ' ~ ' .. state.filter.value) or '',
      state.search and (' · busca "' .. state.search .. '"') or '')
  button_line({
    { '◀ anterior', 'prev' }, { 'próxima ▶', 'next' },
    { 'Filtrar', 'filter' }, { 'Buscar', 'search' },
    { 'Nova linha', 'insert' }, { 'Exportar', 'export' },
    { 'Tabelas', 'erd' },
  })
  lines[#lines + 1] = 'Enter edita célula · d apaga linha · '
    .. 'clique no cabeçalho ordena · q fecha'
  lines[#lines + 1] = ''
  local visible = visible_columns()
  local widths = {}
  for vi, col in ipairs(visible) do
    local label = col.name
    if state.order and state.order.column == col.name then
      label = label .. (state.order.desc and ' ▼' or ' ▲')
    end
    widths[vi] = vim.fn.strdisplaywidth(label)
    for _, row in ipairs(state.rows) do
      widths[vi] = math.max(widths[vi],
        vim.fn.strdisplaywidth(display_cell(row[col.index])))
    end
  end
  local function render(cells)
    local parts, ranges, pos = {}, {}, 3
    for vi, cell in ipairs(cells) do
      local padded = cell .. string.rep(' ',
        widths[vi] - vim.fn.strdisplaywidth(cell))
      ranges[vi] = { s = pos, e = pos + #padded - 1 }
      parts[#parts + 1] = padded
      pos = pos + #padded + 3 -- ' │ ' em bytes: 1+3+1=5? ajustado abaixo
      pos = pos - 3 + 5
    end
    return '  ' .. table.concat(parts, ' │ '), ranges
  end
  local header_cells = {}
  for vi, col in ipairs(visible) do
    local label = col.name
    if state.order and state.order.column == col.name then
      label = label .. (state.order.desc and ' ▼' or ' ▲')
    end
    header_cells[vi] = label
  end
  local header, ranges = render(header_cells)
  lines[#lines + 1] = header
  state.header_line = #lines
  state.col_ranges = ranges
  local separators = {}
  for vi in ipairs(visible) do
    separators[vi] = string.rep('─', widths[vi])
  end
  lines[#lines + 1] = '  ' .. table.concat(separators, '─┼─')
  for ri, row in ipairs(state.rows) do
    local cells = {}
    for vi, col in ipairs(visible) do
      cells[vi] = display_cell(row[col.index])
    end
    lines[#lines + 1] = (render(cells))
    state.line_row[#lines] = ri
  end
  if #state.rows == 0 then
    lines[#lines + 1] = '  (sem linhas)'
  end
  return lines
end

-- Buffer/janela --------------------------------------------------------------

local function render(lines)
  local buf = state.buf
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, security().lines(lines))
  vim.bo[buf].modifiable = false
end

local function ensure_window()
  if state.win and vim.api.nvim_win_is_valid(state.win)
      and state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    vim.api.nvim_set_current_win(state.win)
    return
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'hide'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'grandoj-db-visual'
  pcall(vim.api.nvim_buf_set_name, buf, 'grandoj://banco-visual')
  vim.cmd('botright vertical 84split')
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = 'no'
  vim.wo[win].wrap = false
  vim.wo[win].winbar = '%#GrandoJPanelTitle# Banco visual %*%=%940007@v:lua.grandoj_close_click@%#GrandoJTabClose# [×] %*%X'
  vim.wo[win].winhighlight =
    'Normal:GrandoJPanel,NormalNC:GrandoJPanel,EndOfBuffer:GrandoJPanel'
  state.buf, state.win = buf, win
  M.attach(buf)
end

local function show_erd()
  state.view = 'erd'
  local lines, line_table = M.erd_lines(state.schema)
  state.line_table = line_table
  ensure_window()
  render(lines)
  local first
  for line in pairs(line_table) do
    first = first and math.min(first, line) or line
  end
  if first then
    pcall(vim.api.nvim_win_set_cursor, state.win, { first, 0 })
  end
end

local function show_grid()
  state.view = 'grid'
  ensure_window()
  render(grid_lines())
end

---@param name string
---@param opts table|nil
---@return boolean ok, string|nil err
function M.open_table(name, opts)
  opts = opts or state.opts
  local entry
  for _, candidate in ipairs(state.schema.tables) do
    if candidate.name == name then
      entry = candidate
    end
  end
  if not entry then
    return false, 'tabela não encontrada: ' .. tostring(name)
  end
  state.page = 1
  state.filter, state.search, state.order = nil, nil, nil
  local ok, err = M.load_page(entry, opts)
  if not ok then
    notify(err, vim.log.levels.ERROR)
    return false, err
  end
  show_grid()
  return true, nil
end

--- Abre o banco visual (ERD) da conexão (nome ou ativa).
---@param conn string|nil
---@param opts table|nil
---@return boolean ok, string|nil err
function M.open(conn, opts)
  state.opts = opts or {}
  local schema, err = M.load_schema(conn, state.opts)
  if not schema then
    notify(err, vim.log.levels.ERROR)
    return false, err
  end
  state.schema = schema
  state.conn = schema.connection
  show_erd()
  return true, nil
end

function M.close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, false)
  end
  state.win = nil
end

-- Escrita visual com preview + confirmação -----------------------------------

local function confirm_sql(sql, opts)
  opts = opts or state.opts
  if opts.confirmed == true then
    return true
  end
  local msg = 'Executar no banco ' .. state.conn .. '?\n\n' .. sql
  if type(opts.confirm) == 'function' then
    return opts.confirm(msg) == true
  end
  return vim.fn.confirm(msg, '&Executar\n&Cancelar', 2) == 1
end

local function execute_write(sql, opts)
  if not confirm_sql(sql, opts) then
    return nil, 'cancelado: nada foi executado'
  end
  local conn = db().get_connection(state.conn) or state.conn
  local result, err = db().query(conn, sql,
    vim.tbl_extend('force', opts or state.opts, { confirmed = true }))
  if not result then
    notify(err, vim.log.levels.ERROR)
    return nil, err
  end
  notify(result.message or 'comando executado')
  if state.table_entry then
    M.load_page(state.table_entry, opts)
    if state.view == 'grid' then
      show_grid()
    end
  end
  return result, nil
end

---@param row_idx integer
---@param column string
---@param value string|nil nil = NULL
---@param opts table|nil { confirmed, confirm }
---@return table|nil result, string|nil err
function M.edit_cell(row_idx, column, value, opts)
  local row = state.rows[row_idx]
  if not row then
    return nil, 'linha fora da página atual'
  end
  local sql, err = M.build_update(state.schema.driver,
    state.table_entry, row, state.columns, column, value)
  if not sql then
    notify(err, vim.log.levels.ERROR)
    return nil, err
  end
  return execute_write(sql, opts)
end

---@param values table<string, string|nil>
---@param opts table|nil
---@return table|nil result, string|nil err
function M.insert_row(values, opts)
  local sql, err = M.build_insert(state.schema.driver,
    state.table_entry, values)
  if not sql then
    notify(err, vim.log.levels.ERROR)
    return nil, err
  end
  return execute_write(sql, opts)
end

---@param row_idx integer
---@param opts table|nil
---@return table|nil result, string|nil err
function M.delete_row(row_idx, opts)
  local row = state.rows[row_idx]
  if not row then
    return nil, 'linha fora da página atual'
  end
  local sql, err = M.build_delete(state.schema.driver,
    state.table_entry, row, state.columns)
  if not sql then
    notify(err, vim.log.levels.ERROR)
    return nil, err
  end
  return execute_write(sql, opts)
end

-- Filtro/busca/ordenação/página/exportar --------------------------------------

---@param column string|nil nil limpa
---@param value string|nil
---@return boolean ok, string|nil err
function M.set_filter(column, value)
  if column == nil or value == nil or value == '' then
    state.filter = nil
  else
    local valid = false
    for _, col in ipairs(state.table_entry.columns) do
      valid = valid or col.name == column
    end
    if not valid then
      return false, 'coluna desconhecida: ' .. tostring(column)
    end
    state.filter = { column = column, value = value }
  end
  state.page = 1
  local ok, err = M.load_page(state.table_entry)
  if ok then
    show_grid()
  end
  return ok, err
end

---@param text string|nil
---@return boolean ok, string|nil err
function M.set_search(text)
  state.search = (text and text ~= '') and text or nil
  state.page = 1
  local ok, err = M.load_page(state.table_entry)
  if ok then
    show_grid()
  end
  return ok, err
end

---@param column string
---@return boolean ok, string|nil err
function M.toggle_order(column)
  if state.order and state.order.column == column then
    state.order.desc = not state.order.desc
  else
    state.order = { column = column, desc = false }
  end
  local ok, err = M.load_page(state.table_entry)
  if ok then
    show_grid()
  end
  return ok, err
end

---@param delta integer
---@return boolean ok, string|nil err
function M.change_page(delta)
  state.page = state.page + delta
  local ok, err = M.load_page(state.table_entry)
  if ok then
    show_grid()
  end
  return ok, err
end

--- Exporta o resultado filtrado atual (até 1000 linhas).
---@param format 'csv'|'json'
---@param path string
---@param opts table|nil { overwrite }
---@return boolean ok, string|nil err
function M.export(format, path, opts)
  local driver = state.schema.driver
  local entry = state.table_entry
  local conn = db().get_connection(state.conn) or state.conn
  local result, err = db().query(conn,
    ('SELECT * FROM %s%s LIMIT 1000'):format(
      qualified(driver, entry), where_clause(driver, entry)),
    state.opts)
  if not result then
    return false, err
  end
  return db().export(result, format, path, opts)
end

-- Interação --------------------------------------------------------------------

local function input(prompt, default, callback)
  local provider = state.opts.input_provider
  if provider then
    callback(provider(prompt, default))
    return
  end
  vim.ui.input({ prompt = prompt, default = default or '' }, callback)
end

local function cell_at(line, byte_col)
  local row_idx = state.line_row[line]
  if not row_idx then
    return nil
  end
  local visible = visible_columns()
  for vi, range in ipairs(state.col_ranges) do
    if byte_col >= range.s and byte_col <= range.e then
      return row_idx, visible[vi]
    end
  end
  return row_idx, visible[#visible]
end

local function prompt_edit(row_idx, col)
  local current = state.rows[row_idx][col.index]
  input(('Novo valor de %s (NULL apaga o valor): '):format(col.name),
    current or '', function(value)
      if value == nil then
        return
      end
      M.edit_cell(row_idx, col.name, value == 'NULL' and nil or value)
    end)
end

local function prompt_insert()
  local values = {}
  local columns = state.table_entry.columns
  local function step(i)
    if i > #columns then
      M.insert_row(values)
      return
    end
    local column = columns[i]
    input(('%s (%s, vazio = padrão/NULL): ')
      :format(column.name, column.type or '—'), '', function(value)
        if value == nil then
          return
        end
        if value ~= '' then
          values[column.name] = value == 'NULL' and nil or value
        end
        step(i + 1)
      end)
  end
  step(1)
end

local function prompt_filter()
  local names = vim.tbl_map(function(c) return c.name end,
    state.table_entry.columns)
  vim.ui.select(names, { prompt = 'Filtrar por coluna:' },
    function(column)
      if not column then
        return
      end
      input(('Contém em %s: '):format(column), '', function(value)
        if value ~= nil then
          M.set_filter(column, value)
        end
      end)
    end)
end

local function prompt_export()
  vim.ui.select({ 'csv', 'json' }, { prompt = 'Exportar como:' },
    function(format)
      if not format then
        return
      end
      input('Arquivo: ', state.table_entry.name .. '.' .. format,
        function(path)
          if not path or path == '' then
            return
          end
          local ok, err = M.export(format, path)
          if not ok and err and err:match('já existe')
              and vim.fn.confirm(err .. '\nSobrescrever?',
                '&Sobrescrever\n&Cancelar', 2) == 1 then
            ok, err = M.export(format, path, { overwrite = true })
          end
          notify(ok and ('exportado: ' .. path) or err,
            ok and nil or vim.log.levels.ERROR)
        end)
    end)
end

local actions = {
  prev = function() M.change_page(-1) end,
  next = function() M.change_page(1) end,
  filter = prompt_filter,
  search = function()
    input('Buscar em todas as colunas: ', state.search or '',
      function(value)
        if value ~= nil then
          M.set_search(value)
        end
      end)
  end,
  insert = prompt_insert,
  export = prompt_export,
  erd = show_erd,
}

---@param pos table getmousepos()
function M.click(pos)
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return
  end
  if vim.api.nvim_win_is_valid(pos.winid) then
    vim.api.nvim_set_current_win(pos.winid)
    pcall(vim.api.nvim_win_set_cursor, pos.winid,
      { pos.line, math.max(0, (pos.column or 1) - 1) })
  end
  if state.view == 'erd' then
    local name = state.line_table[pos.line]
    if name then
      M.open_table(name)
    end
    return
  end
  for _, range in ipairs(state.buttons[pos.line] or {}) do
    if pos.column >= range.s and pos.column <= range.e then
      actions[range.action]()
      return
    end
  end
  if pos.line == state.header_line then
    local visible = visible_columns()
    for vi, range in ipairs(state.col_ranges) do
      if pos.column >= range.s and pos.column <= range.e then
        M.toggle_order(visible[vi].name)
        return
      end
    end
    return
  end
  local row_idx, col = cell_at(pos.line, pos.column)
  if row_idx and col then
    prompt_edit(row_idx, col)
  end
end

---@param buf integer
function M.attach(buf)
  local opts = { buffer = buf, silent = true, nowait = true }
  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn,
      vim.tbl_extend('force', opts, { desc = desc }))
  end
  map('q', M.close, 'GrandoJ: fechar banco visual')
  map('<CR>', function()
    local cursor = vim.api.nvim_win_get_cursor(0)
    if state.view == 'erd' then
      local name = state.line_table[cursor[1]]
      if name then
        M.open_table(name)
      end
      return
    end
    local row_idx, col = cell_at(cursor[1], cursor[2] + 1)
    if row_idx and col then
      prompt_edit(row_idx, col)
    end
  end, 'GrandoJ: abrir tabela / editar célula')
  map('e', function()
    local cursor = vim.api.nvim_win_get_cursor(0)
    local row_idx, col = cell_at(cursor[1], cursor[2] + 1)
    if row_idx and col then
      prompt_edit(row_idx, col)
    end
  end, 'GrandoJ: editar célula')
  map('i', function()
    if state.view == 'grid' then
      prompt_insert()
    end
  end, 'GrandoJ: inserir linha')
  map('d', function()
    local cursor = vim.api.nvim_win_get_cursor(0)
    local row_idx = state.line_row[cursor[1]]
    if state.view == 'grid' and row_idx then
      M.delete_row(row_idx)
    end
  end, 'GrandoJ: apagar linha (com confirmação)')
  map('f', function()
    if state.view == 'grid' then
      prompt_filter()
    end
  end, 'GrandoJ: filtrar')
  map('/', actions.search, 'GrandoJ: buscar')
  map('n', function() M.change_page(1) end, 'GrandoJ: próxima página')
  map('p', function() M.change_page(-1) end, 'GrandoJ: página anterior')
  map('b', show_erd, 'GrandoJ: voltar às tabelas')
  map('x', function()
    if state.view == 'grid' then
      prompt_export()
    end
  end, 'GrandoJ: exportar')
  map('R', function()
    if state.view == 'grid' then
      M.load_page(state.table_entry)
      show_grid()
    else
      M.open(state.conn, state.opts)
    end
  end, 'GrandoJ: recarregar')
end

---@return table
function M.state()
  return {
    view = state.view,
    conn = state.conn,
    buf = state.buf,
    win = state.win,
    table = state.table_entry and state.table_entry.name or nil,
    page = state.page,
    total = state.total,
    rows = state.rows,
    columns = state.columns,
    filter = state.filter,
    search = state.search,
    order = state.order,
    tables = state.schema and vim.tbl_map(
      function(t) return t.name end, state.schema.tables) or {},
  }
end

---@param config table|nil
function M.setup(config)
  db().setup(config)
  vim.api.nvim_create_user_command('GrandoJDBVisual', function(cmd)
    M.open(cmd.args ~= '' and cmd.args or nil)
  end, { nargs = '?',
    desc = 'Banco visual: tabelas, relacionamentos e grade editável' })
  local ok, actions_mod = pcall(require, 'grandoj.core.actions')
  if ok then
    actions_mod.register({
      id = 'grandoj.db.visual', optional = true,
      description = 'Banco de dados: visual (tabelas e grade editável)',
      callback = function() return M.open() end,
    })
  end
  return M
end

return M
