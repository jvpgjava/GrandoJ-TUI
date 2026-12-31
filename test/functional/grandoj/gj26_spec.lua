local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local fake_cj = vim.fn.getcwd()
  .. '/test/functional/grandoj/fake_creatingj.py'
local fake_ai = vim.fn.getcwd() .. '/test/functional/grandoj/fake_ai.py'

local preamble = ([[
  local fake_cj, fake_ai = %q, %q
  local function start_fake(script, suffix)
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local port_file, state_file = dir .. '/port', dir .. '/state.json'
    vim.fn.jobstart({ 'python3', script, port_file, state_file })
    assert(vim.wait(5000, function()
      return vim.fn.filereadable(port_file) == 1
    end), 'provedor falso não subiu')
    return {
      state_file = state_file,
      base_url = 'http://127.0.0.1:'
        .. vim.fn.readfile(port_file)[1] .. (suffix or ''),
    }
  end
  local function read_state(server)
    local f = io.open(server.state_file, 'r')
    if not f then return { count = 0, paths = {} } end
    local content = f:read('*a') f:close()
    return vim.json.decode(content)
  end
  local function write(path, content)
    vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
    local f = assert(io.open(path, 'wb'))
    f:write(content) f:close()
  end
  local function project()
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. '/src', 'p')
    write(root .. '/package.json', '{}')
    write(root .. '/src/App.java',
      'class App { /* MARCADOR-APP */ }')
    write(root .. '/src/Util.java', 'class Util {}')
    write(root .. '/README.md', '# projeto de teste')
    write(root .. '/.gitignore', 'ignored.log\n')
    write(root .. '/ignored.log', 'log ignorado')
    write(root .. '/.env', 'SEGREDO_DE_TESTE=valor-falso')
    write(root .. '/print.png',
      '\137PNG\r\n\26\n' .. string.rep('\0', 64))
    write(root .. '/binario.dat', 'abc\0def\0ghi')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    require('grandoj.workspace.trust').allow(root)
    return root
  end
  local function setup_creatingj(server)
    require('grandoj.core').setup({
      splash = false, layout_restore = false,
      ai = { base_url = server.base_url } })
    return require('grandoj.ai')
  end
  local function login(ai)
    assert(ai.login('joao@creatingj.dev', 'senha-falsa'))
    assert(ai.set_enabled(true, { confirm = function() return true end }))
  end
  local function type_input(ui, text)
    local st = ui.state()
    vim.api.nvim_set_current_win(vim.fn.win_findbuf(st.buf)[1])
    vim.api.nvim_buf_set_lines(st.buf, st.input_start - 1,
      st.input_start, false, { '│ › ' .. text })
    local line = vim.api.nvim_buf_get_lines(st.buf,
      st.input_start - 1, st.input_start, false)[1]
    vim.api.nvim_win_set_cursor(0, { st.input_start, #line })
    vim.cmd('doautocmd TextChangedI')
  end
  local function lines_text(ui)
    return table.concat(ui.state().lines, '\n')
  end
]]):format(fake_cj, fake_ai)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj ia anexos @', function()
  before_each(function()
    clear()
  end)

  it('@ filtra por fuzzy, respeita gitignore, chip remove e texto chega no payload', function()
    local out = lua([[
      local server = start_fake(fake_cj)
      local root = project()
      local ai = setup_creatingj(server)
      login(ai)
      local ui = require('grandoj.ui.ai')
      ui.open()
      type_input(ui, 'olha @app')
      local picker = ui.state().picker
      local picker_text = lines_text(ui)
      local has_ignored = false
      for _, rel in ipairs(picker.items) do
        if rel == 'ignored.log' then has_ignored = true end
      end
      assert(ui.picker_choose())
      local after_choose = lines_text(ui)
      local chips = ui.state().attachments
      -- remove pelo × do chip (clique)
      local st = ui.state()
      local chip_line, chip_col
      for i, line in ipairs(st.lines) do
        local byte = line:find('×', 1, true)
        if byte and line:find('Anexos:', 1, true) then
          chip_line = i
          chip_col = vim.fn.strdisplaywidth(line:sub(1, byte - 1)) + 1
        end
      end
      ui.click({ winid = vim.fn.win_findbuf(st.buf)[1],
        line = chip_line, column = chip_col })
      local after_remove = #ui.state().attachments
      -- anexa de novo e envia: conteúdo tem que ir no payload
      type_input(ui, 'explica @Util')
      ui.picker_select(0)
      assert(ui.picker_choose())
      type_input(ui, 'explica o anexo')
      assert(ui.send())
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local body = read_state(server).last_body
      local text = lines_text(ui)
      -- @ colado em email não abre seletor
      type_input(ui, 'manda pra joao@exemplo.com')
      return {
        first_item = picker.items[1],
        has_ignored = has_ignored,
        picker_shown = picker_text:find('@ anexar arquivo', 1, true)
          ~= nil,
        chip_rel = chips[1] and chips[1].rel,
        chip_shown = after_choose:find('Anexos: [src/App.java',
          1, true) ~= nil,
        token_gone = after_choose:find('@app', 1, true) == nil,
        after_remove = after_remove,
        payload_has_marker = body.content:find(
          'anexo: src/Util.java', 1, true) ~= nil
          and body.content:find('class Util', 1, true) ~= nil,
        bubble_chip = text:find('[anexos: src/Util.java', 1, true)
          ~= nil,
        chips_after_send = #ui.state().attachments,
        email_no_picker = ui.state().picker == nil,
      }
    ]])
    eq('src/App.java', out.first_item)
    eq(false, out.has_ignored)
    eq(true, out.picker_shown)
    eq('src/App.java', out.chip_rel)
    eq(true, out.chip_shown)
    eq(true, out.token_gone)
    eq(0, out.after_remove)
    eq(true, out.payload_has_marker)
    eq(true, out.bubble_chip)
    eq(0, out.chips_after_send)
    eq(true, out.email_no_picker)
  end)

  it('.env e fora do root bloqueados sem confirmação; print anexa no CreatingJ e binário é recusado', function()
    local out = lua([[
      local server = start_fake(fake_cj)
      local root = project()
      local ai = setup_creatingj(server)
      login(ai)
      local ui = require('grandoj.ui.ai')
      ui.open()
      local no = function() return false end
      local yes = function() return true end
      local ok_env_no = ui.attach_path('.env', { confirm_secret = no })
      local chips_env_no = #ui.state().attachments
      local note_env = lines_text(ui)
      local ok_env_yes = ui.attach_path('.env',
        { confirm_secret = yes })
      local env_chip = ui.state().attachments[1]
      ui.remove_attachment(1)
      -- fora do root e symlink para fora
      local outside = vim.fn.tempname()
      write(outside, 'fora do projeto')
      local ok_outside, err_outside = ui.attach_path(outside,
        { quiet = true })
      vim.uv.fs_symlink(outside, root .. '/atalho.txt')
      local ok_link, err_link = ui.attach_path('atalho.txt',
        { quiet = true })
      local ok_bin, err_bin = ui.attach_path('binario.dat',
        { quiet = true })
      -- print agora anexa no CreatingJ (attachment base64)
      local ok_png = ui.attach_path('print.png', { quiet = true })
      local png_chip = ui.state().attachments[1]
      ui.remove_attachment(1)
      -- defesa em profundidade: bmp direto no chat não chama rede
      local before = read_state(server).count
      local handle, err_chat = ai.chat('olha o print', {
        attachments = { { kind = 'image', rel = 'print.bmp',
          name = 'print.bmp', mime = 'image/bmp', data = 'x',
          bytes = 1 } },
        callbacks = {},
      })
      -- workspace não confiável: bloqueia sem confirmação
      local attach = require('grandoj.ai_attach')
      local untrusted = vim.fn.tempname()
      vim.fn.mkdir(untrusted, 'p')
      write(untrusted .. '/a.txt', 'oi')
      local att_untrusted, _, kind_untrusted =
        attach.read_attachment(untrusted, 'a.txt', {})
      local att_confirmed = attach.read_attachment(
        untrusted, 'a.txt',
        { confirm_untrusted = yes })
      return {
        ok_env_no = ok_env_no, chips_env_no = chips_env_no,
        note_env = note_env:find('segredo não anexado', 1, true)
          ~= nil,
        ok_env_yes = ok_env_yes,
        env_secret = env_chip and env_chip.secret,
        ok_outside = ok_outside,
        err_outside = err_outside:find('fora do projeto', 1, true)
          ~= nil,
        ok_link = ok_link,
        err_link = err_link:find('fora do projeto', 1, true) ~= nil,
        ok_bin = ok_bin,
        err_bin = err_bin:find('binário', 1, true) ~= nil,
        ok_png = ok_png,
        png_kind = png_chip and png_chip.kind,
        chips_final = #ui.state().attachments,
        handle = handle, err_chat = err_chat,
        network_same = read_state(server).count == before,
        att_untrusted = att_untrusted,
        kind_untrusted = kind_untrusted,
        att_confirmed = att_confirmed and att_confirmed.rel,
        health = table.concat(ai.health_lines(), '\n'),
      }
    ]])
    eq(false, out.ok_env_no)
    eq(0, out.chips_env_no)
    eq(true, out.note_env)
    eq(true, out.ok_env_yes)
    eq(true, out.env_secret)
    eq(false, out.ok_outside)
    eq(true, out.err_outside)
    eq(false, out.ok_link)
    eq(true, out.err_link)
    eq(false, out.ok_bin)
    eq(true, out.err_bin)
    eq(true, out.ok_png)
    eq('image', out.png_kind)
    eq(0, out.chips_final)
    eq(nil, out.handle)
    eq(true, out.err_chat:find('não converte bmp', 1, true)
      ~= nil)
    eq(true, out.network_same)
    eq(nil, out.att_untrusted)
    eq('untrusted', out.kind_untrusted)
    eq('a.txt', out.att_confirmed)
    eq(true, out.health:find('attachment (máx. 4', 1, true)
      ~= nil)
  end)

  it('limites: corte declarado, total, teto de arquivos e payload CreatingJ sem corte silencioso', function()
    local out = lua([[
      local server = start_fake(fake_cj)
      local root = project()
      write(root .. '/grande.txt', string.rep('a', 20000))
      write(root .. '/outro.txt', string.rep('b', 20000))
      local ai = setup_creatingj(server)
      login(ai)
      local ui = require('grandoj.ui.ai')
      ui.open()
      assert(ui.attach_path('grande.txt'))
      local chip = ui.state().attachments[1]
      local ok_second, err_second = ui.attach_path('outro.txt',
        { quiet = true })
      -- teto de arquivos (módulo direto, lista cheia)
      local attach = require('grandoj.ai_attach')
      local full = {}
      for i = 1, 8 do
        full[i] = { kind = 'text', rel = 'f' .. i, bytes = 1 }
      end
      local att_full, err_full = attach.read_attachment(
        root, 'README.md', { current = full })
      -- mensagem + anexo acima de 16000: recusa, não corta, não chama
      local before = read_state(server).count
      type_input(ui, string.rep('pergunta longa ', 400))
      local sent = ui.send()
      local text = lines_text(ui)
      return {
        truncated = chip.truncated, chip_bytes = chip.bytes,
        chip_label = chip.label,
        ok_second = ok_second,
        err_second = err_second:find('limite total', 1, true) ~= nil,
        att_full = att_full,
        err_full = err_full:find('limite de 8 anexos', 1, true) ~= nil,
        sent = sent,
        network_same = read_state(server).count == before,
        limit_shown = text:find('passou do limite do CreatingJ',
          1, true) ~= nil,
        chips_kept = #ui.state().attachments,
      }
    ]])
    eq(true, out.truncated)
    eq(12000, out.chip_bytes)
    eq(true, out.chip_label:find('cortado', 1, true) ~= nil)
    eq(false, out.ok_second)
    eq(true, out.err_second)
    eq(nil, out.att_full)
    eq(true, out.err_full)
    eq(false, out.sent)
    eq(true, out.network_same)
    eq(true, out.limit_shown)
    eq(1, out.chips_kept)
  end)

  it('sem login anexa local mas enviar pede login e não chama a rede', function()
    local out = lua([[
      local server = start_fake(fake_cj)
      project()
      setup_creatingj(server)
      local prompts = 0
      vim.ui.input = function(_, cb) prompts = prompts + 1 cb(nil) end
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_bottom('ia')
      assert(ui.attach_path('src/App.java'))
      -- compositor desabilitado sem sessão: enviar o anexo
      -- pede login e mantém o chip esperando
      local sent = ui.send()
      return {
        sent = sent, prompts = prompts,
        count = read_state(server).count,
        chips_kept = #ui.state().attachments,
        text = lines_text(ui),
      }
    ]])
    eq(false, out.sent)
    eq(1, out.prompts)
    eq(0, out.count)
    eq(1, out.chips_kept)
    eq(true, out.text:find('Faça login', 1, true) ~= nil)
    eq(true, out.text:find('[Entrar]', 1, true)
      ~= nil)
  end)

  it('provedor OpenAI-compatible recebe imagem como image_url e texto como contexto', function()
    local out = lua([[
      local server = start_fake(fake_ai, '/v1')
      project()
      vim.env.GRANDOJ_AI_API_KEY = 'chave-falsa-de-teste'
      require('grandoj.core').setup({
        splash = false, layout_restore = false,
        ai = { provider = 'openai', base_url = server.base_url,
          model = 'fake-ok' } })
      local ai = require('grandoj.ai')
      assert(ai.set_enabled(true,
        { confirm = function() return true end }))
      local ui = require('grandoj.ui.ai')
      ui.open()
      assert(ui.attach_path('print.png'))
      assert(ui.attach_path('src/App.java'))
      local chips = ui.state().attachments
      type_input(ui, 'o que tem no print e no código?')
      assert(ui.send())
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local state = read_state(server)
      local parts = state.last_body.messages[#state.last_body.messages]
        .content
      return {
        chip_kinds = { chips[1].kind, chips[2].kind },
        image_parts = state.image_parts,
        text_has_code = state.last_text:find('MARCADOR-APP', 1, true)
          ~= nil,
        part_types = { parts[1].type, parts[2].type },
        data_uri = parts[2].image_url.url:sub(1, 22),
        status_image = ai.status().attachments.image,
        health = table.concat(ai.health_lines(), '\n'),
      }
    ]])
    eq({ 'image', 'text' }, out.chip_kinds)
    eq(1, out.image_parts)
    eq(true, out.text_has_code)
    eq({ 'text', 'image_url' }, out.part_types)
    eq('data:image/png;base64,', out.data_uri)
    eq(true, out.status_image)
    eq(true, out.health:find('image_url', 1, true) ~= nil)
  end)
end)
