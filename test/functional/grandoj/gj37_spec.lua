local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code) return api.nvim_exec_lua(code, {}) end

-- Mascote CreatingJ: compact.json original byte a byte,
-- estados loop/once no durationMs do arquivo, timer que só
-- roda com chat aberto e focado, e desligamentos honestos
-- (config, Lite, NO_COLOR, ascii, reduced_motion).
describe('grandoj mascote CreatingJ no chat lateral', function()
  before_each(function()
    clear()
  end)

  it('compact.json original preservado e estados fiéis', function()
    local out = lua([==[
      require('grandoj.core').setup({
        splash = false, layout_restore = false })
      local path = vim.api.nvim_get_runtime_file(
        'assets/creatingj-mascot/compact.json', false)[1]
      local f = assert(io.open(path, 'rb'))
      local raw = f:read('*a') f:close()
      local m = require('grandoj.ui.mascot')
      local data = assert(m.load())
      local states = {}
      for _, name in ipairs({ 'idle', 'thinking', 'working',
          'responding', 'success', 'error' }) do
        local st = data.states[name]
        states[name] = { frames = #st.frames, loop = st.loop,
          duration = st.frames[1].durationMs,
          label = st.label }
      end
      return {
        bytes = #raw, sha = vim.fn.sha256(raw),
        columns = data.columns, rows = data.rows,
        palette5 = data.palette['5'], states = states,
        bbox = m.state().bbox,
      }
    ]==])
    eq(153291, out.bytes)
    eq('0b30928825f5c3a9fb2a21644abd4e1babcf50ee68c086fb8'
      .. 'db6b6a16d8502f4', out.sha)
    eq(20, out.columns)
    eq(10, out.rows)
    eq('#0cc5ef', out.palette5)
    eq({ frames = 8, loop = true, duration = 150,
      label = 'Aguardando entrada' }, out.states.idle)
    eq({ frames = 8, loop = true, duration = 150,
      label = 'Pensando' }, out.states.thinking)
    eq({ frames = 12, loop = true, duration = 120,
      label = 'Executando tarefas' }, out.states.working)
    eq({ frames = 8, loop = true, duration = 150,
      label = 'Respondendo' }, out.states.responding)
    eq({ frames = 8, loop = false, duration = 150,
      label = 'Concluído' }, out.states.success)
    eq({ frames = 8, loop = false, duration = 150,
      label = 'Algo deu errado' }, out.states.error)
    -- recorte só da margem transparente (x 3..17, y 1..19 em 1-based)
    eq({ x0 = 3, x1 = 17, y0 = 1, y1 = 19 }, out.bbox)
  end)

  it('render verde dos pixels originais, normal e mini', function()
    local out = lua([==[
      require('grandoj.core').setup({
        splash = false, layout_restore = false })
      local m = require('grandoj.ui.mascot')
      vim.o.columns, vim.o.lines = 120, 40
      local normal = m.render()
      vim.o.columns, vim.o.lines = 80, 24
      local mini = m.render()
      local palette = {
        ['#10291c'] = true, ['#1b3b28'] = true, ['#285d3f'] = true,
        ['#278b53'] = true, ['#37b66d'] = true, ['#54ce83'] = true,
        ['#78e3a1'] = true, ['#b2f4cb'] = true, ['#91bca0'] = true,
        ['#d2ebdd'] = true, ['#f4fff7'] = true,
      }
      local seen, hl_in_palette = {}, true
      for _, rendered in ipairs({ normal, mini }) do
        for _, spans in ipairs(rendered.spans) do
          for _, sp in ipairs(spans) do
            local hl = vim.api.nvim_get_hl(0,
              { name = sp[3], link = false })
            if hl.fg then
              local hex = ('#%06x'):format(hl.fg)
              seen[hex] = true
              hl_in_palette = hl_in_palette and palette[hex] == true
            end
          end
        end
      end
      return {
        normal_cols = normal.cols, normal_rows = normal.rows,
        mini_cols = mini.cols, mini_rows = mini.rows,
        size80 = m.size(),
        half_block = table.concat(normal.lines, '\n')
          :find('▀', 1, true) ~= nil,
        hl_in_palette = hl_in_palette,
        has_green = seen['#54ce83'] == true or seen['#37b66d'] == true,
      }
    ]==])
    eq(16, out.normal_cols)
    eq(7, out.normal_rows)
    eq(10, out.mini_cols)
    eq(4, out.mini_rows)
    eq('mini', out.size80)
    eq(true, out.half_block)
    eq(true, out.hl_in_palette)
    eq(true, out.has_green)
  end)

  it('loop repete e success/error tocam uma vez e voltam', function()
    local out = lua([==[
      require('grandoj.core').setup({
        splash = false, layout_restore = false })
      local m = require('grandoj.ui.mascot')
      m.load()
      m.set_state('working')
      local seen = {}
      for _ = 1, 12 do seen[#seen + 1] = m.advance() end
      local looped = m.state().frame
      m.set_state('success')
      for _ = 1, 8 do m.advance() end
      local after_success = m.current_state()
      m.set_state('error')
      for _ = 1, 7 do m.advance() end
      local still_error = m.current_state()
      m.advance()
      return {
        seen_all_working = table.concat(seen, ',')
          == ('working,'):rep(11) .. 'working',
        looped_frame = looped,
        after_success = after_success,
        still_error = still_error,
        after_error = m.current_state(),
        invalid = m.set_state('dancando'),
      }
    ]==])
    eq(true, out.seen_all_working)
    eq(1, out.looped_frame)
    eq('idle', out.after_success)
    eq('error', out.still_error)
    eq('idle', out.after_error)
    eq(false, out.invalid)
  end)

  it('chat aberto e focado anima; fora de foco e fechado pausa',
    function()
      local out = lua([==[
        require('grandoj.core').setup({
          splash = false, layout_restore = false })
        vim.o.columns, vim.o.lines = 120, 40
        local ui = require('grandoj.ui.ai')
        local layout = require('grandoj.ui.layout')
        layout.open_ai()
        vim.wait(120)
        local panel = table.concat(ui.state().lines, '\n')
        local before = ui.mascot_state()
        vim.wait(700, function()
          return ui.mascot_state().ticks > before.ticks
        end, 20)
        local animating = ui.mascot_state()
        -- sucesso uma vez pelo timer real volta para idle
        ui.set_mascot_state('success')
        vim.wait(3000, function()
          return ui.mascot_state().state == 'idle'
        end, 20)
        local after_success = ui.mascot_state().state
        -- fora de foco: ticks congelam
        layout.focus_editor()
        vim.wait(150)
        local frozen = ui.mascot_state().ticks
        vim.wait(500)
        local still_frozen = ui.mascot_state().ticks == frozen
        local unfocused = vim.tbl_contains(
          ui.mascot_state().paused_reasons, 'unfocused')
        -- fechado: pausa nomeada, sem timer
        layout.open_ai()
        ui.toggle_panel()
        local closed = ui.mascot_state()
        return {
          panel_has_mascot = panel:find('▀', 1, true) ~= nil,
          panel_has_label = panel:find(
            'Aguardando entrada', 1, true) ~= nil,
          rows = before.rows, size = before.size,
          ticks_grew = animating.ticks > before.ticks,
          after_success = after_success,
          still_frozen = still_frozen,
          unfocused = unfocused,
          closed_reason = vim.tbl_contains(
            closed.paused_reasons, 'closed'),
          closed_animating = closed.animating,
        }
      ]==])
      eq(true, out.panel_has_mascot)
      eq(true, out.panel_has_label)
      eq(7, out.rows)
      eq('normal', out.size)
      eq(true, out.ticks_grew)
      eq('idle', out.after_success)
      eq(true, out.still_frozen)
      eq(true, out.unfocused)
      eq(true, out.closed_reason)
      eq(false, out.closed_animating)
    end)

  it('80x24 usa mini e ai_mascot_size fixa ou oculta', function()
    local out = lua([==[
      require('grandoj.core').setup({
        splash = false, layout_restore = false })
      vim.o.columns, vim.o.lines = 80, 24
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      local mini = ui.mascot_state()
      local cfg = require('grandoj.config')
      local fixed = cfg.validate({ ai_mascot_size = 'normal' })
      local hidden = cfg.validate({ ai_mascot_size = 'hidden' })
      local invalid, errors = cfg.validate(
        { ai_mascot_size = 'gigante' })
      return {
        size = mini.size, rows = mini.rows, cols = mini.cols,
        fixed = fixed.ai_mascot_size,
        hidden = hidden.ai_mascot_size,
        invalid_fallback = invalid.ai_mascot_size,
        invalid_error = #errors > 0,
        defaults = cfg.defaults.ai_mascot == true
          and cfg.defaults.reduced_motion == false,
      }
    ]==])
    eq('mini', out.size)
    eq(4, out.rows)
    eq(10, out.cols)
    eq('normal', out.fixed)
    eq('hidden', out.hidden)
    eq('auto', out.invalid_fallback)
    eq(true, out.invalid_error)
    eq(true, out.defaults)
  end)

  it('ai_mascot=false, NO_COLOR e ascii ocultam sem carregar',
    function()
      local out = lua([==[
        require('grandoj.core').setup({
          splash = false, layout_restore = false,
          ai_mascot = false })
        vim.o.columns, vim.o.lines = 120, 40
        local ui = require('grandoj.ui.ai')
        require('grandoj.ui.layout').open_ai()
        local panel = table.concat(ui.state().lines, '\n')
        local off = ui.mascot_state()
        require('grandoj.core').setup({
          splash = false, layout_restore = false })
        vim.env.NO_COLOR = '1'
        local no_color = require('grandoj.ui.mascot').state()
        vim.env.NO_COLOR = nil
        require('grandoj.core').setup({
          splash = false, layout_restore = false,
          icons = 'ascii' })
        local ascii = require('grandoj.ui.mascot').state()
        return {
          off_visible = off.visible,
          off_reason = off.hidden_reason,
          panel_without_blocks = panel:find('▀', 1, true) == nil,
          no_color_reason = no_color.hidden_reason,
          ascii_reason = ascii.hidden_reason,
        }
      ]==])
      eq(false, out.off_visible)
      eq('ai_mascot=false', out.off_reason)
      eq(true, out.panel_without_blocks)
      eq('NO_COLOR', out.no_color_reason)
      eq('ascii', out.ascii_reason)
    end)

  it('reduced_motion mostra frame estático e Lite oculta',
    function()
      local out = lua([==[
        require('grandoj.core').setup({
          splash = false, layout_restore = false,
          reduced_motion = true })
        vim.o.columns, vim.o.lines = 120, 40
        local ui = require('grandoj.ui.ai')
        require('grandoj.ui.layout').open_ai()
        local before = ui.mascot_state()
        vim.wait(500)
        local after = ui.mascot_state()
        local panel = table.concat(ui.state().lines, '\n')
        require('grandoj.core').setup({ mode = 'lite' })
        local lite = require('grandoj.ui.mascot').state()
        return {
          visible = before.visible,
          animating = after.animating,
          ticks_same = after.ticks == before.ticks,
          panel_has_mascot = panel:find('▀', 1, true) ~= nil,
          lite_visible = lite.visible,
          lite_reason = lite.hidden_reason,
        }
      ]==])
      eq(true, out.visible)
      eq(false, out.animating)
      eq(true, out.ticks_same)
      eq(true, out.panel_has_mascot)
      eq(false, out.lite_visible)
      eq('lite', out.lite_reason)
    end)
end)
