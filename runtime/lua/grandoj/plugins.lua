--- Plugins e extensibilidade do GrandoJ.
--- Plugin é código Lua do usuário com acesso local: o risco é
--- explícito, instalação exige origem aprovada e confirmação,
--- integridade por SHA-256, sem hook de instalação silencioso,
--- desativar e rollback recuperam o startup. Modo limpo
--- (--clean/-u NONE) nunca carrega plugin.
local M = {}

M.permissions_known = {
  actions = 'registrar ações na paleta',
  keymaps = 'registrar atalhos',
  panels = 'registrar painéis',
  themes = 'registrar temas',
  filesystem = 'ler/escrever arquivos (acesso local total do Lua)',
  network = 'rede (acesso local total do Lua)',
  process = 'executar processos (acesso local total do Lua)',
}

local function plugins_dir()
  return vim.fn.stdpath('data') .. '/grandoj-plugins'
end

local function state_file()
  return vim.fn.stdpath('state') .. '/grandoj-plugins.json'
end

local function read_json(path)
  local content = require('grandoj.security').read_limited(path)
  if not content then return nil end
  local ok, data = pcall(vim.json.decode, content)
  return ok and type(data) == 'table' and data or nil
end

local function write_json(path, data)
  local ok, encoded = pcall(vim.json.encode, data)
  if not ok then return false end
  return require('grandoj.security').write_private(path, encoded)
end

local function valid_name(name)
  return type(name) == 'string'
    and name:match('^[%w][%w%._%-]*$') ~= nil
    and not name:find('%.%.')
end

local function load_state()
  local state = read_json(state_file()) or {}
  if type(state.disabled) ~= 'table' then state.disabled = {} end
  if type(state.history) ~= 'table' then state.history = {} end
  return state
end

local function save_state(state)
  return write_json(state_file(), state)
end

---@param path string
---@return string|nil sha256 hex
function M.sha256_file(path)
  local f = io.open(path, 'rb')
  if not f then return nil end
  local content = f:read('*a')
  f:close()
  return vim.fn.sha256(content)
end

---@param dir string
---@return table|nil manifest, string|nil err
function M.read_manifest(dir)
  local manifest = read_json(dir .. '/grandoj-plugin.json')
  if not manifest then
    return nil, 'grandoj-plugin.json ausente ou inválido em ' .. dir
  end
  if not valid_name(manifest.name) then
    return nil, 'nome de plugin inválido no manifesto'
  end
  if type(manifest.version) ~= 'string' or manifest.version == ''
      or manifest.version:find('%c') then
    return nil, 'versão ausente no manifesto de ' .. manifest.name
  end
  manifest.entry = manifest.entry or 'init.lua'
  if type(manifest.entry) ~= 'string' or manifest.entry == ''
      or manifest.entry:find('%.%.') or manifest.entry:sub(1, 1) == '/'
      or manifest.entry:find('%c') then
    return nil, 'entry fora do plugin: ' .. tostring(manifest.entry)
  end
  if manifest.permissions ~= nil
      and type(manifest.permissions) ~= 'table' then
    return nil, 'permissions deve ser lista no manifesto de ' .. manifest.name
  end
  manifest.permissions = manifest.permissions or {}
  for _, permission in ipairs(manifest.permissions) do
    if type(permission) ~= 'string'
        or not M.permissions_known[permission] then
      return nil, 'permissão desconhecida: ' .. tostring(permission)
    end
  end
  if manifest.sha256 ~= nil
      and (type(manifest.sha256) ~= 'string'
        or not manifest.sha256:match('^%x+$')) then
    return nil, 'sha256 inválido no manifesto de ' .. manifest.name
  end
  return manifest
end

---@return table[] plugins { name, version, dir, enabled, manifest }
function M.list()
  local state = load_state()
  local out = {}
  local dir = plugins_dir()
  if vim.uv.fs_stat(dir) then
    for name, kind in vim.fs.dir(dir) do
      if kind == 'directory' and not name:match('%.rollback$') then
        local manifest = M.read_manifest(dir .. '/' .. name)
        out[#out + 1] = {
          name = name,
          version = manifest and manifest.version or '?',
          dir = dir .. '/' .. name,
          enabled = not state.disabled[name],
          manifest = manifest,
          valid = manifest ~= nil,
        }
      end
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

