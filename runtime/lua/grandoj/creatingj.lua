--- Cliente CreatingJ além do chat: modo do assistente, cota,
--- projeto associado ao workspace e agente (plano + propostas).
---
--- Honestidade do contrato: o backend conversa, planeja e
--- enfileira — ele NÃO executa browser, e2e, desktop nem
--- performance (isso é a CLI local `creatingj`, nesta máquina), e proposta WRITE_FILE vem sem conteúdo. Quem
--- executa é esta máquina, e só depois de confirmação explícita
--- sua, em workspace confiável, com comando em lista permitida.
--- Nada aqui finge execução no servidor: toda evidência gerada
--- é rotulada como local.
local M = {}

M.modes = {
  { id = 'DEFAULT', label = 'Padrão' },
  { id = 'EDU', label = 'Edu' },
  { id = 'ARCHITECT', label = 'Arquiteto' },
}

-- Preferência de roteamento do harness: quem escolhe provedor
-- e modelo é o servidor (chaves só no ambiente dele); aqui vai
-- só o campo routingPreference no envio da mensagem.
M.routing_preferences = {
  { id = 'AUTO', label = 'Auto' },
  { id = 'FAST', label = 'Rápido' },
  { id = 'QUALITY', label = 'Qualidade' },
  { id = 'PRIVATE', label = 'Privado' },
}

local function ai()
  return require('grandoj.ai')
end

local function display(text)
  return require('grandoj.security').display(tostring(text or ''))
end

-- Estado privado persistido ---------------------------------------------
-- Modo do assistente e projeto associado por workspace ficam em
-- arquivo 0600 no state (nunca no projeto, nunca no repositório).

local function state_path()
  return vim.fn.stdpath('state') .. '/grandoj-creatingj-state.json'
end

local function read_state()
  local cfg = ai().config()
  local f = io.open(state_path(), 'r')
  if not f then
    return { base_url = cfg.base_url, assistant_mode = 'DEFAULT',
      projects = {} }
  end
  local content = f:read('*a') or ''
  f:close()
  if #content > 65536 then
    return { base_url = cfg.base_url, assistant_mode = 'DEFAULT',
      projects = {} }
  end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= 'table' or data.base_url ~= cfg.base_url then
    -- outra instância: associação/modo da antiga não vazam para cá
    return { base_url = cfg.base_url, assistant_mode = 'DEFAULT',
      projects = {} }
  end
  data.projects = type(data.projects) == 'table' and data.projects or {}
  return data
end

local function write_state(state)
  return require('grandoj.security').write_private(
    state_path(), vim.json.encode(state))
end

---@param id string
---@return boolean
function M.valid_mode(id)
  for _, mode in ipairs(M.modes) do
    if mode.id == id then return true end
  end
  return false
end

---@param id string
---@return string rótulo em português
function M.mode_label(id)
  for _, mode in ipairs(M.modes) do
    if mode.id == id then return mode.label end
  end
  return 'Padrão'
end

---@return string DEFAULT|EDU|ARCHITECT (persistido)
function M.mode()
  local mode = read_state().assistant_mode
  return M.valid_mode(mode) and mode or 'DEFAULT'
end

---@param id string
---@return boolean ok, string|nil err
function M.set_mode(id)
  if not M.valid_mode(id) then
    return false, 'modo desconhecido: ' .. tostring(id)
      .. ' (use Padrão, Edu ou Arquiteto)'
  end
  local state = read_state()
  state.assistant_mode = id
  if not write_state(state) then
    return false, 'não consegui gravar o modo do assistente'
  end
  return true, nil
end

