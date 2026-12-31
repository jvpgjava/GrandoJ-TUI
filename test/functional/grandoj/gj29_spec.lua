local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local preamble = [==[
  local function setup()
    -- atalhos salvos de outro teste não vazam para este
    vim.uv.fs_unlink(vim.fn.stdpath('data')
      .. '/grandoj-keybindings.json')
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. '/sub', 'p')
    vim.fn.writefile({ '{}' }, root .. '/package.json')
    vim.fn.writefile({ 'nota da subpasta' }, root .. '/sub/nota.txt')
    vim.fn.writefile({ 'outro' }, root .. '/outro.md')
    vim.fn.writefile({ 'oculto' }, root .. '/.oculto.txt')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    require('grandoj.workspace.trust').allow(root)
    vim.env.GRANDOJ_AI_API_KEY = 'chave-falsa'
    require('grandoj.core').setup({
      splash = false, layout_restore = false,
      ai = { provider = 'openai' } })
    return root
  end
  local function find_line(lines, needle)
    for i, line in ipairs(lines) do
      local col = line:find(needle, 1, true)
      if col then return i, col end
    end
  end
]==]

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj anexos por seletor/clipboard e atalhos', function()
  before_each(function()
    clear()
  end)

  it('botão [Anexar] abre seletor que navega, filtra, mostra ocultos e anexa', function()
    local out = lua([==[
      local root = setup()
      local ui = require('grandoj.ui.ai')
      local picker = require('grandoj.ui.file_picker')
      require('grandoj.ui.layout').open_ai()
      local chat = table.concat(ui.state().lines, '\n')
      local line, col = find_line(ui.state().lines, '[Anexar]')
      ui.click({ winid = ui.state().win, line = line, column = col })
      local opened = picker.state()
      local starts_at_project = opened.open
        and opened.dir == (vim.uv.fs_realpath(root) or root)
      local hidden_before = table.concat(opened.lines, '\n')
        :find('.oculto.txt', 1, true) ~= nil
      picker.toggle_hidden()
      local hidden_after = table.concat(picker.state().lines, '\n')
        :find('.oculto.txt', 1, true) ~= nil
      picker.toggle_hidden()
      -- filtra digitando, entra na pasta, volta, entra de novo
      picker.set_filter('sub')
      picker.choose()
      local in_sub = picker.state().dir:sub(-4) == '/sub'
      picker.up()
      local back = picker.state().dir
        == (vim.uv.fs_realpath(root) or root)
      picker.set_filter('sub')
      picker.choose()
      picker.set_filter('nota')
      picker.choose()
      local chips = ui.state().attachments
      -- clique do mouse num arquivo também anexa
      ui.attach_file_picker()
      local pline, pcol = find_line(picker.state().lines, 'outro.md')
      picker.click({ line = pline, column = pcol })
      return {
        buttons = chat:find('[Anexar]', 1, true) ~= nil
          and chat:find('[@ projeto]', 1, true) ~= nil
          and chat:find('[Anexar por caminho]', 1, true) ~= nil
          and chat:find('[Colar imagem]', 1, true) ~= nil,
        starts_at_project = starts_at_project,
        hidden_before = hidden_before,
        hidden_after = hidden_after,
        in_sub = in_sub, back = back,
        picker_closed = not picker.state().open,
        chips = #ui.state().attachments,
        first_chip = chips[1] and chips[1].rel,
      }
    ]==])
    eq(true, out.buttons)
    eq(true, out.starts_at_project)
    eq(false, out.hidden_before)
    eq(true, out.hidden_after)
    eq(true, out.in_sub)
    eq(true, out.back)
    eq(true, out.picker_closed)
    eq(2, out.chips)
    eq('sub/nota.txt', out.first_chip)
  end)

  it('clipboard sem ferramenta recusa honesto; com imagem vira chip', function()
    local out = lua([==[
      setup()
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      local ok_missing, err_missing = ui.attach_clipboard({
        quiet = true, platform = 'linux', wayland = false,
        executable = function() return false end })
      local png = '\137PNG\r\n\26\n' .. string.rep('\0', 64)
      local ok_png, att = ui.attach_clipboard({
        quiet = true, platform = 'linux', wayland = false,
        executable = function(name) return name == 'xclip' end,
        runner = function(cmd)
          assert(cmd[1] == 'xclip')
          return png, 0
        end })
      local ok_empty, err_empty = ui.attach_clipboard({
        quiet = true, platform = 'macos',
        executable = function(name) return name == 'pngpaste' end,
        runner = function() return '', 1 end })
      local ok_win = ui.attach_clipboard({
        quiet = true, platform = 'windows',
        executable = function(name) return name == 'powershell' end,
        runner = function() return vim.base64.encode(png), 0 end })
      local chips = ui.state().attachments
      return {
        ok_missing = ok_missing, err_missing = err_missing,
        ok_png = ok_png, rel = att and att.rel,
        mime = att and att.mime,
        ok_empty = ok_empty, err_empty = err_empty,
        ok_win = ok_win, chips = #chips,
        second_rel = chips[2] and chips[2].rel,
      }
    ]==])
    eq(false, out.ok_missing)
    eq(true, out.err_missing:find('xclip/wl-paste', 1, true) ~= nil)
    eq(true, out.err_missing:find('Nada foi baixado', 1, true) ~= nil)
    eq(true, out.ok_png)
    eq('print-colado.png', out.rel)
    eq('image/png', out.mime)
    eq(false, out.ok_empty)
    eq(true, out.err_empty:find('não tem imagem', 1, true) ~= nil)
    eq(true, out.ok_win)
    eq(2, out.chips)
    eq('print-colado-2.png', out.second_rel)
  end)

  it('atalhos: busca, rebind persiste, conflito não aplica, resets', function()
    local out = lua([==[
      setup()
      local customize = require('grandoj.keymaps.customize')
      local registry = require('grandoj.keymaps.registry')
      vim.cmd('GrandoJKeybindings')
      local opened = customize.state()
      customize.set_filter('seletor de arquivos')
      local row = customize.selected_row()
      local ok_rebind = customize.rebind(row.id, '<C-A-j>')
      local mapped = vim.fn.maparg('<C-A-j>', 'n', false, true)
      local persisted = customize.load()['grandoj.ai.attach_file']
      local stat = vim.uv.fs_stat(customize.path())
      -- conflito: salvar já quer a tecla do anexar; nada muda
      local ok_conflict, msg_conflict =
        customize.rebind('grandoj.editor.save', '<C-A-j>')
      local save_keys = registry.effective_keys('grandoj.editor.save')
      -- captura de tecla apertada converte para notação
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(
        '<C-A-k>', true, false, true), 't', false)
      local captured = customize.capture_key()
      -- reset por ação e geral
      customize.reset('grandoj.ai.attach_file')
      local after_reset = registry.effective_keys(
        'grandoj.ai.attach_file')
      customize.rebind('grandoj.ai.paste_image', '<C-A-p>')
      customize.reset_all()
      local after_all = registry.effective_keys(
        'grandoj.ai.paste_image')
      -- rebind vale sobre o perfil Vim também
      require('grandoj.keymaps').set_profile('vim')
      customize.rebind('grandoj.ai.attach_file', '<F6>')
      local vim_mapped = vim.fn.maparg('<F6>', 'n', false, true)
      customize.reset_all()
      local lines = table.concat(customize.state().lines, '\n')
      return {
        opened = opened.open,
        header = table.concat(opened.lines, '\n')
          :find('vale sobre o perfil', 1, true) ~= nil,
        row_id = row and row.id,
        ok_rebind = ok_rebind,
        mapped_desc = mapped and mapped.desc,
        persisted = persisted,
        private_mode = stat and (stat.mode % 512),
        ok_conflict = ok_conflict, msg_conflict = msg_conflict,
        save_keys = save_keys, captured = captured,
        after_reset = after_reset, after_all = after_all,
        vim_desc = vim_mapped and vim_mapped.desc,
        chat_group = lines:find('Chat IA', 1, true) ~= nil,
      }
    ]==])
    eq(true, out.opened)
    eq(true, out.header)
    eq('grandoj.ai.attach_file', out.row_id)
    eq(true, out.ok_rebind)
    eq(true, out.mapped_desc:find('seletor de arquivos', 1, true) ~= nil)
    eq('<C-A-j>', out.persisted)
    eq(384, out.private_mode)
    eq(false, out.ok_conflict)
    eq(true, out.msg_conflict:find('conflito, nada foi aplicado', 1, true) ~= nil)
    eq({ '<C-s>' }, out.save_keys)
    eq('<C-A-k>', out.captured)
    eq({}, out.after_reset)
    eq({}, out.after_all)
    eq(true, out.vim_desc:find('seletor de arquivos', 1, true) ~= nil)
    eq(true, out.chat_group)
  end)
end)
