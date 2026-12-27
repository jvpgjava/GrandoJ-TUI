--- Configuracao do GrandoJ: defaults tipados, validacao e fallback.
--- Config invalida nunca derruba o editor: o campo invalido volta ao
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
  sidebar_width = 30,
  bottom_height = 10,
  layout_restore = true,
  -- Remapeamento por ID de acao: 'grandoj.editor.save' = '<C-s>'
  -- troca as teclas, false remove os atalhos da acao no perfil.
  keybindings = {},
}

local schema = {
  mode = { type = 'string', values = { default = true, lite = true } },
  keymap = { type = 'string', values = { intellij = true, vim = true, hybrid = true } },
  trust_prompt = { type = 'boolean' },
  optional_features = { type = 'boolean' },
  theme = { type = 'string', values = { grandoj = true, ['grandoj-light'] = true, none = true } },
  splash = { type = 'boolean' },
  icons = { type = 'string', values = { unicode = true, ascii = true } },
  sidebar_width = { type = 'number', min = 16, max = 48 },
  bottom_height = { type = 'number', min = 4, max = 20 },
  layout_restore = { type = 'boolean' },
  keybindings = { type = 'table' },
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
    errors[#errors + 1] = 'configuracao deve ser uma tabela, recebido ' .. type(opts)
    return config, errors
  end
  for key, value in pairs(opts) do
    local rule = schema[key]
    if not rule then
      errors[#errors + 1] = ('opcao desconhecida ignorada: %s'):format(tostring(key))
    elseif type(value) ~= rule.type then
      errors[#errors + 1] = ('opcao %s deve ser %s, recebido %s; usando padrao %s'):format(
        key,
        rule.type,
        type(value),
        vim.inspect(M.defaults[key])
      )
    elseif rule.min and (value < rule.min or value > rule.max) then
      errors[#errors + 1] = ('opcao %s fora do intervalo %d-%d: %s; usando padrao %s'):format(
        key,
        rule.min,
        rule.max,
        vim.inspect(value),
        vim.inspect(M.defaults[key])
      )
    elseif rule.values and not rule.values[value] then
      local allowed = vim.tbl_keys(rule.values)
      table.sort(allowed)
      errors[#errors + 1] = ('opcao %s invalida: %s (esperado %s); usando padrao %s'):format(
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
    config.optional_features = false
  end
  return config, errors
end

--- Le <stdpath config>/grandoj.lua, se existir. E codigo do proprio
--- usuario, na pasta dele, como o init.lua; erro vira diagnostico.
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