local function copy_dir(from, to)
  vim.fn.mkdir(to, 'p')
  for name, kind in vim.fs.dir(from) do
    if name ~= '.git' then
      if kind == 'directory' then
        copy_dir(from .. '/' .. name, to .. '/' .. name)
      elseif kind == 'file' then
        local content = vim.fn.readfile(from .. '/' .. name, 'b')
        vim.fn.writefile(content, to .. '/' .. name, 'b')
      end
    end
  end
end

--- Instala de diretório local aprovado. Origem remota (URL) só é
--- aceita com approved_origin=true e confirmação de quem chama;
--- o download em si é do Git do usuário, nunca silencioso.
---@param source string diretório local ou URL git
---@param opts table { confirm=true, approved_origin=true, sha256=hex }
---@return boolean ok, string|nil err
function M.install(source, opts)
  opts = opts or {}
  if not opts.confirm then
    return false, 'instalar plugin exige confirmação explícita'
  end
  local is_url = source:match('^https?://') or source:match('^git@')
  local source_dir = source
  local tmp = nil
  if is_url then
    if not opts.approved_origin then
      return false, 'origem não aprovada: ' .. source
    end
    tmp = vim.fn.tempname()
    local result = vim.system(
      { 'git', 'clone', '--depth', '1', '--', source, tmp },
      { text = true }):wait(120000)
    if result.code ~= 0 then
      return false, 'clone falhou: ' .. (result.stderr or '')
    end
    source_dir = tmp
  end
  local manifest, err = M.read_manifest(source_dir)
  if not manifest then
    if tmp then vim.fn.delete(tmp, 'rf') end
    return false, err
  end
  local entry = source_dir .. '/' .. manifest.entry
  if not vim.uv.fs_stat(entry)
      or not require('grandoj.security').inside_root(source_dir, entry) then
    if tmp then vim.fn.delete(tmp, 'rf') end
    return false, 'entry não existe ou escapa do plugin: ' .. manifest.entry
  end
  local hash = M.sha256_file(entry)
  if opts.sha256 and opts.sha256 ~= hash then
    return false, ('integridade: SHA-256 esperado %s, obtido %s')
      :format(opts.sha256, tostring(hash))
  end
  local dest = plugins_dir() .. '/' .. manifest.name
  local state = load_state()
  if vim.uv.fs_stat(dest) then
    -- rollback: guarda a versão anterior antes de substituir
    local rollback = dest .. '.rollback'
    vim.fn.delete(rollback, 'rf')
    vim.uv.fs_rename(dest, rollback)
    state.history[manifest.name] = {
      previous = rollback, at = os.date('%Y-%m-%d %H:%M:%S'),
    }
  end
  copy_dir(source_dir, dest)
  manifest.sha256 = hash
  -- origem sem credencial embutida: token em URL não vai ao disco
  manifest.origin = require('grandoj.security').mask_arg(source)
  write_json(dest .. '/grandoj-plugin.json', manifest)
  state.disabled[manifest.name] = nil
  save_state(state)
  if tmp then
    vim.fn.delete(tmp, 'rf')
  end
  return true, manifest.name .. ' ' .. manifest.version
end

---@return boolean ok, string|nil err
function M.set_enabled(name, enabled)
  if not valid_name(name) then
    return false, 'nome de plugin inválido: ' .. tostring(name)
  end
  local state = load_state()
  if enabled then
    state.disabled[name] = nil
  else
    state.disabled[name] = true
  end
  save_state(state)
  return true
end

---@return boolean ok, string|nil err
function M.rollback(name)
  if not valid_name(name) then
    return false, 'nome de plugin inválido: ' .. tostring(name)
  end
  local dest = plugins_dir() .. '/' .. name
  local rollback = dest .. '.rollback'
  if not vim.uv.fs_stat(rollback) then
    return false, 'sem versão anterior para rollback de ' .. name
  end
  local current = dest .. '.atual'
  vim.fn.delete(current, 'rf')
  if vim.uv.fs_stat(dest) then
    vim.uv.fs_rename(dest, current)
  end
  vim.uv.fs_rename(rollback, dest)
  vim.uv.fs_rename(current, rollback)
  return true
