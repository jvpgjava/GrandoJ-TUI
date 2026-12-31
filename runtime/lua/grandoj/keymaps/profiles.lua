--- Perfis de atalhos. IntelliJ e o padrão; hibrido soma os atalhos
--- de layout com leader; Vim não aplica binding nenhum e devolve o
--- comportamento nativo. Alternativas com virgula só em modo normal.
local M = {}

local function binding(action, keys, modes, fallback, priority)
  return {
    action = action,
    keys = keys,
    modes = modes,
    fallback = fallback,
    priority = priority or 0,
    context = 'editor',
  }
end

local NIV = { 'n', 'i', 'v' }
local NV = { 'n', 'v' }

local function intellij_bindings(hybrid)
  local list = {
    -- Edicao familiar
    binding('grandoj.editor.save', { '<C-s>' }, NIV, nil, 10),
    binding('grandoj.editor.undo', { '<C-z>' }, NIV),
    binding('grandoj.editor.redo', { '<C-S-z>' }, NIV, { ',z' }),
    binding('grandoj.editor.cut', { '<C-x>' }, { 'i', 'v' }),
    binding('grandoj.editor.copy', { '<C-c>' }, { 'v' }),
    binding('grandoj.editor.paste', { '<C-v>' }, hybrid and { 'i' } or { 'i', 'v' }),
    binding('grandoj.editor.select_all', { '<C-a>' }, NIV),
    binding('grandoj.editor.duplicate_line', { '<C-d>' }, NIV, { ',d' }),
    binding('grandoj.editor.delete_line', { '<C-y>' }, NIV, { ',x' }),
    binding('grandoj.editor.comment', { '<C-/>', '<C-_>' }, NV, { ',/' }),
    binding('grandoj.editor.move_line_up', { '<A-S-Up>' }, NIV, { ',K' }),
    binding('grandoj.editor.move_line_down', { '<A-S-Down>' }, NIV, { ',J' }),
    binding('grandoj.editor.find', { '<C-f>' }, NIV),
    binding('grandoj.editor.replace', { '<C-r>' }, NIV),
    binding('grandoj.editor.goto_line', { '<C-g>' }, NIV),
    -- Buffers (abas do editor)
    binding('grandoj.buffer.close', { '<C-F4>' }, NIV, { ',w' }),
    binding('grandoj.buffer.next', { '<C-Tab>', '<A-Right>' }, NIV, { ',]' }),
    binding('grandoj.buffer.previous', { '<C-S-Tab>', '<A-Left>' }, NIV, { ',[' }),
    -- Navegação e código (tabela da seção 4 do README)
    binding('grandoj.palette.open', { '<C-S-p>', '<C-S-a>' }, NIV, { ',a' }),
    binding('grandoj.project.open', { '<C-o>' }, NIV),
    binding('grandoj.file.new', { '<C-n>' }, NIV, { ',N' }),
    binding('grandoj.help.open', { '<F1>' }, NIV, { ',?' }),
    binding('grandoj.search.everywhere', { '<F4>' }, NIV, { ',s' }),
    binding('grandoj.search.replace_project', { '<C-S-h>' }, NIV, { ',h' }),
    binding('grandoj.search.open_file', { '<C-S-n>' }, NIV, { ',f' }),
    binding('grandoj.search.project', { '<C-S-f>' }, NIV, { ',g' }),
    binding('grandoj.search.recent', { '<C-e>' }, NIV, { ',r' }),
    binding('grandoj.code.declaration', { '<C-b>' }, NIV),
    binding('grandoj.code.references', { '<A-F7>' }, NIV),
    binding('grandoj.code.rename', { '<S-F6>' }, NIV, { ',n' }),
    binding('grandoj.code.format', { '<C-A-l>' }, NIV, { ',l' }),
    binding('grandoj.code.quickfix', { '<A-CR>' }, NIV, { ',c' }),
    -- Terminal, tarefas e debug
    binding('grandoj.terminal.toggle', { '<A-F12>' }, { 'n', 'i', 'v', 't' }, { ',t' }),
    binding('grandoj.tasks.run', { '<S-F10>' }, NIV, { ',R' }),
    binding('grandoj.tasks.test_file', { '<C-S-F10>' }, NIV, { ',T' }),
    binding('grandoj.java.goto_test', { '<C-S-t>' }, NIV, { ',j' }),
    binding('grandoj.java.panel', { '<C-A-e>' }, NIV, { ',e' }),
    binding('grandoj.java.organize_imports', { '<C-A-o>' }, NIV, { ',u' }),
    binding('grandoj.angular.related', { '<C-A-t>' }, NIV, { ',m' }),
    binding('grandoj.angular.info', { '<C-A-a>' }, NIV, { ',A' }),
    binding('grandoj.kotlin.goto_test', { '<C-A-k>' }, NIV, { ',k' }),
    binding('grandoj.layout.sidebar', { '<A-1>' }, NIV, { ',E' }),
    binding('grandoj.layout.fullscreen', { '<C-S-F12>' }, NIV, { ',F' }),
    binding('grandoj.git.panel', { '<A-9>' }, NIV, { ',G' }),
    binding('grandoj.git.commit', { '<C-k>' }, NIV, { ',v' }),
    binding('grandoj.git.push', { '<C-S-k>' }, NIV, { ',V' }),
    binding('grandoj.git.pull', { '<C-t>' }, NIV, { ',p' }),
    binding('grandoj.debug.start', { '<S-F9>' }, NIV, { ',D' }),
    binding('grandoj.debug.breakpoint', { '<C-F8>' }, NIV, { ',b' }),
    binding('grandoj.debug.step_over', { '<F8>' }, NIV, { ',o' }),
    binding('grandoj.debug.step_into', { '<F7>' }, NIV, { ',i' }),
    binding('grandoj.debug.step_out', { '<S-F8>' }, NIV, { ',O' }),
    -- IA opcional (desligada por padrão; atalho abre o painel e
    -- explica, nunca envia sozinho)
    binding('grandoj.ai.panel', { '<A-7>' }, NIV, { ',7' }),
    binding('grandoj.ai.explain', { '<C-A-i>' }, NV, { ',I' }),
    binding('grandoj.ai.chat', { '<C-A-c>' }, NIV, { ',C' }),
    binding('grandoj.ai.complete', { '<C-A-Space>' }, { 'n', 'i' }, { ',S' }),
  }
  if hybrid then
    list[#list + 1] = binding('grandoj.layout.sidebar', { '<leader>e' }, { 'n' })
    list[#list + 1] = binding('grandoj.layout.bottom', { '<leader>t' }, { 'n' })
    list[#list + 1] = binding('grandoj.layout.fullscreen', { '<leader>z' }, { 'n' })
    list[#list + 1] = binding('grandoj.palette.open', { '<leader>p' }, { 'n' })
  end
  return list
end

function M.register_all()
  local registry = require('grandoj.keymaps.registry')
  registry.register_profile('intellij', intellij_bindings(false))
  registry.register_profile('hybrid', intellij_bindings(true))
  registry.register_profile('vim', {})
end

return M
