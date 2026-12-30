local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local fake = vim.fn.getcwd() .. '/test/functional/grandoj/fake_ai.py'

local preamble = ([[
  local fake = %q
  local function start_fake()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local port_file, state_file = dir .. '/port', dir .. '/state.json'
    vim.fn.jobstart({ 'python3', fake, port_file, state_file })
    assert(vim.wait(5000, function()
      return vim.fn.filereadable(port_file) == 1
    end), 'provedor falso não subiu')
    return 'http://127.0.0.1:' .. vim.fn.readfile(port_file)[1] .. '/v1'
  end
  local function setup_ai(base_url)
    vim.env.GRANDOJ_AI_API_KEY = 'chave-falsa'
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, 'p')
    vim.fn.writefile({ '{}' }, root .. '/package.json')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    require('grandoj.workspace.trust').allow(root)
    require('grandoj.core').setup({ splash = false,
      layout_restore = false,
      ai = { enabled = true, provider = 'openai',
        base_url = base_url, model = 'fake-ok' } })
    local ai = require('grandoj.ai')
    ai.ensure_consent(ai.config(),
      { confirm = function() return true end })
    return ai, root
  end
  local function panel()
    return table.concat(
      require('grandoj.ui.ai').state().lines, '\n')
  end
  local function find_line(needle)
    local lines = require('grandoj.ui.ai').state().lines
    for i, line in ipairs(lines) do
      local s = line:find(needle, 1, true)
      if s then return i, s end
    end
  end
]]):format(fake)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj chat timeline, aprovação e conversas', function()
  before_each(function()
    clear()
  end)

  it('cabeçalho, estado vazio central e compositor limpo', function()
    local out = lua([[
      setup_ai(start_fake())
      require('grandoj.ui.layout').open_ai()
      local text = panel()
      return { text = text }
    ]])
    eq(true, out.text:find('[◷] [+] [×]', 1, true) ~= nil)
    eq(true, out.text:find('GJ_', 1, true) ~= nil)
    eq(true, out.text:find('Como posso ajudar?', 1, true) ~= nil)
    eq(true, out.text:find('[Perguntar antes de editar]', 1, true)
      ~= nil)
    eq(true, out.text:find('[Contexto:', 1, true) ~= nil)
    eq(true, out.text:find('[/]', 1, true) ~= nil)
    eq(true, out.text:find('[Enviar]', 1, true) ~= nil)
    eq(nil, out.text:find('fake-ok', 1, true))
    eq(nil, out.text:find('Claude', 1, true))
  end)

  it('cartão de aprovação aceita edição e some', function()
    local out = lua([[
      local ai = setup_ai(start_fake())
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      vim.cmd('wincmd p')
      vim.cmd('enew')
      vim.api.nvim_buf_set_lines(0, 0, -1, false,
        { 'local x = 1' })
      vim.fn.setpos("'<", { 0, 1, 1, 0 })
      vim.fn.setpos("'>", { 0, 1, 12, 0 })
      local buf = vim.api.nvim_get_current_buf()
      ui.run('refactor', { buf = buf,
        selection = ai.capture_selection(buf),
        cursor = { 1, 0 } })
      assert(vim.wait(8000, function()
        return panel():find('[1 Sim]', 1, true) ~= nil
      end), 'cartão de aprovação não apareceu')
      local before = panel()
      local line, col = find_line('[1 Sim]')
      local win = ui.state().win
      ui.click({ winid = win, line = line, column = col + 2 })
      local after = panel()
      return { before = before, after = after,
        applied = vim.api.nvim_buf_get_lines(buf, 0, -1,
          false)[1] }
    ]])
    eq(true, out.before:find('Fazer esta edição?', 1, true) ~= nil)
    eq(true, out.before:find(
      '[2 Sim, e não perguntar nesta sessão]', 1, true) ~= nil)
    eq(true, out.before:find('[3 Não]', 1, true) ~= nil)
    eq(true, out.before:find('[Dizer o que fazer…]', 1, true)
      ~= nil)
    eq(true, out.before:find('-local x = 1', 1, true) ~= nil)
    eq(true, out.before:find('+local x = 2', 1, true) ~= nil)
    eq('local x = 2', out.applied)
    eq(nil, out.after:find('[1 Sim]', 1, true))
  end)

  it('histórico troca entre chats e /nova abre outra', function()
    local out = lua([[
      setup_ai(start_fake())
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      ui.run('chat', { message = 'primeira pergunta',
        context = 'none' })
      assert(vim.wait(8000, function()
        return not ui.state().busy
      end))
      ui.run_slash('nova')
      local empty = panel()
      ui.open_history()
      local history = panel()
      local line, col = find_line('primeira pergunta')
      ui.click({ winid = ui.state().win, line = line,
        column = col + 2 })
      local reopened = panel()
      return { empty = empty, history = history,
        reopened = reopened, view = ui.state().view }
    ]])
    eq(true, out.empty:find('Como posso ajudar?', 1, true) ~= nil)
    eq(true, out.history:find('Conversas anteriores', 1, true)
      ~= nil)
    eq(true, out.history:find('primeira pergunta', 1, true) ~= nil)
    eq(true, out.reopened:find('primeira pergunta', 1, true) ~= nil)
    eq('chat', out.view)
  end)
end)
