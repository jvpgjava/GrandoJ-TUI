--- Configuração do GrandoJ: defaults tipados, validação e fallback.
--- Configuração inválida nunca derruba o editor: o campo inválido volta ao
--- default e o problema fica registrado para o :GrandoJHealth.
local M = {}

M.defaults = {
  mode = 'default',
  keymap = 'intellij',
  trust_prompt = true,
  optional_features = true,
  theme = 'grandoj',
  splash = true,
  icons = 'unicode',
  -- Mascote CreatingJ animado no topo do chat lateral
  -- (pixel art original; ai_mascot_size: auto usa mini em
  -- tela estreita/baixa, normal/mini fixam, hidden oculta).
  ai_mascot = true,
  ai_mascot_size = 'auto',
  -- Movimento reduzido: animações viram frame estático.
  reduced_motion = false,
  -- Chrome visual estilo IDE: toolbar superior, faixa de tool
  -- windows e breadcrumbs; cada barra pode ser desligada.
  ui_toolbar = true,
  ui_toolwindow_bar = true,
  ui_breadcrumbs = true,
  -- Fundo transparente: editor e painéis seguem o fundo do
  -- terminal (transparência/blur dele, se houver).
  transparent_background = false,
  sidebar_width = 30,
  bottom_height = 10,
  layout_restore = true,
  explorer_show_hidden = false,
  search_show_hidden = false,
  search_limit = 200,
  search_timeout_ms = 10000,
  -- Remapeamento por ID de ação: 'grandoj.editor.save' = '<C-s>'
  -- troca as teclas, false remove os atalhos da ação no perfil.
  keybindings = {},
  lsp_enabled = true,
  -- Servidores do usuário: nome = { cmd = {...}, filetypes = {...} }
  -- ou false para desligar um servidor conhecido.
  lsp_servers = {},
  treesitter = true,
  autopairs = true,
  env_mask = false,
  snippets = {},
  -- Tarefas do usuário: { name = '...', cmd = { 'make', 'test' } }
  tasks = {},
  tasks_timeout_ms = 0,
  tasks_max_parallel = 4,
  -- JDK escolhido pelo usuário (vazio: JAVA_HOME, depois PATH)
  jdk_home = '',
  -- Perfis Spring padrão da execução (ex.: 'dev' ou 'dev,local')
  java_profiles = '',
  terminal_shell = '',
  terminal_scrollback = 10000,
  -- Limites de performance (arquivo grande degrada destaque/LSP,
  -- nunca edição; explorador corta e declara o corte)
  large_file_bytes = 2 * 1024 * 1024,
  large_file_lines = 100000,
  long_line_bytes = 10000,
  explorer_limit = 2000,
  -- IA opcional: desligada por padrão. Tabela validada em
  -- grandoj.ai (enabled, base_url, model, api_key_env,
  -- api_key_file, timeout_ms, max_context_bytes). A chave em si
  -- nunca entra aqui: só o nome da variável ou o arquivo privado.
  ai = {},
  -- Aviso de release nova: opt-in, sem telemetria (grandoj.update)
  update = {},
}

local schema = {
  mode = { type = 'string', values = { default = true, lite = true } },
  keymap = { type = 'string', values = { intellij = true, vim = true, hybrid = true } },
  trust_prompt = { type = 'boolean' },
  optional_features = { type = 'boolean' },
  theme = { type = 'string', values = { grandoj = true, ['grandoj-light'] = true, none = true } },
  splash = { type = 'boolean' },
  icons = { type = 'string', values = { unicode = true, ascii = true, nerd = true } },
  ai_mascot = { type = 'boolean' },
  ai_mascot_size = { type = 'string', values = { auto = true, normal = true, mini = true, hidden = true } },
  reduced_motion = { type = 'boolean' },
  ui_toolbar = { type = 'boolean' },
  ui_toolwindow_bar = { type = 'boolean' },
  ui_breadcrumbs = { type = 'boolean' },
  transparent_background = { type = 'boolean' },
  sidebar_width = { type = 'number', integer = true, min = 16, max = 48 },
  bottom_height = { type = 'number', integer = true, min = 4, max = 20 },
  layout_restore = { type = 'boolean' },
  explorer_show_hidden = { type = 'boolean' },
  search_show_hidden = { type = 'boolean' },
  search_limit = { type = 'number', integer = true, min = 10, max = 2000 },
  search_timeout_ms = { type = 'number', integer = true, min = 500, max = 60000 },
  keybindings = { type = 'table' },
  lsp_enabled = { type = 'boolean' },
  lsp_servers = { type = 'table' },
  treesitter = { type = 'boolean' },
  autopairs = { type = 'boolean' },
  env_mask = { type = 'boolean' },
  snippets = { type = 'table' },
  tasks = { type = 'table' },
  tasks_timeout_ms = { type = 'number', integer = true, min = 0, max = 3600000 },
  tasks_max_parallel = { type = 'number', integer = true, min = 1, max = 16 },
  jdk_home = { type = 'string' },
  java_profiles = { type = 'string' },
  terminal_shell = { type = 'string' },
  terminal_scrollback = { type = 'number', integer = true, min = 100, max = 100000 },
  large_file_bytes = { type = 'number', integer = true, min = 65536, max = 67108864 },
  large_file_lines = { type = 'number', integer = true, min = 1000, max = 10000000 },
  long_line_bytes = { type = 'number', integer = true, min = 500, max = 1000000 },
  explorer_limit = { type = 'number', integer = true, min = 100, max = 20000 },
  ai = { type = 'table' },
  update = { type = 'table' },
}

