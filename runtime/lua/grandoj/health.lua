--- Diagnóstico do GrandoJ: :GrandoJHealth e :checkhealth grandoj.
--- Somente leitura local; nenhuma ferramenta é executada aqui.
local M = {}

local tools = { 'git', 'rg', 'java', 'node' }

---@return string[]
function M.report()
  local core = require('grandoj.core')
  local state = core.state()
  local lines = {
    'GrandoJ TUI ' .. require('grandoj').version .. ' (base ' .. require('grandoj').base .. ')',
    'modo: ' .. state.config.mode
      .. (vim.env.GRANDOJ_PORTABLE_ROOT
        and (' (portátil: config e estado em ' .. vim.env.GRANDOJ_PORTABLE_ROOT .. '/data)')
        or ''),
    'keymap: ' .. state.config.keymap,
    'recursos opcionais: ' .. (state.config.optional_features and 'ligados' or 'desligados'),
    'ações registradas: ' .. #require('grandoj.core.actions').list(),
    'tema: ' .. tostring(vim.g.colors_name or state.config.theme)
      .. (state.config.transparent_background
        and ' (fundo transparente: segue o terminal)' or ''),
  }
  local trust = require('grandoj.workspace.trust')
  local status, canonical = trust.status(vim.fn.getcwd())
  lines[#lines + 1] = ('workspace atual: %s (%s)'):format(
    trust.status_label(status), tostring(canonical))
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
  -- GJ11 lazy: linguagem só entra no diagnóstico com marcador dela
  local cwd = vim.fn.getcwd()
  local function has(name) return vim.uv.fs_stat(cwd .. '/' .. name) ~= nil end
  if has('angular.json') then
    for _, line in ipairs(require('grandoj.angular').health_lines(cwd)) do
      lines[#lines + 1] = line
    end
  end
  if has('build.gradle.kts') or has('src/commonMain') then
    for _, line in ipairs(require('grandoj.kotlin').health_lines(cwd)) do
      lines[#lines + 1] = line
    end
  end
  for _, marker in ipairs({ 'go.mod', 'Cargo.toml', 'pyproject.toml',
      'CMakeLists.txt', 'composer.json', 'Gemfile', 'build.sbt' }) do
    if has(marker) then
      for _, line in ipairs(require('grandoj.langs').health_lines(cwd)) do
        lines[#lines + 1] = line
      end
      break
    end
  end
  for _, line in ipairs(require('grandoj.git').health_lines()) do
    lines[#lines + 1] = line
  end
  for _, line in ipairs(require('grandoj.dap').health_lines()) do
    lines[#lines + 1] = line
  end
  for _, line in ipairs(require('grandoj.plugins').health_lines()) do
    lines[#lines + 1] = line
  end
  lines[#lines + 1] = 'terminal integrado: shell ' .. require('grandoj.ui.terminal').shell()
    .. ', sessões ' .. #require('grandoj.ui.terminal').list()
  for _, line in ipairs(require('grandoj.ai').health_lines()) do
    lines[#lines + 1] = line
  end
  for _, line in ipairs(require('grandoj.e2e').health_lines(
      require('grandoj.core').state().config)) do
    lines[#lines + 1] = line
  end
  for _, line in ipairs(require('grandoj.perf').health_lines()) do
    lines[#lines + 1] = line
  end
  local ts_state, ts_lang = require('grandoj.editing').treesitter_status(0)
  lines[#lines + 1] = ('tree-sitter no buffer atual: %s (%s)'):format(ts_state, ts_lang or 'sem linguagem')
  return require('grandoj.security').lines(lines)
end

function M.check()
  vim.health.start('grandoj')
  for _, line in ipairs(M.report()) do
    vim.health.info(line)
  end
end

return M
