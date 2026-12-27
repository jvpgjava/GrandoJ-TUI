--- Ajuda de atalhos e conflitos: o que o perfil ativo aplica, o que
--- aguarda fase futura e o que o terminal pode nao entregar. Nada
--- aqui promete combinacao que o terminal nao emite.
local M = {}

---@return string[] linhas de indicio, nao garantia
function M.terminal_info()
  local lines = {}
  local term = vim.env.TERM or ''
  local program = vim.env.TERM_PROGRAM or ''
  lines[#lines + 1] = ('TERM=%s%s'):format(term, program ~= '' and (' (' .. program .. ')') or '')
  if term:match('kitty') or program:match('[Kk]itty') or program:match('[Ww]ez[Tt]erm')
    or program:match('[Gg]hostty') then
    lines[#lines + 1] = 'indicio de terminal com protocolo de teclado estendido (CSI-u/modifyOtherKeys)'
  else
    lines[#lines + 1] = 'sem indicio de CSI-u: combinacoes Ctrl+Shift podem chegar como Ctrl simples'
  end
  if vim.env.TMUX then
    lines[#lines + 1] = 'dentro do tmux: sequencias podem ser alteradas pelo multiplexador'
  end
  if vim.env.SSH_TTY or vim.env.SSH_CONNECTION then
    lines[#lines + 1] = 'sessao SSH: o terminal local decide o que e enviado'
  end
  lines[#lines + 1] = 'o Neovim negocia CSI-u/modifyOtherKeys na abertura; se uma combinacao nao chegar, use a alternativa'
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
    '  na configuracao (false remove os atalhos da acao).',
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
  out[#out + 1] = 'Semantica de teclas sensiveis:'
  out[#out + 1] = '  Ctrl+C copia a selecao no Visual; em Insert/Normal e no terminal integrado nao e interceptado.'
  out[#out + 1] = '  Ctrl+V cola em Insert (e no Visual do perfil IntelliJ; no hibrido o bloco Visual nativo fica).'
  out[#out + 1] = '  Ctrl+Z desfaz; Ctrl+Shift+Z ou ,z refaz. Ctrl+S salva (se o terminal travar com'
  out[#out + 1] = '  controle de fluxo XON/XOFF, desative-o no terminal ou use :w).'
  out[#out + 1] = '  Shift duas vezes nao e detectavel na maioria dos terminais e nao e prometido:'
  out[#out + 1] = '  use F4 ou ,s para a paleta (pesquisa universal e a GJ07).'
  out[#out + 1] = '  macOS: Command normalmente nao chega a um TUI; os perfis usam Ctrl/Alt como no Linux'
  out[#out + 1] = '  (nao validado em Mac).'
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
    out[#out + 1] = 'Conflitos (mapeamento do usuario preservado):'
    for _, conflict in ipairs(conflicts) do
      out[#out + 1] = '  - ' .. conflict
    end
  end
  out[#out + 1] = ''
  out[#out + 1] = 'q ou Esc fecha esta ajuda.'
  return out
end

function M.open()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, M.lines())
  vim.bo[buf].filetype = 'grandoj-keymap'
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = 'wipe'
  local width = math.min(100, math.max(60, vim.o.columns - 8))
  local height = math.min(#M.lines() + 2, math.max(12, vim.o.lines - 6))
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    width = width,
    height = height,
    col = math.floor((vim.o.columns - width) / 2),
    row = math.floor((vim.o.lines - height) / 2),
    style = 'minimal',
    border = 'rounded',
    title = ' Atalhos GrandoJ ',
  })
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
