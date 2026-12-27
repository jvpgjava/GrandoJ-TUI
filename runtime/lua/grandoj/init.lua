--- GrandoJ TUI: identidade, versão e entrada da camada IDE.
--- O trabalho vive nos modulos grandoj.core, grandoj.config,
--- grandoj.workspace.trust e grandoj.health.
local M = {}

M.version = '0.1.0-dev'
M.base = 'Neovim v0.13.0'

---@param opts table|nil ver grandoj.config (mode, keymap, trust_prompt)
function M.setup(opts)
  return require('grandoj.core').setup(opts)
end

function M.teardown()
  require('grandoj.core').teardown()
end

return M