---@param opts table|nil
---@return table config, string[] errors
function M.validate(opts)
  local config = vim.deepcopy(M.defaults)
  local errors = {}
  if opts == nil then
    return config, errors
  end
  if type(opts) ~= 'table' then
    errors[#errors + 1] = 'configuração deve ser uma tabela, recebido '
      .. ({ string = 'texto', number = 'número', boolean = 'booleano' })[type(opts)] or type(opts)
    return config, errors
  end
  for key, value in pairs(opts) do
    local rule = schema[key]
    if not rule then
      errors[#errors + 1] = ('opção desconhecida ignorada: %s'):format(tostring(key))
    elseif type(value) ~= rule.type then
      local type_names = { string = 'texto', number = 'número',
        boolean = 'booleano', table = 'tabela' }
      errors[#errors + 1] = ('opção %s deve ser %s, recebido %s; usando padrão %s'):format(
        key,
        type_names[rule.type] or rule.type,
        type_names[type(value)] or type(value),
        vim.inspect(M.defaults[key])
      )
    elseif rule.type == 'number'
        and (value ~= value or value == math.huge or value == -math.huge
          or (rule.integer and value % 1 ~= 0)) then
      errors[#errors + 1] = ('opção %s deve ser número inteiro finito: %s; usando padrão %s'):format(
        key, vim.inspect(value), vim.inspect(M.defaults[key]))
    elseif rule.type == 'string' and value:find('%c') then
      errors[#errors + 1] = ('opção %s contém caractere de controle; usando padrão %s'):format(
        key, vim.inspect(M.defaults[key]))
    elseif rule.min and (value < rule.min or value > rule.max) then
      errors[#errors + 1] = ('opção %s fora do intervalo %d-%d: %s; usando padrão %s'):format(
        key,
        rule.min,
        rule.max,
        vim.inspect(value),
        vim.inspect(M.defaults[key])
      )
    elseif rule.values and not rule.values[value] then
      local allowed = vim.tbl_keys(rule.values)
      table.sort(allowed)
      errors[#errors + 1] = ('opção %s inválida: %s (esperado %s); usando padrão %s'):format(
        key,
        vim.inspect(value),
        table.concat(allowed, '|'),
        vim.inspect(M.defaults[key])
      )
    else
      config[key] = value
    end
  end
  if config.mode == 'lite' then
    -- Lite desliga integração opcional por padrão; o que o usuário
    -- ligou explicitamente na configuração continua valendo.
    -- Proteções (confiança, swap/undo, confirmações) não entram aqui.
    config.optional_features = false
    local explicit = type(opts) == 'table' and opts or {}
    if explicit.splash == nil then config.splash = false end
    if explicit.layout_restore == nil then config.layout_restore = false end
    if explicit.lsp_enabled == nil then config.lsp_enabled = false end
    if explicit.treesitter == nil then config.treesitter = false end
    if explicit.ui_toolbar == nil then config.ui_toolbar = false end
    if explicit.ui_toolwindow_bar == nil then config.ui_toolwindow_bar = false end
    if explicit.ui_breadcrumbs == nil then config.ui_breadcrumbs = false end
    if explicit.tasks_max_parallel == nil then config.tasks_max_parallel = 2 end
    -- Lite não tem IA, mesmo se a configuração pedir: leveza e
    -- nenhuma chamada de rede no modo enxuto.
    config.ai = vim.tbl_extend('force', config.ai, { enabled = false })
  end
  return config, errors
end

--- Lê <stdpath config>/grandoj.lua, se existir. É código do próprio
--- usuário, na pasta dele, como o init.lua; erro vira diagnóstico.
---@return table|nil opts, string|nil err
function M.load_user_file()
  local path = vim.fn.stdpath('config') .. '/grandoj.lua'
  if vim.fn.filereadable(path) ~= 1 then
    return nil, nil
  end
  local chunk, load_err = loadfile(path)
  if not chunk then
    return nil, ('erro ao ler %s: %s'):format(path, load_err)
  end
  local ok, result = pcall(chunk)
  if not ok then
    return nil, ('erro ao executar %s: %s'):format(path, result)
  end
  if result ~= nil and type(result) ~= 'table' then
    return nil, ('%s deve retornar uma tabela, retornou %s'):format(path, type(result))
  end
  return result, nil
end

return M
