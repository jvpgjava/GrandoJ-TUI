--- Chatzinho de IA lateral direito (abre/fecha no clique,
--- Alt+7 ou comando; largura ajustável e persistida; em tela
--- estreita vira sobreposição): conversa com histórico, campo
--- de entrada dedicado embaixo, streaming na bolha da IA,
--- contexto e anexos (@ escolhe arquivo do projeto; caminho
--- digitado aceita qualquer lugar com confirmação; documento é
--- extraído localmente; imagem vai ao modelo de visão) e
--- preview antes de aplicar código. Ligada apontando
--- CreatingJ; sem login nenhuma chamada acontece.
local M = {}

local state = {
  buf = nil, messages = {}, history = {}, busy = false,
  input = { '' }, context = 'none', input_start = nil,
  footer_start = nil, click_map = {}, focus_input = false,
  skip_capture = false, attachments = {}, picker = nil,
  chip_spans = {}, picker_lines = {}, rendering = false,
  cursor_to_end = false,
}
local ns = vim.api.nvim_create_namespace('grandoj-ai-chat')
local contexts = { 'none', 'selection', 'file', 'error' }
local context_labels = {
  none = 'sem contexto', selection = 'seleção',
  file = 'arquivo atual', error = 'erro atual',
}

local function ai()
  return require('grandoj.ai')
end

local function notify(msg, level)
  require('grandoj.ui.layout').notify(msg, level)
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
      input[i] = line:gsub('^› ?', '')
    else
      input[i] = line:gsub('^  ', '')
    end
  end
  state.input = input
end

