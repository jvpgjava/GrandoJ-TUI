if vim.g.loaded_grandoj then
  return
end
for _, arg in ipairs(vim.v.argv) do
  if arg == '--clean' then
    return
  end
end
vim.g.loaded_grandoj = 1
require('grandoj').setup()
