--- Ajuda de atalhos e conflitos: o que o perfil ativo aplica, o que
--- aguarda fase futura e o que o terminal pode não entregar. Nada
--- aqui promete combinação que o terminal não emite.
local M = {}

---@return string[] linhas de indicio, não garantia
function M.terminal_info()
  local lines = {}
  local term = vim.env.TERM or ''
  local program = vim.env.TERM_PROGRAM or ''
  lines[#lines + 1] = ('TERM=%s%s'):format(term, program ~= '' and (' (' .. program .. ')') or '')
  if term:match('kitty') or program:match('[Kk]itty') or program:match('[Ww]ez[Tt]erm')
    or program:match('[Gg]hostty') then
    lines[#lines + 1] = 'indicio de terminal com protocolo de teclado estendido (CSI-u/modifyOtherKeys)'
  else
    lines[#lines + 1] = 'sem indicio de CSI-u: combinações Ctrl+Shift podem chegar como Ctrl simples'
  end
  if vim.env.TMUX then
    lines[#lines + 1] = 'dentro do tmux: sequencias podem ser alterádas pelo multiplexador'
  end
  if vim.env.SSH_TTY or vim.env.SSH_CONNECTION then
    lines[#lines + 1] = 'sessão SSH: o terminal local decide o que e enviado'
  end
  lines[#lines + 1] = 'o Neovim negocia CSI-u/modifyOtherKeys na abertura; se uma combinação não chegar, use a alternativa'
  return lines
end

---@return string[]
function M.lines()
  local registry = require('grandoj.keymaps.registry')
  local actions = require('grandoj.core.actions')
  local profile = registry.current() or 'intellij'
  local out = {
    'GrandoJ TUI - atalhos do perfil ' .. profile,
    '',
    'Trocar de perfil sem reiniciar: :GrandoJKeymap intellij|vim|hybrid',
    'Remapear sem editar internos: keybindings = { ["grandoj.editor.save"] = "<C-s>" }',
    '  na configuração (false remove os atalhos da ação).',
    'Tela de atalhos configuráveis: :GrandoJKeybindings (busca, Enter',
    '  troca capturando a tecla, Ctrl+R padrão, reset geral; conflito',
    '  avisado sem aplicar; salvo em JSON privado, vale sobre o perfil).',
    '',
  }
  local bindings = registry.bindings(profile) or {}
  if #bindings == 0 then
    out[#out + 1] = 'Perfil Vim: nenhum atalho aplicado, comportamento nativo do Neovim.'
    out[#out + 1] = ''
  end
  for _, binding in ipairs(bindings) do
    local action = actions.get(binding.action)
    local desc = action and action.description or binding.action
    local keys = table.concat(binding.keys or {}, ' ')
    local fallback = binding.fallback and ('  (alternativa ' .. table.concat(binding.fallback, ' ') .. ')') or ''
    local state = ''
    if action and action.enabled == false then
      state = '  [aguarda ' .. tostring(action.unavailable or 'fase futura') .. ']'
    end
    out[#out + 1] = ('%-14s %s%s%s'):format(keys, desc, fallback, state)
  end
  out[#out + 1] = ''
  out[#out + 1] = 'Semântica de teclas sensíveis:'
  out[#out + 1] = '  Ctrl+C copia a seleção no Visual; em Insert/Normal e no terminal integrado não e interceptado.'
  out[#out + 1] = '  Ctrl+V cola em Insert (e no Visual do perfil IntelliJ; no hibrido o bloco Visual nativo fica).'
  out[#out + 1] = '  Ctrl+Z desfaz; Ctrl+Shift+Z ou ,z refaz. Ctrl+S salva (se o terminal travar com'
  out[#out + 1] = '  controle de fluxo XON/XOFF, desative-o no terminal ou use :w).'
  out[#out + 1] = '  Shift duas vezes não é detectável na maioria dos terminais e não é prometido:'
  out[#out + 1] = '  use F4 ou ,s para a pesquisa universal (arquivos, conteúdo, ações e recentes).'
  out[#out + 1] = '  macOS: Command normalmente não chega a um TUI; os perfis usam Ctrl/Alt como no Linux'
  out[#out + 1] = '  (não validado em Mac).'
  out[#out + 1] = ''
  out[#out + 1] = 'Terminal atual:'
  for _, line in ipairs(M.terminal_info()) do
    out[#out + 1] = '  ' .. line
  end
  local conflicts = registry.conflicts()
  out[#out + 1] = ''
  if #conflicts == 0 then
    out[#out + 1] = 'Conflitos: nenhum.'
  else
    out[#out + 1] = 'Conflitos (mapeamento do usuário preservado):'
    for _, conflict in ipairs(conflicts) do
      out[#out + 1] = '  - ' .. conflict
    end
  end
  out[#out + 1] = ''
  out[#out + 1] = 'q ou Esc fecha esta ajuda.'
  return out
end

function M.open()
  local lines = M.lines()
  local win, buf = require('grandoj.ui.float').open('Atalhos GrandoJ', lines)
  vim.bo[buf].filetype = 'grandoj-keymap'
  for _, lhs in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', lhs, function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end, { buffer = buf, silent = true, desc = 'GrandoJ: fechar ajuda de atalhos' })
  end
  return buf
end

return M
