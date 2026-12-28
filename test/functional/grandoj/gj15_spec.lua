local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code)
  return api.nvim_exec_lua(code, {})
end

describe('grandoj performance e modo lite', function()
  before_each(function()
    clear()
  end)

  it('lite desliga integracoes, mantem protecoes e respeita opt-in', function()
    local result = lua([[
      require('grandoj.core').setup({ mode = 'lite' })
      local cfg = require('grandoj.core').state().config
      local trust = require('grandoj.workspace.trust')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      local before = trust.status(root)
      local explicit = require('grandoj.config').validate(
        { mode = 'lite', lsp_enabled = true, treesitter = true })
      local health = table.concat(require('grandoj.perf').health_lines(), '\n')
      return {
        mode = cfg.mode, optional = cfg.optional_features,
        splash = cfg.splash, layout_restore = cfg.layout_restore,
        lsp = cfg.lsp_enabled, treesitter = cfg.treesitter,
        plugins_loaded = package.loaded['grandoj.plugins'] ~= nil,
        trust_before = before,
        explicit_lsp = explicit.lsp_enabled,
        explicit_ts = explicit.treesitter,
        health_lite = health:match('nunca desliga') ~= nil,
        health_budget = health:match('orçamento') ~= nil,
        perf_cmd = vim.fn.exists(':GrandoJPerf'),
      }
    ]])
    eq('lite', result.mode)
    eq(false, result.optional)
    eq(false, result.splash)
    eq(false, result.layout_restore)
    eq(false, result.lsp)
    eq(false, result.treesitter)
    eq(false, result.plugins_loaded)
    eq(true, result.trust_before ~= 'trusted')
    eq(true, result.explicit_lsp)
    eq(true, result.explicit_ts)
    eq(true, result.health_lite)
    eq(true, result.health_budget)
    eq(2, result.perf_cmd)
  end)

  it('abrir texto nao carrega linguagem, git, debug nem paineis', function()
    local result = lua([[
      require('grandoj.core').setup({ splash = false })
      local path = vim.fn.tempname() .. '.txt'
      vim.fn.writefile({ 'nota simples' }, path)
      vim.cmd('edit ' .. vim.fn.fnameescape(path))
      local loaded = {}
      for _, name in ipairs(require('grandoj.perf').loaded_modules()) do
        loaded[name] = true
      end
      return {
        java = loaded['grandoj.java'] or false,
        angular = loaded['grandoj.angular'] or false,
        kotlin = loaded['grandoj.kotlin'] or false,
        langs = loaded['grandoj.langs'] or false,
        git = loaded['grandoj.git'] or false,
        dap = loaded['grandoj.dap'] or false,
        debug_ui = loaded['grandoj.ui.debug'] or false,
        git_ui = loaded['grandoj.ui.git'] or false,
        explorer = loaded['grandoj.ui.explorer'] or false,
        search_ui = loaded['grandoj.ui.search'] or false,
        tasks = loaded['grandoj.tasks'] or false,
        terminal = loaded['grandoj.ui.terminal'] or false,
      }
    ]])
    for name, loaded in pairs(result) do
      eq(false, loaded, name .. ' nao deveria carregar abrindo txt')
    end
  end)

  it('arquivo grande e minificado degrada sem travar a edicao', function()
    local result = lua([[
      require('grandoj.core').setup({
        splash = false, large_file_bytes = 65536,
        large_file_lines = 1000, long_line_bytes = 1000,
      })
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, 'p')
      -- minificado: uma linha gigante
      local mini = dir .. '/bundle.min.js'
      local f = io.open(mini, 'w')
      f:write('var x="' .. string.rep('a', 200000) .. '";')
      f:close()
      vim.cmd('edit ' .. vim.fn.fnameescape(mini))
      local mini_buf = vim.api.nvim_get_current_buf()
      local _, lsp_state = require('grandoj.lsp').maybe_start(mini_buf)
      local pairs_map = vim.fn.maparg('(', 'i', false, true)
      vim.api.nvim_buf_set_lines(mini_buf, 1, 1, false, { '// editado' })
      vim.cmd('write')
      -- muitas linhas
      local many = dir .. '/muitas.txt'
      local lines = {}
      for i = 1, 3000 do lines[i] = 'linha ' .. i end
      vim.fn.writefile(lines, many)
      vim.cmd('edit ' .. vim.fn.fnameescape(many))
      local many_reason = vim.b.grandoj_large_file
      -- arquivo normal nao degrada
      local small = dir .. '/pequeno.txt'
      vim.fn.writefile({ 'oi' }, small)
      vim.cmd('edit ' .. vim.fn.fnameescape(small))
      return {
        mini_reason = vim.b[mini_buf].grandoj_large_file,
        mini_syntax = vim.bo[mini_buf].syntax,
        mini_wrap = vim.wo.wrap,
        lsp_state = lsp_state,
        has_pairs = pairs_map ~= nil and next(pairs_map) ~= nil,
        edited = vim.fn.readfile(mini)[2],
        many_reason = many_reason,
        small_reason = vim.b.grandoj_large_file,
      }
    ]])
    eq(true, result.mini_reason ~= nil)
    eq('', result.mini_syntax)
    eq(true, result.lsp_state:match('arquivo grande') ~= nil)
    eq(false, result.has_pairs)
    eq('// editado', result.edited)
    eq(true, result.many_reason ~= nil)
    eq(nil, result.small_reason)
  end)

  it('explorador corta em repo grande e declara o corte', function()
    local result = lua([[
      require('grandoj.core').setup({ splash = false, explorer_limit = 100 })
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      for i = 1, 300 do
        vim.fn.writefile({ 'x' }, ('%s/arquivo-%03d.txt'):format(root, i))
      end
      local explorer = require('grandoj.ui.explorer')
      explorer.set_root(root)
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_win_set_buf(0, buf)
      explorer.attach(buf, vim.api.nvim_get_current_win())
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      return {
        count = #lines,
        truncated = explorer.truncated(),
        marker = lines[#lines]:match('cortado em 100') ~= nil,
      }
    ]])
    eq(true, result.count <= 103)
    eq(true, result.truncated)
    eq(true, result.marker)
  end)

  it('busca em repo grande respeita limite, detalhe curto e cancelamento', function()
    local result = lua([[
      require('grandoj.core').setup({ splash = false })
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      for i = 1, 120 do
        local lines = {}
        for j = 1, 20 do
          lines[j] = 'agulha ' .. string.rep('x', 500) .. ' ' .. j
        end
        vim.fn.writefile(lines, ('%s/f-%03d.txt'):format(root, i))
      end
      local search = require('grandoj.search')
      local found = search.content_search_sync(root, 'agulha', { limit = 50 })
      local max_detail = 0
      for _, item in ipairs(found.items) do
        max_detail = math.max(max_detail, #item.detail)
      end
      local listed = search.list_files(root, { limit = 10 })
      local exact_root = vim.fn.tempname()
      vim.fn.mkdir(exact_root, 'p')
      for i = 1, 10 do
        vim.fn.writefile({ 'x' }, exact_root .. '/a' .. i .. '.txt')
      end
      local exact = search.list_files(exact_root, { limit = 10 })
      -- cancelamento do fallback antes da primeira fatia
      local cancelled
      local handle = search.content_search_async(root, 'agulha',
        { force_fallback = true, limit = 5000 }, function(r)
          cancelled = r
        end)
      handle.cancel()
      vim.wait(3000, function() return cancelled ~= nil end, 10)
      return {
        items = #found.items, truncated = found.truncated,
        max_detail = max_detail,
        listed = #listed.files, listed_truncated = listed.truncated,
        exact = #exact.files, exact_truncated = exact.truncated,
        cancelled = cancelled and cancelled.cancelled or false,
      }
    ]])
    eq(50, result.items)
    eq(true, result.truncated)
    eq(true, result.max_detail <= 303)
    eq(10, result.listed)
    eq(true, result.listed_truncated)
    eq(10, result.exact)
    eq(false, result.exact_truncated)
    eq(true, result.cancelled)
  end)
end)
