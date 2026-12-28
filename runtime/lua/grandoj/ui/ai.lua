--- Chatzinho de IA (tool window inferior): conversa com histórico,
--- campo de entrada dedicado embaixo, streaming na bolha da IA,
--- contexto anexado visível e preview antes de aplicar código.
--- Ligada apontando CreatingJ; sem login nenhuma chamada acontece.
local M = {}

local state = {
  buf = nil, messages = {}, history = {}, busy = false,
  input = { '' }, context = 'none', input_start = nil,
  footer_start = nil, click_map = {}, focus_input = false,
  skip_capture = false,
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
  else
    lines[#lines + 1] = ('IA · %s%s · %s%s'):format(
      st.provider == 'creatingj' and 'CreatingJ ' or '',
      st.host or '?', st.model or 'modelo padrão',
      st.logged_in and (' · ' .. tostring(st.email)) or '')
  end
  return lines
end

function M.refresh()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then return end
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
  for _, line in ipairs(header_lines()) do add(line, 'GrandoJMuted') end
  add(string.rep('─', 60), 'GrandoJMuted')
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
  add(string.rep('─', 60), 'GrandoJMuted')
  state.input_start = #lines + 1
  for i, line in ipairs(state.input) do
    add((i == 1 and '› ' or '  ') .. line)
  end
  state.footer_start = #lines + 1
  local foot = add('[Enviar] Enter envia · Ctrl+J quebra linha'
    .. ' · Ctrl+T contexto · N nova conversa', 'GrandoJMuted')
  state.click_map[foot] = 'send'
  add('e explicar · t teste · r refatorar · c completar'
    .. ' · a aplicar · d descartar · x cancelar · O logout · q fechar',
    'GrandoJMuted')
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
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
      pcall(vim.api.nvim_win_set_cursor, win,
        { last, #lines[last] })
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

function M.focus_input()
  local win = require('grandoj.ui.layout').open_bottom('ia')
  if win and vim.api.nvim_win_is_valid(win) and vim.o.lines >= 30 then
    local want = math.min(18, math.floor(vim.o.lines * 0.45))
    if vim.api.nvim_win_get_height(win) < want then
      pcall(vim.api.nvim_win_set_height, win, want)
    end
  end
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_set_current_win(win)
  end
  state.focus_input = true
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
  require('grandoj.ui.layout').open_bottom('ia')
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
  local call_opts = {
    buf = editor_buf, selection = opts.selection, cursor = opts.cursor,
    callbacks = callbacks, instruction = opts.instruction,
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
    push('user', user_text, { context = context })
    push('system', tostring(err))
    M.refresh()
    return false
  end
  push('user', user_text, { context = context })
  assistant = push('assistant', '', { streaming = true })
  state.busy = true
  M.refresh()
  return true
end

--- Envia o campo de entrada como mensagem do chat.
function M.send()
  capture_input()
  local message = vim.trim(table.concat(state.input, '\n'))
  if message == '' then
    notify('escreva uma mensagem para enviar à IA')
    return false
  end
  if M.needs_login() then
    M.login_prompt()
    return false
  end
  state.input = { '' }
  state.skip_capture = true
  state.focus_input = true
  local ok = M.run('chat', { message = message, context = state.context })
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

---@return integer|nil win, boolean login_pedido
function M.open()
  local win = require('grandoj.ui.layout').open_bottom('ia')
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
  system_note(ai().logout() and 'logout feito; sessão apagada'
    or 'nenhuma sessão para sair')
end

--- Compatibilidade: abre o chat com o campo focado.
function M.chat_prompt()
  if M.needs_login() then
    require('grandoj.ui.layout').open_bottom('ia')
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
  if hit('[Enviar]') then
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
  -- entrada do chat
  map('i', '<CR>', M.send, 'GrandoJ IA: enviar mensagem')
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
    require('grandoj.ui.layout').close_bottom()
  end, 'GrandoJ IA: fechar painel')
  M.refresh()
end

function M.state()
  return {
    buf = state.buf, messages = state.messages,
    history = state.history, busy = state.busy,
    input = state.input, context = state.context,
    input_start = state.input_start,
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
end

return M
