local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

local function make_project()
  return lua([[
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. '/src/main', 'p')
    vim.fn.mkdir(root .. '/build', 'p')
    vim.fn.writefile({ '<project/>' }, root .. '/pom.xml')
    vim.fn.writefile({ 'build/', '*.log' }, root .. '/.gitignore')
    vim.fn.writefile({
      'public class Main {',
      '  String nome = "GrandoJ TUI";',
      '  String outro = "GrandoJ de novo";',
      '}',
    }, root .. '/src/main/Main.java')
    vim.fn.writefile({ 'class CursoController {}' }, root .. '/src/main/CursoController.java')
    vim.fn.writefile({ 'GrandoJ escondido' }, root .. '/build/Oculto.java')
    vim.fn.writefile({ 'GrandoJ log' }, root .. '/debug.log')
    vim.fn.writefile({ 'GrandoJ segredo' }, root .. '/.env')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    return root
  ]])
end

describe('GrandoJ TUI GJ07', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
    lua([[require('grandoj').setup({ splash = false, layout_restore = false })]])
    lua([[vim.wait(80)]])
    api.nvim_command('enew!')
  end)

  it('arquivos fuzzy respeitam gitignore e ocultos', function()
    local root = make_project()
    local items = lua(([[return require('grandoj.search').file_items(%q, 'mnjv', {})]]):format(root))
    eq('src/main/Main.java', items[1].rel)
    local all = lua(([[return require('grandoj.search').list_files(%q, {})]]):format(root))
    local joined = table.concat(all.files, '\n')
    eq(nil, joined:match('Oculto'))
    eq(nil, joined:match('debug%.log'))
    eq(nil, joined:match('%.env'))
    local hidden = lua(([[return require('grandoj.search').list_files(%q, { show_hidden = true })]])
      :format(root))
    eq(true, table.concat(hidden.files, '\n'):match('%.env') ~= nil)
    local camel = lua(([[return require('grandoj.search').file_items(%q, 'cc', {})]]):format(root))
    eq('src/main/CursoController.java', camel[1].rel)
  end)

  it('conteúdo com ripgrep e fallback interno, gitignore nos dois', function()
    local root = make_project()
    local rg = lua(([[return require('grandoj.search').content_search_sync(%q, 'GrandoJ', {})]])
      :format(root))
    eq(2, #rg.items)
    eq('src/main/Main.java', rg.items[1].rel)
    if lua([[return require('grandoj.search').has_ripgrep()]]) then
      eq('ripgrep', rg.engine)
    end
    local fallback = lua(
      ([[return require('grandoj.search').content_search_sync(%q, 'GrandoJ', { force_fallback = true })]])
        :format(root)
    )
    eq(2, #fallback.items)
    eq(true, fallback.engine:match('interno') ~= nil)
    -- consulta começando por hífen não vira opção de comando
    local dash = lua(([[return require('grandoj.search').content_search_sync(%q, '-GrandoJ', {})]])
      :format(root))
    eq(0, #dash.items)
    local regex = lua(
      ([[return require('grandoj.search').content_search_sync(%q, 'GrandoJ (TUI|de)', { regex = true, force_fallback = true })]])
        :format(root)
    )
    eq(2, #regex.items)
  end)

  it('limite, cancelamento e symlink para fora do root', function()
    local root = make_project()
    local limited = lua(
      ([[return require('grandoj.search').content_search_sync(%q, 'GrandoJ', { limit = 1, force_fallback = true })]])
        :format(root)
    )
    eq(1, #limited.items)
    eq(true, limited.truncated)
    local cancelled = lua(([[      local search = require('grandoj.search')
      local result
      local handle = search.content_search_async(%q, 'GrandoJ', { force_fallback = true }, function(r)
        result = r
      end)
      handle.cancel()
      vim.wait(2000, function() return result ~= nil end, 10)
      return result
    ]]):format(root))
    eq(true, cancelled.cancelled)
    lua(([[vim.uv.fs_symlink('/etc/hostname', %q)]]):format(root .. '/atalho.txt'))
    local listed = lua(([[return require('grandoj.search').list_files(%q, {})]]):format(root))
    eq(nil, table.concat(listed.files, '\n'):match('atalho'))
    eq(true, listed.skipped_symlinks >= 1)
  end)

  it('universal agrupa, abre resultado e registra histórico', function()
    local root = make_project()
    api.nvim_command('edit ' .. root .. '/pom.xml')
    lua([[require('grandoj.ui.search').open('everywhere', 'Main')]])
    lua([[vim.wait(1500, function()
      for _, item in ipairs(require('grandoj.ui.search').results()) do
        if item.kind == 'content' then return true end
      end
      return false
    end, 50)]])
    local kinds = lua([[
      local out = {}
      for _, item in ipairs(require('grandoj.ui.search').results()) do
        out[#out + 1] = item.kind .. ':' .. item.label
      end
      return out
    ]])
    eq('file:Main.java', kinds[1])
    local has_content, has_buffer = false, false
    for _, entry in ipairs(kinds) do
      has_content = has_content or entry:match('^content:') ~= nil
      has_buffer = has_buffer or entry:match('^buffer:pom%.xml') ~= nil
    end
    eq(true, has_content)
    eq(false, has_buffer) -- pom.xml não casa com "Main"
    lua([[require('grandoj.ui.search').set_query('pom')]])
    lua([[vim.wait(800)]])
    local buffer_found = lua([[
      for _, item in ipairs(require('grandoj.ui.search').results()) do
        if item.kind == 'buffer' and item.label == 'pom.xml' then return true end
      end
      return false
    ]])
    eq(true, buffer_found)
    lua([[require('grandoj.ui.search').set_query('GrandoJ de novo')]])
    lua([[vim.wait(1500, function()
      local first = require('grandoj.ui.search').results()[1]
      return first ~= nil and first.kind == 'content'
    end, 50)]])
    lua([[require('grandoj.ui.search').open_selected()]])
    eq(root .. '/src/main/Main.java', api.nvim_buf_get_name(0))
    eq(3, api.nvim_win_get_cursor(0)[1])
    local history = lua([[return require('grandoj.search').history()]])
    eq('GrandoJ de novo', history[1].query)
  end)

  it('ações e recentes na mesma entrada, atalhos apontando para a busca', function()
    make_project()
    local actions = lua([[return require('grandoj.search').action_items('tema', {})]])
    eq('grandoj.theme.toggle', actions[1].action_id)
    local help = lua([[return table.concat(require('grandoj.keymaps.help').lines(), '\n')]])
    eq(true, help:match('pesquisa universal') ~= nil)
    eq(nil, help:match('universal na GJ07'))
    local desc = lua([[return require('grandoj.core.actions').get('grandoj.search.open_file').description]])
    eq(nil, desc:match(':find'))
    eq(2, lua([[return vim.fn.exists(':GrandoJSearch')]]))
  end)

  it('substituir confirma por arquivo, cancela e pula buffer modificado', function()
    local root = make_project()
    local refused = lua(([[      return require('grandoj.search').replace_in_project(%q, 'GrandoJ', 'GJ', {
        confirm = function() return false end,
      })
    ]]):format(root))
    eq(0, refused.files_changed)
    eq(true, lua(([[return table.concat(vim.fn.readfile(%q), '\n'):match('GrandoJ TUI') ~= nil]])
      :format(root .. '/src/main/Main.java')))
    local cancelled = lua(([[      return require('grandoj.search').replace_in_project(%q, 'GrandoJ', 'GJ', {
        confirm = function() return 'cancel' end,
      })
    ]]):format(root))
    eq(true, cancelled.cancelled)
    eq(0, cancelled.files_changed)
    -- sem confirmação nada muda
    local silent = lua(([[      return require('grandoj.search').replace_in_project(%q, 'GrandoJ', 'GJ', {})
    ]]):format(root))
    eq(0, silent.files_changed)
    local done = lua(([[      return require('grandoj.search').replace_in_project(%q, 'GrandoJ', 'GJ', {
        confirm = function(rel, count, preview)
          assert(rel == 'src/main/Main.java' and count == 2 and #preview >= 1)
          return true
        end,
      })
    ]]):format(root))
    eq(1, done.files_changed)
    eq(2, done.replacements)
    eq(true, lua(([[return table.concat(vim.fn.readfile(%q), '\n'):match('GJ TUI') ~= nil]])
      :format(root .. '/src/main/Main.java')))
    -- buffer modificado é pulado, nunca sobrescrito
    api.nvim_command('edit ' .. root .. '/src/main/CursoController.java')
    api.nvim_buf_set_lines(0, 0, -1, false, { 'class CursoController { String x = "GJ"; }' })
    local skipped = lua(([[      return require('grandoj.search').replace_in_project(%q, 'GJ', 'GrandoJ', {
        confirm = function() return true end,
      })
    ]]):format(root))
    eq(1, skipped.files_changed) -- Main.java volta
    eq('src/main/CursoController.java', skipped.skipped_modified[1])
  end)
end)
