local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code) return api.nvim_exec_lua(code, {}) end

-- Servidor HTTP local de fixture (python3, porta efêmera): ecoa
-- método/caminho/corpo/Authorization em JSON.
local server_helper = [==[
  local function start_server()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local script = dir .. '/servidor.py'
    vim.fn.writefile({
      'import json, sys',
      'from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer',
      'class H(BaseHTTPRequestHandler):',
      '    def _eco(self):',
      '        n = int(self.headers.get("Content-Length") or 0)',
      '        corpo = self.rfile.read(n).decode() if n else ""',
      '        dados = json.dumps({"method": self.command,',
      '            "path": self.path, "body": corpo,',
      '            "auth": self.headers.get("Authorization") or ""})',
      '        self.send_response(201 if self.command == "POST" else 200)',
      '        self.send_header("Content-Type", "application/json")',
      '        self.send_header("X-Teste", "ok")',
      '        self.end_headers()',
      '        self.wfile.write(dados.encode())',
      '    do_GET = _eco',
      '    do_POST = _eco',
      '    do_PUT = _eco',
      '    do_DELETE = _eco',
      '    def log_message(self, *a): pass',
      'srv = ThreadingHTTPServer(("127.0.0.1", 0), H)',
      'open(sys.argv[1], "w").write(str(srv.server_address[1]))',
      'srv.serve_forever()',
    }, script)
    local port_file = dir .. '/porta.txt'
    local job = vim.fn.jobstart({ 'python3', script, port_file })
    local ok = vim.wait(8000, function()
      return vim.fn.filereadable(port_file) == 1
    end, 50)
    if not ok then return nil, job end
    local port = tonumber(vim.fn.readfile(port_file)[1])
    return port, job
  end
]==]

