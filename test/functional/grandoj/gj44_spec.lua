local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local preamble = [==[
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  local db = require('grandoj.db')
  db.setup({ connections_path = dir .. '/conns.json' })
  local file = dir .. '/loja.db'
  assert(db.save_connection(
    { name = 'loja', driver = 'sqlite', path = file }))
  assert(db.set_active('loja'))
  local function exec(sql)
    local result, err = db.query('loja', sql, { confirmed = true })
    assert(result, err)
    return result
  end
  exec([[CREATE TABLE clientes (
    id INTEGER PRIMARY KEY, nome TEXT NOT NULL, cidade TEXT)]])
  exec([[CREATE TABLE pedidos (
    id INTEGER PRIMARY KEY,
    cliente_id INTEGER NOT NULL REFERENCES clientes(id),
    produto TEXT, total REAL)]])
  exec([[INSERT INTO clientes (id, nome, cidade) VALUES
    (1, 'Ana', 'Porto Alegre'), (2, 'Beto', 'Canoas'),
    (3, 'Cida', 'Porto Alegre')]])
  exec([[INSERT INTO pedidos (id, cliente_id, produto, total) VALUES
    (10, 1, 'Teclado', 199.9), (11, 2, 'Mouse', 89.9)]])
  local visual = require('grandoj.db_visual')
]==]

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj banco visual', function()
  before_each(function()
    clear()
  end)

  it('ERD desenha tabelas com PK, FK e relacionamentos', function()
    local out = lua([[
      local ok, err = visual.open('loja')
      assert(ok, err)
      local lines = vim.api.nvim_buf_get_lines(
        visual.state().buf, 0, -1, false)
      local text = table.concat(lines, '\n')
      return {
        view = visual.state().view,
        tables = visual.state().tables,
        box = text:find('┌', 1, true) ~= nil,
        pk = text:find('id INTEGER [PK]', 1, true) ~= nil,
        fk = text:find('FK→clientes', 1, true) ~= nil,
        rel = text:find('pedidos.cliente_id ──▶ clientes.id',
          1, true) ~= nil,
      }
    ]])
    eq('erd', out.view)
    eq({ 'clientes', 'pedidos' }, out.tables)
    eq(true, out.box)
    eq(true, out.pk)
    eq(true, out.fk)
    eq(true, out.rel)
  end)

  it('grade pagina, filtra, busca, ordena e exporta', function()
    local out = lua([[
      assert(visual.open('loja', { page_size = 2 }))
      assert(visual.open_table('clientes', { page_size = 2 }))
      local page1 = #visual.state().rows
      assert(visual.change_page(1))
      local page2 = #visual.state().rows
      assert(visual.set_filter('cidade', 'Porto'))
      local filtered = visual.state().total
      assert(visual.set_filter(nil))
      assert(visual.set_search('Beto'))
      local searched = visual.state().total
      assert(visual.set_search(nil))
      assert(visual.toggle_order('nome'))
      assert(visual.toggle_order('nome'))
      local first_desc = visual.state().rows[1][2]
      local csv = dir .. '/clientes.csv'
      local ok, err = visual.export('csv', csv)
      assert(ok, err)
      return {
        page1 = page1, page2 = page2, filtered = filtered,
        searched = searched, first_desc = first_desc,
        csv = table.concat(vim.fn.readfile(csv), '\n'),
      }
    ]])
    eq(2, out.page1)
    eq(1, out.page2)
    eq(2, out.filtered)
    eq(1, out.searched)
    eq('Cida', out.first_desc)
    eq(true, out.csv:find('Ana', 1, true) ~= nil)
  end)

  it('editar, inserir e apagar passam por preview e confirmação',
    function()
      local out = lua([[
        assert(visual.open('loja'))
        assert(visual.open_table('clientes'))
        local previews = {}
        local opts = { confirm = function(msg)
          previews[#previews + 1] = msg
          return true
        end }
        assert(visual.edit_cell(1, 'cidade', 'Gravataí', opts))
        assert(visual.insert_row(
          { nome = 'Duda', cidade = 'Esteio' }, opts))
        local after_insert = visual.state().total
        local refused, rerr = visual.delete_row(2,
          { confirm = function() return false end })
        local still = visual.state().total
        assert(visual.delete_row(2, opts))
        local rows = exec(
          'SELECT nome, cidade FROM clientes ORDER BY id').rows
        return {
          previews = previews, after_insert = after_insert,
          refused = refused == nil, rerr = rerr, still = still,
          total = visual.state().total, rows = rows,
        }
      ]])
      eq(4, out.after_insert)
      eq(true, out.refused)
      eq(4, out.still)
      eq(3, out.total)
      eq('Gravataí', out.rows[1][2])
      eq(true, out.previews[1]:find(
        "UPDATE \"clientes\" SET \"cidade\" = 'Gravataí' "
          .. 'WHERE "id" = \'1\'', 1, true) ~= nil)
      eq(true, out.previews[2]:find('INSERT INTO "clientes"',
        1, true) ~= nil)
      eq(true, out.previews[3]:find('DELETE FROM "clientes"',
        1, true) ~= nil)
    end)

  it('clique na tabela abre a grade e SQL é escapado', function()
    local out = lua([[
      assert(visual.open('loja'))
      local buf = visual.state().buf
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      local target
      for i, line in ipairs(lines) do
        if line:find('clientes', 1, true) then
          target = i
          break
        end
      end
      visual.click({ winid = visual.state().win, line = target,
        column = 3 })
      local sql = visual.build_update('postgres',
        { name = 't', type = 'table',
          columns = { { name = 'id', pk = true } } },
        { '1' }, { 'id' }, 'nome', "O'Brien")
      local mysql = visual.quote_ident('mysql', 'a`b')
      return {
        view = visual.state().view, table = visual.state().table,
        sql = sql, mysql = mysql,
      }
    ]])
    eq('grid', out.view)
    eq('clientes', out.table)
    eq(true, out.sql:find("'O''Brien'", 1, true) ~= nil)
    eq('`a``b`', out.mysql)
  end)
end)
