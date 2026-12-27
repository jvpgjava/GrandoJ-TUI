--- Bootstrap minimo do GrandoJ TUI (GJ02).
--- Sem downloads, sem I/O pesado: apenas identidade e versao.
--- A camada IDE (acoes, keymaps, workspace) entra nas fases seguintes.
local M = {}

M.version = '0.1.0-dev'
M.base = 'Neovim v0.13.0'

function M.setup()
  vim.g.grandoj_version = M.version
  vim.g.grandoj_base = M.base
end

return M
