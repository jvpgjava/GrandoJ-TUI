local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code) return api.nvim_exec_lua(code, {}) end

local server_helper = [==[
  local function start_server()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local script = dir .. '/servidor.py'
    vim.fn.writefile({
      'import json, sys, time',
      'from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer',
      'from urllib.parse import urlparse, parse_qs',
      'class H(BaseHTTPRequestHandler):',
      '    protocol_version = "HTTP/1.1"',
      '    def _eco(self):',
      '        n = int(self.headers.get("Content-Length") or 0)',
      '        corpo = self.rfile.read(n).decode("utf-8", "replace") if n else ""',
      '        u = urlparse(self.path)',
      '        if u.path == "/lento": time.sleep(3)',
      '        if u.path == "/redir":',
      '            self.send_response(302)',
      '            self.send_header("Location", "/eco")',
      '            self.send_header("Content-Length", "0")',
      '            self.end_headers(); return',
      '        dados = json.dumps({"method": self.command, "path": u.path,',
      '            "query": parse_qs(u.query), "body": corpo,',
      '            "headers": dict(self.headers)}).encode()',
      '        self.send_response(200)',
      '        self.send_header("Content-Type", "application/json")',
      '        self.send_header("X-Teste", "ok")',
      '        self.send_header("Content-Length", str(len(dados)))',
      '        self.end_headers(); self.wfile.write(dados)',
      '    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = _eco',
      '    def log_message(self, *a): pass',
      'srv = ThreadingHTTPServer(("127.0.0.1", 0), H)',
      'open(sys.argv[1], "w").write(str(srv.server_address[1]))',
      'srv.serve_forever()',
    }, script)
    local port_file = dir .. '/porta.txt'
    local job = vim.fn.jobstart({ 'python3', script, port_file })
    if not vim.wait(8000, function()
      return vim.fn.filereadable(port_file) == 1
    end, 50) then
      return nil, job
    end
    return tonumber(vim.fn.readfile(port_file)[1]), job
  end
]==]

