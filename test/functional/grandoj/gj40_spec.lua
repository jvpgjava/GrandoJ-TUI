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
    return require('grandoj.ai'), root
  end
  local yes = function() return true end
  local function await_refactor(ai, instruction)
    local done = false
    ai.refactor({ instruction = instruction, confirm = yes,
      callbacks = { on_done = function() done = true end,
        on_error = function(m) error(m) end } })
    assert(vim.wait(8000, function() return done end))
  end
]]):format(fake)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj chat limpo e diff por hunk', function()
  before_each(function()
    clear()
  end)

  it('aceita um hunk e rejeita outro da refatoração', function()
    local out = lua([[
      local ai = setup_ai(start_fake())
      vim.cmd('enew')
      local lines = {}
      for i = 1, 10 do lines[i] = 'linha ' .. i end
      vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
      vim.fn.setpos("'<", { 0, 1, 1, 0 })
      vim.fn.setpos("'>", { 0, 10, 8, 0 })
      await_refactor(ai, 'multi-hunk')
      local hunks = ai.preview_hunks()
      local preview = table.concat(ai.preview_lines(), '\n')
      local ok1 = ai.apply_preview_hunk(1)
      local mid = vim.api.nvim_buf_get_lines(0, 0, -1, false)
      local ok2 = ai.reject_preview_hunk(2)
      local final = vim.api.nvim_buf_get_lines(0, 0, -1, false)
      return { hunks = #hunks, preview = preview, ok1 = ok1,
        ok2 = ok2, first = mid[1], last_mid = mid[10],
        last = final[10], preview_after = ai.current_preview() }
    ]])
    eq(2, out.hunks)
    eq(true, out.preview:find('[Aceitar hunk 1]', 1, true) ~= nil)
    eq(true, out.preview:find('[Rejeitar hunk 2]', 1, true) ~= nil)
    eq(true, out.preview:find('-linha 1', 1, true) ~= nil)
    eq(true, out.preview:find('+L10', 1, true) ~= nil)
    eq(true, out.ok1)
    eq('L1', out.first)
    eq('linha 10', out.last_mid)
    eq(true, out.ok2)
    eq('linha 10', out.last)
    eq(nil, out.preview_after)
  end)

  it('chat não mostra modelo nem provedor e fica enxuto', function()
    local out = lua([[
      local ai = setup_ai(start_fake())
      require('grandoj.ui.layout').open_ai()
      local ui = require('grandoj.ui.ai')
      local panel = table.concat(ui.state().lines, '\n')
      return { panel = panel, lines = #ui.state().lines }
    ]])
    eq(nil, out.panel:find('fake-ok', 1, true))
    eq(nil, out.panel:find('[modelo:', 1, true))
    eq(nil, out.panel:find('Agente planeja no servidor', 1, true))
    eq(true, out.panel:find('Como posso ajudar?', 1, true) ~= nil)
    eq(true, out.panel:find('[Enviar]', 1, true) ~= nil)
  end)

  it('diff do Git tem botão clicável de stage por hunk', function()
    local out = lua([[
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      local function sh(args)
        local r = vim.system(args, { cwd = root, text = true }):wait()
        assert(r.code == 0, r.stderr or '')
      end
      sh({ 'git', 'init', '-b', 'main' })
      sh({ 'git', 'config', 'user.email', 'joao@exemplo.dev' })
      sh({ 'git', 'config', 'user.name', 'Joao Grando' })
      sh({ 'git', 'config', 'commit.gpgsign', 'false' })
      local lines = {}
      for i = 1, 24 do lines[i] = 'linha ' .. i end
      vim.fn.writefile(lines, root .. '/app.txt')
      sh({ 'git', 'add', '-A' })
      sh({ 'git', 'commit', '-m', 'inicial' })
      lines[1] = 'linha um alterada'
      lines[24] = 'linha vinte e quatro alterada'
      vim.fn.writefile(lines, root .. '/app.txt')
      vim.cmd('cd ' .. vim.fn.fnameescape(root))
      require('grandoj.core').setup({ splash = false,
        layout_restore = false })
      require('grandoj.workspace.trust').allow(root)
      local layout = require('grandoj.ui.layout')
      layout.open_bottom('git')
      local git_ui = require('grandoj.ui.git')
      git_ui.show_diff('app.txt', false)
      local buf = vim.api.nvim_get_current_buf()
      local buf_lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      local button_line = nil
      for i, line in ipairs(buf_lines) do
        if line:find('[Stage hunk 1/2]', 1, true) then
          button_line = i
        end
      end
      local win = vim.fn.win_findbuf(buf)[1]
      git_ui.click({ winid = win, line = button_line, column = 4 })
      local st = require('grandoj.git').status(root)
      local after = table.concat(
        vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      return { button = button_line ~= nil, staged = st.staged,
        unstaged = st.unstaged,
        still_diff = after:find('Diff', 1, true) ~= nil }
    ]])
    eq(true, out.button)
    eq(1, out.staged)
    eq(1, out.unstaged)
    eq(true, out.still_diff)
  end)
end)