local function header_lines()
  local st = ai().status()
  local lines = {}
  if st.lite then
    lines[#lines + 1] = 'IA — indisponível no modo Lite'
    lines[#lines + 1] = 'O Lite não carrega IA: edição, busca e explorador seguem leves.'
  elseif not st.enabled then
    lines[#lines + 1] = 'IA — desligada nesta sessão'
    lines[#lines + 1] = 'Nada é enviado ao digitar. Aperte l para religar.'
  elseif st.provider == 'creatingj' and not st.logged_in then
    lines[#lines + 1] = 'IA CreatingJ — faça login para conversar'
    lines[#lines + 1] = 'Conta criada pelo dono da instância (sem auto-registro).'
    lines[#lines + 1] = 'Sem login nenhuma chamada de IA acontece.'
    lines[#lines + 1] = 'Anexos: @ do projeto ou caminho de '
      .. 'qualquer lugar (confirma fora do projeto): texto, '
      .. 'documento (PDF/Office/…) e imagem png/jpeg/webp/gif.'
  else
    lines[#lines + 1] = ('IA · %s%s · %s%s'):format(
      st.provider == 'creatingj' and 'CreatingJ ' or '',
      st.host or '?', st.model or 'modelo padrão',
      st.logged_in and (' · ' .. tostring(st.email)) or '')
    if st.provider == 'creatingj' then
      lines[#lines + 1] = 'Anexos: @ do projeto ou caminho de '
        .. 'qualquer lugar: texto/documento extraído localmente '
        .. 'e imagem png/jpeg/webp/gif (máx. 4, 5 MiB; bmp não).'
    else
      lines[#lines + 1] = 'Anexos: @ do projeto ou caminho de '
        .. 'qualquer lugar: texto/documento extraído localmente '
        .. 'e imagem inclusive bmp (exige modelo com visão).'
    end
  end
  return lines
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
      saved_cursor = { cur[1] - state.input_start, cur[2] }
    end
  end
  state.cursor_to_end = false
  if state.skip_capture then
    state.skip_capture = false
  else
    capture_input()
  end
  local lines, marks = {}, {}
  local function add(line, hl)
    lines[#lines + 1] = line
    if hl then marks[#marks + 1] = { #lines, hl } end
    return #lines
  end
  local chat_width = 60
  local chat_wins = vim.fn.win_findbuf(buf)
  if chat_wins[1] and vim.api.nvim_win_is_valid(chat_wins[1]) then
    chat_width = math.max(28,
      vim.api.nvim_win_get_width(chat_wins[1]) - 2)
  end
  for _, line in ipairs(header_lines()) do add(line, 'GrandoJMuted') end
  add(string.rep('─', chat_width), 'GrandoJMuted')
  if #state.messages == 0 then
    add('Conversa vazia. Escreva embaixo e aperte Enter para enviar.',
      'GrandoJMuted')
    add('Ações: e explicar · t gerar teste · r refatorar · c completar',
      'GrandoJMuted')
  end
  for _, msg in ipairs(state.messages) do
    add('')
    if msg.role == 'user' then
      add('Você', 'GrandoJAccent')
    elseif msg.role == 'assistant' then
      add(msg.streaming and 'IA · respondendo…' or 'IA', 'GrandoJAccent')
    else
      add('Sistema', 'GrandoJMuted')
    end
    if msg.context and msg.context ~= 'none' then
      add('  [contexto anexado: ' .. (context_labels[msg.context]
        or msg.context) .. ']', 'GrandoJMuted')
    end
    if msg.attachments and #msg.attachments > 0 then
      add('  [anexos: ' .. table.concat(msg.attachments, '; ') .. ']',
        'GrandoJMuted')
    end
    local text = msg.text ~= '' and msg.text
      or (msg.streaming and 'pensando…' or '')
    for _, line in ipairs(vim.split(text, '\n', { plain = true })) do
      add('  ' .. line)
    end
    if msg.usage then add('  [' .. msg.usage .. ']', 'GrandoJMuted') end
  end
  add('')
  state.click_map = {}
  local ctx_line = add(('Contexto: [%s]  [Nova conversa]  [Limpar]%s')
    :format(context_labels[state.context],
      state.busy and '  [Cancelar]' or ''), 'GrandoJMuted')
  state.click_map[ctx_line] = 'context'
  -- chips de anexo: visíveis antes de enviar, × remove (clique)
  state.chip_spans = {}
  if #state.attachments > 0 then
    local width = 80
    local wins = vim.fn.win_findbuf(buf)
    if wins[1] and vim.api.nvim_win_is_valid(wins[1]) then
      width = math.max(40, vim.api.nvim_win_get_width(wins[1]) - 2)
    end
    local line_text, spans = 'Anexos: ', {}
    local function flush_chips()
      local lnum = add(line_text, 'GrandoJAccent')
      for _, span in ipairs(spans) do
        span.line = lnum
        state.chip_spans[#state.chip_spans + 1] = span
      end
      line_text, spans = '        ', {}
    end
    for index, att in ipairs(state.attachments) do
      local chip = '[' .. attach_mod().chip_label(att) .. ' ×]'
      if vim.fn.strdisplaywidth(line_text .. chip) > width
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
      }
    end
    flush_chips()
  end
  -- seletor @ aberto: resultados fuzzy acima do campo
  state.picker_lines = {}
  if state.picker then
    local picker = state.picker
    add(('@ anexar arquivo do projeto: "%s"  '
      .. '(↑↓ escolhe · Enter/Tab anexa · Esc fecha · clique anexa)')
      :format(picker.query), 'GrandoJAccent')
    if #picker.items == 0 then
      add('  nenhum arquivo do projeto casa com "' .. picker.query
        .. '" (respeita .gitignore)', 'GrandoJMuted')
    else
      local first = math.max(1, math.min(picker.selected - 3,
        #picker.items - 7))
      for i = first, math.min(#picker.items, first + 7) do
        local rel = picker.items[i]
        local tag = attach_mod().path_tag(rel)
        local lnum = add(('  %s %s%s'):format(
          i == picker.selected and '>' or ' ', rel,
          tag and ('  [' .. tag .. ']') or ''),
          i == picker.selected and 'GrandoJAccent' or nil)
        state.picker_lines[lnum] = i
      end
      add(('  %d arquivo(s) · respeita .gitignore · fora do '
        .. 'projeto pelo [Anexar por caminho], com confirmação · '
        .. 'segredo pede confirmação forte')
        :format(#picker.items), 'GrandoJMuted')
    end
  end
  add(string.rep('─', chat_width), 'GrandoJMuted')
  state.input_start = #lines + 1
  for i, line in ipairs(state.input) do
    add((i == 1 and '› ' or '  ') .. line)
  end
  state.footer_start = #lines + 1
  local foot = add('[Enviar] [Anexar @] [Anexar por caminho] '
    .. 'Enter envia · @ escolhe arquivo · Ctrl+J quebra linha',
    'GrandoJMuted')
  state.click_map[foot] = 'send'
  add('Ctrl+T contexto · N nova conversa · X remove último anexo'
    .. ' · e explicar · t teste · r refatorar · c completar',
    'GrandoJMuted')
  add('a aplicar · d descartar · x cancelar · O logout · q fechar',
    'GrandoJMuted')
  vim.bo[buf].modifiable = true
  state.rendering = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  state.rendering = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    pcall(vim.api.nvim_buf_set_extmark, buf, ns, mark[1] - 1, 0, {
      end_row = mark[1] - 1, end_col = #lines[mark[1]],
      hl_group = mark[2],
    })
  end
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true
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

local function system_note(text)
  push('system', text)
  M.refresh()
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
  -- início do campo (após o prefixo › ) ou após espaço
  local prefix = cur[1] == state.input_start and 5 or 3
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
    local prefix_len = field_line == 1 and 4 or 2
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

function M.focus_input()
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
          push('system', table.concat(ai().preview_lines(), '\n')
            .. '\na aplica · d descarta')
        end
        M.refresh()
      end)
    end,
    on_error = function(message, err_kind)
      vim.schedule(function()
        state.busy = false
        if assistant then
          assistant.streaming = false
          assistant.text = assistant.text
            .. (assistant.text ~= '' and '\n' or '')
            .. '[' .. (err_kind == 'cancelled' and 'cancelado' or 'erro')
            .. '] ' .. message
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
    buf = editor_buf, selection = opts.selection, cursor = opts.cursor,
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
    push('system', tostring(err))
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

--- Envia o campo de entrada como mensagem do chat.
function M.send()
  if state.picker then
    return M.picker_choose()
  end
  capture_input()
  local message = vim.trim(table.concat(state.input, '\n'))
  if message == '' and #state.attachments == 0 then
    notify('escreva uma mensagem ou anexe um arquivo com @')
    return false
  end
  if message == '' then
    message = 'Veja o(s) arquivo(s) anexado(s).'
  end
  if M.needs_login() then
    -- sem login nenhuma chamada; chips e texto ficam esperando
    M.login_prompt()
    return false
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
  state.messages = {}
  state.history = {}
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
    M.login_prompt()
    return win, true
  end
  if ai().status().enabled and not ai().status().lite then
    M.focus_input()
  end
  return win, false
end

local function login_cancelled()
  system_note('login cancelado; sem login nenhuma chamada de IA acontece')
end

--- Login CreatingJ: email visível, senha mascarada e nunca salva.
function M.login_prompt()
  vim.ui.input({ prompt = 'Email CreatingJ: ' }, function(email)
    if not email or vim.trim(email) == '' then
      login_cancelled()
      return
    end
    local password = vim.fn.inputsecret('Senha CreatingJ: ')
    if not password or password == '' then
      login_cancelled()
      return
    end
    local ok, message = ai().login(email, password)
    password = nil
    system_note(message)
    if ok then
      local cok, cerr = ai().set_enabled(true)
      if not cok then system_note(tostring(cerr)) end
      M.focus_input()
    end
    M.refresh()
  end)
end

function M.logout()
  M.clear_attachments()
  system_note(ai().logout() and 'logout feito; sessão apagada'
    or 'nenhuma sessão para sair')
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

local function refactor_prompt()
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
    if ok and M.needs_login() then M.login_prompt() end
  end
  M.refresh()
end

local function apply()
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
  if chip_hit then
    M.remove_attachment(chip_hit.index)
    M.focus_input()
  elseif state.picker_lines[line] then
    M.picker_choose(state.picker_lines[line])
  elseif hit('[Anexar @]') then
    M.open_picker()
  elseif hit('[Anexar por caminho]') then
    M.attach_prompt()
  elseif hit('[Enviar]') then
    M.send()
  elseif hit('[Cancelar]') then
    ai().cancel()
  elseif hit('[Nova conversa]') or hit('[Limpar]') then
    M.new_conversation()
    M.focus_input()
  elseif state.click_map[line] == 'context' then
    M.cycle_context()
  elseif state.input_start and line >= state.input_start
      and line < state.footer_start then
    state.focus_input = true
    vim.cmd('startinsert!')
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
  map('n', 'N', function()
    M.new_conversation() M.focus_input()
  end, 'GrandoJ IA: nova conversa')
  map('n', '@', M.open_picker,
    'GrandoJ IA: anexar arquivo do projeto (@)')
  map('n', 'A', M.attach_prompt,
    'GrandoJ IA: anexar arquivo/print por caminho')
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
    attachments = attachments,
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
  M.clear_attachments()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_ai_attach')
end

return M