end

--- API de extensão entregue ao plugin: registrar ação, atalho,
--- painel e tema pelo contrato estável, sem tocar no núcleo.
local function extension_api(manifest)
  local function allowed(permission)
    return vim.tbl_contains(manifest.permissions, permission)
  end
  return {
    name = manifest.name,
    register_action = function(action)
      if not allowed('actions') then
        return false, 'plugin sem permissão actions'
      end
      action.id = 'plugin.' .. manifest.name .. '.' .. action.id
      action.description = action.description or action.title
      action.callback = action.callback or action.run
      return require('grandoj.core.actions').register(action)
    end,
    register_keymap = function(action_id, keys, modes)
      if not allowed('keymaps') then
        return false, 'plugin sem permissão keymaps'
      end
      for _, key in ipairs(keys) do
        vim.keymap.set(modes or { 'n' }, key, function()
          require('grandoj.core.actions').run(
            'plugin.' .. manifest.name .. '.' .. action_id, {})
        end, { desc = 'Plugin ' .. manifest.name .. ': ' .. action_id })
      end
      return true
    end,
    register_theme = function(name, colors)
      if not allowed('themes') then
        return false, 'plugin sem permissão themes'
      end
      return require('grandoj.ui.theme').register_variant(
        manifest.name .. '-' .. name, colors)
    end,
    notify = function(msg)
      vim.notify(msg, vim.log.levels.INFO, { title = manifest.name })
    end,
  }
end

--- Carrega plugins ativados. Erro de plugin não derruba o editor.
---@return table[] loaded { name, ok, err }
function M.load_all()
  local loaded = {}
  for _, plugin in ipairs(M.list()) do
    if plugin.enabled and plugin.valid then
      local entry = plugin.dir .. '/' .. plugin.manifest.entry
      local chunk, load_err = nil, nil
      if not require('grandoj.security').inside_root(plugin.dir, entry) then
        load_err = 'entry escapa do diretório do plugin'
      elseif plugin.manifest.sha256
          and M.sha256_file(entry) ~= plugin.manifest.sha256 then
        -- integridade registrada na instalação é conferida a
        -- cada carga: entry adulterado não executa em silêncio
        load_err = 'SHA-256 do entry diverge do registrado na '
          .. 'instalação; plugin não carregado (reinstale para confiar)'
      else
        chunk, load_err = loadfile(entry)
      end
      if not chunk then
        loaded[#loaded + 1] = { name = plugin.name, ok = false, err = load_err }
      else
        local ok, result = pcall(chunk, extension_api(plugin.manifest))
        loaded[#loaded + 1] = {
          name = plugin.name, ok = ok,
          err = not ok and tostring(result) or nil,
        }
      end
    end
  end
  return loaded
end

-- Configuração como dados: exportar/importar sem executar Lua -----

---@param path string
---@return boolean ok, string|nil err
function M.export_config(path)
  local config = require('grandoj.core').state().config
  local data = {}
  for key, value in pairs(config) do
    if type(value) ~= 'function' then
      data[key] = value
    end
  end
  return write_json(path, { grandoj_config = 1, config = data })
end

--- Importa somente dados validados pelo schema; Lua importado
--- nunca é executado.
---@param path string
---@return table|nil config, string[] errors
function M.import_config(path)
  local data = read_json(path)
  if not data or data.grandoj_config ~= 1 or type(data.config) ~= 'table' then
    return nil, { 'arquivo de configuração inválido (esperado JSON de dados)' }
  end
  local config, errors = require('grandoj.config').validate(data.config)
  return config, errors
end

---@return string[]
function M.health_lines()
  local plugins = M.list()
  local lines = { ('plugins: %d instalado(s), código Lua com acesso local'
    .. ' — só instale origem em que confia'):format(#plugins) }
  for _, plugin in ipairs(plugins) do
    lines[#lines + 1] = require('grandoj.security').display(
      ('  %s %s [%s]%s'):format(plugin.name, plugin.version,
      plugin.enabled and 'ativado' or 'desativado',
      plugin.valid and '' or ' (manifesto inválido)'))
  end
  return lines
end

return M