describe('grandoj banco de dados e cliente http', function()
  before_each(function()
    clear()
    lua([[require('grandoj').setup({ splash = false,
      layout_restore = false })]])
  end)

  it('sqlite real: conexao privada, escrita confirmada, schema, export', function()
    local out = lua([==[
      local db = require('grandoj.db')
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, 'p')
      db.setup({ connections_path = dir .. '/conexoes.json' })
      local senha_recusada = db.save_connection({ name = 'x',
        driver = 'sqlite', path = dir .. '/a.db', password = 'segredo' })
      local ok = db.save_connection({ name = 'local', driver = 'sqlite',
        path = dir .. '/teste.db' })
      db.set_active('local')
      local stat = vim.uv.fs_stat(dir .. '/conexoes.json')
      local content = table.concat(
        vim.fn.readfile(dir .. '/conexoes.json'), '\n')
      local created = db.query('local',
        'CREATE TABLE usuarios (id INTEGER PRIMARY KEY, nome TEXT)',
        { confirmed = true })
      local inserted = db.query(nil,
        "INSERT INTO usuarios (nome) VALUES ('Ana, \"dev\"'), (NULL)",
        { confirmed = true })
      local denied, denied_err = db.query(nil,
        'DELETE FROM usuarios', { confirm = function() return false end })
      local selected = db.query(nil,
        'SELECT id, nome FROM usuarios ORDER BY id')
      local schema = db.schema('local')
      local csv = db.to_csv(selected)
      local json = db.to_json(selected)
      local exported = db.export(selected, 'csv', dir .. '/saida.csv')
      local overwrite = db.export(selected, 'csv', dir .. '/saida.csv')
      local shell, shell_err = db.query(nil, '.shell echo oi')
      local ext, ext_err = db.query(nil,
        "SELECT load_extension('x')")
      return {
        senha_recusada, ok, stat.mode % 512,
        content:find('segredo', 1, true) == nil,
        created ~= nil, inserted.message,
        denied == nil, denied_err:find('confirmação', 1, true) ~= nil,
        selected.columns, selected.row_count,
        selected.rows[1][2], selected.rows[2][2] == nil,
        schema.tables[1].name, schema.tables[1].columns[2].name,
        schema.tables[1].columns[1].pk,
        csv:find('"Ana, ""dev"""', 1, true) ~= nil,
        json:find('"nome": null', 1, true) ~= nil,
        exported, overwrite,
        shell == nil, shell_err:find('cliente', 1, true) ~= nil,
        ext == nil, ext_err:find('load_extension', 1, true) ~= nil,
        table.concat(db.format_table(selected), '\n')
          :find('Ana', 1, true) ~= nil,
        db.describe(db.active()):find('local', 1, true) ~= nil,
      }
    ]==])
    eq({ false, true, 384, true, true,
      'comando executado (2 linha(s) afetada(s) no último comando)',
      true, true, { 'id', 'nome' }, 2, 'Ana, "dev"', true,
      'usuarios', 'nome', true, true, true, true, false,
      true, true, true, true, true, true }, out)
  end)

  it('classificacao, clientes ausentes declarados e comandos', function()
    local out = lua([==[
      local db = require('grandoj.db')
      local http = require('grandoj.http_client')
      db.setup({})
      http.setup({})
      local available = db.available()
      local absent = {}
      for _, name in ipairs({ 'postgres', 'mysql' }) do
        if not available[name].found then
          local conn = { name = 'remoto', driver = name,
            host = 'localhost', database = 'app', user = 'app' }
          local result, err = db.query(conn, 'SELECT 1',
            { no_prompt = true })
          absent[#absent + 1] = result == nil
            and err:find('ausente no PATH', 1, true) ~= nil
        else
          absent[#absent + 1] = true -- cliente presente: nada a declarar
        end
      end
      local actions = require('grandoj.core.actions')
      return {
        db.classify('SELECT * FROM a'),
        db.classify("SELECT * FROM a WHERE nome = 'delete'"),
        db.classify('INSERT INTO a VALUES (1)'),
        db.classify('UPDATE a SET nome = 1'),
        db.classify('DELETE FROM a'),
        db.classify('DROP TABLE a'),
        db.classify('ALTER TABLE a ADD COLUMN x TEXT'),
        db.classify('TRUNCATE TABLE a'),
        db.classify('WITH x AS (SELECT 1) DELETE FROM a'),
        db.classify('PRAGMA table_info(a)'),
        db.classify('PRAGMA journal_mode = WAL'),
        db.classify('QUALQUER COISA'),
        absent[1], absent[2],
        table.concat(db.health_lines(), '\n')
          :find('sem download', 1, true) ~= nil,
        vim.fn.exists(':GrandoJDB'), vim.fn.exists(':GrandoJDBQuery'),
        vim.fn.exists(':GrandoJDBSchema'),
        vim.fn.exists(':GrandoJDBExport'),
        vim.fn.exists(':GrandoJHttp'), vim.fn.exists(':GrandoJHttpPanel'),
        vim.fn.exists(':GrandoJHttpSend'),
        actions.get('grandoj.db.query') ~= nil,
        actions.get('grandoj.http.panel') ~= nil,
      }
    ]==])
    eq({ 'read', 'read', 'write', 'write', 'write', 'destructive',
      'write', 'destructive', 'write', 'read', 'write', 'unknown',
      true, true, true, 2, 2, 2, 2, 2, 2, 2, true, true }, out)
  end)

  it('parse .http com variaveis mascaradas e politica de confirmacao', function()
    local out = lua([==[
      local http = require('grandoj.http_client')
      local parsed = http.parse_http(table.concat({
        '@baseUrl = http://127.0.0.1:8080',
        '@token = segredo-http-123',
        '',
        '### listar usuarios',
        'GET {{baseUrl}}/usuarios',
        'Authorization: Bearer {{token}}',
        'Accept: application/json',
        '',
        '### criar usuario',
        'POST {{baseUrl}}/usuarios',
        'Content-Type: application/json',
        '',
        '{"nome": "Ana"}',
      }, '\n'))
      local first, second = parsed.requests[1], parsed.requests[2]
      local shown = http.display_request(first)
      local resolved = http.resolve(first)
      local missing, missing_err = http.resolve(
        { method = 'GET', url = '{{baseUrl}}/{{falta}}', headers = {},
          vars = { baseUrl = 'http://localhost' } })
      return {
        #parsed.requests, first.name, first.method, second.method,
        second.body, #first.headers,
        shown:find('segredo-http-123', 1, true) == nil,
        shown:find('•••', 1, true) ~= nil,
        resolved.url, resolved.headers[1].value,
        missing == nil,
        missing_err:find('falta', 1, true) ~= nil,
        http.is_local_url('http://localhost:3000/a'),
        http.is_local_url('http://127.0.0.1/a'),
        http.is_local_url('https://api.exemplo.com/a'),
        http.needs_confirmation({ method = 'POST',
          url = 'https://api.exemplo.com/a' }),
        http.needs_confirmation({ method = 'POST',
          url = 'http://localhost:3000/a' }),
        http.needs_confirmation({ method = 'GET',
          url = 'https://api.exemplo.com/a' }),
        http.needs_confirmation({ method = 'DELETE',
          url = 'https://api.exemplo.com/a' }),
        http.validate_url('file:///etc/passwd') ~= nil,
      }
    ]==])
    eq({ 2, 'listar usuarios', 'GET', 'POST', '{"nome": "Ana"}', 2,
      true, true, 'http://127.0.0.1:8080/usuarios',
      'Bearer segredo-http-123', true, true, true, true, false,
      true, false, false, true, true }, out)
  end)

  it('parse .bru, ambiente, curl e openapi com roundtrip', function()
    local out = lua([==[
      local http = require('grandoj.http_client')
      local req = http.parse_bru(table.concat({
        'meta {',
        '  name: criar usuario',
        '  type: http',
        '  seq: 2',
        '}',
        '',
        'post {',
        '  url: {{baseUrl}}/usuarios',
        '  body: json',
        '  auth: bearer',
        '}',
        '',
        'headers {',
        '  Content-Type: application/json',
        '  ~X-Debug: 1',
        '}',
        '',
        'auth:bearer {',
        '  token: {{token}}',
        '}',
        '',
        'body:json {',
        '  {"nome": "Ana", "tags": ["a", "b"]}',
        '}',
        '',
        'script:pre-request {',
        '  bru.setVar("x", 1);',
        '}',
      }, '\n'))
      local again = http.parse_bru(http.to_bru(req))
      local env = http.parse_bru_env(table.concat({
        'vars {',
        '  baseUrl: http://127.0.0.1:8080',
        '  token: segredo-env-456',
        '}',
        '',
        'vars:secret [',
        '  token',
        ']',
      }, '\n'))
      local env_text = http.to_bru_env(env)
      local curl_req, curl_errors = http.parse_curl(
        "curl -X POST 'https://api.exemplo.com/usuarios' "
        .. "-H 'Authorization: Bearer segredo-curl-789' "
        .. "-H 'Content-Type: application/json' "
        .. "--data-raw '{\"nome\":\"Ana\"}'")
      local exported = http.to_curl(curl_req)
      local openapi, openapi_errors = http.parse_openapi(vim.json.encode({
        openapi = '3.0.0',
        servers = { { url = 'https://api.exemplo.com/v1' } },
        security = { { bearerAuth = {} } },
        components = { securitySchemes = { bearerAuth = {
          type = 'http', scheme = 'bearer' } } },
        paths = { ['/usuarios'] = {
          get = { summary = 'listar', parameters = {
            { name = 'pagina', ['in'] = 'query', required = true } } },
          post = { summary = 'criar', requestBody = { content = {
            ['application/json'] = { schema = { type = 'object',
              properties = { nome = { type = 'string' } } } } } } },
        } },
      }))
      local yaml, yaml_errors = http.parse_openapi('openapi: 3.0.0')
      return {
        req.name, req.method, req.url, req.auth.type, req.auth.token,
        req.headers[2].enabled,
        req.body:find('"Ana"', 1, true) ~= nil,
        #req.extra_blocks,
        again.method, again.url, again.auth.token,
        http.to_bru(req):find('script:pre-request', 1, true) ~= nil,
        env.baseUrl.value, env.token.secret,
        env_text:find('segredo-env-456', 1, true) == nil,
        env_text:find('vars:secret', 1, true) ~= nil,
        curl_req.method, curl_req.auth.type, curl_req.body,
        #curl_errors,
        exported:find('segredo-curl-789', 1, true) == nil,
        exported:find('•••', 1, true) ~= nil,
        #openapi, openapi[1].url, openapi[2].method,
        openapi[2].body:find('"nome"', 1, true) ~= nil,
        openapi[1].auth.token, #openapi_errors,
        #yaml, yaml_errors[1]:find('YAML', 1, true) ~= nil,
      }
    ]==])
    eq({ 'criar usuario', 'POST', '{{baseUrl}}/usuarios', 'bearer',
      '{{token}}', false, true, 1, 'POST', '{{baseUrl}}/usuarios',
      '{{token}}', true, 'http://127.0.0.1:8080', true, true, true,
      'POST', 'bearer', '{"nome":"Ana"}', 0, true, true, 2,
      'https://api.exemplo.com/v1/usuarios?pagina={{pagina}}', 'POST',
      true, '{{token}}', 0, 0, true }, out)
  end)

  it('http real em servidor local e historico sem segredo', function()
    local out = lua(server_helper .. [==[
      local http = require('grandoj.http_client')
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, 'p')
      http.setup({ history_path = dir .. '/historico.json' })
      local port, job = start_server()
      if not port then return { 'sem-servidor' } end
      local base = 'http://127.0.0.1:' .. port
      local vars = { token = 'segredo-real-321' }
      local get = http.send({ method = 'GET', url = base .. '/eco',
        headers = {}, auth = { type = 'bearer', token = '{{token}}' } },
        { vars = vars })
      local post = http.send({ method = 'POST', url = base .. '/eco',
        headers = { { name = 'Content-Type',
          value = 'application/json', enabled = true } },
        body = '{"nome":"Ana"}', auth = { type = 'none' } })
      local denied, denied_err = http.send(
        { method = 'POST', url = 'https://api.exemplo.com/x',
          headers = {}, body = '{}', auth = { type = 'none' } },
        { confirm = function() return false end })
      local history_text = table.concat(
        vim.fn.readfile(dir .. '/historico.json'), '\n')
      local formatted = table.concat(http.format_response(get), '\n')
      local header_ok = false
      for _, header in ipairs(get.headers) do
        if header.name:lower() == 'x-teste' then header_ok = true end
      end
      vim.fn.jobstop(job)
      return {
        get.status, get.body:find('/eco', 1, true) ~= nil, header_ok,
        get.duration_ms >= 0, get.size_bytes > 0,
        formatted:find('segredo-real-321', 1, true) == nil,
        post.status, post.body:find('Ana', 1, true) ~= nil,
        denied == nil,
        denied_err:find('confirmação', 1, true) ~= nil,
        #http.history(),
        history_text:find('segredo-real-321', 1, true) == nil,
        history_text:find('Authorization', 1, true) == nil,
      }
    ]==])
    eq({ 200, true, true, true, true, true, 201, true, true, true,
      2, true, true }, out)
  end)

  it('painel lateral de api com colecao, ambiente e envio', function()
    api.nvim_set_option_value('columns', 140, {})
    api.nvim_set_option_value('lines', 45, {})
    local out = lua(server_helper .. [==[
      local http = require('grandoj.http_client')
      local panel = require('grandoj.ui.http_panel')
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, 'p')
      http.setup({ history_path = dir .. '/historico.json' })
      local port, job = start_server()
      if not port then return { 'sem-servidor' } end
      local root = dir .. '/projeto'
      vim.fn.mkdir(root .. '/usuarios', 'p')
      vim.fn.mkdir(root .. '/environments', 'p')
      vim.fn.writefile({ '{"version":"1","name":"Minha API",'
        .. '"type":"collection"}' }, root .. '/bruno.json')
      vim.fn.writefile({
        'meta {', '  name: listar usuarios', '  type: http', '}',
        '', 'get {', '  url: {{baseUrl}}/eco', '  body: none',
        '  auth: bearer', '}', '',
        'auth:bearer {', '  token: {{token}}', '}',
      }, root .. '/usuarios/listar.bru')
      vim.fn.writefile({
        'vars {', '  baseUrl: http://127.0.0.1:' .. port, '}', '',
        'vars:secret [', '  token', ']',
      }, root .. '/environments/local.bru')
      panel.open(root)
      local opened = panel.state()
      local set_ok = panel.set_var('token', 'segredo-painel-654',
        { secret = true })
      local env_text = table.concat(vim.fn.readfile(
        root .. '/environments/local.bru'), '\n')
      local response = panel.send_current({ sync = true })
      local after_send = panel.state()
      local panel_text = table.concat(after_send.lines, '\n')
      local imported = panel.import_curl(
        "curl 'http://127.0.0.1:" .. port .. "/eco' "
        .. "-H 'Authorization: Bearer segredo-importado-987'")
      local imported_text = imported and table.concat(
        vim.fn.readfile(imported), '\n') or ''
      local created = panel.new_request('criar usuario', 'POST',
        '{{baseUrl}}/eco', 'usuarios')
      local exported, export_errors = panel.export_collection(
        dir .. '/exportada')
      local toggled = panel.toggle()
      vim.fn.jobstop(job)
      return {
        opened.open, opened.collection_name, opened.request_count,
        opened.env_name, opened.selected,
        table.concat(opened.lines, '\n')
          :find('listar usuarios', 1, true) ~= nil,
        set_ok, env_text:find('segredo-painel-654', 1, true) == nil,
        env_text:find('vars:secret', 1, true) ~= nil,
        response.status,
        panel_text:find('Resposta: HTTP 200', 1, true) ~= nil,
        panel_text:find('segredo-painel-654', 1, true) == nil,
        imported ~= nil,
        imported_text:find('segredo-importado-987', 1, true) == nil,
        imported_text:find('{{token}}', 1, true) ~= nil,
        created ~= nil, exported, #export_errors, toggled,
        panel.state().open,
      }
    ]==])
    eq({ true, 'Minha API', 1, 'local', 'listar usuarios', true, true,
      true, true, 200, true, true, true, true, true, true, 3, 0,
      false, false }, out)
  end)
end)
