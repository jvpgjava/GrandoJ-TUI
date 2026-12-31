local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

describe('grandoj chat sem mascote', function()
  before_each(function()
    clear()
  end)

  it('chat abre limpo, sem módulo, asset ou config do mascote',
    function()
      local out = api.nvim_exec_lua([[
        require('grandoj.core').setup({
          splash = false, layout_restore = false })
        local ui = require('grandoj.ui.ai')
        require('grandoj.ui.layout').open_ai()
        local text = table.concat(ui.state().lines, '\n')
        local cfg, errors = require('grandoj.config').validate({
          ai_mascot = true })
        return {
          module = package.loaded['grandoj.ui.mascot'] ~= nil,
          asset = #vim.api.nvim_get_runtime_file(
            'assets/creatingj-mascot/compact.json', false),
          pixel = text:find('▀', 1, true) ~= nil,
          status = text:find('✦ CreatingJ', 1, true) ~= nil,
          input = text:find('[Entrar]', 1, true) ~= nil
            and text:find('[Enviar]', 1, true) == nil,
          config = cfg.ai_mascot,
          unknown = errors[1] ~= nil
            and errors[1]:find('ai_mascot', 1, true) ~= nil,
          state = ui.state().mascot,
        }
      ]], {})
      eq(false, out.module)
      eq(0, out.asset)
      eq(false, out.pixel)
      eq(false, out.status)
      eq(true, out.input)
      eq(nil, out.config)
      eq(true, out.unknown)
      eq(nil, out.state)
    end)
end)
