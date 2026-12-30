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


describe('grandoj ia chat', function()
  before_each(function()
    clear()
  end)

  it('sem login enviar pede login e não chama a rede', function()
    local out = lua([[
      local server = start_fake()
      local ai = setup(server)
      local prompts = {}
      vim.ui.input = function(opts, cb)
        prompts[#prompts + 1] = opts.prompt
        cb(nil)
      end
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_bottom('ia')
      local st = ui.state()
      vim.api.nvim_buf_set_lines(st.buf, st.input_start - 1,
        st.input_start, false, { '› oi, tudo bem?' })
      local sent = ui.send()
      local text = table.concat(ui.state().lines, '\n')
      return {
        sent = sent, prompts = prompts,
        count = read_state(server).count,
        login_shown = text:find('Faça login', 1, true) ~= nil,
        input_kept = text:find('oi, tudo bem?', 1, true) ~= nil,
      }
    ]])
    eq(false, out.sent)
    eq(1, #out.prompts)
    eq(0, out.count)
    eq(true, out.login_shown)
    eq(true, out.input_kept)
  end)

  it('chat envia, streama na bolha, reaproveita conversa e nova conversa reseta', function()
    local out = lua([[
      local server = start_fake()
      local ai = setup(server)
      ai.login('joao@creatingj.dev', 'senha-falsa')
      ai.set_enabled(true, { confirm = yes })
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_bottom('ia')
      local function type_and_send(text)
        local st = ui.state()
        vim.api.nvim_buf_set_lines(st.buf, st.input_start - 1,
          st.input_start, false, { '› ' .. text })
        assert(ui.send(), 'envio não iniciou: ' .. text)
        assert(vim.wait(8000, function()
          return not ui.state().busy
        end), 'resposta não terminou')
      end
      type_and_send('primeira pergunta')
      local after_first = table.concat(ui.state().lines, '\n')
      type_and_send('segunda pergunta')
      local state1 = read_state(server)
      local creations = 0
      for _, path in ipairs(state1.paths) do
        if path == '/api/v1/conversations' then creations = creations + 1 end
      end
      ui.new_conversation()
      local cleared = #ui.state().messages
      type_and_send('terceira pergunta')
      local state2 = read_state(server)
      local creations2 = 0
      for _, path in ipairs(state2.paths) do
        if path == '/api/v1/conversations' then creations2 = creations2 + 1 end
      end
      local text = table.concat(ui.state().lines, '\n')
      return {
        user_bubble = after_first:find('Você', 1, true) ~= nil
          and after_first:find('primeira pergunta', 1, true) ~= nil,
        ai_bubble = after_first:find('Resposta CreatingJ', 1, true) ~= nil,
        input_box = text:find('›', 1, true) ~= nil
          and text:find('[Enviar]', 1, true) ~= nil,
        creations = creations, cleared = cleared,
        creations2 = creations2,
        last_body = state2.last_body and state2.last_body.content,
        history = #ui.state().history,
      }
    ]])
    eq(true, out.user_bubble)
    eq(true, out.ai_bubble)
    eq(true, out.input_box)
    eq(1, out.creations)
    eq(0, out.cleared)
    eq(2, out.creations2)
    eq(true, out.last_body:find('terceira pergunta', 1, true) ~= nil)
    eq(2, out.history)
  end)

  it('contexto anexado visível, cancelar e preview sem aplicar sozinho', function()
    local out = lua([[
      local server = start_fake()
      local ai = setup(server)
      ai.login('joao@creatingj.dev', 'senha-falsa')
      ai.set_enabled(true, { confirm = yes })
      local ui = require('grandoj.ui.ai')
      vim.api.nvim_buf_set_lines(0, 0, -1, false,
        { 'local x = 1', 'print(x)' })
      vim.api.nvim_buf_set_name(0, vim.fn.getcwd() .. '/exemplo.lua')
      require('grandoj.ui.layout').open_bottom('ia')
      -- contexto arquivo visível antes de enviar
      ui.cycle_context() ui.cycle_context()
      local before = table.concat(ui.state().lines, '\n')
      local st = ui.state()
      vim.api.nvim_buf_set_lines(st.buf, st.input_start - 1,
        st.input_start, false, { '› explica este arquivo' })
      assert(ui.send())
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local after = table.concat(ui.state().lines, '\n')
      -- cancelar pedido lento
      st = ui.state()
      vim.api.nvim_buf_set_lines(st.buf, st.input_start - 1,
        st.input_start, false, { '› demora por favor' })
      assert(ui.send())
      local thinking = table.concat(ui.state().lines, '\n')
      ai.cancel()
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local cancelled = table.concat(ui.state().lines, '\n')
      return {
        context_before = before:find('arquivo atual', 1, true) ~= nil,
        context_chip = after:find('contexto anexado: arquivo atual',
          1, true) ~= nil,
        thinking = thinking:find('respondendo', 1, true) ~= nil
          and thinking:find('[Cancelar]', 1, true) ~= nil,
        cancelled = cancelled:find('cancelado', 1, true) ~= nil,
        preview = ai.current_preview(),
      }
    ]])
    eq(true, out.context_before)
    eq(true, out.context_chip)
    eq(true, out.thinking)
    eq(true, out.cancelled)
    eq(nil, out.preview)
  end)
end)
