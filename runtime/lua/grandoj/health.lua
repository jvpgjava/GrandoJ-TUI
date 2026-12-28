--- Diagnóstico do GrandoJ: :GrandoJHealth e :checkhealth grandoj.
--- Somente leitura local; nenhuma ferramenta e executada aqui.
local M = {}

local tools = { 'git', 'rg', 'java', 'node' }

---@return string[]
function M.report()
  local core = require('grandoj.core')
  local state = core.state()
  local lines = {
    'GrandoJ TUI ' .. require('grandoj').version .. ' (base ' .. require('grandoj').base .. ')',
    'modo: ' .. state.config.mode,
    'keymap: ' .. state.config.keymap,
    'recursos opcionais: ' .. (state.config.optional_features and 'ligados' or 'desligados'),
    'ações registradas: ' .. #require('grandoj.core.actions').list(),
  }
  local trust = require('grandoj.workspace.trust')
  local status, canonical = trust.status(vim.fn.getcwd())
  lines[#lines + 1] = ('workspace atual: %s (%s)'):format(tostring(canonical), status)
  if #state.errors > 0 then
    lines[#lines + 1] = 'problemas de configuração:'
    for _, err in ipairs(state.errors) do
      lines[#lines + 1] = '  - ' .. err
    end
  else
    lines[#lines + 1] = 'configuração: ok'
  end
  lines[#lines + 1] = 'busca de conteúdo: '
    .. (vim.fn.executable('rg') == 1 and 'ripgrep' or 'fallback interno limitado (ripgrep ausente)')
  lines[#lines + 1] = 'ferramentas no PATH:'
  for _, tool in ipairs(tools) do
    local found = vim.fn.executable(tool) == 1
    lines[#lines + 1] = ('  %s: %s'):format(tool, found and 'encontrada' or 'ausente')
  end
  for _, line in ipairs(require('grandoj.lsp').health_lines()) do
    lines[#lines + 1] = line
  end
  for _, line in ipairs(require('grandoj.tasks').health_lines()) do
    lines[#lines + 1] = line
  end
  for _, line in ipairs(require('grandoj.java').health_lines()) do
    lines[#lines + 1] = line
  end
  lines[#lines + 1] = 'terminal integrado: shell ' .. require('grandoj.ui.terminal').shell()
    .. ', sessões ' .. #require('grandoj.ui.terminal').list()
  local ts_state, ts_lang = require('grandoj.editing').treesitter_status(0)
  lines[#lines + 1] = ('tree-sitter no buffer atual: %s (%s)'):format(ts_state, ts_lang or 'sem linguagem')
  return lines
end

function M.check()
  vim.health.start('grandoj')
  for _, line in ipairs(M.report()) do
    vim.health.info(line)
  end
end

return M
