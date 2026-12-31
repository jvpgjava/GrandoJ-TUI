local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local fake = vim.fn.getcwd() .. '/test/functional/grandoj/fake_creatingj.py'

local preamble = ([[
  local fake = %q
  local function start_fake()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local port_file, state_file = dir .. '/port', dir .. '/state.json'
    vim.fn.jobstart({ 'python3', fake, port_file, state_file })
    assert(vim.wait(5000, function()
      return vim.fn.filereadable(port_file) == 1
    end), 'CreatingJ falso não subiu')
    return {
      state_file = state_file,
      base_url = 'http://127.0.0.1:' .. vim.fn.readfile(port_file)[1],
    }
  end
  local function read_state(server)
    local f = io.open(server.state_file, 'r')
    if not f then return { count = 0, paths = {} } end
    local content = f:read('*a') f:close()
    return vim.json.decode(content)
  end
  local function setup(server)
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, 'p')
    vim.fn.writefile({ '{}' }, root .. '/package.json')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    require('grandoj.workspace.trust').allow(root)
    require('grandoj.core').setup({
      splash = false, layout_restore = false,
      ai = { base_url = server.base_url } })
    return require('grandoj.ai')
  end
  local yes = function() return true end
]]):format(fake)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj ia creatingj', function()
  before_each(function()
    clear()
  end)

  it('preset padrão aponta para a API pública do CreatingJ', function()
    local out = lua([[
      require('grandoj.core').setup({ splash = false })
      local ai = require('grandoj.ai')
      return { base_url = ai.config().base_url, host = ai.status().host }
    ]])
    eq('https://api-creatingj.jgnx.com.br', out.base_url)
    eq('api-creatingj.jgnx.com.br', out.host)
  end)

  it('ligada por padrão, sem login nenhuma chamada acontece', function()
    local out = lua([[
      local server = start_fake()
      local ai = setup(server)
      local handle, err = ai.chat('oi', {
        confirm = yes,
        callbacks = { on_error = function() end },
      })
      require('grandoj.ui.layout').open_bottom('ia')
      local buf = vim.api.nvim_get_current_buf()
      local lines = table.concat(
        vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      return {
        handle = handle, err = err, enabled = ai.enabled(),
        provider = ai.status().provider,
        logged_in = ai.status().logged_in,
        count = read_state(server).count,
        panel_login = lines:find('Faça login', 1, true) ~= nil,
      }
    ]])
    eq(nil, out.handle)
    eq(true, out.err:find('login', 1, true) ~= nil)
    eq(true, out.enabled)
    eq('creatingj', out.provider)
    eq(false, out.logged_in)
    eq(0, out.count)
    eq(true, out.panel_login)
  end)

  it('login guarda sessão privada, chat streama e logout apaga', function()
    local out = lua([[
      local server = start_fake()
      local ai = setup(server)
      local bad_ok, bad_msg = ai.login('joao@creatingj.dev', 'errada')
      local ok, msg = ai.login('joao@creatingj.dev', 'senha-falsa')
      local session_file = vim.fn.stdpath('state')
        .. '/grandoj-creatingj-session.json'
      local stat = vim.uv.fs_stat(session_file)
      local f = io.open(session_file, 'r')
      local saved = f:read('*a') f:close()
      _G.done, _G.result = false, nil
      local handle = ai.chat('explique recursão', {
        confirm = yes,
        callbacks = {
          on_done = function(result)
            _G.result = result _G.done = true
          end,
          on_error = function(message)
            _G.result = { error = message } _G.done = true
          end,
        },
      })
      assert(handle, 'chat não iniciou')
      assert(vim.wait(8000, function() return _G.done end),
        'chat não terminou')
      local state = read_state(server)
      local health = table.concat(ai.health_lines(), '\n')
      local had = ai.logout()
      return {
        bad_ok = bad_ok, bad_msg = bad_msg, ok = ok, msg = msg,
        mode = stat and stat.mode % 512 or -1,
        password_saved = saved:find('senha-falsa', 1, true) ~= nil,
        text = _G.result.text, error = _G.result.error,
        total = _G.result.usage and _G.result.usage.total_tokens,
        paths = state.paths, auth = state.auth_present,
        health_has_token = health:find('token-falso', 1, true) ~= nil,
        health_login = health:find('joao@creatingj.dev', 1, true) ~= nil,
        had = had,
        session_gone = vim.fn.filereadable(session_file) == 0,
        logged_after = ai.status().logged_in,
      }
    ]])
    eq(false, out.bad_ok)
    eq(true, out.bad_msg:find('inválidos', 1, true) ~= nil)
    eq(true, out.ok)
    eq(384, out.mode) -- 0600
    eq(false, out.password_saved)
    eq('Resposta CreatingJ', out.text)
    eq(12, out.total)
    eq(true, out.auth)
    eq('/api/v1/conversations/conv-1/messages/stream', out.paths[#out.paths])
    eq(false, out.health_has_token)
    eq(true, out.health_login)
    eq(true, out.had)
    eq(true, out.session_gone)
    eq(false, out.logged_after)
  end)

  it('sem sessão foca [Entrar]; clique/L pede login, cancelar sem spam', function()
    local out = lua([[
      local server = start_fake()
      local ai = setup(server)
      local layout = require('grandoj.ui.layout')
      local ui = require('grandoj.ui.ai')
      local prompts = {}
      local answers = { false, false, 'sem-arroba',
        'joao@creatingj.dev' }
      vim.ui.input = function(opts, cb)
        prompts[#prompts + 1] = opts.prompt
        local answer = table.remove(answers, 1)
        cb(answer or nil)
      end
      vim.fn.inputsecret = function(prompt)
        prompts[#prompts + 1] = prompt
        return 'senha-falsa'
      end
      local function panel_text()
        return table.concat(ui.state().lines, '\n')
      end
      local function click_entrar()
        for i, line in ipairs(ui.state().lines) do
          local col = line:find('[Entrar]', 1, true)
          if col then
            ui.click({ winid = ui.state().win, line = i,
              column = col + 2 })
            return
          end
        end
        error('[Entrar] não encontrado')
      end
      -- abrir sem sessão: foco no [Entrar], nenhum prompt,
      -- compositor desabilitado (sem Enviar/Anexar, não editável)
      layout.strip_activate('ia')
      local opened = {
        prompts = #prompts,
        cursor_line = vim.api.nvim_win_get_cursor(0)[1],
        login_line = ui.state().login_line,
        mode = vim.api.nvim_get_mode().mode,
        modifiable = vim.bo[ui.state().buf].modifiable,
        has_send = panel_text():find('[Enviar]', 1, true) ~= nil,
        has_attach = panel_text():find('[Anexar]', 1, true) ~= nil,
        hint = panel_text():find('L entrar', 1, true) ~= nil,
      }
      -- clicar [Entrar] e cancelar duas vezes: sem spam
      click_entrar()
      click_entrar()
      local after_cancel = {
        prompts = #prompts,
        count = read_state(server).count,
        logged_in = ai.status().logged_in,
        cancelled = panel_text():find('login cancelado', 1, true)
          ~= nil,
        cursor_line = vim.api.nvim_win_get_cursor(0)[1],
        login_line = ui.state().login_line,
      }
      -- L com email inválido: erro legível no cartão
      vim.api.nvim_feedkeys('L', 'mx', false)
      local after_bad = {
        prompts = #prompts,
        error = ui.state().login_error,
        in_panel = panel_text():find('Email inválido', 1, true)
          ~= nil,
      }
      -- L com email certo: senha mascarada e login entra
      vim.api.nvim_feedkeys('L', 'mx', false)
      local after_login = {
        prompts = #prompts, secret = prompts[#prompts],
        logged_in = ai.status().logged_in,
        count = read_state(server).count,
        error = ui.state().login_error,
        modifiable = vim.bo[ui.state().buf].modifiable,
        has_send = panel_text():find('[Enviar]', 1, true) ~= nil,
      }
      -- logado: fechar e reabrir não pede login
      layout.strip_activate('ia')
      layout.strip_activate('ia')
      local prompts_logged = #prompts
      -- logout: reabrir foca [Entrar] sem prompt automático
      ui.logout()
      layout.strip_activate('ia')
      layout.strip_activate('ia')
      return {
        opened = opened, after_cancel = after_cancel,
        after_bad = after_bad, after_login = after_login,
        prompts_logged = prompts_logged,
        prompts_after_logout = #prompts,
        logged_final = ai.status().logged_in,
        final_cursor = vim.api.nvim_win_get_cursor(0)[1],
        final_login_line = ui.state().login_line,
      }
    ]])
    eq(0, out.opened.prompts)
    eq(out.opened.login_line, out.opened.cursor_line)
    eq('n', out.opened.mode)
    eq(false, out.opened.modifiable)
    eq(false, out.opened.has_send)
    eq(false, out.opened.has_attach)
    eq(true, out.opened.hint)
    eq(2, out.after_cancel.prompts)
    eq(0, out.after_cancel.count)
    eq(false, out.after_cancel.logged_in)
    eq(false, out.after_cancel.cancelled)
    eq(out.after_cancel.login_line, out.after_cancel.cursor_line)
    eq(3, out.after_bad.prompts)
    eq(true, out.after_bad.in_panel)
    eq('Senha CreatingJ: ', out.after_login.secret)
    eq(true, out.after_login.logged_in)
    eq(true, out.after_login.count >= 1)
    eq(nil, out.after_login.error)
    eq(true, out.after_login.modifiable)
    eq(true, out.after_login.has_send)
    eq(out.after_login.prompts, out.prompts_logged)
    eq(out.after_login.prompts, out.prompts_after_logout)
    eq(false, out.logged_final)
    eq(out.final_login_line, out.final_cursor)
  end)

  it('sessão expirada é recusada sem chamar a rede', function()
    local out = lua([[
      local server = start_fake()
      local ai = setup(server)
      local session_file = vim.fn.stdpath('state')
        .. '/grandoj-creatingj-session.json'
      require('grandoj.security').write_private(session_file,
        vim.json.encode({
          base_url = server.base_url,
          access_token = 'token-velho',
          email = 'joao@creatingj.dev',
          expires_at = '2000-01-01T00:00:00Z',
        }))
      local handle, err = ai.chat('oi', {
        confirm = yes,
        callbacks = { on_error = function() end },
      })
      return {
        handle = handle, err = err,
        logged_in = ai.status().logged_in,
        count = read_state(server).count,
      }
    ]])
    eq(nil, out.handle)
    eq(true, out.err:find('login', 1, true) ~= nil)
    eq(false, out.logged_in)
    eq(0, out.count)
  end)
end)