---@return string próximo modo (Padrão → Edu → Arquiteto → Padrão)
function M.cycle_mode()
  local current = M.mode()
  for i, mode in ipairs(M.modes) do
    if mode.id == current then
      local next_mode = M.modes[i % #M.modes + 1].id
      M.set_mode(next_mode)
      return next_mode
    end
  end
  M.set_mode('DEFAULT')
  return 'DEFAULT'
end

---@param id string
---@return boolean
function M.valid_routing_preference(id)
  for _, pref in ipairs(M.routing_preferences) do
    if pref.id == id then return true end
  end
  return false
end

---@param id string
---@return string rótulo em português
function M.routing_preference_label(id)
  for _, pref in ipairs(M.routing_preferences) do
    if pref.id == id then return pref.label end
  end
  return 'Auto'
end

---@return string AUTO|FAST|QUALITY|PRIVATE (persistido)
function M.routing_preference()
  local state = read_state()
  -- chave antiga lida só para não perder a preferência salva
  local pref = state.routing_preference or state.model_preference
  return M.valid_routing_preference(pref) and pref or 'AUTO'
end

---@param id string
---@return boolean ok, string|nil err
function M.set_routing_preference(id)
  if not M.valid_routing_preference(id) then
    return false, 'preferência de roteamento desconhecida: '
      .. tostring(id) .. ' (use Auto, Rápido, Qualidade '
      .. 'ou Privado)'
  end
  local state = read_state()
  state.routing_preference = id
  if not write_state(state) then
    return false, 'não consegui gravar a preferência de roteamento'
  end
  return true, nil
end

---@return string próxima preferência (Auto → Rápido → …)
function M.cycle_routing_preference()
  local current = M.routing_preference()
  for i, pref in ipairs(M.routing_preferences) do
    if pref.id == current then
      local next_pref = M.routing_preferences[i % #M.routing_preferences + 1].id
      M.set_routing_preference(next_pref)
      return next_pref
    end
  end
  M.set_routing_preference('AUTO')
  return 'AUTO'
end

--- Linha com o modelo que o servidor diz ter usado; sem
--- modelId/providerId (backend sem harness) devolve nil
--- e nada é exibido nem inventado.
---@param model_id string|nil
---@param provider_id string|nil
---@return string|nil
function M.model_line(model_id, provider_id)
  local model = type(model_id) == 'string'
    and vim.trim(display(model_id)) or ''
  local provider = type(provider_id) == 'string'
    and vim.trim(display(provider_id)) or ''
  if model ~= '' and provider ~= '' then
    return 'modelo: ' .. model .. ' · ' .. provider
  end
  if model ~= '' then return 'modelo: ' .. model end
  if provider ~= '' then return 'provedor: ' .. provider end
  return nil
end

local function canonical(root)
  local trust = require('grandoj.workspace.trust')
  local canon = trust.canonical(root)
  return canon or root
end

---@param root string workspace
---@return table|nil { id, name } projeto CreatingJ associado
function M.project_for(root)
  if not root or root == '' then return nil end
  local entry = read_state().projects[canonical(root)]
  if type(entry) == 'table' and type(entry.id) == 'string'
      and entry.id ~= '' then
    return entry
  end
  return nil
end

--- Associa (ou desassocia, com id nil) o workspace a um projeto
--- CreatingJ. Só o id/nome ficam no estado privado local.
---@param root string
---@param id string|nil
---@param name string|nil
---@return boolean ok, string|nil err
function M.associate(root, id, name)
  if not root or root == '' then
    return false, 'workspace sem root para associar'
  end
  local state = read_state()
  if id == nil or id == '' then
    state.projects[canonical(root)] = nil
  else
    state.projects[canonical(root)] = { id = id, name = name or id }
  end
  if not write_state(state) then
    return false, 'não consegui gravar a associação do projeto'
  end
  return true, nil
end

-- API ---------------------------------------------------------------------
-- Todas as chamadas passam por ai.http_json: login obrigatório,
-- consentimento registrado e token fora de argv/log.

local function api(method, path, payload)
  return ai().http_json(method, path, payload)
end

local function api_error(status, parsed, err, what)
  if err then return err end
  local detail = type(parsed) == 'table'
    and (parsed.title or parsed.message or parsed.error) or nil
  if type(detail) == 'table' then detail = detail.message end
  return ('%s falhou (HTTP %s)%s'):format(what, tostring(status),
    detail and (': ' .. display(detail)) or '')
end

--- Cota/uso da conta: GET /usage/me.
---@return table|nil uso, string|nil err
function M.usage()
  local status, parsed, err = api('GET', '/api/v1/usage/me')
  if err or not status or status >= 400 or type(parsed) ~= 'table' then
    return nil, api_error(status, parsed, err, 'consulta de cota')
  end
  return parsed, nil
end

--- Contrato real de GET /usage/me: usedTokens/remainingTokens,
--- usedRequests/remainingRequests e recentRecords (só a
--- contagem é exibida; subcampo de registro não é inventado).
---@param usage table|nil resposta de GET /usage/me
---@return string linha honesta (nunca inventa número)
function M.usage_line(usage)
  if type(usage) ~= 'table' then
    return 'cota não informada pelo servidor'
  end
  local parts = {}
  if usage.usedTokens ~= nil or usage.remainingTokens ~= nil then
    local bits = {}
    if usage.usedTokens ~= nil then
      bits[#bits + 1] = 'usados ' .. tostring(usage.usedTokens)
    end
    if usage.remainingTokens ~= nil then
      bits[#bits + 1] = 'restam ' .. tostring(usage.remainingTokens)
    end
    parts[#parts + 1] = 'tokens ' .. table.concat(bits, ' · ')
  end
  if usage.usedRequests ~= nil or usage.remainingRequests ~= nil then
    local bits = {}
    if usage.usedRequests ~= nil then
      bits[#bits + 1] = 'usados ' .. tostring(usage.usedRequests)
    end
    if usage.remainingRequests ~= nil then
      bits[#bits + 1] = 'restam ' .. tostring(usage.remainingRequests)
    end
    parts[#parts + 1] = 'pedidos ' .. table.concat(bits, ' · ')
  end
  if type(usage.recentRecords) == 'table' then
    parts[#parts + 1] = ('registros recentes: %d')
      :format(#usage.recentRecords)
  end
  if #parts == 0 then
    return 'cota: servidor respondeu sem números de uso'
  end
  return 'cota: ' .. table.concat(parts, ' · ')
end

local function as_list(parsed, keys)
  if type(parsed) ~= 'table' then return {} end
  if #parsed > 0 or next(parsed) == nil then return parsed end
  for _, key in ipairs(keys) do
    if type(parsed[key]) == 'table' then return parsed[key] end
  end
  return {}
end

--- Conversas anteriores da conta (sem modelo: a IDE não
--- mostra modelo/provedor em uso).
---@return table[]|nil conversas { id, title, updated_at }, string|nil err
function M.list_conversations()
  local status, parsed, err = api('GET',
    '/api/v1/conversations?page=0&size=30')
  if err or not status or status >= 400 then
    return nil, api_error(status, parsed, err,
      'listagem de conversas')
  end
  local conversations = {}
  for _, item in ipairs(as_list(parsed,
      { 'items', 'content', 'conversations', 'data' })) do
    if type(item) == 'table' and item.id then
      conversations[#conversations + 1] = {
        id = tostring(item.id),
        title = display(item.title or 'Conversa sem título'),
        updated_at = display(item.updatedAt or item.createdAt or ''),
      }
    end
  end
  return conversations, nil
end

--- Histórico de uma conversa para abrir e continuar.
---@param id string
---@return table|nil { id, title, messages }, string|nil err
function M.conversation_history(id)
  local status, parsed, err = api('GET',
    '/api/v1/conversations/' .. tostring(id))
  if err or not status or status >= 400
      or type(parsed) ~= 'table' then
    return nil, api_error(status, parsed, err,
      'histórico da conversa')
  end
  local messages = {}
  for _, item in ipairs(as_list(parsed, { 'messages' })) do
    if type(item) == 'table' and item.content then
      messages[#messages + 1] = {
        role = tostring(item.role or ''):lower() == 'user'
          and 'user' or 'assistant',
        text = tostring(item.content),
      }
    end
  end
  local conv = type(parsed.conversation) == 'table'
    and parsed.conversation or {}
  return { id = tostring(conv.id or id),
    title = display(conv.title or 'Conversa'),
    messages = messages }, nil
end

---@return table[]|nil projetos { id, name }, string|nil err
function M.list_projects()
  local status, parsed, err = api('GET', '/api/v1/projects')
  if err or not status or status >= 400 then
    return nil, api_error(status, parsed, err, 'listagem de projetos')
  end
  local projects = {}
  for _, item in ipairs(as_list(parsed,
      { 'items', 'content', 'projects', 'data' })) do
    if type(item) == 'table' and item.id then
      projects[#projects + 1] = {
        id = tostring(item.id),
        name = display(item.name or item.title or item.id),
      }
    end
  end
  return projects, nil
end

---@param name string
---@return table|nil projeto { id, name }, string|nil err
function M.create_project(name)
  name = vim.trim(name or '')
  if name == '' then
    return nil, 'informe o nome do projeto CreatingJ'
  end
  local status, parsed, err = api('POST', '/api/v1/projects',
    { name = name })
  if err or not status or status >= 400
      or type(parsed) ~= 'table' or not parsed.id then
    return nil, api_error(status, parsed, err, 'criação do projeto')
  end
  return { id = tostring(parsed.id),
    name = display(parsed.name or name) }, nil
end

-- Agente: plano e propostas ------------------------------------------------

--- Contrato real da proposta: toolName, targetPath,
--- commandText, rationale, policyDecision, policyReason,
--- approvalStatus e stepIndex. Os campos derivados (type/path/
--- command/title/policy/status) são só leitura local disso —
--- WRITE_FILE segue sem conteúdo, como o backend manda.
---@param raw table proposta como veio do backend
---@return table proposta normalizada
function M.normalize_proposal(raw)
  raw = type(raw) == 'table' and raw or {}
  local tool = tostring(raw.toolName or 'UNKNOWN'):upper()
  local command = raw.commandText
  if command == '' then command = nil end
  local target = raw.targetPath
  if target == '' then target = nil end
  local rationale = display(raw.rationale or '')
  local policy_decision = display(raw.policyDecision or '')
  local policy_reason = display(raw.policyReason or '')
  local approval = display(raw.approvalStatus or '')
  -- cenário/URL/ação/padrão derivam dos campos reais, sem
  -- inventar campo novo no fio
  local scenario, url, action_name, pattern
  if tool == 'E2E_RUN' then
    scenario = target
  elseif tool == 'BROWSER_TEST' then
    if target and tostring(target):match('^https?://') then
      url = target
    end
  elseif tool == 'DESKTOP_ACTION' then
    action_name = target or command
  elseif tool == 'SEARCH_CODE' then
    pattern = command or target
  end
  local policy_bits = {}
  if policy_decision ~= '' then
    policy_bits[#policy_bits + 1] = policy_decision
  end
  if policy_reason ~= '' then
    policy_bits[#policy_bits + 1] = policy_reason
  end
  return {
    id = raw.id and tostring(raw.id) or nil,
    type = tool,
    tool_name = tool,
    target_path = target,
    path = target,
    command = command,
    command_text_raw = command,
    rationale = rationale,
    title = rationale,
    scenario = scenario,
    url = url,
    action_name = action_name,
    pattern = pattern,
    content = nil,
    policy_decision = policy_decision,
    policy_reason = policy_reason,
    policy = table.concat(policy_bits, ' — '),
    approval_status = approval,
    status = approval,
    step_index = tonumber(raw.stepIndex),
    raw = raw,
  }
end

---@param proposal table
---@return string comando exibível ('' se não houver)
function M.command_text(proposal)
  local command = proposal.command
  if type(command) == 'table' then
    return require('grandoj.security').display_cmd(command)
  end
  return display(command or '')
end

--- Política exibida ao lado da proposta: quem executa e com que
--- portões. Nunca sugere execução no servidor.
---@param proposal table
---@return string
function M.policy_line(proposal)
  local kind = proposal.type
  local base
  if kind == 'READ_FILE' or kind == 'SEARCH_CODE' then
    base = 'leitura local nesta máquina, dentro do projeto, '
      .. 'só com sua confirmação'
  elseif kind == 'RUN_COMMAND' then
    base = 'executa nesta máquina (não no servidor), só comando '
      .. 'da lista permitida, workspace confiável + sua confirmação'
  elseif kind == 'WRITE_FILE' then
    base = 'não aplicável: a proposta vem sem conteúdo; '
      .. 'peça o texto no chat e aplique pelo preview'
  elseif kind == 'BROWSER_TEST' or kind == 'E2E_RUN' then
    base = 'sem executor no backend; roda nesta máquina pela '
      .. 'CLI local creatingj (e2e run/browser snapshot), se '
      .. 'ela estiver no PATH, com sua confirmação'
  elseif kind == 'PERFORMANCE' then
    base = 'sem executor no backend; roda nesta máquina só se '
      .. 'houver k6 local, com sua confirmação'
  elseif kind == 'DESKTOP_ACTION' then
    base = 'sem executor no backend; roda nesta máquina pela '
      .. 'CLI local creatingj (desktop windows/screenshot), se '
      .. 'ela estiver no PATH, com sua confirmação'
  else
    base = 'tipo sem executor conhecido: não executa'
  end
  if proposal.policy and proposal.policy ~= '' then
    base = base .. ' · servidor: ' .. proposal.policy
  end
  return base
end

--- Contrato real do run: { goal, workspaceFiles:
--- [{path, content}], includeProjectRag, ragTopK }.
--- includeProjectRag liga o RAG do projeto associado.
---@param project_id string
---@param instruction string objetivo (goal)
---@param context_files table[]|nil { path, content } escolhidos por você
---@param opts table|nil { include_project_rag?: boolean, rag_top_k?: integer }
---@return table|nil run { id, proposals, status }, string|nil err
function M.agent_run(project_id, instruction, context_files, opts)
  opts = opts or {}
  instruction = vim.trim(instruction or '')
  if not project_id or project_id == '' then
    return nil, 'associe um projeto CreatingJ a este workspace '
      .. 'antes de pedir plano ao agente ([Projetos] no chat)'
  end
  if instruction == '' then
    return nil, 'escreva a instrução do agente antes de pedir o plano'
  end
  local files = {}
  for _, file in ipairs(context_files or {}) do
    if type(file) == 'table' and file.path
        and type(file.content) == 'string' then
      files[#files + 1] = { path = file.path, content = file.content }
    end
  end
  local payload = {
    goal = instruction,
    workspaceFiles = files,
    includeProjectRag = opts.include_project_rag ~= false,
    ragTopK = tonumber(opts.rag_top_k) or 5,
  }
  local status, parsed, err = api('POST',
    '/api/v1/projects/' .. project_id .. '/agent/runs', payload)
  if err or not status or status >= 400 or type(parsed) ~= 'table' then
    return nil, api_error(status, parsed, err, 'pedido de plano ao agente')
  end
  local raw_proposals = as_list(parsed, { 'proposals' })
  if #raw_proposals == 0 and type(parsed.run) == 'table' then
    raw_proposals = as_list(parsed.run, { 'proposals' })
    parsed = parsed.run
  end
  local proposals = {}
  for _, raw in ipairs(raw_proposals) do
    proposals[#proposals + 1] = M.normalize_proposal(raw)
  end
  -- ordem do plano é o stepIndex do servidor, não a do JSON
  table.sort(proposals, function(a, b)
    return (a.step_index or math.huge) < (b.step_index or math.huge)
  end)
  return {
    id = parsed.id and tostring(parsed.id) or nil,
    status = display(parsed.status or ''),
    summary = display(parsed.summary or ''),
    proposals = proposals,
  }, nil
end

---@param project_id string
---@param run_id string
---@param proposal_id string
---@param approved boolean
---@return boolean ok, string|nil err
function M.decide(project_id, run_id, proposal_id, approved)
  if not (project_id and run_id and proposal_id) then
    return false, 'proposta sem identificação para decidir no servidor'
  end
  local status, parsed, err = api('POST',
    ('/api/v1/projects/%s/agent/runs/%s/proposals/%s/decision')
      :format(project_id, run_id, proposal_id),
    { action = approved and 'APPROVE' or 'REJECT' })
  if err or not status or status >= 400 then
    return false, api_error(status, parsed, err,
      approved and 'aprovação da proposta' or 'rejeição da proposta')
  end
  return true, nil
end

---@param project_id string
---@param run_id string
---@return boolean ok, string|nil err
function M.cancel_run(project_id, run_id)
  if not (project_id and run_id) then
    return false, 'nenhum run do agente para cancelar'
  end
  local status, parsed, err = api('POST',
    ('/api/v1/projects/%s/agent/runs/%s/cancel')
      :format(project_id, run_id), {})
  if err or not status or status >= 400 then
    return false, api_error(status, parsed, err,
      'cancelamento do run')
  end
  return true, nil
end

-- Execução local -------------------------------------------------------------
-- Portões, nesta ordem: workspace confiável → tipo com executor
-- local → comando na lista permitida → confirmação explícita
-- mostrando exatamente o que roda nesta máquina.

--- Divide comando em tokens (aspas simples/duplas simples).
--- Metacaractere de shell recusa: nada de encadear/redirecionar.
---@param text string
---@return string[]|nil tokens, string|nil err
function M.tokenize(text)
  if type(text) ~= 'string' or vim.trim(text) == '' then
    return nil, 'proposta sem comando'
  end
  if text:find('[;|&<>$`\n\r]') or text:find('%$%(') then
    return nil, 'comando com metacaractere de shell recusado: '
      .. display(text)
  end
  local tokens, current, quote = {}, {}, nil
  for i = 1, #text do
    local char = text:sub(i, i)
    if quote then
      if char == quote then quote = nil
      else current[#current + 1] = char end
    elseif char == '"' or char == "'" then
      quote = char
    elseif char:match('%s') then
      if #current > 0 then
        tokens[#tokens + 1] = table.concat(current)
        current = {}
      end
    else
      current[#current + 1] = char
    end
  end
  if quote then
    return nil, 'comando com aspas não fechadas recusado'
  end
  if #current > 0 then
    tokens[#tokens + 1] = table.concat(current)
  end
  if #tokens == 0 then
    return nil, 'proposta sem comando'
  end
  return tokens, nil
end

local function base_name(token)
  return (token:gsub('\\', '/'):match('([^/]+)$') or token)
    :gsub('%.exe$', ''):gsub('%.cmd$', ''):gsub('%.bat$', '')
end

--- Lista permitida de comandos do agente. Build/teste/leitura
--- conhecidos; instalar, apagar, rede e shell genérico fora.
---@param tokens string[]
---@return boolean ok, string|nil motivo
function M.command_allowed(tokens)
  if type(tokens) ~= 'table' or #tokens == 0 then
    return false, 'comando vazio'
  end
  for _, token in ipairs(tokens) do
    if token:find('%c') then
      return false, 'comando com caractere de controle recusado'
    end
  end
  local prog = base_name(tokens[1])
  local sub = tokens[2] or ''
  local function one_of(value, list)
    for _, item in ipairs(list) do
      if value == item then return true end
    end
    return false
  end
  local allowed = false
  if prog == 'git' then
    allowed = one_of(sub, { 'status', 'diff', 'log', 'show', 'branch' })
  elseif one_of(prog, { 'npm', 'pnpm', 'yarn', 'bun' }) then
    allowed = one_of(sub, { 'test', 'run' })
      and (sub == 'test' or one_of(tokens[3] or '',
        { 'test', 'build', 'lint', 'check', 'typecheck' }))
  elseif prog == 'make' or prog == 'cmake' then
    allowed = sub == '' or one_of(sub,
      { 'test', 'build', 'check', 'all', '--build' })
  elseif prog == 'cargo' then
    allowed = one_of(sub, { 'test', 'build', 'check', 'clippy' })
  elseif prog == 'go' then
    allowed = one_of(sub, { 'test', 'build', 'vet' })
  elseif one_of(prog, { 'mvn', 'mvnw', 'gradle', 'gradlew' }) then
    allowed = one_of(sub,
      { 'test', 'compile', 'verify', 'build', 'check' })
  elseif prog == 'pytest' then
    allowed = true
  elseif one_of(prog, { 'python', 'python3' }) then
    allowed = sub == '-m' and tokens[3] == 'pytest'
  elseif prog == 'node' then
    allowed = sub == '--test'
  elseif prog == 'creatingj' then
    -- CLI local do CreatingJ: só os subcomandos conhecidos,
    -- com --json (saída parseável) e, no browser, --screenshot
    -- (evidência anexável). Flag fora disso recusa.
    local function flags_ok(from, extra)
      for i = from, #tokens do
        local token = tokens[i]
        if token == '--json' then
          -- ok em e2e/browser/desktop
        elseif token == '--screenshot' and extra then
          -- ok só no browser snapshot
        elseif token:sub(1, 1) == '-' then
          return false
        elseif extra == 'url' then
          -- URL posicional do browser snapshot
          if not token:match('^https?://') then return false end
        else
          return false
        end
      end
      return true
    end
    allowed = (sub == 'e2e' and tokens[3] == 'run'
        and tokens[4] ~= nil and tokens[4]:sub(1, 1) ~= '-'
        and flags_ok(5, false))
      or (sub == 'browser' and tokens[3] == 'snapshot'
        and flags_ok(4, 'url'))
      or (sub == 'desktop' and one_of(tokens[3] or '',
        { 'windows', 'screenshot' }) and flags_ok(4, false))
  elseif prog == 'k6' then
    allowed = sub == 'run' and tokens[3] ~= nil
  elseif one_of(prog, { 'rg', 'grep', 'ls' }) then
    allowed = true
  end
  if not allowed then
    return false, ('comando fora da lista permitida do agente: %s '
      .. '(permitidos: testes/build/lint conhecidos, git de '
      .. 'leitura, rg/grep/ls, creatingj e2e/browser/desktop '
      .. 'com --json/--screenshot, k6 run; '
      .. 'instalar/apagar/shell genérico não)')
      :format(require('grandoj.security').display_cmd(tokens))
  end
  return true, nil
end

---@param proposal table
---@return string[]|nil tokens, string|nil err
function M.proposal_tokens(proposal)
  if type(proposal.command) == 'table' then
    local tokens = {}
    for _, token in ipairs(proposal.command) do
      tokens[#tokens + 1] = tostring(token)
    end
    if #tokens == 0 then return nil, 'proposta sem comando' end
    return tokens, nil
  end
  return M.tokenize(proposal.command or '')
end

--- CLI local do CreatingJ (`creatingj` no PATH): é ela que faz
--- browser/e2e/desktop nesta máquina — o backend só propõe.
--- Nunca baixa nada: presente ou ausente, declarado como está.
---@param opts table|nil { executable?: fun(name): boolean }
---@return boolean presente
function M.cli_present(opts)
  opts = opts or {}
  local executable = opts.executable
    or function(name) return vim.fn.executable(name) == 1 end
  return executable('creatingj') == true
end

--- Roda a CLI local só para health (versão/status), com teto
--- de tempo: health nunca trava o editor esperando a CLI.
---@param tokens string[]
---@return table|nil { code, lines }
local function cli_probe(tokens)
  if not (vim.system) then return nil end
  local ok, result = pcall(function()
    return vim.system(tokens, { text = true, timeout = 2000 }):wait()
  end)
  if not ok or type(result) ~= 'table' then return nil end
  local lines = {}
  for line in tostring(result.stdout or ''):gmatch('[^\n]+') do
    lines[#lines + 1] = line
  end
  return { code = result.code, lines = lines }
end

---@param opts table|nil { executable?, runner? } runner injetável p/ teste
---@return string linha de health da CLI local
function M.cli_health_line(opts)
  opts = opts or {}
  if not M.cli_present(opts) then
    return '  CLI local creatingj: ausente no PATH (browser/e2e/'
      .. 'desktop do agente não executam; nada é baixado)'
  end
  local runner = opts.runner or cli_probe
  -- health de verdade quando a CLI responde: --version, depois
  -- status; se nenhum existir/responder, cai para o PATH
  for _, probe in ipairs({ { 'creatingj', '--version' },
      { 'creatingj', 'status' } }) do
    local ok, result = pcall(runner, probe)
    if ok and type(result) == 'table' and result.code == 0
        and result.lines and result.lines[1]
        and vim.trim(result.lines[1]) ~= '' then
      return ('  CLI local creatingj: presente (%s: %s) — '
        .. 'browser/e2e/desktop do agente rodam por ela, '
        .. 'nesta máquina')
        :format(table.concat(probe, ' '),
          display(vim.trim(result.lines[1])))
    end
  end
  return '  CLI local creatingj: presente no PATH '
    .. '(--version/status não responderam; browser/e2e/desktop '
    .. 'do agente rodam por ela, nesta máquina)'
end

--- Ferramenta local para browser/e2e/desktop/performance.
---@param kind string
---@param root string
---@param opts table|nil { executable?: fun(name): boolean }
---@return string|nil nome, string|nil motivo
function M.local_tool(kind, root, opts)
  opts = opts or {}
  local executable = opts.executable
    or function(name) return vim.fn.executable(name) == 1 end
  if kind == 'BROWSER_TEST' or kind == 'E2E_RUN'
      or kind == 'DESKTOP_ACTION' then
    if M.cli_present(opts) then
      return 'creatingj', nil
    end
    return nil, 'CLI local creatingj não encontrada no PATH '
      .. 'desta máquina; é ela que executa browser/e2e/desktop '
      .. 'e o backend não executa — nada foi rodado'
  elseif kind == 'PERFORMANCE' then
    if executable('k6') then
      return 'k6', nil
    end
    return nil, 'k6 não encontrado no PATH desta máquina; '
      .. 'o backend não executa performance — nada foi rodado'
  end
  return nil, 'tipo sem ferramenta local'
end

--- Comando da CLI local para a proposta, como ela é:
--- e2e run <cenário> --json · browser snapshot [url]
--- --screenshot --json · desktop windows/screenshot --json.
--- --json pede saída parseável (quando a CLI suporta; se ela
--- recusar a flag, a execução tenta de novo sem ela) e
--- --screenshot pede a imagem de evidência anexável ao chat.
--- Proposta já com commandText creatingj válido passa (com as
--- flags completadas); outro comando não vira execução disfarçada.
---@param proposal table
---@return string[]|nil tokens, string|nil err
function M.cli_tokens(proposal)
  local function with_flags(tokens)
    local has = {}
    for _, token in ipairs(tokens) do has[token] = true end
    if proposal.type == 'BROWSER_TEST' and not has['--screenshot'] then
      tokens[#tokens + 1] = '--screenshot'
    end
    if not has['--json'] then
      tokens[#tokens + 1] = '--json'
    end
    return tokens
  end
  local tokens = M.proposal_tokens(proposal)
  if tokens then
    if base_name(tokens[1]) ~= 'creatingj' then
      return nil, 'proposta traz comando que não é da CLI '
        .. 'creatingj: ' .. require('grandoj.security')
          .display_cmd(tokens)
    end
    return with_flags(tokens), nil
  end
  if proposal.type == 'E2E_RUN' then
    local scenario = proposal.scenario or proposal.target_path
    if not scenario or scenario == '' then
      return nil, 'proposta E2E sem cenário (targetPath) para '
        .. '`creatingj e2e run <cenário>`'
    end
    return with_flags({ 'creatingj', 'e2e', 'run', scenario }), nil
  elseif proposal.type == 'BROWSER_TEST' then
    local cmd = { 'creatingj', 'browser', 'snapshot' }
    if proposal.url and proposal.url ~= '' then
      cmd[#cmd + 1] = proposal.url
    end
    return with_flags(cmd), nil
  elseif proposal.type == 'DESKTOP_ACTION' then
    local action = tostring(proposal.action_name
      or proposal.target_path or proposal.rationale or ''):lower()
    if action:find('screenshot', 1, true)
        or action:find('print', 1, true) then
      return with_flags({ 'creatingj', 'desktop', 'screenshot' }), nil
    end
    return with_flags({ 'creatingj', 'desktop', 'windows' }), nil
  end
  return nil, 'tipo sem comando da CLI creatingj'
end

--- Plano/evidência em texto para o que não executa: honesto,
--- anexável ao chat para o modelo (ou você) seguir manualmente.
---@param proposal table
---@param reason string|nil
---@return string
function M.plan_text(proposal, reason)
  local lines = {
    ('[plano local — %s] %s'):format(proposal.type,
      proposal.title ~= '' and proposal.title or '(sem título)'),
    'O backend do CreatingJ planeja/enfileira, mas não executa '
      .. 'isto; nenhum executor rodou no servidor.',
  }
  if reason then
    lines[#lines + 1] = 'Motivo: ' .. reason
  end
  local command = M.command_text(proposal)
  if command ~= '' then
    lines[#lines + 1] = 'Comando sugerido (rodar manualmente '
      .. 'nesta máquina, se fizer sentido): ' .. command
  end
  if proposal.target_path then
    lines[#lines + 1] = 'Alvo citado (targetPath): '
      .. display(proposal.target_path)
  end
  if proposal.rationale and proposal.rationale ~= '' then
    lines[#lines + 1] = 'Motivo do servidor (rationale): '
      .. proposal.rationale
  end
  lines[#lines + 1] = 'Evidência esperada: saída do comando, '
    .. 'print da tela ou relatório gerado localmente, anexados '
    .. 'ao chat ([Colar imagem] para print).'
  return table.concat(lines, '\n')
end

--- Saída --json da CLI local, quando ela suporta: parseia e
--- resume os campos escalares do topo (sem inventar esquema);
--- caminho de screenshot vira linha própria, anexável ao chat.
---@param lines string[]
---@return string[]|nil resumo, string|nil screenshot
local function json_evidence(lines)
  local text = vim.trim(table.concat(lines, '\n'))
  if text:sub(1, 1) ~= '{' and text:sub(1, 1) ~= '[' then
    return nil, nil
  end
  local ok, parsed = pcall(vim.json.decode, text)
  if not ok or type(parsed) ~= 'table' then
    return nil, nil
  end
  local summary, screenshot = {}, nil
  local function scan(tbl, depth)
    for key, value in pairs(tbl) do
      local name = tostring(key):lower()
      if type(value) == 'string'
          and (name:find('screenshot', 1, true)
            or name == 'image' or name == 'imagepath')
          and value:match('%.[Pp][Nn][Gg]$') then
        screenshot = value
      elseif depth < 2 and type(value) == 'table' then
        scan(value, depth + 1)
      end
    end
  end
  scan(parsed, 0)
  if #parsed > 0 then
    summary[#summary + 1] = ('resultado (JSON da CLI): %d item(ns)')
      :format(#parsed)
  else
    local keys = {}
    for key in pairs(parsed) do keys[#keys + 1] = tostring(key) end
    table.sort(keys)
    local bits = {}
    for _, key in ipairs(keys) do
      local value = parsed[key]
      if type(value) == 'string' or type(value) == 'number'
          or type(value) == 'boolean' then
        bits[#bits + 1] = key .. '=' .. display(value)
      elseif type(value) == 'table' then
        bits[#bits + 1] = key .. '=[' .. #value .. ']'
      end
    end
    summary[#summary + 1] = 'resultado (JSON da CLI): '
      .. table.concat(bits, ' · ')
  end
  if screenshot then
    summary[#summary + 1] = 'screenshot (anexável ao chat): '
      .. display(screenshot)
  end
  return summary, screenshot
end
M.json_evidence = json_evidence

---@param evidence string|nil texto de evidência local
---@return string|nil caminho do screenshot citado nela
function M.screenshot_path(evidence)
  if type(evidence) ~= 'string' then return nil end
  return evidence:match('screenshot %(anexável ao chat%): ([^\n]+)')
end

local function evidence_text(proposal, headline, lines, code, note)
  local out = {
    ('[evidência local — %s, executado nesta máquina] %s')
      :format(proposal.type, headline),
  }
  if code ~= nil then
    out[#out + 1] = 'código de saída: ' .. tostring(code)
  end
  if note then
    out[#out + 1] = note
  end
  local summary = json_evidence(lines)
  if summary then
    vim.list_extend(out, summary)
    return table.concat(out, '\n')
  end
  local tail = {}
  for i = math.max(1, #lines - 59), #lines do
    tail[#tail + 1] = display(lines[i])
  end
  if #lines > 60 then
    out[#out + 1] = ('(saída cortada: últimas 60 de %d linhas)')
      :format(#lines)
  end
  vim.list_extend(out, tail)
  -- texto puro também pode citar o print gerado
  for _, line in ipairs(lines) do
    local shot = line:match('([%w%._%-%/\\]+%.[Pp][Nn][Gg])')
    if shot and line:lower():find('screenshot', 1, true) then
      out[#out + 1] = 'screenshot (anexável ao chat): '
        .. display(shot)
      break
    end
  end
  return table.concat(out, '\n')
end
M.evidence_text = evidence_text

local function confirm_local(opts, summary)
  if opts.confirm then
    return opts.confirm(summary) == true
  end
  return vim.fn.confirm(summary,
    '&Executar nesta máquina\n&Não executar', 2) == 1
end

local function secret_path(path)
  local security = require('grandoj.security')
  local lower = path:lower()
  return security.is_env_file(path)
    or lower:find('/%.git/', 1, false) ~= nil
    or lower:match('%.pem$') ~= nil or lower:match('%.key$') ~= nil
    or lower:find('id_rsa', 1, true) ~= nil
    or lower:find('credential', 1, true) ~= nil
    or lower:find('secret', 1, true) ~= nil
end

--- CLI antiga pode não conhecer --json/--screenshot: se ela
--- recusar a flag nomeando-a, tenta de novo sem ela (subconjunto
--- do que você confirmou) e declara isso na evidência.
---@param tokens string[]
---@param code integer|nil
---@param lines string[]
---@return string[]|nil tokens_sem_flag, string|nil nota
local function unsupported_flag_retry(tokens, code, lines)
  if not code or code == 0 then return nil, nil end
  local output = table.concat(lines or {}, '\n'):lower()
  if not (output:find('unknown', 1, true)
      or output:find('unrecognized', 1, true)
      or output:find('invalid option', 1, true)
      or output:find('unexpected argument', 1, true)
      or output:find('não reconhec', 1, true)
      or output:find('opção inválida', 1, true)) then
    return nil, nil
  end
  for _, flag in ipairs({ '--json', '--screenshot' }) do
    if output:find(flag, 1, true) then
      local retry = {}
      for _, token in ipairs(tokens) do
        if token ~= flag then retry[#retry + 1] = token end
      end
      if #retry < #tokens then
        return retry, ('CLI local não suporta %s; executado de '
          .. 'novo sem ela, saída em texto'):format(flag)
      end
    end
  end
  return nil, nil
end
M.unsupported_flag_retry = unsupported_flag_retry

--- Executa a proposta NESTA máquina, se todos os portões
--- passarem. Retorna (true, evidência) ou (false, motivo).
--- Com tarefa real (sem opts.runner) é assíncrono: retorna
--- (true, 'rodando…') e chama opts.on_done(evidência).
---@param proposal table normalizada
---@param opts table { root, confirm?, runner?, executable?, on_done? }
---@return boolean ok, string evidência_ou_motivo
function M.execute_local(proposal, opts)
  opts = opts or {}
  local root = opts.root
  if not root or root == '' then
    return false, 'workspace sem root: nada executado'
  end
  local trust = require('grandoj.workspace.trust')
  if not trust.is_trusted(root) then
    return false, ('workspace %s: proposta do agente não executa '
      .. 'aqui. Confie explicitamente com :GrandoJTrust allow '
      .. 'e tente de novo — nada foi rodado')
      :format(trust.status_label(trust.status(root)))
  end
  local kind = proposal.type

  if kind == 'WRITE_FILE' then
    if type(proposal.content) == 'string' and proposal.content ~= '' then
      return false, 'WRITE_FILE não é aplicado direto pelo agente; '
        .. 'peça o conteúdo no chat e aplique pelo preview com diff'
    end
    return false, 'WRITE_FILE sem conteúdo não é aplicável: o '
      .. 'backend propõe o arquivo, mas não manda o texto. '
      .. 'Peça o conteúdo no chat (modo Arquiteto ajuda) e '
      .. 'aplique pelo preview — nenhum arquivo foi tocado'
  end

  if kind == 'READ_FILE' then
    local path = proposal.path
    if not path or path == '' then
      return false, 'READ_FILE sem caminho na proposta'
    end
    local full = path:sub(1, 1) == '/' and path or (root .. '/' .. path)
    local inside, resolved = require('grandoj.security')
      .inside_root(root, full)
    if not inside then
      return false, 'READ_FILE fora do projeto recusado: '
        .. display(resolved)
    end
    if secret_path(resolved) then
      return false, 'READ_FILE de segredo recusado: '
        .. display(resolved)
    end
    local summary = ('Ler arquivo nesta máquina?\n\n%s\n\n'
      .. 'A leitura é local; o conteúdo só sai daqui se você '
      .. 'anexar a evidência ao chat.'):format(display(resolved))
    if not confirm_local(opts, summary) then
      return false, 'leitura cancelada por você; nada foi lido'
    end
    local content, err = require('grandoj.security')
      .read_limited(resolved, 32768)
    if not content then
      return false, 'não consegui ler: ' .. tostring(err)
    end
    return true, evidence_text(proposal, display(resolved),
      vim.split(content, '\n', { plain = true }), nil)
  end

  if kind == 'SEARCH_CODE' then
    local pattern = proposal.pattern
    -- commandText pode vir como termo ou como rg/grep <termo>
    local search_tokens = pattern and M.tokenize(pattern) or nil
    if search_tokens and (base_name(search_tokens[1]) == 'rg'
        or base_name(search_tokens[1]) == 'grep') then
      pattern = nil
      for i = 2, #search_tokens do
        if search_tokens[i]:sub(1, 1) ~= '-' then
          pattern = search_tokens[i]
          break
        end
      end
    end
    if not pattern or pattern == '' then
      return false, 'SEARCH_CODE sem padrão na proposta '
        .. '(commandText/targetPath)'
    end
    local summary = ('Buscar no código nesta máquina?\n\n'
      .. 'Padrão literal: %s\nEm: %s (sem .git, sem .env)')
      :format(display(pattern), display(root))
    if not confirm_local(opts, summary) then
      return false, 'busca cancelada por você; nada foi buscado'
    end
    local cmd
    if vim.fn.executable('rg') == 1 then
      cmd = { 'rg', '--fixed-strings', '--line-number',
        '--max-count', '5', '--glob', '!.env*', '--', pattern, root }
    else
      cmd = { 'grep', '-RInF', '--exclude-dir=.git',
        '--exclude=.env*', '--', pattern, root }
    end
    local lines = vim.fn.systemlist(cmd)
    local kept = {}
    for _, line in ipairs(lines) do
      if not line:find('/%.env', 1, false) and #kept < 50 then
        kept[#kept + 1] = line
      end
    end
    if #kept == 0 then
      kept = { '(nenhuma ocorrência)' }
    end
    return true, evidence_text(proposal,
      'busca por ' .. display(pattern), kept, nil)
  end

  if kind == 'RUN_COMMAND' or kind == 'BROWSER_TEST'
      or kind == 'E2E_RUN' or kind == 'DESKTOP_ACTION'
      or kind == 'PERFORMANCE' then
    local tokens, terr
    if kind == 'RUN_COMMAND' then
      tokens, terr = M.proposal_tokens(proposal)
      if not tokens then
        return false, terr
      end
    else
      local tool, reason = M.local_tool(kind, root, opts)
      if not tool then
        return false, M.plan_text(proposal, reason)
      end
      if kind == 'PERFORMANCE' then
        tokens, terr = M.proposal_tokens(proposal)
        if not tokens then
          return false, M.plan_text(proposal,
            'proposta de performance sem comando k6 run <arquivo>')
        end
        tokens[1] = tool
      else
        -- browser/e2e/desktop: só pela CLI local creatingj,
        -- nos subcomandos conhecidos dela
        tokens, terr = M.cli_tokens(proposal)
        if not tokens then
          return false, M.plan_text(proposal, terr)
        end
      end
    end
    local allowed, reason = M.command_allowed(tokens)
    if not allowed then
      return false, reason .. ' — nada foi executado'
    end
    local shown = require('grandoj.security').display_cmd(tokens)
    local summary = ('Executar nesta máquina (não no servidor)?\n\n'
      .. '%s\n\nEm: %s\nWorkspace confiável, comando da lista '
      .. 'permitida. A saída vira evidência local no chat.')
      :format(shown, display(root))
    if not confirm_local(opts, summary) then
      return false, 'execução cancelada por você; nada foi rodado'
    end
    if opts.runner then
      local result = opts.runner(tokens, root) or {}
      local retry, note = unsupported_flag_retry(tokens,
        result.code, result.lines)
      if retry then
        local second = opts.runner(retry, root) or {}
        local retry2, note2 = unsupported_flag_retry(retry,
          second.code, second.lines)
        if retry2 then
          second = opts.runner(retry2, root) or {}
          note = note .. ' · ' .. note2
          retry = retry2
        end
        return true, evidence_text(proposal,
          require('grandoj.security').display_cmd(retry),
          second.lines or {}, second.code, note)
      end
      return true, evidence_text(proposal, shown,
        result.lines or {}, result.code)
    end
    -- tarefa existente do GrandoJ: saída ao vivo no painel de
    -- tarefas, cancelável, erros clicáveis — e evidência no fim
    local tasks = require('grandoj.tasks')
    local function run_task(cmd_tokens, note, retries_left)
      local shown_cmd = require('grandoj.security')
        .display_cmd(cmd_tokens)
      local run, run_err = tasks.run({
        id = 'creatingj-agent',
        name = 'Agente CreatingJ (local): ' .. shown_cmd,
        cmd = cmd_tokens, root = root, cwd = root,
        available = true, env = {},
      }, {
        on_exit = function(finished)
          local retry, retry_note = retries_left > 0
            and unsupported_flag_retry(cmd_tokens,
              finished.exit_code, finished.lines) or nil
          if retry then
            run_task(retry, (note and (note .. ' · ') or '')
              .. retry_note, retries_left - 1)
          elseif opts.on_done then
            opts.on_done(evidence_text(proposal, shown_cmd,
              finished.lines or {}, finished.exit_code, note))
          end
        end,
      })
      return run, run_err, shown_cmd
    end
    local run, run_err = run_task(tokens, nil, 2)
    if not run then
      return false, tostring(run_err)
    end
    return true, 'rodando nesta máquina pelo painel de tarefas: '
      .. shown .. ' (evidência entra no chat ao terminar)'
  end

  return false, M.plan_text(proposal,
    'tipo de proposta sem executor local conhecido')
end

return M