describe('grandoj cliente http auditoria', function()
  before_each(function()
    clear()
    lua([[require('grandoj').setup({ splash = false,
      layout_restore = false })]])
  end)

  it('metodos, auth, form, multipart, redirect, timeout e erro', function()
    local out = lua(server_helper .. [==[
      local http = require('grandoj.http_client')
      local port, job = start_server()
      local base = 'http://127.0.0.1:' .. port
      local function eco(req, opts)
        local r, err = http.send(req, opts or { record = false })
        if not r then return nil, err end
        return r, vim.json.decode(r.body)
      end
      local methods = {}
      for _, m in ipairs({ 'GET', 'POST', 'PUT', 'PATCH', 'DELETE' }) do
        local _, j = eco({ method = m, url = base .. '/eco?x=1',
          body = m ~= 'GET' and '{"a":1}' or '' })
        methods[#methods + 1] = j and j.method
      end
      local _, bearer = eco({ method = 'GET', url = base .. '/eco',
        auth = { type = 'bearer', token = 'segredo123' } })
      local _, basic = eco({ method = 'GET', url = base .. '/eco',
        auth = { type = 'basic', username = 'joao',
          password = 'senha123' } })
      local bru = http.parse_bru(table.concat({
        'meta {', '  name: Form', '}', '',
        'post {', '  url: ' .. base .. '/eco',
        '  body: form-urlencoded', '}', '',
        'body:form-urlencoded {', '  nome: João Silva',
        '  obs: a&b=c', '}',
      }, '\n'))
      local _, form = eco(bru)
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, 'p')
      vim.fn.writefile({ 'conteudo-do-arquivo' }, dir .. '/anexo.txt')
      local multi = http.parse_bru(table.concat({
        'meta {', '  name: Multi', '}', '',
        'post {', '  url: ' .. base .. '/eco',
        '  body: multipart-form', '}', '',
        'body:multipart-form {', '  descricao: teste',
        '  arquivo: @file(' .. dir .. '/anexo.txt)', '}',
      }, '\n'))
      local _, multi_j = eco(multi)
      local query = http.parse_bru(table.concat({
        'meta {', '  name: Q', '}', '',
        'get {', '  url: ' .. base .. '/eco', '}', '',
        'params:query {', '  q: João Silva', '}',
      }, '\n'))
      local _, query_j = eco(query)
      local key = http.parse_bru(table.concat({
        'meta {', '  name: K', '}', '',
        'get {', '  url: ' .. base .. '/eco', '  auth: apikey', '}', '',
        'auth:apikey {', '  key: api_key', '  value: chave123',
        '  placement: queryparams', '}',
      }, '\n'))
      local _, key_j = eco(key)
      local redir = http.send({ method = 'GET', url = base .. '/redir' },
        { record = false })
      local followed = http.send({ method = 'GET',
        url = base .. '/redir', follow = true }, { record = false })
      local slow, slow_err = http.send({ method = 'GET',
        url = base .. '/lento' }, { record = false, timeout_ms = 1000 })
      local refused, refused_err = http.send({ method = 'GET',
        url = 'http://127.0.0.1:18999/x' },
        { record = false, timeout_ms = 3000 })
      vim.fn.jobstop(job)
      return {
        table.concat(methods, ','),
        bearer.headers.Authorization,
        basic.headers.Authorization:find('^Basic ') ~= nil,
        form.body,
        multi_j.body:find('conteudo-do-arquivo', 1, true) ~= nil,
        query_j.query.q[1],
        key_j.query.api_key[1],
        key_j.headers.api_key == nil,
        redir.status, followed.status,
        slow == nil, slow_err:find('tempo esgotado', 1, true) ~= nil,
        refused == nil,
        refused_err:find('não conectou', 1, true) ~= nil,
      }
    ]==])
    eq({ 'GET,POST,PUT,PATCH,DELETE', 'Bearer segredo123', true,
      'nome=Jo%C3%A3o+Silva&obs=a%26b%3Dc', true, 'João Silva',
      'chave123', true, 302, 200, true, true, true, true }, out)
  end)

  it('curl/openapi importar exportar sem segredo e historico', function()
    local out = lua(server_helper .. [==[
      local http = require('grandoj.http_client')
      local port, job = start_server()
      local base = 'http://127.0.0.1:' .. port
      local imported = http.parse_curl(
        "curl --data-urlencode 'nome=João Silva' " .. base .. '/eco')
      local spec = http.to_openapi({
        { name = 'Listar', method = 'GET', url = base .. '/eco?q=ola',
          auth = { type = 'bearer', token = 'segredo123' } },
        { name = 'Criar', method = 'POST', url = base .. '/eco',
          headers = { { name = 'Content-Type',
            value = 'application/json' } },
          body = '{"nome":"Ana","token":"segredo123"}' },
      }, { title = 'Teste' })
      local decoded = vim.json.decode(spec)
      local roundtrip = http.parse_openapi(spec)
      http.clear_history()
      http.send({ method = 'GET', url = base .. '/eco?token=x',
        auth = { type = 'bearer', token = 'segredo123' } },
        { vars = { token = { value = 'segredo123', secret = true } } })
      local history = vim.json.encode(http.history())
      vim.fn.jobstop(job)
      return {
        imported.method, imported.body,
        spec:find('segredo123', 1, true) == nil,
        decoded.openapi, decoded.paths['/eco'].get.summary,
        decoded.components.securitySchemes.bearerAuth.scheme,
        #roundtrip, roundtrip[1].auth.type,
        history:find('segredo123', 1, true) == nil,
        http.url_encode('a b&c={{token}}'),
      }
    ]==])
    eq({ 'POST', 'nome=Jo%C3%A3o+Silva', true, '3.0.3', 'Listar',
      'bearer', 2, 'bearer', true, 'a+b%26c%3D{{token}}' }, out)
  end)
end)
