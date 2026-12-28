--- Edição inteligente genérica: Tree-sitter quando há parser,
--- sintaxe clássica como fallback declarado, pares automáticos,
--- seleção estrutural e snippets do usuário como dados.
--- Parser nunca é baixado sem consentimento explícito.
local M = {}

local config = {}
local pairs_map = { ['('] = ')', ['['] = ']', ['{'] = '}', ['"'] = '"', ["'"] = "'", ['`'] = '`' }

---@param bufnr integer|nil
---@return string state ativo|fallback, string|nil lang
function M.treesitter_status(bufnr)
  if not bufnr or bufnr == 0 then bufnr = vim.api.nvim_get_current_buf() end
  local lang = vim.treesitter.language.get_lang(vim.bo[bufnr].filetype)
  if lang and vim.treesitter.highlighter.active[bufnr] then
    return 'ativo', lang
  end
  return 'fallback', lang
end

local function try_treesitter(bufnr)
  if config.treesitter == false then
    return 'fallback'
  end
  local lang = vim.treesitter.language.get_lang(vim.bo[bufnr].filetype)
  if not lang then
    return 'fallback'
  end
  local ok = pcall(vim.treesitter.start, bufnr, lang)
  if not ok then
    return 'fallback' -- sem parser: sintaxe clássica segue valendo
  end
  for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
    vim.wo[win].foldmethod = 'expr'
    vim.wo[win].foldexpr = 'v:lua.vim.treesitter.foldexpr()'
    -- arquivo abre desdobrado; dobrar continua disponível (zc/za)
    vim.wo[win].foldenable = true
    vim.wo[win].foldlevel = 99
  end
  if vim.treesitter.query.get(lang, 'indents') then
    vim.bo[bufnr].indentexpr = "v:lua.require'grandoj.editing'.indentexpr()"
  end
  return 'ativo'
end

function M.indentexpr()
  local ok, result = pcall(vim.treesitter.indentexpr)
  return ok and result or -1
end

--- Seleção estrutural: expande para o nó Tree-sitter pai.
---@return boolean
function M.select_parent()
  local node = vim.treesitter.get_node()
  if not node then
    return false
  end
  local parent = node:parent()
  local target = parent or node
  local sr, sc, er, ec = target:range()
  vim.api.nvim_win_set_cursor(0, { sr + 1, sc })
  vim.cmd('normal! v')
  vim.api.nvim_win_set_cursor(0, { er + 1, math.max(0, ec - 1) })
  return true
end

--- Snippet do usuário como dado: $1 vira posição final do cursor.
---@param name string|nil
---@return boolean
function M.expand_snippet(name)
  local snippets = config.snippets or {}
  local body = name and snippets[name]
  if not body then
    local word = vim.fn.expand('<cword>')
    body = snippets[word]
    if body then
      vim.cmd('normal! diw')
    end
  end
  if type(body) ~= 'string' then
    return false
  end
  local lines = vim.split(body, '\n', { plain = true })
  local cursor_line, cursor_col
  for i, line in ipairs(lines) do
    local col = line:find('$1', 1, true)
    if col then
      cursor_line, cursor_col = i, col - 1
      lines[i] = line:gsub('%$1', '', 1)
    end
    lines[i] = lines[i]:gsub('%$0', '')
  end
  local row = vim.api.nvim_win_get_cursor(0)[1]
  vim.api.nvim_put(lines, 'c', true, true)
  if cursor_line then
    vim.api.nvim_win_set_cursor(0, { row + cursor_line - 1, cursor_col })
  end
  return true
end

local function setup_pairs(bufnr)
  if config.autopairs == false then
    return
  end
  for open, close in pairs(pairs_map) do
    vim.keymap.set('i', open, function()
      local col = vim.api.nvim_win_get_cursor(0)[2]
      local line = vim.api.nvim_get_current_line()
      local next_char = line:sub(col + 1, col + 1)
      if open == close and next_char == close then
        return '<Right>'
      end
      return open .. close .. '<Left>'
    end, { buffer = bufnr, expr = true, desc = 'GrandoJ: par automático' })
    if open ~= close then
      vim.keymap.set('i', close, function()
        local col = vim.api.nvim_win_get_cursor(0)[2]
        local line = vim.api.nvim_get_current_line()
        if line:sub(col + 1, col + 1) == close then
          return '<Right>'
        end
        return close
      end, { buffer = bufnr, expr = true, desc = 'GrandoJ: fechar par' })
    end
  end
  vim.keymap.set('i', '<BS>', function()
    local col = vim.api.nvim_win_get_cursor(0)[2]
    local line = vim.api.nvim_get_current_line()
    local before, after = line:sub(col, col), line:sub(col + 1, col + 1)
    if pairs_map[before] == after and before ~= '' then
      return '<BS><Del>'
    end
    return '<BS>'
  end, { buffer = bufnr, expr = true, desc = 'GrandoJ: apagar par vazio' })
end

function M.setup(cfg)
  config = cfg or {}
  vim.o.foldlevel = 99
  local group = vim.api.nvim_create_augroup('grandoj_editing', { clear = true })
  vim.api.nvim_create_autocmd('FileType', {
    group = group,
    desc = 'GrandoJ: Tree-sitter sob demanda e pares automáticos',
    callback = function(args)
      if vim.bo[args.buf].buftype == ''
          and not require('grandoj.perf').is_large(args.buf) then
        try_treesitter(args.buf)
        setup_pairs(args.buf)
      end
      if vim.bo[args.buf].buftype == ''
          and vim.bo[args.buf].filetype == 'dotenv' and config.env_mask then
        require('grandoj.filetypes').mask_env(args.buf, true)
      end
    end,
  })
end

function M.teardown()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_editing')
end

return M
