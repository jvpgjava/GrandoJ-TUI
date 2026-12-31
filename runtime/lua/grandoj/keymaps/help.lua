--- Ajuda de atalhos e conflitos: o que o perfil ativo aplica, o que
--- aguarda fase futura e o que o terminal pode não entregar. Nada
--- aqui promete combinação que o terminal não emite.
local M = {}
local help_state = { buf = nil, win = nil, targets = {} }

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
    local function human(list)
      local out = {}
      for _, key in ipairs(list or {}) do
        out[#out + 1] = key:gsub('<C%-S%-', 'Ctrl+Shift+')
          :gsub('<C%-A%-', 'Ctrl+Alt+'):gsub('<C%-', 'Ctrl+')
          :gsub('<A%-', 'Alt+'):gsub('<S%-', 'Shift+')
          :gsub('[<>]', ''):gsub('(%+%a)$', function(x)
            return x:upper()
          end)
      end
      return table.concat(out, ' ou ')
    end
    local keys = human(binding.keys)
    local fallback = binding.fallback
      and ('  (alternativa ' .. human(binding.fallback) .. ')') or ''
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

local help_actions = {
  { label = '[Abrir pasta]  Ctrl+O', id = 'grandoj.project.open' },
  { label = '[Abrir arquivo]  Ctrl+Shift+N', id = 'grandoj.search.open_file' },
  { label = '[Novo arquivo]  Ctrl+N', id = 'grandoj.file.new' },
  { label = '[Salvar]  Ctrl+S', id = 'grandoj.editor.save' },
  { label = '[Buscar no projeto]  Ctrl+Shift+F', id = 'grandoj.search.project' },
  { label = '[Rodar projeto]  Shift+F10', id = 'grandoj.tasks.run' },
  { label = '[Rodar testes]', id = 'grandoj.tasks.test' },
  { label = '[Git]  Alt+9', id = 'grandoj.git.panel' },
  { label = '[Terminal]  Alt+F12', id = 'grandoj.terminal.toggle' },
  { label = '[IA]  Alt+7', id = 'grandoj.ai.panel' },
  { label = '[Todas as ações]  Ctrl+Shift+P', id = 'grandoj.palette.open' },
}

function M.click(pos)
  local id = help_state.targets[pos.line]
  if not id then return false end
  if help_state.win and vim.api.nvim_win_is_valid(help_state.win) then
    vim.api.nvim_win_close(help_state.win, true)
  end
  require('grandoj.core.actions').run(id, {
    optional_features = require('grandoj.core').state().config.optional_features,
  })
  return true
end

function M.open()
  local lines = {
    'Como usar o GrandoJ',
    '',
    'Clique numa ação abaixo, ou feche no [×] / Esc.',
    'Nos painéis, Esc volta ao editor. Nas abas, [×] fecha.',
    'EDITANDO significa que pode digitar; Esc volta a NAVEGAR.',
    '',
  }
  help_state.targets = {}
  for _, action in ipairs(help_actions) do
    lines[#lines + 1] = action.label
    help_state.targets[#lines] = action.id
  end
  lines[#lines + 1] = ''
  lines[#lines + 1] = 'Atalhos completos do perfil:'
  lines[#lines + 1] = ''
  vim.list_extend(lines, M.lines())
  local win, buf = require('grandoj.ui.float').open('Ajuda do GrandoJ', lines)
  help_state.win, help_state.buf = win, buf
  vim.bo[buf].filetype = 'grandoj-help'
  for _, lhs in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', lhs, function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end, { buffer = buf, silent = true, desc = 'GrandoJ: fechar ajuda' })
  end
  vim.keymap.set('n', '<CR>', function()
    M.click({ line = vim.api.nvim_win_get_cursor(0)[1] })
  end, { buffer = buf, silent = true, desc = 'GrandoJ: executar ação da ajuda' })
  return buf
end

return M
