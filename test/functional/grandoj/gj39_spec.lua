local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local fake = vim.fn.getcwd()
  .. '/test/functional/grandoj/fake_creatingj.py'

local preamble = ([==[
  local fake = %q
  local function start_fake()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local port_file, state_file = dir .. '/port', dir .. '/state.json'
    local job = vim.fn.jobstart({ 'python3', fake, port_file, state_file })
    assert(vim.wait(5000, function()
      return vim.fn.filereadable(port_file) == 1
    end), 'CreatingJ falso não subiu')
    return {
      job = job, state_file = state_file,
      base_url = 'http://127.0.0.1:' .. vim.fn.readfile(port_file)[1],
    }
  end
  local function read_state(server)
    local f = io.open(server.state_file, 'r')
    if not f then return {} end
    local content = f:read('*a') f:close()
    local ok, data = pcall(vim.json.decode, content)
    return ok and data or {}
  end
  local function setup(server)
    for _, name in ipairs({ 'grandoj-creatingj-state.json',
        'grandoj-creatingj-session.json',
        'grandoj-ai-consent.json' }) do
      vim.uv.fs_unlink(vim.fn.stdpath('state') .. '/' .. name)
    end
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, 'p')
    vim.fn.writefile({ '{}' }, root .. '/package.json')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    require('grandoj.workspace.trust').allow(root)
    require('grandoj.core').setup({
      splash = false, layout_restore = false,
      ai = { base_url = server.base_url } })
    local ai = require('grandoj.ai')
    ai.login('joao@creatingj.dev', 'senha-falsa')
    ai.set_enabled(true, { confirm = function() return true end })
    return ai, root
  end
]==]):format(fake)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj CreatingJ preferência de roteamento', function()
  before_each(function()
    clear()
  end)

  it('seletor Auto/Rápido/Qualidade/Privado envia sem mostrar modelo usado',
    function()
      local out = lua([==[
        local server = start_fake()
        local ai, root = setup(server)
        local cj = require('grandoj.creatingj')
        local ui = require('grandoj.ui.ai')
        require('grandoj.ui.layout').open_ai()
        local panel = table.concat(ui.state().lines, '\n')
        local selector = panel:find('Roteamento: [● Auto]', 1, true) ~= nil
          and panel:find('[○ Rápido]', 1, true) ~= nil
          and panel:find('[○ Qualidade]', 1, true) ~= nil
          and panel:find('[○ Privado]', 1, true) ~= nil
        local invalid_ok = cj.set_routing_preference('gpt-qualquer')
        ui.set_routing_preference('QUALITY')
        local persisted = cj.routing_preference()
        local panel_after = table.concat(ui.state().lines, '\n')
        -- envio pelo chat da UI: corpo leva a preferência e a
        -- resposta com modelId/providerId aparece no painel
        ui.run('chat', { message = 'com-modelo oi' })
        vim.wait(8000, function() return not ui.state().busy end)
        local state = read_state(server)
        local panel_done = table.concat(ui.state().lines, '\n')
        return {
          selector = selector,
          invalid_refused = invalid_ok == false,
          persisted = persisted,
          selector_after = panel_after:find(
              'Roteamento: [○ Auto] [○ Rápido]', 1, true) ~= nil
            and panel_after:find('[● Qualidade] [○ Privado]',
              1, true) ~= nil,
          sent = state.last_chat_body
            and state.last_chat_body.routingPreference,
          shown = panel_done:find(
            '[modelo: modelo-falso-1 · provedor-falso]',
            1, true) ~= nil,
          cycle = cj.cycle_routing_preference(),
          line_none = cj.model_line(nil, nil),
          line_model = cj.model_line('m1', nil),
        }
      ]==])
      eq(true, out.selector)
      eq(true, out.invalid_refused)
      eq('QUALITY', out.persisted)
      eq(true, out.selector_after)
      eq('QUALITY', out.sent)
      eq(false, out.shown)
      eq('PRIVATE', out.cycle)
      eq(nil, out.line_none)
      eq('modelo: m1', out.line_model)
    end)

  it('sem modelId na resposta não quebra nem inventa modelo',
    function()
      local out = lua([==[
        local server = start_fake()
        local ai, root = setup(server)
        local cj = require('grandoj.creatingj')
        cj.set_routing_preference('FAST')
        local result, failed = nil, false
        ai.chat('oi', { context = 'none', root = root, callbacks = {
          on_done = function(r) result = r end,
          on_error = function() failed = true end } })
        vim.wait(8000, function()
          return result ~= nil or failed end)
        local state = read_state(server)
        return {
          failed = failed,
          text = result and result.text,
          model_id = result and result.model_id,
          provider_id = result and result.provider_id,
          sent = state.last_chat_body
            and state.last_chat_body.routingPreference,
        }
      ]==])
      eq(false, out.failed)
      eq('Resposta CreatingJ', out.text)
      eq(nil, out.model_id)
      eq(nil, out.provider_id)
      eq('FAST', out.sent)
    end)
end)
