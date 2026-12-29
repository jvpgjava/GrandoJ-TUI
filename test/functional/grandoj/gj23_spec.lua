local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local fake = vim.fn.getcwd() .. '/test/functional/grandoj/fake_ai.py'

-- Preâmbulo: provedor falso local, workspace temporário e setup.
local preamble = ([[
  local fake = %q
  local function start_fake()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local port_file, state_file = dir .. '/port', dir .. '/state.json'
    local job = vim.fn.jobstart({ 'python3', fake, port_file, state_file })
    local ok = vim.wait(5000, function()
      return vim.fn.filereadable(port_file) == 1
    end)
    assert(ok, 'provedor falso não subiu')
    local port = vim.fn.readfile(port_file)[1]
    return {
      job = job, dir = dir, state_file = state_file,
      base_url = 'http://127.0.0.1:' .. port .. '/v1',
    }
  end
  local function read_state(server)
    local f = io.open(server.state_file, 'r')
    if not f then return { count = 0 } end
    local content = f:read('*a') f:close()
    return vim.json.decode(content)
  end
  local function workspace(trusted)
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, 'p')
    vim.fn.writefile({ '{}' }, root .. '/package.json')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    if trusted then
      require('grandoj.workspace.trust').allow(root)
    end
    return root
  end
  local function setup_ai(server, extra)
    vim.env.GRANDOJ_AI_API_KEY = 'chave-falsa-de-teste'
    local ai = { enabled = true, provider = 'openai', base_url = server.base_url,
      model = 'fake-ok' }
    for k, v in pairs(extra or {}) do ai[k] = v end
    require('grandoj.core').setup({
      splash = false, layout_restore = false, ai = ai })
    return require('grandoj.ai')
  end
  local function await()
    local ok = vim.wait(8000, function() return _G.done end)
    assert(ok, 'pedido de IA não terminou')
    return _G.result
  end
  local function callbacks()
    _G.done, _G.result, _G.deltas = false, nil, {}
    return {
      on_delta = function(delta) _G.deltas[#_G.deltas + 1] = delta end,
      on_done = function(result)
        _G.result = { ok = true, text = result.text, usage = result.usage }
        _G.done = true
      end,
      on_error = function(message, kind)
        _G.result = { ok = false, message = message, kind = kind }
        _G.done = true
      end,
    }
  end
  local yes = function() return true end
]]):format(fake)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj ia', function()
  before_each(function()
    clear()
  end)

  it('desligada por padrão: painel explica e nenhuma rede é chamada', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      local ai = setup_ai(server, { enabled = false })
      local handle, err = ai.chat('oi', { callbacks = callbacks() })
      require('grandoj.ui.layout').open_bottom('ia')
      local buf = vim.api.nvim_get_current_buf()
      local lines = table.concat(
        vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      return {
        handle = handle, err = err, enabled = ai.enabled(),
        count = read_state(server).count,
        filetype = vim.bo[buf].filetype,
        panel_says_off = lines:find('desligada', 1, true) ~= nil,
        health = table.concat(ai.health_lines(), '\n'),
      }
    ]])
    eq(nil, out.handle)
    eq(true, out.err:find('desligada', 1, true) ~= nil)
    eq(false, out.enabled)
    eq(0, out.count)
    eq('grandoj-ia', out.filetype)
    eq(true, out.panel_says_off)
    eq(nil, out.health:find('chave-falsa', 1, true))
  end)

  it('streaming com consentimento uma vez, uso e custo informados', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      local ai = setup_ai(server)
      local confirms, summary = 0, ''
      local confirm = function(text)
        confirms = confirms + 1 summary = text return true
      end
      local handle = ai.chat('explique recursão',
        { callbacks = callbacks(), confirm = confirm })
      local first = await()
      local deltas = #_G.deltas
      ai.chat('e de novo', { callbacks = callbacks(), confirm = confirm })
      local second = await()
      local state = read_state(server)
      return {
        handle = handle ~= nil, text = first.text, deltas = deltas,
        usage = first.usage, confirms = confirms,
        summary_says = summary:find('sai da máquina', 1, true) ~= nil,
        second_ok = second.ok, count = state.count,
        auth = state.auth_present,
        consent = ai.status().consent,
      }
    ]])
    eq(true, out.handle)
    eq('resposta falsa em partes', out.text)
    eq(true, out.deltas >= 2)
    eq(18, out.usage.total_tokens)
    eq(0.001, out.usage.cost)
    eq(1, out.confirms)
    eq(true, out.summary_says)
    eq(true, out.second_ok)
    eq(2, out.count)
    eq(true, out.auth)
    eq(true, out.consent)
  end)

  it('erro do provedor é honesto e nunca vaza a chave', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      local ai = setup_ai(server, { model = 'fake-erro' })
      ai.chat('oi', { callbacks = callbacks(), confirm = yes })
      local result = await()
      return {
        ok = result.ok, kind = result.kind, message = result.message,
        health = table.concat(ai.health_lines(), '\n'),
      }
    ]])
    eq(false, out.ok)
    eq('http', out.kind)
    eq(true, out.message:find('HTTP 500', 1, true) ~= nil)
    eq(nil, out.message:find('chave-falsa', 1, true))
    eq(nil, out.health:find('chave-falsa', 1, true))
  end)

  it('cancelamento e timeout param o pedido', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      local ai = setup_ai(server, { model = 'fake-lento' })
      local handle = ai.chat('demora',
        { callbacks = callbacks(), confirm = yes })
      vim.wait(5000, function() return #_G.deltas >= 1 end)
      local cancelled = handle.cancel()
      local first = await()
      ai.chat('demora de novo', { callbacks = callbacks(),
        confirm = yes, timeout_ms = 700 })
      local second = await()
      return {
        cancelled = cancelled, first_kind = first.kind,
        second_kind = second.kind, second_message = second.message,
        running = ai.is_running(),
      }
    ]])
    eq(true, out.cancelled)
    eq('cancelled', out.first_kind)
    eq('timeout', out.second_kind)
    eq(true, out.second_message:find('tempo esgotado', 1, true) ~= nil)
    eq(false, out.running)
  end)

  it('refatorar mostra diff e só aplica com confirmação', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      local ai = setup_ai(server)
      vim.cmd('enew')
      vim.bo.filetype = 'lua'
      vim.api.nvim_buf_set_lines(0, 0, -1, false,
        { 'local x = 1', 'return x' })
      vim.fn.setpos("'<", { 0, 1, 1, 0 })
      vim.fn.setpos("'>", { 0, 2, 8, 0 })
      ai.refactor({ callbacks = callbacks(), confirm = yes })
      local result = await()
      local before = table.concat(
        vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
      local preview = table.concat(ai.preview_lines(), '\n')
      local applied_ok, applied_msg = ai.apply_preview()
      local after = table.concat(
        vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
      -- descartar também não toca o buffer
      vim.fn.setpos("'<", { 0, 1, 1, 0 })
      vim.fn.setpos("'>", { 0, 2, 8, 0 })
      ai.refactor({ callbacks = callbacks(), confirm = yes })
      await()
      local discarded = ai.discard_preview()
      local final = table.concat(
        vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
      return {
        ok = result.ok, before = before, preview = preview,
        applied_ok = applied_ok, applied_msg = applied_msg,
        after = after, discarded = discarded, final = final,
      }
    ]])
    eq(true, out.ok)
    eq('local x = 1\nreturn x', out.before)
    eq(true, out.preview:find('-local x = 1', 1, true) ~= nil)
    eq(true, out.preview:find('+local x = 2', 1, true) ~= nil)
    eq(true, out.applied_ok)
    eq('local x = 2\nreturn x', out.after)
    eq(true, out.discarded)
    eq('local x = 2\nreturn x', out.final)
  end)

  it('completar é sob demanda: digitar não envia, preview não insere', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      local ai = setup_ai(server)
      vim.cmd('enew')
      vim.bo.filetype = 'lua'
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'local total = 40' })
      vim.api.nvim_win_set_cursor(0, { 1, 16 })
      vim.api.nvim_feedkeys('A + 2', 'xt', false)
      vim.wait(200)
      local count_typing = read_state(server).count
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'local total = 40' })
      vim.api.nvim_win_set_cursor(0, { 1, 16 })
      ai.complete({ callbacks = callbacks(), confirm = yes })
      local result = await()
      local before = vim.api.nvim_buf_get_lines(0, 0, -1, false)[1]
      local applied = ai.apply_preview()
      local after = vim.api.nvim_buf_get_lines(0, 0, -1, false)[1]
      return {
        count_typing = count_typing, ok = result.ok,
        before = before, applied = applied, after = after,
      }
    ]])
    eq(0, out.count_typing)
    eq(true, out.ok)
    eq('local total = 40', out.before)
    eq(true, out.applied)
    eq('local total = 40 + 1', out.after)
  end)

  it('gerar teste e explicar erro; chat só manda contexto escolhido', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      local ai = setup_ai(server)
      vim.cmd('enew')
      vim.bo.filetype = 'lua'
      vim.api.nvim_buf_set_lines(0, 0, -1, false,
        { 'local function soma(a, b) return a + b end', 'soma(1)' })
      vim.fn.setpos("'<", { 0, 1, 1, 0 })
      vim.fn.setpos("'>", { 0, 1, 40, 0 })
      ai.generate_test({ callbacks = callbacks(), confirm = yes })
      local test_result = await()
      local preview_kind = ai.current_preview().kind
      local buffers_before = #vim.api.nvim_list_bufs()
      local applied_ok = ai.apply_preview()
      local buffers_after = #vim.api.nvim_list_bufs()
      ai.discard_preview()
      -- explicar erro usa o diagnóstico, não o arquivo inteiro
      local ns = vim.api.nvim_create_namespace('gj23')
      vim.diagnostic.set(ns, 0, { {
        lnum = 1, col = 0, severity = vim.diagnostic.severity.ERROR,
        message = 'argumento faltando', source = 'teste' } })
      vim.api.nvim_win_set_cursor(0, { 2, 0 })
      ai.explain({ source = 'error', callbacks = callbacks(),
        confirm = yes })
      local explain_result = await()
      local explain_body = vim.json.encode(read_state(server).last_body)
      -- chat sem contexto não leva a seleção; com seleção, leva
      ai.chat('oi', { context = 'none', callbacks = callbacks(),
        confirm = yes })
      await()
      local none_body = vim.json.encode(read_state(server).last_body)
      ai.chat('oi', { context = 'selection', callbacks = callbacks(),
        confirm = yes })
      await()
      local sel_body = vim.json.encode(read_state(server).last_body)
      return {
        test_ok = test_result.ok, preview_kind = preview_kind,
        applied_ok = applied_ok,
        buffers_grew = buffers_after > buffers_before,
        explain_ok = explain_result.ok,
        explain_has_diag = explain_body:find('argumento faltando', 1, true) ~= nil,
        none_has_code = none_body:find('function soma', 1, true) ~= nil,
        sel_has_code = sel_body:find('function soma', 1, true) ~= nil,
      }
    ]])
    eq(true, out.test_ok)
    eq('test', out.preview_kind)
    eq(true, out.applied_ok)
    eq(true, out.buffers_grew)
    eq(true, out.explain_ok)
    eq(true, out.explain_has_diag)
    eq(false, out.none_has_code)
    eq(true, out.sel_has_code)
  end)

  it('workspace não confiável exige confirmação por pedido', function()
    local out = lua([[
      local server = start_fake()
      workspace(false)
      local ai = setup_ai(server)
      local handle, err = ai.chat('oi', {
        callbacks = callbacks(), confirm = yes,
        confirm_untrusted = function() return false end })
      local count_refused = read_state(server).count
      ai.chat('oi', { callbacks = callbacks(), confirm = yes,
        confirm_untrusted = yes })
      local result = await()
      return {
        handle = handle, err = err, count_refused = count_refused,
        ok = result.ok, count_after = read_state(server).count,
      }
    ]])
    eq(nil, out.handle)
    eq(true, out.err:find('não confiável', 1, true) ~= nil)
    eq(0, out.count_refused)
    eq(true, out.ok)
    eq(1, out.count_after)
  end)

  it('Lite não tem IA mesmo com configuração pedindo', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      vim.env.GRANDOJ_AI_API_KEY = 'chave-falsa-de-teste'
      require('grandoj.core').setup({
        splash = false, layout_restore = false, mode = 'lite',
        ai = { enabled = true, provider = 'openai', base_url = server.base_url,
          model = 'fake-ok' } })
      local ai = require('grandoj.ai')
      local handle, err = ai.chat('oi', { callbacks = callbacks() })
      local actions = require('grandoj.core.actions')
      local config = require('grandoj.core').state().config
      return {
        enabled = ai.enabled(), handle = handle, err = err,
        count = read_state(server).count,
        action_enabled = actions.is_enabled(
          actions.get('grandoj.ai.panel'), config.optional_features),
        health = table.concat(ai.health_lines(), '\n'),
      }
    ]])
    eq(false, out.enabled)
    eq(nil, out.handle)
    eq(true, out.err:find('Lite', 1, true) ~= nil)
    eq(0, out.count)
    eq(false, out.action_enabled)
    eq(true, out.health:find('Lite', 1, true) ~= nil)
  end)

  it('chave só de env ou arquivo 0600; URL insegura é recusada', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      local key_file = vim.fn.tempname()
      vim.fn.writefile({ 'chave-de-arquivo' }, key_file)
      vim.uv.fs_chmod(key_file, 420) -- 0644
      local ai = setup_ai(server, { api_key_file = key_file })
      local open_key, open_err = ai.api_key(ai.config())
      vim.uv.fs_chmod(key_file, 384) -- 0600
      local private_key, source = ai.api_key(ai.config())
      local _, http_err = ai.validate_base_url('http://api.exemplo.com/v1')
      local _, cred_err = ai.validate_base_url(
        'https://usuario:segredo@api.exemplo.com/v1')
      local host = ai.validate_base_url('https://api.exemplo.com/v1')
      return {
        open_key = open_key, open_err = open_err,
        private_ok = private_key == 'chave-de-arquivo', source = source,
        http_err = http_err, cred_err = cred_err, host = host,
      }
    ]])
    eq(nil, out.open_key)
    eq(true, out.open_err:find('0600', 1, true) ~= nil)
    eq(true, out.private_ok)
    eq('arquivo privado', out.source)
    eq(true, out.http_err:find('https', 1, true) ~= nil)
    eq(true, out.cred_err:find('credencial', 1, true) ~= nil)
    eq('api.exemplo.com', out.host)
  end)

  it('ações, atalhos e comando registrados', function()
    local out = lua([[
      local server = start_fake()
      workspace(true)
      setup_ai(server, { enabled = false })
      local actions = require('grandoj.core.actions')
      local ids = {}
      for _, action in ipairs(actions.list()) do
        if action.id:match('^grandoj%.ai%.') then
          ids[#ids + 1] = action.id
        end
      end
      table.sort(ids)
      local mapped = {}
      for _, map in ipairs(vim.api.nvim_get_keymap('n')) do
        mapped[map.lhs] = true
      end
      return {
        ids = ids,
        alt7 = mapped['<M-7>'] == true,
        command = vim.fn.exists(':GrandoJAI'),
      }
    ]])
    eq(13, #out.ids)
    eq(true, out.alt7)
    eq(2, out.command)
  end)
end)
