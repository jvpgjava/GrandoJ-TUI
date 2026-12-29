--- Performance e modo Lite: limites declarados, arquivo grande com
--- degradação honesta e auditoria do que carregou. Nada aqui desliga
--- proteção: confiança de workspace, swap/undo e confirmações ficam
--- valendo em qualquer modo, inclusive Lite e arquivo grande.
local M = {}

local config = {}
local large_notified = false

--- Orçamento declarado (medido por scripts/grandoj/benchmark.py,
--- mediana de 30 aberturas headless, cache quente, sem LSP):
--- estourar é regressão a investigar, não número a maquiar.
M.budget = {
  clean_ms = 25,
  clean_rss_mib = 16,
  padrao_ms = 60,
  padrao_rss_mib = 25,
  lite_ms = 50,
  lite_rss_mib = 22,
  idle_cpu_pct = 1,
  buffers100_rss_mib = 40,
}

function M.limits()
  return {
    large_file_bytes = config.large_file_bytes or 2 * 1024 * 1024,
    large_file_lines = config.large_file_lines or 100000,
    long_line_bytes = config.long_line_bytes or 10000,
    explorer_limit = config.explorer_limit or 2000,
  }
end

---@param path string|nil
---@return string|nil reason motivo se o arquivo em disco é grande
function M.classify_path(path)
  if not path or path == '' then
    return nil
  end
  local stat = vim.uv.fs_stat(path)
  if stat and stat.type == 'file' and stat.size > M.limits().large_file_bytes then
    return ('arquivo de %.1f MiB (limite %.1f MiB)'):format(
      stat.size / 1048576, M.limits().large_file_bytes / 1048576)
  end
  if stat and stat.type == 'file' then
    -- Amostra do início: linha longa denuncia minificado antes de
    -- carregar, para a degradação valer já no BufReadPre.
    local fd = vim.uv.fs_open(path, 'r', 438)
    if fd then
      local chunk = vim.uv.fs_read(fd, 65536, 0) or ''
      vim.uv.fs_close(fd)
      local first_line = chunk:match('^[^\n]*') or ''
      if #first_line > M.limits().long_line_bytes then
        return ('linha de pelo menos %d bytes (limite %d, provável minificado)'):format(
          #first_line, M.limits().long_line_bytes)
      end
    end
  end
  return nil
end

---@param bufnr integer
---@return string|nil reason linhas demais ou linha longa (minificado)
function M.classify_buffer(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].buftype ~= '' then
    return nil
  end
  local limits = M.limits()
  local lines = vim.api.nvim_buf_line_count(bufnr)
  if lines > limits.large_file_lines then
    return ('%d linhas (limite %d)'):format(lines, limits.large_file_lines)
  end
  -- Linha longa: primeira linha e amostra do início; arquivo
  -- minificado denuncia na primeira. Amostra declarada, sem varrer
  -- o buffer inteiro a cada abertura.
  local sample = vim.api.nvim_buf_get_lines(bufnr, 0, math.min(lines, 200), false)
  for _, line in ipairs(sample) do
    if #line > limits.long_line_bytes then
      return ('linha de %d bytes (limite %d, provável minificado)'):format(
        #line, limits.long_line_bytes)
    end
  end
  return nil
end

---@param bufnr integer|nil
---@return boolean
function M.is_large(bufnr)
  if not bufnr or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  return vim.api.nvim_buf_is_valid(bufnr)
    and vim.b[bufnr].grandoj_large_file ~= nil
end

--- Aplica a degradação declarada: sem destaque sintático/Tree-sitter,
--- sem LSP, sem pares automáticos, sem wrap de linha gigante.
--- Edição, busca no buffer, undo e swap continuam normais.
---@param bufnr integer
---@param reason string
function M.mark_large(bufnr, reason)
  if vim.b[bufnr].grandoj_large_file then
    return
  end
  vim.b[bufnr].grandoj_large_file = reason
  vim.bo[bufnr].syntax = ''
  pcall(vim.treesitter.stop, bufnr)
  for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
    vim.wo[win].wrap = false
    vim.wo[win].cursorline = false
    vim.wo[win].foldmethod = 'manual'
  end
  if not large_notified then
    large_notified = true
    require('grandoj.ui.layout').notify(
      'Arquivo grande: destaque/LSP desligados neste buffer (:GrandoJPerf)',
      vim.log.levels.WARN)
  end
end

---@return string[] módulos grandoj já carregados (auditoria lazy)
function M.loaded_modules()
  local out = {}
  for name in pairs(package.loaded) do
    if name:match('^grandoj') then
      out[#out + 1] = name
    end
  end
  table.sort(out)
  return out
end

---@return string[] o que o Lite desliga e o que nunca desliga
function M.lite_lines()
  return {
    'modo Lite desliga: LSP automático, Tree-sitter, plugins, '
      .. 'tela de abertura, restauração automática de layout/sessão, '
      .. 'status Git no explorador e ações opcionais',
    'modo Lite mantém: edição e atalhos, busca e explorador sob '
      .. 'demanda, terminal e tarefas por ação explícita, tema',
    'modo Lite nunca desliga: confiança de workspace, swap/undo, '
      .. 'confirmações destrutivas e limites de arquivo grande/busca',
    'recurso desligado pelo Lite volta se você ligar na configuração '
      .. '(ex.: lsp_enabled = true com mode = "lite")',
  }
end

---@return string[]
function M.health_lines()
  local limits = M.limits()
  local lines = {
    ('performance: arquivo grande > %.1f MiB, > %d linhas ou linha > %d bytes; '
      .. 'explorador até %d entradas; busca até %d resultados/%d ms'):format(
      limits.large_file_bytes / 1048576, limits.large_file_lines,
      limits.long_line_bytes, limits.explorer_limit,
      config.search_limit or 200, config.search_timeout_ms or 10000),
    ('orçamento: padrão ≤ %d ms/≤ %d MiB, Lite ≤ %d ms/≤ %d MiB, '
      .. '--clean ≤ %d ms/≤ %d MiB, CPU ociosa < %d%% '
      .. '(scripts/grandoj/benchmark.py)'):format(
      M.budget.padrao_ms, M.budget.padrao_rss_mib,
      M.budget.lite_ms, M.budget.lite_rss_mib,
      M.budget.clean_ms, M.budget.clean_rss_mib, M.budget.idle_cpu_pct),
    'módulos carregados agora: ' .. table.concat(M.loaded_modules(), ', '),
  }
  if config.mode == 'lite' then
    vim.list_extend(lines, M.lite_lines())
  end
  local large = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.b[buf].grandoj_large_file then
      large[#large + 1] = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ':t')
        .. ' (' .. vim.b[buf].grandoj_large_file .. ')'
    end
  end
  if #large > 0 then
    lines[#lines + 1] = 'buffers em modo arquivo grande: ' .. table.concat(large, '; ')
  end
  return lines
end

---@param cfg table configuração validada
function M.setup(cfg)
  config = cfg or {}
  local group = vim.api.nvim_create_augroup('grandoj_perf', { clear = true })
  vim.api.nvim_create_autocmd('BufReadPre', {
    group = group,
    desc = 'GrandoJ: detectar arquivo grande antes de carregar',
    callback = function(args)
      local reason = M.classify_path(vim.api.nvim_buf_get_name(args.buf))
      if reason then
        -- marca já: FileType (LSP/Tree-sitter) consulta is_large
        vim.b[args.buf].grandoj_large_file = reason
      end
    end,
  })
  vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufEnter' }, {
    group = group,
    desc = 'GrandoJ: degradar destaque em arquivo grande/minificado',
    callback = function(args)
      if vim.bo[args.buf].buftype ~= '' then
        return
      end
      local reason = vim.b[args.buf].grandoj_large_file
        or M.classify_buffer(args.buf)
      if reason then
        -- BufEnter repete: mark_large só age/notifica uma vez
        local already = vim.b[args.buf].grandoj_large_applied
        if not already then
          vim.b[args.buf].grandoj_large_file = nil
          M.mark_large(args.buf, reason)
          vim.b[args.buf].grandoj_large_applied = true
        end
      end
    end,
  })
end

function M.teardown()
  large_notified = false
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_perf')
end

return M
