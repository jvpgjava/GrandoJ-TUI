--- Chatzinho de IA lateral direito (abre/fecha no clique,
--- Alt+7 ou comando; largura ajustável e persistida; em tela
--- estreita vira sobreposição): conversa com histórico,
--- compositor dedicado embaixo com borda arredondada,
--- streaming com cursor, contexto e anexos (@ escolhe arquivo
--- do projeto; caminho digitado aceita qualquer lugar com
--- confirmação; documento é extraído localmente; imagem vai
--- ao modelo de visão) e preview antes de aplicar código.
--- Design system próprio do GrandoJ (verde da logo): mensagem
--- do usuário em superfície sutil com barra, resposta da IA em
--- fluxo de documento sem bolha pesada, chips legíveis e ações
--- discretas — princípios de hierarquia de painéis de IA
--- modernos, sem marca/ícone/texto de terceiros. Ligada
--- apontando CreatingJ; sem login nenhuma chamada acontece.
local M = {}

local state = {
  buf = nil, messages = {}, history = {}, busy = false,
  input = { '' }, context = 'none', input_start = nil,
  footer_start = nil, click_map = {}, focus_input = false,
  skip_capture = false, attachments = {}, picker = nil,
  chip_spans = {}, picker_lines = {}, rendering = false,
  cursor_to_end = false,
  cj = { usage_line = nil, usage_error = nil, run = nil,
    proposals = {}, evidence = nil, clicks = {} },
  view = 'chat', conversations = {}, local_chats = {},
  buttons = {}, tool_open = {}, always_edit = false,
  login_error = nil, login_prompting = false, login_line = nil,
  always_execute = false, conversation_title = nil,
}
local refactor_prompt, apply, system_note
local ns = vim.api.nvim_create_namespace('grandoj-ai-chat')
local contexts = { 'none', 'selection', 'file', 'error' }
local context_labels = {
  none = 'sem contexto', selection = 'seleção',
  file = 'arquivo atual', error = 'erro atual',
}

local function ai()
  return require('grandoj.ai')
end

local function notify(msg)
  system_note(msg)
end

local function cj()
  return require('grandoj.creatingj')
end

local function attach_mod()
  return require('grandoj.ai_attach')
end

local function project_root()
  return require('grandoj.ui.explorer').root()
end

--- Lê o campo de entrada do buffer (linhas após o separador).
local function capture_input()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf)
      or not state.input_start or not state.footer_start then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(
    buf, state.input_start - 1, state.footer_start - 1, false)
  if #lines == 0 then return end
  local input = {}
  for i, line in ipairs(lines) do
    if i == 1 then
      input[i] = line:gsub('^│ › ?', ''):gsub('^› ?', '')
    else
      input[i] = line:gsub('^│   ', ''):gsub('^  ', '')
    end
  end
  state.input = input
end

