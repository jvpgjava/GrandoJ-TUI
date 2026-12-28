--- Painel de IA (tool window inferior): transcript com streaming,
--- ações explícitas e preview antes de aplicar. Ligada apontando
--- CreatingJ; sem login nenhuma chamada de IA acontece.
local M = {}

local state = { buf = nil, lines = {}, history = {}, busy = false }

local function ai()
  return require('grandoj.ai')
end

local function header_lines()
  local st = ai().status()
  local lines = {}
  if st.lite then
    lines[#lines + 1] = 'IA opcional — indisponível no modo Lite'
    lines[#lines + 1] = 'O Lite não carrega IA: edição, busca e explorador seguem leves.'
  elseif not st.enabled then
    lines[#lines + 1] = 'IA — desligada nesta sessão'
    lines[#lines + 1] = 'Nada é enviado ao digitar ou abrir projeto. Aperte l para religar.'
  elseif st.provider == 'creatingj' and not st.logged_in then
    lines[#lines + 1] = 'IA CreatingJ — faça login para usar'
    lines[#lines + 1] = 'Conta criada pelo dono da instância (sem auto-registro).'
    lines[#lines + 1] = 'Ao entrar na IA o login é pedido direto;'
      .. ' L tenta de novo · l desligar · q fechar'
    lines[#lines + 1] = 'Sem login nenhuma chamada de IA acontece.'
  else
    lines[#lines + 1] = ('IA — ligada · %s%s · %s%s'):format(
      st.provider == 'creatingj' and 'CreatingJ ' or '',
      st.host or '?', st.model or 'modelo padrão',
      state.busy and ' · respondendo… (x cancela)' or '')
    if st.logged_in then
      lines[#lines + 1] = 'logado como ' .. tostring(st.email)
    end
    lines[#lines + 1] = 'i chat (contexto escolhido) · e explicar seleção/erro'
      .. ' · t gerar teste · r refatorar (preview) · c completar'
    lines[#lines + 1] = 'a aplicar preview · d descartar · x cancelar'
      .. ' · O logout · l desligar · q fechar'
  end
  lines[#lines + 1] = string.rep('─', 60)
  return lines
end

function M.refresh()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local lines = header_lines()
  vim.list_extend(lines, state.lines)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[buf].modifiable = false
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true
    pcall(vim.api.nvim_win_set_cursor, win, { #lines, 0 })
  end
  require('grandoj.ui.layout').update_winbar()
end

local function append(text)
  for i, line in ipairs(vim.split(text, '\n', { plain = true })) do
    if i == 1 and #state.lines > 0 then
      state.lines[#state.lines] = state.lines[#state.lines] .. line
    else
      state.lines[#state.lines + 1] = line
    end
  end
  M.refresh()
end

local function append_block(text)
  if #state.lines > 0 and state.lines[#state.lines] ~= '' then
    state.lines[#state.lines + 1] = ''
  end
  for _, line in ipairs(vim.split(text, '\n', { plain = true })) do
    state.lines[#state.lines + 1] = line
  end
  M.refresh()
end

local function notify(msg, level)
  require('grandoj.ui.layout').notify(msg, level)
end

--- Executa uma ação de IA mostrando streaming no painel.
---@param kind string explain|explain_error|test|refactor|complete|chat
---@param opts table|nil { buf, selection, cursor, message, context }
---@return boolean iniciou
function M.run(kind, opts)
  opts = opts or {}
  local editor_buf = opts.buf
  if not editor_buf then
    require('grandoj.ui.layout').focus_editor()
    editor_buf = vim.api.nvim_get_current_buf()
    opts.selection = opts.selection or ai().capture_selection(editor_buf)
    opts.cursor = opts.cursor or vim.api.nvim_win_get_cursor(0)
  end
  require('grandoj.ui.layout').open_bottom('ia')
  local titles = {
    explain = 'Explicar', explain_error = 'Explicar erro',
    test = 'Gerar teste', refactor = 'Refatorar (preview)',
    complete = 'Completar sob demanda', chat = 'Chat',
  }
  local callbacks = {
    on_delta = function(delta)
      vim.schedule(function() append(delta) end)
    end,
    on_done = function(result)
      vim.schedule(function()
        state.busy = false
        if kind == 'chat' then
          state.history[#state.history + 1] =
            { role = 'user', content = opts.message }
          state.history[#state.history + 1] =
            { role = 'assistant', content = result.text }
          while #state.history > 20 do
            table.remove(state.history, 1)
          end
        end
        append_block('[' .. ai().usage_line(result.usage) .. ']')
        if ai().current_preview() then
          append_block(table.concat(ai().preview_lines(), '\n'))
        end
        M.refresh()
      end)
    end,
    on_error = function(message, err_kind)
      vim.schedule(function()
        state.busy = false
        append_block(('[%s] %s'):format(
          err_kind == 'cancelled' and 'cancelado' or 'erro', message))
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
    call_opts.context = opts.context or 'none'
    call_opts.history = state.history
    handle, err = ai().chat(opts.message, call_opts)
  else
    handle, err = nil, 'ação de IA desconhecida: ' .. tostring(kind)
  end
  if not handle then
    append_block('[' .. (titles[kind] or kind) .. '] ' .. tostring(err))
    M.refresh()
    return false
  end
  state.busy = true
  append_block(('— %s —'):format(titles[kind] or kind))
  if kind == 'chat' then
    append_block('Você: ' .. opts.message
      .. (opts.context and opts.context ~= 'none'
        and ('  [contexto: ' .. opts.context .. ']') or ''))
  end
  state.lines[#state.lines + 1] = ''
  M.refresh()
  return true
end

--- Sem sessão CreatingJ válida o uso da IA exige login direto.
---@return boolean
function M.needs_login()
  local st = ai().status()
  return st.enabled and not st.lite and st.provider == 'creatingj'
    and not st.logged_in
end

--- Entrada na IA (botão da faixa, aba do painel, Alt+7, paleta,
--- :GrandoJAI): abre o painel e, sem sessão válida, pede email e
--- senha na hora. Logado, abre o painel normal. Cancelar o login
--- volta ao painel sem nenhuma chamada de IA.
---@return integer|nil win, boolean login_pedido
function M.open()
  local win = require('grandoj.ui.layout').open_bottom('ia')
  if M.needs_login() then
    M.login_prompt()
    return win, true
  end
  return win, false
end

local function login_cancelled()
  append_block('[login cancelado; sem login nenhuma chamada de IA acontece]')
  M.refresh()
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
    append_block('[' .. message .. ']')
    if ok then
      local cok, cerr = ai().set_enabled(true)
      if not cok then append_block('[' .. tostring(cerr) .. ']') end
    end
    M.refresh()
  end)
end

function M.logout()
  append_block(ai().logout() and '[logout feito; sessão apagada]'
    or '[nenhuma sessão para sair]')
  M.refresh()
end

function M.chat_prompt()
  vim.ui.input({ prompt = 'Perguntar à IA: ' }, function(message)
    if not message or vim.trim(message) == '' then
      return
    end
    local choice = vim.fn.confirm(
      'Qual contexto enviar junto com a pergunta?',
      '&Sem contexto\n&Seleção\n&Arquivo atual\n&Erro atual', 1)
    local contexts = { 'none', 'selection', 'file', 'error' }
    if choice < 1 then
      return
    end
    M.run('chat', { message = message, context = contexts[choice] })
  end)
end

local function refactor_prompt()
  require('grandoj.ui.layout').focus_editor()
  local buf = vim.api.nvim_get_current_buf()
  local selection = ai().capture_selection(buf)
  local cursor = vim.api.nvim_win_get_cursor(0)
  vim.ui.input({
    prompt = 'Refatorar como? (vazio = legibilidade, mesmo comportamento) ',
  }, function(instruction)
    if instruction == nil then
      return
    end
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
    append_block('[IA desligada nesta sessão]')
  else
    local ok, err = ai().set_enabled(true)
    append_block(ok and '[IA ligada nesta sessão]'
      or ('[não ligou] ' .. tostring(err)))
    M.refresh()
    if ok and M.needs_login() then
      M.login_prompt()
    end
    return
  end
  M.refresh()
end

local function apply()
  local ok, message = ai().apply_preview()
  append_block('[' .. tostring(message) .. ']')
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
  if state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and vim.api.nvim_win_is_valid(pos.winid) then
    vim.api.nvim_set_current_win(pos.winid)
  end
end

---@param buf integer
function M.attach(buf)
  state.buf = buf
  local opts = { buffer = buf, silent = true, nowait = true }
  local function map(key, fn, desc)
    vim.keymap.set('n', key, fn,
      vim.tbl_extend('force', opts, { desc = desc }))
  end
  map('i', M.chat_prompt, 'GrandoJ IA: chat com contexto escolhido')
  map('e', function() M.run('explain') end,
    'GrandoJ IA: explicar seleção ou erro')
  map('E', function() M.run('explain_error') end,
    'GrandoJ IA: explicar erro atual')
  map('t', function() M.run('test') end, 'GrandoJ IA: gerar teste')
  map('r', refactor_prompt, 'GrandoJ IA: refatorar seleção com preview')
  map('c', function() M.run('complete') end,
    'GrandoJ IA: completar sob demanda')
  map('a', apply, 'GrandoJ IA: aplicar preview')
  map('d', function()
    append_block(ai().discard_preview() and '[preview descartado]'
      or '[nenhum preview aguardando]')
    M.refresh()
  end, 'GrandoJ IA: descartar preview')
  map('x', function()
    if not ai().cancel() then
      notify('nenhum pedido de IA em andamento')
    end
  end, 'GrandoJ IA: cancelar pedido')
  map('l', M.toggle, 'GrandoJ IA: ligar/desligar nesta sessão')
  map('L', M.login_prompt, 'GrandoJ IA: login CreatingJ')
  map('O', M.logout, 'GrandoJ IA: logout CreatingJ')
  map('R', function() M.refresh() end, 'GrandoJ IA: atualizar')
  map('q', function()
    require('grandoj.ui.layout').close_bottom()
  end, 'GrandoJ IA: fechar painel')
  M.refresh()
end

function M.state()
  return {
    buf = state.buf, lines = state.lines,
    history = state.history, busy = state.busy,
  }
end

function M.teardown()
  state.buf = nil
  state.lines = {}
  state.history = {}
  state.busy = false
end

return M
