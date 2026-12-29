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
  local function setup(server, extra)
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, 'p')
    vim.fn.writefile({ '{}' }, root .. '/package.json')
    vim.fn.writefile({ 'conteudo do anexo' }, root .. '/nota.txt')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    require('grandoj.workspace.trust').allow(root)
    require('grandoj.core').setup(vim.tbl_extend('force', {
      splash = false, layout_restore = false,
      ai = { base_url = server.base_url } }, extra or {}))
    return require('grandoj.ai')
  end
  local yes = function() return true end
  local function chat_text(ui)
    return table.concat(ui.state().lines, '\n')
  end
  local function extmark_hls(buf)
    local ns = vim.api.nvim_get_namespaces()['grandoj-ai-chat']
    local out = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(
        buf, ns, 0, -1, { details = true })) do
      local d = mark[4] or {}
      if d.hl_group then out[d.hl_group] = true end
      if d.virt_text then
        for _, chunk in ipairs(d.virt_text) do
          out['virt:' .. chunk[1]] = chunk[2]
        end
      end
    end
    return out
  end
 ]==]):format(fake)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj chat design system', function()
  before_each(function()
    clear()
  end)

  it('contraste AA medido nos pares principais, claro e escuro', function()
    local out = lua([==[
      local theme = require('grandoj.ui.theme')
      local pairs_def = {
        { 'fg', 'bg_panel' }, { 'fg_muted', 'bg_panel' },
        { 'accent_strong', 'bg_panel' }, { 'fg', 'chat_user_bg' },
        { 'accent_strong', 'chat_user_bg' },
        { 'chat_chip_fg', 'chat_chip_bg' },
        { 'fg', 'chat_input_bg' }, { 'fg_muted', 'chat_input_bg' },
        { 'accent_fg', 'accent_bg' }, { 'error', 'chat_error_bg' },
        { 'error', 'bg_panel' },
      }
      local worst, border_worst = 99, 99
      for _, variant in ipairs({ 'dark', 'light' }) do
        local p = theme.palettes[variant]
        for _, pair in ipairs(pairs_def) do
          worst = math.min(worst, theme.contrast(p[pair[1]], p[pair[2]]))
        end
        border_worst = math.min(border_worst,
          theme.contrast(p.chat_border, p.bg_panel))
        border_worst = math.min(border_worst,
          theme.contrast(p.accent, p.bg_panel))
      end
      return { worst = worst, border_worst = border_worst }
    ]==])
    eq(true, out.worst >= 4.5)
    eq(true, out.border_worst >= 3.0)
  end)

  it('estados login/vazio, compositor arredondado e placeholder virtual', function()
    local out = lua([==[
      local server = start_fake()
      local ai = setup(server)
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      local login_text = chat_text(ui)
      local login_hls = extmark_hls(ui.state().buf)
      ai.login('joao@creatingj.dev', 'senha-falsa')
      ai.set_enabled(true, { confirm = yes })
      ui.refresh()
      local empty_text = chat_text(ui)
      local hls = extmark_hls(ui.state().buf)
      local st = ui.state()
      return {
        login_card = login_text:find('faça login', 1, true) ~= nil
          and login_text:find('[Entrar]', 1, true) ~= nil
          and login_text:find('sem auto-registro', 1, true) ~= nil,
        login_send_hl = login_hls['GrandoJChatSend'] == true,
        empty = empty_text:find('Como posso ajudar?', 1, true) ~= nil,
        rounded = empty_text:find('╭', 1, true) ~= nil
          and empty_text:find('╰', 1, true) ~= nil
          and empty_text:find('│ › ', 1, true) ~= nil,
        -- placeholder é texto virtual: não está no buffer
        placeholder_virt = hls['virt:Pergunte algo…  (@ anexa arquivo)']
          == 'GrandoJChatPlaceholder',
        placeholder_not_in_buffer = empty_text:find('Pergunte algo', 1, true)
          == nil,
        input_inside_box = st.footer_start == st.input_start + 1,
      }
    ]==])
    eq(true, out.login_card)
    eq(true, out.login_send_hl)
    eq(true, out.empty)
    eq(true, out.rounded)
    eq(true, out.placeholder_virt)
    eq(true, out.placeholder_not_in_buffer)
    eq(true, out.input_inside_box)
  end)

  it('usuário em superfície sutil, IA em documento, chip remove no clique', function()
    local out = lua([==[
      local server = start_fake()
      local ai = setup(server)
      ai.login('joao@creatingj.dev', 'senha-falsa')
      ai.set_enabled(true, { confirm = yes })
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      assert(ui.attach_path('nota.txt'))
      local chip_text = chat_text(ui)
      local chip_hls = extmark_hls(ui.state().buf)
      -- clique no × do chip remove o anexo
      local span = ui.state().chip_spans[1]
      ui.click({ winid = ui.state().win, line = span.line,
        column = span.e })
      local after_remove = #ui.state().attachments
      -- envia e confere hierarquia das mensagens
      local st = ui.state()
      vim.api.nvim_buf_set_lines(st.buf, st.input_start - 1,
        st.input_start, false, { '│ › explica a nota' })
      assert(ui.send())
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local text = chat_text(ui)
      local hls = extmark_hls(ui.state().buf)
      return {
        chip = chip_text:find('Anexos: [nota.txt', 1, true) ~= nil
          and chip_text:find('×]', 1, true) ~= nil,
        chip_hl = chip_hls['GrandoJChatChip'] == true
          and chip_hls['GrandoJChatChipRemove'] == true,
        after_remove = after_remove,
        user_surface = text:find('▎ Você', 1, true) ~= nil
          and text:find('▎ explica a nota', 1, true) ~= nil
          and hls['GrandoJChatUser'] == true,
        assistant_document = text:find('✦ IA', 1, true) ~= nil
          and text:find('\nResposta CreatingJ', 1, true) ~= nil
          and hls['GrandoJChatAssistantLabel'] == true,
        send_action = text:find('[Enviar]', 1, true) ~= nil
          and hls['GrandoJChatSend'] == true,
      }
    ]==])
    eq(true, out.chip)
    eq(true, out.chip_hl)
    eq(0, out.after_remove)
    eq(true, out.user_surface)
    eq(true, out.assistant_document)
    eq(true, out.send_action)
  end)

  it('pensando/streaming com indicador, cancelar e erro visível', function()
    local out = lua([==[
      local server = start_fake()
      local ai = setup(server)
      ai.login('joao@creatingj.dev', 'senha-falsa')
      ai.set_enabled(true, { confirm = yes })
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      local function type_line(text)
        local st = ui.state()
        vim.api.nvim_buf_set_lines(st.buf, st.input_start - 1,
          st.input_start, false, { '│ › ' .. text })
      end
      type_line('demora por favor')
      assert(ui.send())
      local thinking = chat_text(ui)
      ai.cancel()
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local cancelled = chat_text(ui)
      -- erro: servidor cai, envio mostra [erro] sem travar o chat
      vim.fn.jobstop(server.job)
      vim.wait(500, function() return false end)
      type_line('vai falhar')
      local sent = ui.send()
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local errored = chat_text(ui)
      local hls = extmark_hls(ui.state().buf)
      return {
        thinking = thinking:find('respondendo', 1, true) ~= nil
          and thinking:find('pensando', 1, true) ~= nil
          and thinking:find('[Cancelar]', 1, true) ~= nil,
        cancelled = cancelled:find('[cancelado]', 1, true) ~= nil,
        sent = sent,
        error_shown = errored:find('[erro]', 1, true) ~= nil
          and hls['GrandoJChatError'] == true,
      }
    ]==])
    eq(true, out.thinking)
    eq(true, out.cancelled)
    eq(true, out.sent)
    eq(true, out.error_shown)
  end)

  it('transparente tira fundos do chat e Lite não carrega IA', function()
    local out = lua([==[
      local server = start_fake()
      local ai = setup(server)
      local theme = require('grandoj.ui.theme')
      theme.apply('dark', { transparent = true })
      local function bg_of(group)
        return vim.api.nvim_get_hl(0, { name = group }).bg
      end
      local transparent = {
        user = bg_of('GrandoJChatUser'),
        chip = bg_of('GrandoJChatChip'),
        input = bg_of('GrandoJChatInput'),
        send = bg_of('GrandoJChatSend'),
      }
      theme.apply('light', { transparent = false })
      local light = {
        user = bg_of('GrandoJChatUser'),
        chip = bg_of('GrandoJChatChip'),
        input = bg_of('GrandoJChatInput'),
      }
      return { transparent = transparent, light = light }
    ]==])
    eq(nil, out.transparent.user)
    eq(nil, out.transparent.chip)
    eq(nil, out.transparent.input)
    eq(true, out.transparent.send ~= nil)
    eq(true, out.light.user ~= nil and out.light.chip ~= nil
      and out.light.input ~= nil)

    clear()
    local lite = lua([==[
      local server = start_fake()
      local ai = setup(server, { mode = 'lite' })
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      local text = chat_text(ui)
      return {
        lite_state = text:find('indisponível no modo Lite', 1, true) ~= nil,
        attach_refused = not ui.attach_path('nota.txt', { quiet = true }),
        needs_login = ui.needs_login(),
      }
    ]==])
    eq(true, lite.lite_state)
    eq(true, lite.attach_refused)
    eq(false, lite.needs_login)
  end)
end)