--- Cabeçalho enxuto: título forte, metadados discretos e, nos
--- estados que pedem ação (login/desligada/Lite), cartão com
--- barra verde e botão clicável. Nada de manual no topo: as
--- dicas vivem no estado vazio e no rodapé do compositor.
---@return table[] linhas { text, hl, spans? }
local function header_lines(chat_width)
  local st = ai().status()
  local lines = {}
  local function title(suffix)
    local left = '✦ IA' .. (suffix or '')
      .. (state.conversation_title
        and (' · ' .. state.conversation_title) or '')
    local actions = '[◷] [+] [×]'
    local pad = math.max(1, (chat_width or 60)
      - vim.fn.strdisplaywidth(left)
      - vim.fn.strdisplaywidth(actions))
    local text = left .. string.rep(' ', pad) .. actions
    local base = #left + pad
    lines[#lines + 1] = {
      text = text, hl = 'GrandoJChatTitle',
      spans = { { 0, #'✦', 'GrandoJChatAssistantLabel' },
        { base, base + #actions, 'GrandoJChatAction' } },
      buttons = {
        { s = base + 1, e = base + 1 + #'[◷]',
          action = 'history' },
        { s = base + 1 + #'[◷] ', e = base + 1 + #'[◷] [+]',
          action = 'new_chat' },
        { s = base + 1 + #'[◷] [+] ',
          e = base + 1 + #actions, action = 'close_panel' },
      },
    }
  end
  local function note(text, hl)
    lines[#lines + 1] = { text = '▎ ' .. text,
      hl = hl or 'GrandoJChatMuted',
      spans = { { 0, #'▎', 'GrandoJChatAssistantLabel' } } }
  end
  if st.lite then
    title(' · modo Lite')
    note('IA indisponível no modo Lite: o Lite não carrega IA.')
    note('Edição, busca e explorador seguem leves.')
  elseif not st.enabled then
    title(' · desligada')
    note('IA desligada nesta sessão; nada é enviado ao digitar.')
    lines[#lines + 1] = { text = '▎ [Ligar]  ou aperte l',
      hl = 'GrandoJChatMuted',
      spans = { { 0, #'▎', 'GrandoJChatAssistantLabel' },
        { #'▎ ', #'▎ [Ligar]', 'GrandoJChatSend' } } }
  elseif st.provider == 'creatingj' and not st.logged_in then
    title()
    note('Faça login com sua conta CreatingJ para conversar.',
      'GrandoJChatTitle')
    if state.login_error then
      lines[#lines + 1] = { text = '▎ ' .. state.login_error,
        hl = 'GrandoJChatError', spans = {
          { 0, #'▎', 'GrandoJChatErrorLabel' } } }
    end
    lines[#lines + 1] = { text = '▎ [Entrar]  clique ou aperte L',
      hl = 'GrandoJChatMuted', login_button = true,
      spans = { { 0, #'▎', 'GrandoJChatAssistantLabel' },
        { #'▎ ', #'▎ [Entrar]', 'GrandoJChatSend' } },
      buttons = { { s = #'▎ ' + 1, e = #'▎ [Entrar]' + 1,
        action = 'login' } } }
  else
    title()
    if st.logged_in and st.email then
      lines[#lines + 1] = { text = tostring(st.email),
        hl = 'GrandoJChatMuted' }
    end
  end
  return lines
end

local spinner_frames = { '●○○', '○●○', '○○●' }
local function spinner()
  local tick = math.floor(vim.uv.now() / 240)
  return spinner_frames[tick % #spinner_frames + 1]
end

function M.refresh()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then return end
  -- preserva o cursor dentro do campo ao redesenhar (digitar @,
  -- streaming chegando): sem isso o cursor pula para o fim
  local saved_cursor = nil
  if state.input_start and not state.cursor_to_end
      and vim.api.nvim_get_current_buf() == buf then
    local cur = vim.api.nvim_win_get_cursor(0)
    if cur[1] >= state.input_start
        and (not state.footer_start or cur[1] < state.footer_start) then
      -- prefixo do compositor pode mudar de largura no redesenho
      -- (linha antiga '› ' -> '│ › '): cursor acompanha o texto
      local old_line = vim.api.nvim_buf_get_lines(
        buf, cur[1] - 1, cur[1], false)[1] or ''
      local function prefix_len(line)
        if line:sub(1, #'│ › ') == '│ › ' then return 8 end
        if line:sub(1, #'│   ') == '│   ' then return 6 end
        if line:sub(1, #'› ') == '› ' then return 4 end
        return 2
      end
      local new_len = cur[1] == state.input_start and 8 or 6
      saved_cursor = { cur[1] - state.input_start,
        cur[2] + new_len - prefix_len(old_line) }
    end
  end
  state.cursor_to_end = false
  if state.skip_capture then
    state.skip_capture = false
  elseif not M.needs_login() then
    capture_input()
  end
  local lines, marks = {}, {}
  -- marks: { line, hl, s?, e?, eol?, virt?, virt_col? } em bytes
  local function add(line, hl, opts)
    lines[#lines + 1] = line
    if hl then
      marks[#marks + 1] = vim.tbl_extend('force',
        { line = #lines, hl = hl }, opts or {})
    end
    return #lines
  end
  local function span(lnum, s, e, hl)
    marks[#marks + 1] = { line = lnum, hl = hl, s = s, e = e }
  end
  local chat_width = 60
  local chat_wins = vim.fn.win_findbuf(buf)
  if chat_wins[1] and vim.api.nvim_win_is_valid(chat_wins[1]) then
    chat_width = math.max(28,
      vim.api.nvim_win_get_width(chat_wins[1]) - 2)
  end
  state.buttons = {}
  state.login_line = nil
  for _, line in ipairs(header_lines(chat_width)) do
    local lnum = add(line.text, line.hl)
    if line.login_button then state.login_line = lnum end
    for _, sp in ipairs(line.spans or {}) do
      span(lnum, sp[1], sp[2], sp[3])
    end
    if line.buttons then state.buttons[lnum] = line.buttons end
  end
  add(string.rep('─', chat_width), 'GrandoJChatBorder')
  local st = ai().status()
  local function centered(text, hl)
    local pad = math.max(0, math.floor((chat_width
      - vim.fn.strdisplaywidth(text)) / 2))
    local lnum = add(string.rep(' ', pad) .. text, hl)
    return lnum, pad
  end
  if state.view == 'history' then
    add('')
    local back = add('[← Voltar]   [+ Nova conversa]',
      'GrandoJChatAction')
    state.buttons[back] = {
      { s = 1, e = 1 + #'[← Voltar]', action = 'back_chat' },
      { s = #'[← Voltar]   ' + 1,
        e = #'[← Voltar]   [+ Nova conversa]' + 1,
        action = 'new_chat' },
    }
    add('')
    add('Conversas anteriores', 'GrandoJChatTitle')
    if #state.conversations == 0 and #state.local_chats == 0 then
      add('Nenhuma conversa ainda. Comece uma nova com [+].',
        'GrandoJChatMuted')
    end
    for index, conv in ipairs(state.conversations) do
      local label = '◷ ' .. conv.title
      local lnum = add(label, 'GrandoJChatTool')
      span(lnum, 0, #'◷', 'GrandoJChatAssistantLabel')
      state.buttons[lnum] = { { s = 1, e = #label + 1,
        action = 'open_conversation', arg = index } }
      if conv.updated_at and conv.updated_at ~= '' then
        add('   ' .. conv.updated_at:sub(1, 10),
          'GrandoJChatMuted')
      end
    end
    for index, chat in ipairs(state.local_chats) do
      local label = '◷ ' .. chat.title .. ' (nesta sessão)'
      local lnum = add(label, 'GrandoJChatTool')
      span(lnum, 0, #'◷', 'GrandoJChatAssistantLabel')
      state.buttons[lnum] = { { s = 1, e = #label + 1,
        action = 'open_local_chat', arg = index } }
    end
  elseif #state.messages == 0 and st.enabled and not st.lite
      and not M.needs_login() then
    add('')
    add('')
    centered('GJ_', 'GrandoJChatAssistantLabel')
    add('')
    centered('Como posso ajudar?', 'GrandoJChatTitle')
    centered('Peça uma edição ou faça uma pergunta.',
      'GrandoJChatMuted')
    add('')
  end
  for msg_index, msg in ipairs(state.view == 'history'
      and {} or state.messages) do
    add('')
    if msg.role == 'user' then
      -- superfície sutil com barra verde: destaca sem bolha pesada
      local lnum = add('▎ Você', 'GrandoJChatUserLabel', { eol = true })
      span(lnum, 0, #'▎', 'GrandoJChatAssistantLabel')
      if msg.context and msg.context ~= 'none' then
        local chip = '[contexto anexado: '
          .. (context_labels[msg.context] or msg.context) .. ']'
        local cl = add('▎ ' .. chip, 'GrandoJChatUser', { eol = true })
        span(cl, #'▎ ', #'▎ ' + #chip, 'GrandoJChatChip')
      end
      if msg.attachments and #msg.attachments > 0 then
        local chip = '[anexos: '
          .. table.concat(msg.attachments, '; ') .. ']'
        local cl = add('▎ ' .. chip, 'GrandoJChatUser', { eol = true })
        span(cl, #'▎ ', #'▎ ' + #chip, 'GrandoJChatChip')
      end
      for _, line in ipairs(vim.split(msg.text, '\n', { plain = true })) do
        add('▎ ' .. line, 'GrandoJChatUser', { eol = true })
      end
    elseif msg.role == 'assistant' then
      -- fluxo de documento: rótulo pequeno, texto na largura toda
      if msg.streaming then
        local label = '✦ IA · respondendo ' .. spinner()
        local lnum = add(label, 'GrandoJChatMuted')
        span(lnum, 0, #'✦ IA', 'GrandoJChatAssistantLabel')
        span(lnum, #label - #spinner(), #label, 'GrandoJChatStream')
      else
        add('✦ IA', 'GrandoJChatAssistantLabel')
      end
      local thinking = msg.streaming and msg.text == ''
      local text = thinking and ('pensando ' .. spinner()) or msg.text
      local last_lnum = nil
      for _, line in ipairs(vim.split(text, '\n', { plain = true })) do
        last_lnum = add(line,
          thinking and 'GrandoJChatSystem' or nil)
      end
      if msg.streaming and not thinking and last_lnum then
        marks[#marks + 1] = { line = last_lnum,
          hl = 'GrandoJChatStream', virt = ' ▍',
          virt_col = #lines[last_lnum] }
      end
      if msg.error_text then
        local kind = msg.cancelled and 'cancelado' or 'erro'
        local lnum = add('▎ [' .. kind .. '] ' .. msg.error_text,
          msg.cancelled and 'GrandoJChatSystem' or 'GrandoJChatError',
          { eol = not msg.cancelled })
        span(lnum, 0, #'▎', msg.cancelled
          and 'GrandoJChatMuted' or 'GrandoJChatErrorLabel')
      end
      if msg.usage then
        add('[' .. msg.usage .. ']', 'GrandoJChatMuted')
      end
    elseif msg.role == 'approval' then
      -- ferramenta recolhível + diff inline + cartão de aprovação
      local open = state.tool_open[msg_index] ~= false
      local head = ('● %s %s'):format(msg.tool or 'Editar',
        open and '▾' or '▸')
      local hnum = add(head, 'GrandoJChatToolName')
      span(hnum, 0, #'●', 'GrandoJChatAssistantLabel')
      state.buttons[hnum] = { { s = 1, e = #head + 1,
        action = 'toggle_tool', arg = msg_index } }
      if open then
        for _, line in ipairs(vim.split(msg.text, '\n',
            { plain = true })) do
          if line:find('[Aceitar', 1, true)
              or line:find('[Rejeitar', 1, true) then
            local lnum = add('  ' .. line, 'GrandoJChatMuted')
            for _, label in ipairs({ '[Aceitar tudo]',
                '[Rejeitar tudo]' }) do
              local bs = line:find(label, 1, true)
              if bs then
                span(lnum, bs + 1, bs + 1 + #label,
                  label == '[Aceitar tudo]'
                    and 'GrandoJChatSend'
                    or 'GrandoJChatErrorLabel')
              end
            end
            local acc = line:match('%[Aceitar hunk %d+%]')
            local rej = line:match('%[Rejeitar hunk %d+%]')
            for _, label in ipairs({ acc, rej }) do
              if label then
                local bs = line:find(label, 1, true)
                span(lnum, bs + 1, bs + 1 + #label,
                  label:sub(2, 8) == 'Aceitar'
                    and 'GrandoJChatSend'
                    or 'GrandoJChatErrorLabel')
              end
            end
          elseif line:sub(1, 1) == '+'
              and line:sub(1, 3) ~= '+++' then
            add(line, 'GrandoJChatDiffAdd', { eol = true })
          elseif line:sub(1, 1) == '-'
              and line:sub(1, 3) ~= '---' then
            add(line, 'GrandoJChatDiffDel', { eol = true })
          else
            add('  ' .. line, 'GrandoJChatMuted')
          end
        end
      end
      if msg.pending then
        local w = math.max(24, chat_width - 2)
        add('╭' .. string.rep('─', w) .. '╮',
          'GrandoJChatCardBorder')
        local function card(text, hl, action)
          local lnum = add('│ ' .. text, hl or 'GrandoJChatCard',
            { eol = true })
          span(lnum, 0, #'│', 'GrandoJChatCardBorder')
          if action then
            state.buttons[lnum] = { { s = 1,
              e = #'│ ' + #text + 1, action = action,
              arg = msg_index } }
          end
          return lnum
        end
        card(msg.question or 'Fazer esta edição?',
          'GrandoJChatTitle')
        card('[1 Sim]', 'GrandoJChatCardSel', 'approval_yes')
        card('[2 Sim, e não perguntar nesta sessão]',
          'GrandoJChatCard', 'approval_always')
        card('[3 Não]', 'GrandoJChatCard', 'approval_no')
        card('[Dizer o que fazer…]', 'GrandoJChatMuted',
          'approval_instruct')
        add('╰' .. string.rep('─', w) .. '╯',
          'GrandoJChatCardBorder')
      elseif msg.decision then
        add('  ' .. msg.decision, 'GrandoJChatMuted')
      end
    else
      for _, line in ipairs(vim.split(msg.text, '\n', { plain = true })) do
        local diff_hl = line:sub(1, 1) == '+' and line:sub(1, 3) ~= '+++'
            and 'GrandoJChatDiffAdd'
          or line:sub(1, 1) == '-' and line:sub(1, 3) ~= '---' and 'GrandoJChatDiffDel'
          or nil
        local lnum = add('▎ ' .. line,
          msg.error and 'GrandoJChatError' or 'GrandoJChatSystem',
          { eol = msg.error or false })
        span(lnum, 0, #'▎', msg.error
          and 'GrandoJChatErrorLabel' or 'GrandoJChatMuted')
        if diff_hl then span(lnum, #'▎ ', #'▎ ' + #line, diff_hl) end
        for _, label in ipairs({ '[Aceitar tudo]', '[Rejeitar tudo]' }) do
          local s = line:find(label, 1, true)
          if s then
            span(lnum, #'▎ ' + s - 1, #'▎ ' + s - 1 + #label,
              label == '[Aceitar tudo]' and 'GrandoJChatSend'
                or 'GrandoJChatErrorLabel')
          end
        end
        local acc = line:match('%[Aceitar hunk %d+%]')
        local rej = line:match('%[Rejeitar hunk %d+%]')
        for _, label in ipairs({ acc, rej }) do
          if label then
            local s = line:find(label, 1, true)
            span(lnum, #'▎ ' + s - 1, #'▎ ' + s - 1 + #label,
              label:sub(2, 8) == 'Aceitar' and 'GrandoJChatSend'
                or 'GrandoJChatErrorLabel')
          end
        end
      end
    end
  end
  add('')
  state.click_map = {}
  -- CreatingJ: modo, cota, projeto e agente. O servidor planeja;
  -- execução de proposta é nesta máquina, com confirmação.
  state.cj.clicks = {}
  if st.provider == 'creatingj' and st.enabled and not st.lite
      and st.logged_in then
    local function cj_line(text, buttons)
      local lnum = add(text, 'GrandoJChatMuted')
      state.cj.clicks[lnum] = {}
      for _, button in ipairs(buttons or {}) do
        local bs = text:find(button[1], 1, true)
        if bs then
          span(lnum, bs - 1, bs - 1 + #button[1],
            button[3] or 'GrandoJChatAction')
          state.cj.clicks[lnum][#state.cj.clicks[lnum] + 1] = {
            s = bs, e = bs + #button[1],
            action = button[2], arg = button[4],
          }
        end
      end
      return lnum
    end
    local mode = cj().mode()
    local mode_text = 'Modo:'
    local mode_buttons = {}
    for _, item in ipairs(cj().modes) do
      local label = item.id == mode
        and ('[● ' .. item.label .. ']')
        or ('[○ ' .. item.label .. ']')
      mode_text = mode_text .. ' ' .. label
      mode_buttons[#mode_buttons + 1] = { label, 'mode', nil, item.id }
    end
    cj_line(mode_text, mode_buttons)
    -- duas linhas: painel estreito não corta o Privado e o
    -- clique de cada botão cai na linha certa
    local pref = cj().routing_preference()
    for row = 0, 1 do
      local pref_text = row == 0 and 'Roteamento:' or '           '
      local pref_buttons = {}
      for i = row * 2 + 1, row * 2 + 2 do
        local item = cj().routing_preferences[i]
        local label = item.id == pref
          and ('[● ' .. item.label .. ']')
          or ('[○ ' .. item.label .. ']')
        pref_text = pref_text .. ' ' .. label
        pref_buttons[#pref_buttons + 1] =
          { label, 'routing_preference', nil, item.id }
      end
      cj_line(pref_text, pref_buttons)
    end
    if state.cj.usage_line then
      add(state.cj.usage_line, 'GrandoJChatMuted')
    elseif state.cj.usage_error then
      add('cota indisponível: ' .. state.cj.usage_error,
        'GrandoJChatError')
    elseif st.logged_in then
    end
    local project = cj().project_for(project_root())
    local project_text = 'Projeto: '
      .. (project and project.name or '(nenhum associado)')
      .. '  [Projetos] [Criar projeto]'
    cj_line(project_text, {
      { '[Projetos]', 'projects' },
      { '[Criar projeto]', 'create_project' },
    })
    local agent_text = 'Agente: [Pedir plano] [Uso/cota]'
      .. (state.cj.run and ' [Cancelar run]' or '')
      .. (state.cj.evidence
        and ' [Anexar evidência ao chat]' or '')
    cj_line(agent_text, {
      { '[Pedir plano]', 'agent_plan' },
      { '[Uso/cota]', 'usage' },
      { '[Cancelar run]', 'agent_cancel',
        'GrandoJChatErrorLabel' },
      { '[Anexar evidência ao chat]', 'attach_evidence' },
    })
    if state.cj.run then
      add(('Run do agente%s: %d proposta(s)')
        :format(state.cj.run.status ~= ''
          and (' · ' .. state.cj.run.status) or '',
          #state.cj.proposals), 'GrandoJChatAssistantLabel')
      if state.cj.run.summary ~= '' then
        add(state.cj.run.summary, 'GrandoJChatMuted')
      end
    end
    for index, proposal in ipairs(state.cj.proposals) do
      local detail = cj().command_text(proposal)
      if detail == '' then
        detail = proposal.target_path or proposal.scenario
          or proposal.pattern or ''
      end
      local step = proposal.step_index
        and ('#' .. tostring(proposal.step_index) .. ' ') or ''
      local approval = proposal.decision
        or (proposal.approval_status ~= ''
          and proposal.approval_status or nil)
      local head = ('%d. %s%s %s%s'):format(index, step,
        proposal.type, detail,
        approval and (' · ' .. approval) or '')
      add(head, 'GrandoJChatTitle')
      if proposal.rationale and proposal.rationale ~= '' then
        add('   motivo: ' .. proposal.rationale,
          'GrandoJChatMuted')
      end
      add('   política: ' .. cj().policy_line(proposal),
        'GrandoJChatMuted')
      local w = math.max(24, chat_width - 5)
      add('   ╭' .. string.rep('─', w) .. '╮',
        'GrandoJChatCardBorder')
      cj_line('   │ Permitir esta ação?', {})
      cj_line('   │ [1 Sim — Executar aqui]', {
        { '[1 Sim — Executar aqui]', 'execute',
          'GrandoJChatCardSel', index },
      })
      cj_line('   │ [2 Sim, e não perguntar nesta sessão]', {
        { '[2 Sim, e não perguntar nesta sessão]',
          'execute_always', 'GrandoJChatCard', index },
      })
      cj_line('   │ [3 Não — Rejeitar]', {
        { '[3 Não — Rejeitar]', 'reject',
          'GrandoJChatErrorLabel', index },
      })
      add('   ╰' .. string.rep('─', w) .. '╯',
        'GrandoJChatCardBorder')
    end
    if state.cj.evidence then
      add('Última evidência/plano local:', 'GrandoJChatAssistantLabel')
      local ev_lines = vim.split(state.cj.evidence, '\n',
        { plain = true })
      for i = 1, math.min(#ev_lines, 6) do
        add(ev_lines[i], 'GrandoJChatMuted')
      end
      if #ev_lines > 6 then
        add('… (completa em [Anexar evidência ao chat])',
          'GrandoJChatMuted')
      end
    end
  end
  -- chips de anexo: visíveis antes de enviar, × remove (clique)
  state.chip_spans = {}
  if #state.attachments > 0 then
    local line_text, spans = 'Anexos: ', {}
    local function flush_chips()
      local lnum = add(line_text, 'GrandoJChatMuted')
      for _, sp in ipairs(spans) do
        sp.line = lnum
        state.chip_spans[#state.chip_spans + 1] = sp
        span(lnum, sp.byte_s, sp.byte_e, 'GrandoJChatChip')
        span(lnum, sp.byte_e - #'×]', sp.byte_e - #']',
          'GrandoJChatChipRemove')
      end
      line_text, spans = '', {}
    end
    for index, att in ipairs(state.attachments) do
      local chip = '[' .. attach_mod().chip_label(att) .. ' ×]'
      if vim.fn.strdisplaywidth(line_text .. chip) > chat_width
          and #spans > 0 then
        flush_chips()
      end
      local before = line_text
      line_text = line_text .. chip .. ' '
      spans[#spans + 1] = {
        index = index,
        s = vim.fn.strdisplaywidth(before .. '['
          .. attach_mod().chip_label(att) .. ' ') + 1,
        e = vim.fn.strdisplaywidth(before .. chip),
        byte_s = #before, byte_e = #before + #chip,
      }
    end
    flush_chips()
  end
  -- seletor @ aberto: resultados fuzzy acima do compositor
  state.picker_lines = {}
  if state.picker then
    local picker = state.picker
    add(('@ anexar arquivo do projeto: "%s"'):format(picker.query),
      'GrandoJChatAssistantLabel')
    add('↑↓ escolhe · Enter/Tab anexa · Esc fecha · clique anexa',
      'GrandoJChatMuted')
    if #picker.items == 0 then
      add('nenhum arquivo do projeto casa com "' .. picker.query
        .. '" (respeita .gitignore)', 'GrandoJChatMuted')
    else
      local first = math.max(1, math.min(picker.selected - 3,
        #picker.items - 7))
      for i = first, math.min(#picker.items, first + 7) do
        local rel = picker.items[i]
        local tag = attach_mod().path_tag(rel)
        local lnum = add(('  %s %s%s'):format(
          i == picker.selected and '›' or ' ', rel,
          tag and ('  [' .. tag .. ']') or ''),
          i == picker.selected and 'GrandoJChatPickerSel' or nil,
          { eol = i == picker.selected })
        state.picker_lines[lnum] = i
      end
      add(('%d arquivo(s) · respeita .gitignore · fora do '
        .. 'projeto pelo [Anexar por caminho], com confirmação · '
        .. 'segredo pede confirmação forte')
        :format(#picker.items), 'GrandoJChatMuted')
    end
  end
  -- compositor: caixa de borda arredondada, placeholder como
  -- texto virtual (não entra no buffer nem no envio)
  local focused = state.focus_input and chat_wins[1]
    and vim.api.nvim_get_current_win() == chat_wins[1]
  local border_hl = focused and 'GrandoJChatBorderFocus'
    or 'GrandoJChatBorder'
  add('╭' .. string.rep('─', math.max(0, chat_width - 2)) .. '╮',
    border_hl)
  local login_needed = M.needs_login()
  state.input_start = #lines + 1
  for i, line in ipairs(login_needed and { '' } or state.input) do
    local prefix = i == 1 and '│ › ' or '│   '
    local lnum = add(prefix .. line, 'GrandoJChatInput', { eol = true })
    span(lnum, 0, #'│', border_hl)
    if i == 1 then
      span(lnum, #'│ ', #'│ ›', 'GrandoJChatAssistantLabel')
    end
  end
  state.placeholder_shown = login_needed
    or (#state.input == 1 and state.input[1] == '')
  if state.placeholder_shown then
    local placeholder = st.lite and 'modo Lite sem IA'
      or (not st.enabled and 'IA desligada — aperte l para religar')
      or (login_needed
        and 'Entre para conversar — [Entrar] ou L')
      or 'Peça uma edição ou faça uma pergunta…'
    marks[#marks + 1] = { line = state.input_start,
      hl = 'GrandoJChatPlaceholder', virt = placeholder,
      virt_col = #'│ › ' }
  end
  state.footer_start = #lines + 1
  -- menu de comandos / acima do compositor
  local slash = state.input[1] and state.input[1]:match('^/(%S*)$')
  if not login_needed and slash ~= nil and #state.input == 1 then
    for _, cmd in ipairs(M.slash_commands()) do
      if cmd.name:sub(1, #slash) == slash then
        local label = '/' .. cmd.name .. '  ' .. cmd.desc
        local lnum = add('  ' .. label, 'GrandoJChatTool')
        span(lnum, 2, 2 + #cmd.name + 1,
          'GrandoJChatAssistantLabel')
        state.buttons[lnum] = { { s = 1, e = #label + 3,
          action = 'slash', arg = cmd.name } }
      end
    end
  end
  if login_needed then
    local foot = '│ [Entrar] para conversar'
    local fl = add(foot, 'GrandoJChatMuted', { eol = true })
    span(fl, 0, #'│', border_hl)
    local bs = foot:find('[Entrar]', 1, true)
    span(fl, bs - 1, bs - 1 + #'[Entrar]', 'GrandoJChatSend')
    state.click_map[fl] = 'login'
  else
  local perm_label = state.always_edit
    and '[Editar sem perguntar]' or '[Perguntar antes de editar]'
  local ctx_label = '[Contexto: ' .. context_labels[state.context]
    .. ']'
  local foot1 = '│ ＋ [Anexar] [@ projeto] [/] [Enviar] ↑'
    .. (state.busy and ' [Cancelar]' or '')
  local f1 = add(foot1, 'GrandoJChatMuted', { eol = true })
  span(f1, 0, #'│', border_hl)
  state.click_map[f1] = 'send'
  for _, label in ipairs({ '[Anexar]', '[@ projeto]', '[/]',
      '[Enviar]', '[Cancelar]' }) do
    local bs = foot1:find(label, 1, true)
    if bs then
      span(f1, bs - 1, bs - 1 + #label,
        label == '[Enviar]' and 'GrandoJChatSend'
          or label == '[Cancelar]' and 'GrandoJChatErrorLabel'
          or 'GrandoJChatAction')
    end
  end
  local foot2 = '│ ' .. perm_label .. ' ' .. ctx_label
  local f2 = add(foot2, 'GrandoJChatMuted', { eol = true })
  span(f2, 0, #'│', border_hl)
  for _, label in ipairs({ perm_label, ctx_label }) do
    local bs = foot2:find(label, 1, true)
    if bs then
      span(f2, bs - 1, bs - 1 + #label, 'GrandoJChatChip')
    end
  end
  local foot3 = '│ [Anexar por caminho] [Colar imagem]'
  local f3 = add(foot3, 'GrandoJChatMuted', { eol = true })
  span(f3, 0, #'│', border_hl)
  for _, label in ipairs({ '[Anexar por caminho]',
      '[Colar imagem]' }) do
    local bs = foot3:find(label, 1, true)
    if bs then
      span(f3, bs - 1, bs - 1 + #label, 'GrandoJChatAction')
    end
  end
  end
  add('╰' .. string.rep('─', math.max(0, chat_width - 2)) .. '╯',
    border_hl)
  add(login_needed and 'L entrar · q fechar'
    or 'Enter envia · Ctrl+J linha · / comandos · q fechar',
    'GrandoJChatMuted')
  vim.bo[buf].modifiable = true
  state.rendering = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  state.rendering = false
  vim.bo[buf].modifiable = not login_needed
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    if mark.virt then
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, mark.line - 1,
        mark.virt_col or 0, {
          virt_text = { { mark.virt, mark.hl } },
          virt_text_pos = 'overlay',
        })
    else
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, mark.line - 1,
        mark.s or 0, {
          end_row = mark.line - 1,
          end_col = mark.e or #lines[mark.line],
          hl_group = mark.hl, hl_eol = mark.eol or false,
          priority = mark.s and 200 or 100,
        })
    end
  end
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true
    vim.wo[win].breakindent = true
    if state.focus_input and vim.api.nvim_get_current_win() == win then
      local last = state.input_start + #state.input - 1
      -- rola até o rodapé para entrada e [Enviar] caberem juntos
      pcall(vim.api.nvim_win_set_cursor, win, { #lines, 0 })
      if saved_cursor then
        local row = math.min(state.input_start + saved_cursor[1], last)
        pcall(vim.api.nvim_win_set_cursor, win,
          { row, math.min(saved_cursor[2], #lines[row]) })
      else
        pcall(vim.api.nvim_win_set_cursor, win,
          { last, #lines[last] })
      end
    elseif not state.focus_input then
      -- acompanha o fim da conversa sem roubar o cursor de quem digita
      local cur = vim.api.nvim_win_get_cursor(win)[1]
      if cur < state.input_start then
        pcall(vim.api.nvim_win_set_cursor, win,
          { math.max(1, state.input_start - 2), 0 })
      end
    end
  end
  require('grandoj.ui.layout').update_winbar()
end

local function push(role, text, extra)
  local msg = vim.tbl_extend('force',
    { role = role, text = text or '' }, extra or {})
  state.messages[#state.messages + 1] = msg
  return msg
end

system_note = function(text)
  push('system', text)
  M.refresh()
end

--- Exibição da IA vive só no chatzinho: comandos e ações
--- externos abrem o painel e deixam a nota aqui dentro.
function M.note(text)
  if not require('grandoj.ui.layout').ai_open() then
    M.open()
  end
  system_note(tostring(text))
end

-- Anexos (@ e botão) -----------------------------------------------------
-- Anexar é leitura local explícita: nenhuma rede, nenhum login
-- necessário para montar os chips. Enviar continua exigindo
-- login/consentimento e mostra os anexos no resumo.

local function default_confirm(summary)
  -- padrão é NÃO anexar: fora do projeto/workspace estranho só
  -- com sim explícito, vendo o caminho resolvido
  return vim.fn.confirm(summary, '&Anexar\n&Não anexar', 2) == 1
end

local function default_confirm_strong(summary)
  -- segredo/.git: dois passos e digitar a palavra — clique
  -- distraído não anexa credencial
  if vim.fn.confirm(summary,
      '&Entendi o risco\n&Não anexar', 2) ~= 1 then
    return false
  end
  local typed = vim.fn.input(
    'Confirmação forte: digite ANEXAR para anexar o segredo: ')
  return typed == 'ANEXAR'
end

---@param path string relativo, absoluto ou ~/… (qualquer lugar)
---@param opts table|nil { confirm_outside?, confirm_secret?,
---  confirm_untrusted?, quiet? }
---@return boolean ok, table|string|nil attachment_ou_erro
function M.attach_path(path, opts)
  opts = opts or {}
  if ai().is_lite() then
    if not opts.quiet then system_note('modo Lite não tem IA nem anexos') end
    return false, 'modo Lite não tem IA nem anexos'
  end
  local att, err = attach_mod().read_attachment(project_root(), path, {
    provider = ai().status().provider,
    current = state.attachments,
    confirm_outside = opts.confirm_outside or default_confirm,
    confirm_secret = opts.confirm_secret or default_confirm_strong,
    confirm_untrusted = opts.confirm_untrusted or default_confirm,
  })
  if not att then
    if not opts.quiet then system_note(tostring(err)) end
    return false, err
  end
  state.attachments[#state.attachments + 1] = att
  M.refresh()
  return true, att
end

---@param index integer
---@return boolean removeu
function M.remove_attachment(index)
  if not state.attachments[index] then return false end
  table.remove(state.attachments, index)
  M.refresh()
  return true
end

function M.clear_attachments()
  state.attachments = {}
  state.picker = nil
end

local function picker_update(query)
  local root = project_root()
  local picker = state.picker
  if not picker or picker.root ~= root then
    local files, listed = attach_mod().candidates(root)
    picker = { root = root, files = files, truncated = listed.truncated,
      query = nil, items = {}, selected = 1 }
    state.picker = picker
  end
  if picker.query ~= query then
    picker.query = query
    picker.items = attach_mod().rank(picker.files, query, 50)
    picker.selected = 1
  end
  return picker
end

--- Token @query sob o cursor no campo de entrada, se houver.
--- @ colado em palavra (email) não abre o seletor.
---@return string|nil query, integer|nil linha_do_campo, integer|nil inicio
local function current_token()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf)
      or vim.api.nvim_get_current_buf() ~= buf
      or not state.input_start or not state.footer_start then
    return nil
  end
  local cur = vim.api.nvim_win_get_cursor(0)
  if cur[1] < state.input_start or cur[1] >= state.footer_start then
    return nil
  end
  local line = vim.api.nvim_buf_get_lines(buf, cur[1] - 1, cur[1],
    false)[1] or ''
  local before = line:sub(1, cur[2])
  local at = before:match('.*()@')
  if not at then return nil end
  local prev = at > 1 and before:sub(at - 1, at - 1) or ''
  -- início do campo (após o prefixo do compositor) ou após espaço
  local prefix
  if line:sub(1, #'│ › ') == '│ › ' then prefix = 9
  elseif line:sub(1, #'│   ') == '│   ' then prefix = 7
  elseif line:sub(1, #'› ') == '› ' then prefix = 5
  else prefix = 3 end
  if at ~= prefix and prev ~= ' ' and prev ~= '\t' then
    return nil
  end
  local query = before:sub(at + 1)
  if not query:match('^[%w%._%-%/]*$') then
    return nil
  end
  return query, cur[1] - state.input_start + 1, at
end

local function on_input_changed()
  if state.rendering then return end
  capture_input()
  local query = current_token()
  if query ~= nil then
    local before_query = state.picker and state.picker.query
    picker_update(query)
    if before_query ~= query then
      M.refresh()
    end
  elseif state.picker then
    state.picker = nil
    M.refresh()
  else
    -- placeholder virtual some ao digitar e volta ao apagar tudo
    local empty = #state.input == 1 and state.input[1] == ''
    if empty ~= (state.placeholder_shown or false) then
      M.refresh()
    end
  end
end

---@param delta integer
function M.picker_select(delta)
  if not state.picker or #state.picker.items == 0 then return end
  local picker = state.picker
  picker.selected = math.min(#picker.items,
    math.max(1, picker.selected + delta))
  M.refresh()
end

function M.picker_close()
  if state.picker then
    state.picker = nil
    M.refresh()
  end
end

--- Anexa o arquivo selecionado no @ e tira o token do campo:
--- quem manda é o chip, visível e removível antes de enviar.
---@param index integer|nil
---@return boolean
function M.picker_choose(index)
  if not state.picker then return false end
  local rel = state.picker.items[index or state.picker.selected]
  if not rel then
    notify('nenhum arquivo selecionado no @')
    return false
  end
  capture_input()
  local _, field_line, at = current_token()
  state.picker = nil
  local ok = M.attach_path(rel)
  if field_line and at then
    local raw = vim.api.nvim_buf_get_lines(state.buf,
      state.input_start + field_line - 2,
      state.input_start + field_line - 1, false)[1] or ''
    local prefix_len = raw:sub(1, #'│ › ') == '│ › ' and 8
      or raw:sub(1, #'│   ') == '│   ' and 6
      or raw:sub(1, #'› ') == '› ' and 4 or 2
    local text = state.input[field_line] or ''
    local start = at - prefix_len
    local rest = text:sub(start)
    local token_len = #(rest:match('^@[%w%._%-%/]*') or '@')
    state.input[field_line] = text:sub(1, start - 1)
      .. text:sub(start + token_len)
    state.skip_capture = true
  end
  state.focus_input = true
  M.refresh()
  local wins = vim.fn.win_findbuf(state.buf)
  if wins[1] and vim.api.nvim_get_current_win() == wins[1] then
    vim.cmd('startinsert!')
  end
  return ok
end

--- Abre o seletor @ (botão, tecla @ no painel): escreve o @ no
--- campo e lista os arquivos do projeto.
function M.open_picker()
  if ai().is_lite() then
    system_note('modo Lite não tem IA nem anexos')
    return false
  end
  capture_input()
  local last = state.input[#state.input] or ''
  if last ~= '' and last:sub(-1) ~= ' ' then
    last = last .. ' '
  end
  state.input[#state.input] = last .. '@'
  state.skip_capture = true
  state.focus_input = true
  state.cursor_to_end = true
  picker_update('')
  M.focus_input()
  return true
end

--- Anexar por caminho digitado: qualquer lugar da máquina
--- (relativo, absoluto, ~/…, com espaços). Fora do projeto,
--- segredo e .git pedem confirmação mostrando o resolvido.
function M.attach_prompt()
  if ai().is_lite() then
    system_note('modo Lite não tem IA nem anexos')
    return
  end
  local path = vim.fn.input(
    'Caminho do arquivo/documento/print (qualquer lugar): ',
    '', 'file')
  if not path or vim.trim(path) == '' then
    M.focus_input()
    return
  end
  M.attach_path(vim.trim(path))
  M.focus_input()
end

--- Seletor de arquivos do computador: navega por pastas e o
--- arquivo escolhido passa pelas mesmas confirmações/limites
--- do caminho digitado (fora do projeto, segredo forte).
---@param opts table|nil { start_dir? }
---@return boolean abriu
function M.attach_file_picker(opts)
  opts = opts or {}
  if ai().is_lite() then
    system_note('modo Lite não tem IA nem anexos')
    return false
  end
  return require('grandoj.ui.file_picker').open({
    start_dir = opts.start_dir, project = project_root(),
    on_pick = function(path)
      M.attach_path(path)
      M.focus_input()
    end,
  })
end

--- Colar imagem da área de transferência (print copiado), só
--- com ferramenta já presente no SO; ausente = recusa honesta.
---@param opts table|nil repassado a ai_attach (testes)
---@return boolean ok, table|string|nil attachment_ou_erro
function M.attach_clipboard(opts)
  opts = opts or {}
  if ai().is_lite() then
    if not opts.quiet then system_note('modo Lite não tem IA nem anexos') end
    return false, 'modo Lite não tem IA nem anexos'
  end
  local att, err = attach_mod().read_clipboard_image({
    provider = ai().status().provider,
    current = state.attachments,
    platform = opts.platform, wayland = opts.wayland,
    executable = opts.executable, runner = opts.runner,
  })
  if not att then
    if not opts.quiet then system_note(tostring(err)) end
    return false, err
  end
  state.attachments[#state.attachments + 1] = att
  M.refresh()
  return true, att
end

--- Sem sessão o foco fica no [Entrar], em modo normal: nada de
--- cursor piscando num compositor que não pode enviar.
function M.focus_login()
  local win = require('grandoj.ui.layout').open_ai()
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_set_current_win(win)
  end
  state.focus_input = false
  M.refresh()
  vim.cmd('stopinsert')
  if win and vim.api.nvim_win_is_valid(win) and state.login_line then
    pcall(vim.api.nvim_win_set_cursor, win,
      { state.login_line, #'▎ ' })
  end
  return win
end

function M.focus_input()
  if M.needs_login() then
    M.focus_login()
    return false
  end
  local win = require('grandoj.ui.layout').open_ai()
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_set_current_win(win)
  end
  state.focus_input = true
  state.cursor_to_end = true
  M.refresh()
  vim.cmd('startinsert!')
end

--- Executa ação/chat como mensagem na conversa.
---@param kind string explain|explain_error|test|refactor|complete|chat
---@param opts table|nil
---@return boolean iniciou
function M.run(kind, opts)
  opts = opts or {}
  if state.busy then
    notify('IA já está respondendo; cancele com x ou [Cancelar]')
    return false
  end
  local editor_buf = opts.buf
  if not editor_buf then
    require('grandoj.ui.layout').focus_editor()
    editor_buf = vim.api.nvim_get_current_buf()
    opts.selection = opts.selection or ai().capture_selection(editor_buf)
    opts.cursor = opts.cursor or vim.api.nvim_win_get_cursor(0)
  end
  require('grandoj.ui.layout').open_ai()
  local titles = {
    explain = 'Explique a seleção ou o erro atual.',
    explain_error = 'Explique o erro atual.',
    test = 'Gere um teste para este código.',
    refactor = 'Refatore a seleção'
      .. (opts.instruction and (': ' .. opts.instruction) or '.'),
    complete = 'Complete o código no cursor.',
  }
  local user_text = kind == 'chat' and opts.message or titles[kind] or kind
  local context = kind == 'chat' and (opts.context or state.context)
    or (opts.selection and 'selection' or 'file')
  local assistant = nil
  local callbacks = {
    on_delta = function(delta)
      vim.schedule(function()
        if assistant then
          if assistant.text == '' then
          end
          assistant.text = assistant.text .. delta
          M.refresh()
        end
      end)
    end,
    on_done = function(result)
      vim.schedule(function()
        state.busy = false
        if assistant then
          assistant.streaming = false
          if assistant.text == '' then assistant.text = result.text end
          assistant.usage = ai().usage_line(result.usage)
        end
        if kind == 'chat' then
          state.history[#state.history + 1] =
            { role = 'user', content = opts.message }
          state.history[#state.history + 1] =
            { role = 'assistant', content = result.text }
          while #state.history > 20 do table.remove(state.history, 1) end
        end
        if ai().current_preview() then
          if state.always_edit then
            local ok, message = ai().apply_preview()
            push('system', ok and ('✓ edição aplicada '
              .. '(sem perguntar nesta sessão)')
              or tostring(message), { error = not ok })
          else
            push('approval',
              table.concat(ai().preview_lines(), '\n'),
              { pending = true, tool = 'Editar',
                question = 'Fazer esta edição?' })
          end
        end
        M.refresh()
      end)
    end,
    on_error = function(message, err_kind)
      vim.schedule(function()
        state.busy = false
        if assistant then
          assistant.streaming = false
          assistant.cancelled = err_kind == 'cancelled'
          assistant.error_text = message
        end
        M.refresh()
      end)
    end,
  }
  local attach_labels = {}
  for _, att in ipairs(opts.attachments or {}) do
    attach_labels[#attach_labels + 1] = attach_mod().chip_label(att)
  end
  local call_opts = {
    buf = editor_buf, root = project_root(),
    selection = opts.selection, cursor = opts.cursor,
    callbacks = callbacks, instruction = opts.instruction,
    attachments = opts.attachments,
  }
  local handle, err
  if kind == 'explain' then
    handle, err = ai().explain(call_opts)
  elseif kind == 'explain_error' then
    call_opts.source = 'error'
    handle, err = ai().explain(call_opts)
  elseif kind == 'test' then
    handle, err = ai().generate_test(call_opts)
  elseif kind == 'refactor' then
    handle, err = ai().refactor(call_opts)
  elseif kind == 'complete' then
    handle, err = ai().complete(call_opts)
  elseif kind == 'chat' then
    call_opts.context = context
    call_opts.history = state.history
    handle, err = ai().chat(opts.message, call_opts)
  else
    handle, err = nil, 'ação de IA desconhecida: ' .. tostring(kind)
  end
  if not handle then
    push('user', user_text,
      { context = context, attachments = attach_labels })
    push('system', tostring(err), { error = true })
    M.refresh()
    return false
  end
  push('user', user_text,
    { context = context, attachments = attach_labels })
  assistant = push('assistant', '', { streaming = true })
  state.busy = true
  M.refresh()
  return true
end

---@return table[] comandos / do compositor
function M.slash_commands()
  return {
    { name = 'nova', desc = 'nova conversa' },
    { name = 'historico', desc = 'conversas anteriores' },
    { name = 'explicar', desc = 'explicar seleção ou erro' },
    { name = 'teste', desc = 'gerar teste' },
    { name = 'refatorar', desc = 'refatorar seleção' },
    { name = 'contexto', desc = 'trocar contexto anexado' },
    { name = 'ajuda', desc = 'atalhos do chat' },
  }
end

---@param name string
---@return boolean executou
function M.run_slash(name)
  state.input = { '' }
  state.skip_capture = true
  if name == 'nova' then
    M.new_conversation() M.focus_input()
  elseif name == 'historico' then
    M.open_history()
  elseif name == 'explicar' then
    M.run('explain')
  elseif name == 'teste' then
    M.run('test')
  elseif name == 'refatorar' then
    refactor_prompt()
  elseif name == 'contexto' then
    M.cycle_context() M.focus_input()
  elseif name == 'ajuda' then
    system_note('Enter envia · Ctrl+J linha · @ anexa arquivo · '
      .. '/ comandos · H conversas · N nova · q fechar · '
      .. '1/2/3 decidem aprovação')
    M.focus_input()
  else
    system_note('comando desconhecido: /' .. name
      .. ' (veja /ajuda)')
    M.focus_input()
    return false
  end
  return true
end

--- Histórico: conversas da conta (CreatingJ) + desta sessão.
function M.open_history()
  state.view = 'history'
  if ai().status().provider == 'creatingj'
      and ai().status().logged_in then
    local conversations, err = cj().list_conversations()
    if conversations then
      state.conversations = conversations
    else
      system_note(tostring(err))
      state.view = 'history'
    end
  end
  M.refresh()
end

---@param index integer
---@return boolean abriu
function M.open_conversation(index)
  local conv = state.conversations[index]
  if not conv then return false end
  local history, err = cj().conversation_history(conv.id)
  if not history then
    system_note(tostring(err))
    return false
  end
  M.archive_current()
  state.messages = {}
  state.history = {}
  for _, msg in ipairs(history.messages) do
    push(msg.role, msg.text)
    state.history[#state.history + 1] =
      { role = msg.role, content = msg.text }
  end
  ai().set_conversation_id(history.id)
  state.conversation_title = history.title
  state.view = 'chat'
  M.refresh()
  M.focus_input()
  return true
end

---@param index integer
---@return boolean abriu
function M.open_local_chat(index)
  local chat = state.local_chats[index]
  if not chat then return false end
  M.archive_current()
  state.messages = chat.messages
  state.history = chat.history
  ai().set_conversation_id(chat.conversation_id)
  state.conversation_title = chat.title
  state.view = 'chat'
  M.refresh()
  M.focus_input()
  return true
end

--- Guarda a conversa atual na lista da sessão (trocar de chat
--- não perde o que estava aberto).
function M.archive_current()
  if #state.messages == 0 then return end
  local title = state.conversation_title
  if not title then
    for _, msg in ipairs(state.messages) do
      if msg.role == 'user' then
        title = msg.text:sub(1, 48)
        break
      end
    end
  end
  state.local_chats[#state.local_chats + 1] = {
    title = title or 'Conversa', messages = state.messages,
    history = state.history,
    conversation_id = ai().conversation_id(),
  }
end

--- Decisão do cartão de aprovação da edição proposta.
---@param choice string yes|always|no|instruct
---@param msg_index integer|nil
function M.approval_decide(choice, msg_index)
  local msg = msg_index and state.messages[msg_index] or nil
  if choice == 'yes' or choice == 'always' then
    if choice == 'always' then state.always_edit = true end
    if msg then msg.pending = false msg.decision = '✓ edição aceita' end
    apply()
  elseif choice == 'no' then
    if msg then msg.pending = false msg.decision = '✗ edição recusada' end
    system_note(ai().discard_preview() and 'edição recusada; '
      .. 'nada foi aplicado' or 'nenhuma edição aguardando')
  elseif choice == 'instruct' then
    vim.ui.input({ prompt = 'Dizer o que fazer: ' },
      function(text)
        if not text or vim.trim(text) == '' then
          M.focus_input()
          return
        end
        if msg then
          msg.pending = false
          msg.decision = '↪ nova instrução: ' .. text
        end
        ai().discard_preview()
        M.run('refactor', { instruction = text })
      end)
    return
  end
  M.refresh()
end

--- Envia o campo de entrada como mensagem do chat.
function M.send()
  if state.picker then
    return M.picker_choose()
  end
  capture_input()
  local message = vim.trim(table.concat(state.input, '\n'))
  local slash_cmd = message:match('^/(%S+)$')
  if slash_cmd then
    return M.run_slash(slash_cmd)
  end
  if M.needs_login() then
    -- sem login nenhuma chamada; chips e texto ficam esperando
    M.login_prompt()
    return false
  end
  if message == '' and #state.attachments == 0 then
    notify('escreva uma mensagem ou anexe um arquivo com @')
    return false
  end
  if message == '' then
    message = 'Veja o(s) arquivo(s) anexado(s).'
  end
  local attachments = state.attachments
  state.input = { '' }
  state.skip_capture = true
  state.focus_input = true
  local ok = M.run('chat', { message = message,
    context = state.context, attachments = attachments })
  if ok then
    state.attachments = {}
  end
  if ok then
    -- volta o foco para digitar a próxima
    local wins = vim.fn.win_findbuf(state.buf)
    if wins[1] and vim.api.nvim_get_current_win() == wins[1] then
      vim.cmd('startinsert!')
    end
  else
    state.input = vim.split(message, '\n', { plain = true })
    state.skip_capture = true
    M.refresh()
  end
  return ok
end

function M.cycle_context()
  local idx = 1
  for i, c in ipairs(contexts) do
    if c == state.context then idx = i end
  end
  state.context = contexts[idx % #contexts + 1]
  M.refresh()
  return state.context
end

--- Nova conversa: limpa a tela e a próxima mensagem cria outra
--- conversa na conta CreatingJ (a anterior fica salva no servidor).
function M.new_conversation()
  if state.busy then ai().cancel() end
  state.busy = false
  M.archive_current()
  state.messages = {}
  state.history = {}
  state.conversation_title = nil
  state.view = 'chat'
  M.clear_attachments()
  ai().new_conversation()
  ai().discard_preview()
  M.refresh()
end

function M.clear()
  M.new_conversation()
end

---@return boolean
function M.needs_login()
  local st = ai().status()
  return st.enabled and not st.lite and st.provider == 'creatingj'
    and not st.logged_in
end

--- Abre/fecha o chat lateral (toolbar, faixa de ferramentas,
--- Alt+7, comando). Abrir sem sessão pede login; fechar
--- devolve o foco ao editor.
---@return boolean aberto
function M.toggle_panel()
  local layout = require('grandoj.ui.layout')
  if layout.is_ai_open() then
    layout.close_ai()
    return false
  end
  M.open()
  return true
end

---@return integer|nil win, boolean login_pedido
function M.open()
  local win = require('grandoj.ui.layout').open_ai()
  if M.needs_login() then
    M.focus_login()
    return win, false
  end
  if ai().status().enabled and not ai().status().lite then
    if ai().status().logged_in and not state.cj.usage_line
        and not state.cj.usage_error then
      M.refresh_usage()
    end
    M.focus_input()
  end
  return win, false
end

--- Login CreatingJ: email visível, senha mascarada e nunca salva.
--- Cancelar não deixa mensagem; erro fica legível no cartão,
--- com o foco de volta no [Entrar]. Um prompt por vez.
function M.login_prompt()
  if state.login_prompting then return end
  if not M.needs_login() then
    M.focus_input()
    return
  end
  state.login_prompting = true
  vim.cmd('stopinsert')
  vim.ui.input({ prompt = 'Email CreatingJ: ' }, function(email)
    if not email or vim.trim(email) == '' then
      state.login_prompting = false
      M.focus_login()
      return
    end
    email = vim.trim(email)
    if not email:match('^[^%s@]+@[^%s@]+%.[^%s@]+$') then
      state.login_prompting = false
      state.login_error = 'Email inválido — confira e tente de novo.'
      M.focus_login()
      return
    end
    local password = vim.fn.inputsecret('Senha CreatingJ: ')
    state.login_prompting = false
    if not password or password == '' then
      M.focus_login()
      return
    end
    vim.cmd('redraw')
    local ok, message = ai().login(email, password)
    password = nil
    if ok then
      state.login_error = nil
      system_note(message)
      local cok, cerr = ai().set_enabled(true)
      if not cok then system_note(tostring(cerr)) end
      M.refresh_usage()
      M.focus_input()
    else
      state.login_error = tostring(message)
      M.focus_login()
    end
    M.refresh()
  end)
end

function M.logout()
  state.login_error = nil
  M.clear_attachments()
  state.cj = { usage_line = nil, usage_error = nil, run = nil,
    proposals = {}, evidence = nil, clicks = {} }
  system_note(ai().logout() and 'logout feito; sessão apagada'
    or 'nenhuma sessão para sair')
end


-- CreatingJ: modo/cota/projeto/agente -------------------------------------

function M.set_mode(id)
  local ok, err = cj().set_mode(id)
  if not ok then system_note(tostring(err)) end
  M.refresh()
  return ok
end

function M.cycle_mode()
  local mode = cj().cycle_mode()
  system_note('modo do assistente: ' .. cj().mode_label(mode)
    .. ' (vale para as próximas mensagens)')
  return mode
end

function M.set_routing_preference(id)
  local ok, err = cj().set_routing_preference(id)
  if not ok then system_note(tostring(err)) end
  M.refresh()
  return ok
end

function M.cycle_routing_preference()
  local pref = cj().cycle_routing_preference()
  system_note('preferência de roteamento: '
    .. cj().routing_preference_label(pref)
    .. ' (vale para as próximas mensagens)')
  M.refresh()
  return pref
end

--- Consulta GET /usage/me e mostra no painel; erro é honesto.
---@return boolean ok
function M.refresh_usage()
  vim.cmd('redraw')
  local usage, err = cj().usage()
  if usage then
    state.cj.usage_line = cj().usage_line(usage)
    state.cj.usage_error = nil
  else
    state.cj.usage_line = nil
    state.cj.usage_error = tostring(err)
  end
  M.refresh()
  return usage ~= nil
end

---@param project table { id, name }
---@return boolean
function M.associate_project(project)
  local ok, err = cj().associate(project_root(),
    project.id, project.name)
  system_note(ok and ('projeto CreatingJ associado a este '
    .. 'workspace: ' .. project.name) or tostring(err))
  return ok
end

--- Lista projetos da conta e associa o escolhido a este workspace.
function M.projects_prompt()
  if M.needs_login() then M.login_prompt() return end
  local projects, err = cj().list_projects()
  if not projects then
    system_note(tostring(err))
    return
  end
  if #projects == 0 then
    system_note('nenhum projeto CreatingJ na conta; '
      .. 'use [Criar projeto]')
    return
  end
  vim.ui.select(projects, {
    prompt = 'Projeto CreatingJ para este workspace:',
    format_item = function(project) return project.name end,
  }, function(project)
    if project then M.associate_project(project) end
    M.focus_input()
  end)
end

function M.create_project_prompt(name)
  if M.needs_login() then M.login_prompt() return end
  local function create(project_name)
    if not project_name or vim.trim(project_name) == '' then
      M.focus_input()
      return
    end
    local project, err = cj().create_project(project_name)
    if not project then
      system_note(tostring(err))
      return
    end
    M.associate_project(project)
    M.focus_input()
  end
  if name then
    create(name)
  else
    vim.ui.input({ prompt = 'Nome do projeto CreatingJ: ' }, create)
  end
end

--- Pede plano ao agente: instrução + arquivos de contexto que
--- você escolheu (anexos texto). Propostas voltam para aprovar,
--- rejeitar ou executar aqui — nada roda sozinho.
---@param instruction string|nil vazio usa o campo do chat/prompt
---@param opts table|nil
---@return boolean ok
function M.agent_plan(instruction, opts)
  opts = opts or {}
  if M.needs_login() then M.login_prompt() return false end
  local project = cj().project_for(project_root())
  if not project then
    system_note('associe um projeto CreatingJ a este workspace '
      .. 'antes do agente: [Projetos] ou [Criar projeto]')
    return false
  end
  if not instruction or vim.trim(instruction) == '' then
    capture_input()
    instruction = vim.trim(table.concat(state.input, '\n'))
  end
  if instruction == '' and not opts.no_prompt then
    vim.ui.input({
      prompt = 'Instrução para o agente (contexto: anexos): ',
    }, function(text)
      if text and vim.trim(text) ~= '' then
        M.agent_plan(text, opts)
      else
        M.focus_input()
      end
    end)
    return false
  end
  local workspace_files = {}
  for _, att in ipairs(state.attachments) do
    if att.kind == 'text' and type(att.content) == 'string' then
      workspace_files[#workspace_files + 1] =
        { path = att.rel, content = att.content }
    end
  end
  vim.cmd('redraw')
  local run, err = cj().agent_run(project.id, instruction,
    workspace_files, { include_project_rag = true, rag_top_k = 5 })
  if not run then
    system_note(tostring(err))
    return false
  end
  state.cj.run = run
  state.cj.proposals = run.proposals
  state.cj.evidence = nil
  push('user', 'Agente, planeje: ' .. instruction)
  push('system', ('plano recebido do servidor: %d proposta(s). '
    .. 'Nada foi executado — aprove/rejeite no servidor ou '
    .. '[Executar aqui] nesta máquina, com confirmação.')
    :format(#run.proposals))
  M.refresh()
  return true
end

---@param index integer
---@param approved boolean
---@return boolean ok
function M.decide_proposal(index, approved)
  local proposal = state.cj.proposals[index]
  local project = cj().project_for(project_root())
  if not proposal or not state.cj.run or not project then
    system_note('nenhuma proposta do agente para decidir')
    return false
  end
  local ok, err = cj().decide(project.id, state.cj.run.id,
    proposal.id, approved)
  if ok then
    proposal.decision = approved and 'aprovada' or 'rejeitada'
    system_note(('proposta %d %s no servidor%s'):format(index,
      proposal.decision,
      approved and ' — executar continua sendo aqui, '
        .. 'com sua confirmação' or ''))
  else
    system_note(tostring(err))
  end
  return ok
end

--- Executa a proposta nesta máquina (portões em creatingj.lua:
--- confiança, lista permitida, confirmação explícita).
---@param index integer
---@param opts table|nil { confirm?, runner?, executable? }
---@return boolean ok, string evidência_ou_motivo
function M.execute_proposal(index, opts)
  opts = opts or {}
  local proposal = state.cj.proposals[index]
  if not proposal then
    return false, 'nenhuma proposta do agente neste índice'
  end
  if proposal.decision == 'rejeitada' then
    system_note('proposta rejeitada não executa; '
      .. 'peça um plano novo se mudou de ideia')
    return false, 'proposta rejeitada'
  end
  local ok, evidence = cj().execute_local(proposal, {
    root = project_root(),
    confirm = opts.confirm
      or (state.always_execute
        and function() return true end or nil),
    runner = opts.runner,
    executable = opts.executable,
    on_done = function(done_evidence)
      vim.schedule(function()
        state.cj.evidence = done_evidence
        push('system', done_evidence)
        M.refresh()
      end)
    end,
  })
  state.cj.evidence = evidence
  push('system', evidence, { error = not ok })
  M.refresh()
  return ok, evidence
end

---@return boolean ok
function M.cancel_agent_run()
  local project = cj().project_for(project_root())
  if not state.cj.run or not project then
    system_note('nenhum run do agente para cancelar')
    return false
  end
  local ok, err = cj().cancel_run(project.id, state.cj.run.id)
  if ok then
    state.cj.run.status = 'cancelado'
    system_note('run do agente cancelado no servidor; '
      .. 'nada mais será proposto por ele')
  else
    system_note(tostring(err))
  end
  M.refresh()
  return ok
end

--- Coloca a última evidência/plano local no campo do chat para
--- você revisar e enviar (Enter). Screenshot citado na
--- evidência (browser snapshot --screenshot) entra como chip
--- de imagem anexável, com os mesmos portões de anexo.
---@param opts table|nil { confirm_outside?, confirm_secret?,
---  confirm_untrusted? }
---@return boolean
function M.attach_evidence(opts)
  opts = opts or {}
  if not state.cj.evidence then
    notify('nenhuma evidência local ainda')
    return false
  end
  local shot = cj().screenshot_path(state.cj.evidence)
  if shot then
    local full = shot:sub(1, 1) == '/' and shot
      or (project_root() .. '/' .. shot)
    if vim.fn.filereadable(full) == 1 then
      local already = false
      for _, att in ipairs(state.attachments) do
        if att.path == full or att.rel == shot then
          already = true
        end
      end
      if not already then
        M.attach_path(full, {
          confirm_outside = opts.confirm_outside,
          confirm_secret = opts.confirm_secret,
          confirm_untrusted = opts.confirm_untrusted,
          quiet = true,
        })
      end
    end
  end
  capture_input()
  local current = vim.trim(table.concat(state.input, '\n'))
  local text = (current ~= '' and (current .. '\n\n') or '')
    .. state.cj.evidence
  state.input = vim.split(text, '\n', { plain = true })
  state.skip_capture = true
  M.focus_input()
  return true
end

--- Compatibilidade: abre o chat com o campo focado.
function M.chat_prompt()
  if M.needs_login() then
    require('grandoj.ui.layout').open_ai()
    M.login_prompt()
    return
  end
  M.focus_input()
end

refactor_prompt = function()
  require('grandoj.ui.layout').focus_editor()
  local buf = vim.api.nvim_get_current_buf()
  local selection = ai().capture_selection(buf)
  local cursor = vim.api.nvim_win_get_cursor(0)
  vim.ui.input({
    prompt = 'Refatorar como? (vazio = legibilidade, mesmo comportamento) ',
  }, function(instruction)
    if instruction == nil then return end
    M.run('refactor', {
      buf = buf, selection = selection, cursor = cursor,
      instruction = vim.trim(instruction) ~= '' and instruction or nil,
    })
  end)
end

function M.toggle()
  if ai().enabled() then
    ai().set_enabled(false)
    state.busy = false
    system_note('IA desligada nesta sessão')
  else
    local ok, err = ai().set_enabled(true)
    system_note(ok and 'IA ligada nesta sessão'
      or ('não ligou: ' .. tostring(err)))
    if ok and M.needs_login() then M.focus_login() end
  end
  M.refresh()
end

apply = function()
  local ok, message = ai().apply_preview()
  system_note(tostring(message))
  if ok and message:find('buffer novo', 1, true) then
    local buf = tonumber(message:match('(%d+)$'))
    if buf and vim.api.nvim_buf_is_valid(buf) then
      require('grandoj.ui.layout').focus_editor()
      vim.api.nvim_win_set_buf(0, buf)
    end
  end
  M.refresh()
end

---@param pos table getmousepos()
function M.click(pos)
  if not (state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and vim.api.nvim_win_is_valid(pos.winid)) then
    return
  end
  vim.api.nvim_set_current_win(pos.winid)
  local line = pos.line or vim.api.nvim_win_get_cursor(pos.winid)[1]
  local col = pos.column or 1
  local text = vim.api.nvim_buf_get_lines(
    state.buf, line - 1, line, false)[1] or ''
  local function hit(label)
    local s = text:find(label, 1, true)
    return s and col >= s and col < s + #label
  end
  local chip_hit = nil
  for _, span in ipairs(state.chip_spans) do
    if span.line == line and col >= span.s and col <= span.e then
      chip_hit = span
    end
  end
  local cj_hit = nil
  for _, button in ipairs(state.cj.clicks[line] or {}) do
    if col >= button.s and col < button.e then cj_hit = button end
  end
  local btn_hit = nil
  for _, button in ipairs(state.buttons[line] or {}) do
    if col >= button.s and col < button.e then btn_hit = button end
  end
  if btn_hit then
    local action = btn_hit.action
    if M.needs_login() and (action == 'history'
        or action == 'new_chat') then
      M.login_prompt()
      return
    end
    if action == 'history' then M.open_history()
    elseif action == 'new_chat' then
      M.new_conversation() M.focus_input()
    elseif action == 'close_panel' then
      require('grandoj.ui.layout').close_ai()
    elseif action == 'back_chat' then
      state.view = 'chat' M.refresh() M.focus_input()
    elseif action == 'open_conversation' then
      M.open_conversation(btn_hit.arg)
    elseif action == 'open_local_chat' then
      M.open_local_chat(btn_hit.arg)
    elseif action == 'toggle_tool' then
      state.tool_open[btn_hit.arg] =
        state.tool_open[btn_hit.arg] == false
      M.refresh()
    elseif action == 'approval_yes' then
      M.approval_decide('yes', btn_hit.arg)
    elseif action == 'approval_always' then
      M.approval_decide('always', btn_hit.arg)
    elseif action == 'approval_no' then
      M.approval_decide('no', btn_hit.arg)
    elseif action == 'approval_instruct' then
      M.approval_decide('instruct', btn_hit.arg)
    elseif action == 'slash' then
      M.run_slash(btn_hit.arg)
    elseif action == 'login' then
      M.login_prompt()
    end
  elseif cj_hit then
    if cj_hit.action == 'mode' then M.set_mode(cj_hit.arg)
    elseif cj_hit.action == 'routing_preference' then
      M.set_routing_preference(cj_hit.arg)
    elseif cj_hit.action == 'usage' then M.refresh_usage()
    elseif cj_hit.action == 'projects' then M.projects_prompt()
    elseif cj_hit.action == 'create_project' then
      M.create_project_prompt()
    elseif cj_hit.action == 'agent_plan' then M.agent_plan()
    elseif cj_hit.action == 'agent_cancel' then M.cancel_agent_run()
    elseif cj_hit.action == 'attach_evidence' then M.attach_evidence()
    elseif cj_hit.action == 'approve' then
      M.decide_proposal(cj_hit.arg, true)
    elseif cj_hit.action == 'reject' then
      M.decide_proposal(cj_hit.arg, false)
    elseif cj_hit.action == 'execute' then
      M.execute_proposal(cj_hit.arg)
    elseif cj_hit.action == 'execute_always' then
      state.always_execute = true
      M.execute_proposal(cj_hit.arg,
        { confirm = function() return true end })
    end
  elseif chip_hit then
    M.remove_attachment(chip_hit.index)
    M.focus_input()
  elseif state.picker_lines[line] then
    M.picker_choose(state.picker_lines[line])
  elseif text:match('%[Aceitar hunk (%d+)%]') and hit(
      text:match('%[Aceitar hunk %d+%]')) then
    local ok, message = ai().apply_preview_hunk(
      tonumber(text:match('%[Aceitar hunk (%d+)%]')))
    system_note(tostring(message))
    if ok and ai().current_preview() then
      push('system', table.concat(ai().preview_lines(), '\n'))
      M.refresh()
    end
  elseif text:match('%[Rejeitar hunk (%d+)%]') and hit(
      text:match('%[Rejeitar hunk %d+%]')) then
    local ok, message = ai().reject_preview_hunk(
      tonumber(text:match('%[Rejeitar hunk (%d+)%]')))
    system_note(tostring(message))
    if ok and ai().current_preview() then
      push('system', table.concat(ai().preview_lines(), '\n'))
      M.refresh()
    end
  elseif hit('[Aceitar tudo]') then
    apply()
  elseif hit('[Rejeitar tudo]') then
    system_note(ai().discard_preview() and 'preview descartado'
      or 'nenhum preview aguardando')
  elseif hit('[Entrar]') then
    M.login_prompt()
  elseif hit('[Ligar]') then
    M.toggle()
  elseif hit('[Perguntar antes de editar]')
      or hit('[Editar sem perguntar]') then
    state.always_edit = not state.always_edit
    system_note(state.always_edit
      and 'edições da IA serão aplicadas sem perguntar '
        .. 'nesta sessão'
      or 'a IA vai perguntar antes de editar')
    M.focus_input()
  elseif hit('[Contexto:') then
    M.cycle_context()
    M.focus_input()
  elseif hit('[/]') then
    capture_input()
    state.input = { '/' }
    state.skip_capture = true
    M.focus_input()
  elseif hit('[Anexar por caminho]') then
    M.attach_prompt()
  elseif hit('[Colar imagem]') then
    M.attach_clipboard()
    M.focus_input()
  elseif hit('[@ projeto]') then
    M.open_picker()
  elseif hit('[Anexar]') then
    M.attach_file_picker()
  elseif hit('[Enviar]') then
    M.send()
  elseif hit('[Cancelar]') then
    ai().cancel()
  elseif hit('[Nova conversa]') or hit('[Limpar]') then
    M.new_conversation()
    M.focus_input()
  elseif state.click_map[line] == 'context' then
    M.cycle_context()
  elseif state.click_map[line] == 'login' then
    M.login_prompt()
  elseif state.input_start and line >= state.input_start
      and line < state.footer_start then
    if M.needs_login() then
      M.login_prompt()
    else
      state.focus_input = true
      vim.cmd('startinsert!')
    end
  end
end

---@param buf integer
function M.attach(buf)
  state.buf = buf
  vim.bo[buf].modifiable = true
  local opts = { buffer = buf, silent = true, nowait = true }
  local function map(modes, key, fn, desc)
    vim.keymap.set(modes, key, fn,
      vim.tbl_extend('force', opts, { desc = desc }))
  end
  -- @ digitado no campo abre o seletor fuzzy do projeto
  local group = vim.api.nvim_create_augroup('grandoj_ai_attach',
    { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChangedI', 'TextChanged' }, {
    group = group, buffer = buf, callback = on_input_changed,
  })
  -- borda do compositor acende com o foco no chat
  vim.api.nvim_create_autocmd({ 'WinEnter', 'WinLeave' }, {
    group = group,
    callback = function()
      if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
        vim.schedule(function()
          M.refresh()
        end)
      end
    end,
  })
  vim.api.nvim_create_autocmd('VimResized', {
    group = group,
    callback = function()
      if state.buf and vim.api.nvim_buf_is_valid(state.buf)
          and #vim.fn.win_findbuf(state.buf) > 0 then
        vim.schedule(M.refresh)
      end
    end,
  })
  -- entrada do chat (Enter com seletor @ aberto anexa, não envia)
  map('i', '<CR>', function()
    if state.picker then M.picker_choose() else M.send() end
  end, 'GrandoJ IA: enviar mensagem / anexar do @')
  vim.keymap.set('i', '<Tab>', function()
    if state.picker then
      vim.schedule(M.picker_choose)
      return ''
    end
    return '<Tab>'
  end, vim.tbl_extend('force', opts,
    { expr = true, desc = 'GrandoJ IA: anexar do @' }))
  for _, key in ipairs({ '<Down>', '<C-n>' }) do
    vim.keymap.set('i', key, function()
      if state.picker then
        vim.schedule(function() M.picker_select(1) end)
        return ''
      end
      return key
    end, vim.tbl_extend('force', opts,
      { expr = true, desc = 'GrandoJ IA: próximo arquivo do @' }))
  end
  for _, key in ipairs({ '<Up>', '<C-p>' }) do
    vim.keymap.set('i', key, function()
      if state.picker then
        vim.schedule(function() M.picker_select(-1) end)
        return ''
      end
      return key
    end, vim.tbl_extend('force', opts,
      { expr = true, desc = 'GrandoJ IA: arquivo anterior do @' }))
  end
  vim.keymap.set('i', '<Esc>', function()
    if state.picker then
      vim.schedule(M.picker_close)
      return ''
    end
    return '<Esc>'
  end, vim.tbl_extend('force', opts,
    { expr = true, desc = 'GrandoJ IA: fechar seletor @' }))
  map('i', '<S-CR>', '<CR>', 'GrandoJ IA: quebrar linha')
  map('i', '<C-j>', '<CR>', 'GrandoJ IA: quebrar linha')
  map({ 'n', 'i' }, '<C-t>', M.cycle_context,
    'GrandoJ IA: trocar contexto anexado')
  map('n', '<CR>', function()
    local line = vim.api.nvim_win_get_cursor(0)[1]
    if state.input_start and line >= state.input_start then
      M.send()
    else
      M.focus_input()
    end
  end, 'GrandoJ IA: enviar / focar entrada')
  map('n', 'i', M.focus_input, 'GrandoJ IA: escrever mensagem')
  map('n', 'H', M.open_history,
    'GrandoJ IA: conversas anteriores')
  for key, choice in pairs({ ['1'] = 'yes', ['2'] = 'always',
      ['3'] = 'no' }) do
    map('n', key, function()
      for i = #state.messages, 1, -1 do
        local msg = state.messages[i]
        if msg.role == 'approval' and msg.pending then
          M.approval_decide(choice, i)
          return
        end
      end
      notify('nenhuma aprovação aguardando')
    end, 'GrandoJ IA: decidir aprovação (' .. key .. ')')
  end
  map('n', 'N', function()
    M.new_conversation() M.focus_input()
  end, 'GrandoJ IA: nova conversa')
  map('n', '@', M.open_picker,
    'GrandoJ IA: anexar arquivo do projeto (@)')
  map('n', 'A', function() M.attach_file_picker() end,
    'GrandoJ IA: anexar pelo seletor de arquivos')
  map('n', 'P', function()
    M.attach_clipboard()
    M.focus_input()
  end, 'GrandoJ IA: colar imagem da área de transferência')
  map('n', 'X', function()
    if not M.remove_attachment(#state.attachments) then
      notify('nenhum anexo para remover')
    end
  end, 'GrandoJ IA: remover último anexo')
  map('n', 'e', function() M.run('explain') end,
    'GrandoJ IA: explicar seleção ou erro')
  map('n', 'E', function() M.run('explain_error') end,
    'GrandoJ IA: explicar erro atual')
  map('n', 't', function() M.run('test') end, 'GrandoJ IA: gerar teste')
  map('n', 'r', refactor_prompt, 'GrandoJ IA: refatorar seleção com preview')
  map('n', 'c', function() M.run('complete') end,
    'GrandoJ IA: completar sob demanda')
  map('n', 'a', apply, 'GrandoJ IA: aplicar preview')
  map('n', 'd', function()
    system_note(ai().discard_preview() and 'preview descartado'
      or 'nenhum preview aguardando')
  end, 'GrandoJ IA: descartar preview')
  map('n', 'x', function()
    if not ai().cancel() then
      notify('nenhum pedido de IA em andamento')
    end
  end, 'GrandoJ IA: cancelar pedido')
  map('n', 'm', M.cycle_mode,
    'GrandoJ IA: modo do assistente (Padrão/Edu/Arquiteto)')
  map('n', 'M', M.cycle_routing_preference,
    'GrandoJ IA: preferência de roteamento '
      .. '(Auto/Rápido/Qualidade/Privado)')
  map('n', 'u', M.refresh_usage, 'GrandoJ IA: uso/cota da conta')
  map('n', 'g', function() M.agent_plan() end,
    'GrandoJ IA: pedir plano ao agente CreatingJ')
  map('n', 'l', M.toggle, 'GrandoJ IA: ligar/desligar nesta sessão')
  map('n', 'L', M.login_prompt, 'GrandoJ IA: login CreatingJ')
  map('n', 'O', M.logout, 'GrandoJ IA: logout CreatingJ')
  map('n', 'R', function() M.refresh() end, 'GrandoJ IA: atualizar')
  map('n', 'q', function()
    require('grandoj.ui.layout').close_ai()
  end, 'GrandoJ IA: fechar chat lateral')
  map('n', '<', function()
    require('grandoj.ui.layout').resize_ai(-4)
    M.refresh()
  end, 'GrandoJ IA: estreitar chat lateral')
  map('n', '>', function()
    require('grandoj.ui.layout').resize_ai(4)
    M.refresh()
  end, 'GrandoJ IA: alargar chat lateral')
  M.refresh()
end

function M.state()
  local attachments = {}
  for _, att in ipairs(state.attachments) do
    attachments[#attachments + 1] = {
      rel = att.rel, kind = att.kind, bytes = att.bytes,
      size = att.size, truncated = att.truncated or false,
      secret = att.secret or false, outside = att.outside or false,
      path = att.path, meta = att.meta, doc_type = att.doc_type,
      mime = att.mime, width = att.width, height = att.height,
      label = attach_mod().chip_label(att),
    }
  end
  local layout_state = require('grandoj.ui.layout').state()
  return {
    buf = state.buf, messages = state.messages,
    open = layout_state.ai_open, overlay = layout_state.ai_overlay,
    width = layout_state.ai_width, win = layout_state.ai_win,
    history = state.history, busy = state.busy,
    input = state.input, context = state.context,
    input_start = state.input_start,
    footer_start = state.footer_start,
    chip_spans = state.chip_spans,
    attachments = attachments,
    creatingj = {
      mode = cj().mode(),
      routing_preference = cj().routing_preference(),
      usage_line = state.cj.usage_line,
      usage_error = state.cj.usage_error,
      project = cj().project_for(project_root()),
      run = state.cj.run,
      proposals = state.cj.proposals,
      evidence = state.cj.evidence,
    },
    view = state.view, always_edit = state.always_edit,
    login_error = state.login_error,
    login_line = state.login_line,
    conversations = state.conversations,
    local_chats = state.local_chats,
    conversation_title = state.conversation_title,
    picker = state.picker and {
      query = state.picker.query, items = state.picker.items,
      selected = state.picker.selected,
    } or nil,
    -- compatibilidade com quem lia as linhas do transcript
    lines = state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and vim.api.nvim_buf_get_lines(state.buf, 0, -1, false) or {},
  }
end

function M.teardown()
  state.buf = nil
  state.messages = {}
  state.history = {}
  state.busy = false
  state.input = { '' }
  state.context = 'none'
  state.focus_input = false
  state.cj = { usage_line = nil, usage_error = nil, run = nil,
    proposals = {}, evidence = nil, clicks = {} }
  M.clear_attachments()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_ai_attach')
end

return M
