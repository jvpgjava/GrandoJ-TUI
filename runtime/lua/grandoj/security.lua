--- Defesas compartilhadas do GrandoJ: exibição segura de texto
--- vindo do projeto/processos, máscara de segredo, escrita privada
--- e atômica de estado, leitura limitada e contenção de caminho
--- com symlink resolvido. Nenhum módulo aqui executa nada.
local M = {}

--- Remove sequências de escape ANSI/OSC/DCS/APC e caracteres de
--- controle. Texto do projeto (nome de arquivo, branch, saída de
--- tarefa, diagnóstico) é dado: nunca pode pintar a tela, mover o
--- cursor, redefinir título nem quebrar o buffer com newline.
---@param text any
---@return string
function M.display(text)
  local s = tostring(text == nil and '' or text)
  s = s:gsub('\27%][^\7\27]*\7', '') -- OSC ... BEL
  s = s:gsub('\27%][^\27]*\27\\', '') -- OSC ... ST
  s = s:gsub('\27[PX^_][^\27]*\27\\', '') -- DCS/SOS/PM/APC ... ST
  s = s:gsub('\27%[[%d;?]*[ -/]*[@-~]', '') -- CSI
  s = s:gsub('\27[ -/]*[@-~]', '') -- demais escapes de 2 bytes
  s = s:gsub('\194[\128-\159]', '·') -- C1 em UTF-8
  s = s:gsub('[%z\1-\8\10-\31\127]', '·') -- C0 (tab fica), DEL
  return s
end

---@param lines string[]
---@return string[]
function M.lines(lines)
  local out = {}
  for i, line in ipairs(lines or {}) do
    out[i] = M.display(line)
  end
  return out
end

---@param path string|nil
---@return boolean
function M.is_env_file(path)
  if type(path) ~= 'string' then
    return false
  end
  local name = path:match('[^/]+$') or path
  return name == '.env' or name == '.envrc'
    or name:match('^%.env%.') ~= nil
    or name:match('%.env$') ~= nil
end

--- Mascara o valor de uma linha KEY=valor (com ou sem export).
--- A chave fica visível; o valor nunca aparece em preview, busca,
--- log ou diagnóstico.
---@param line string
---@return string
function M.mask_env_line(line)
  local prefix, key = line:match('^(%s*export%s+)([%w_.-]+)%s*=')
  if not key then
    prefix, key = line:match('^(%s*)([%w_.-]+)%s*=')
  end
  if not key then
    -- comentário ou continuação pode carregar o valor: mascara
    -- qualquer trecho após = ou : em linha de arquivo env
    if line:match('^%s*#') and line:find('=', 1, true) then
      return (line:gsub('=.*$', '=•••'))
    end
    return line
  end
  return prefix .. key .. '=•••'
end

local secret_words = { 'token', 'password', 'passwd', 'secret',
  'api_key', 'api-key', 'apikey', 'auth', 'credential', 'private_key' }

local function looks_secret(name)
  local n = name:lower()
  for _, word in ipairs(secret_words) do
    if n:find(word, 1, true) then
      return true
    end
  end
  return false
end

--- Mascara argumento que carrega segredo (--token=..., URL com
--- credencial embutida). O restante do comando continua legível.
---@param arg string
---@return string
function M.mask_arg(arg)
  if type(arg) ~= 'string' then
    return tostring(arg)
  end
  local name = arg:match('^%-*([%w_-]+)=')
  if name and looks_secret(name) then
    return arg:match('^(.-=)') .. '•••'
  end
  local scheme = arg:match('^(%a[%w+.-]*://)[^/@]+@')
  if scheme then
    return scheme .. '•••@' .. arg:match('@(.+)$')
  end
  return arg
end

---@param cmd string[]
---@return string comando exibível sem segredo
function M.display_cmd(cmd)
  local parts = {}
  local mask_next = false
  for _, arg in ipairs(cmd or {}) do
    if mask_next then
      parts[#parts + 1] = '•••'
      mask_next = false
    else
      parts[#parts + 1] = M.display(M.mask_arg(arg))
      local flag = type(arg) == 'string' and arg:match('^%-+([%w_-]+)$')
      if flag and looks_secret(flag) then
        mask_next = true
      end
    end
  end
  return table.concat(parts, ' ')
end

--- Overrides de configuração do Git para repositório NÃO confiável.
--- O .git/config do projeto pode apontar fsmonitor, hooks, pager,
--- diff externo, credential helper, sshCommand, proxy, transporte
--- ext:: e assinatura para comandos arbitrários: rodar qualquer
--- git ali sem neutralizar isso executaria código do projeto só
--- por abrir o painel. Com workspace confiável, nada é imposto.
---@param trusted boolean
---@return string[] argumentos -c chave=valor
function M.git_safe_args(trusted)
  if trusted then
    return {}
  end
  local pairs_list = {
    { 'core.fsmonitor', 'false' },
    { 'core.hooksPath', '/dev/null/grandoj-sem-hooks' },
    { 'core.pager', 'cat' },
    { 'core.editor', 'true' },
    { 'core.sshCommand', 'ssh' },
    { 'core.gitProxy', '' },
    { 'credential.helper', '' },
    { 'protocol.ext.allow', 'never' },
    { 'commit.gpgsign', 'false' },
    { 'tag.gpgsign', 'false' },
    { 'core.alternateRefsCommand', '' },
    { 'interactive.diffFilter', 'cat' },
  }
  local args = {}
  for _, pair in ipairs(pairs_list) do
    args[#args + 1] = '-c'
    args[#args + 1] = pair[1] .. '=' .. pair[2]
  end
  return args
end

--- Escreve estado do usuário de forma privada (0600) e atômica
--- (temporário no mesmo diretório + rename): crash no meio não
--- corrompe o arquivo anterior e outro usuário local não lê
--- sessão, recentes, histórico de busca nem breakpoints.
---@param path string
---@param content string
---@return boolean
function M.write_private(path, content)
  local dir = vim.fn.fnamemodify(path, ':h')
  vim.fn.mkdir(dir, 'p')
  local tmp = ('%s.tmp-%d-%d'):format(path, vim.uv.os_getpid(),
    math.floor(vim.uv.hrtime() % 1000000000))
  local fd = vim.uv.fs_open(tmp, 'w', 384) -- 0600
  if not fd then
    return false
  end
  local ok = vim.uv.fs_write(fd, content, 0) ~= nil
  vim.uv.fs_close(fd)
  if not ok or not vim.uv.fs_rename(tmp, path) then
    vim.uv.fs_unlink(tmp)
    return false
  end
  vim.uv.fs_chmod(path, 384)
  return true
end

--- Lê arquivo de dados do projeto com teto de tamanho: JSON
--- gigante ou hostil vira erro recuperável, nunca memória cheia.
---@param path string
---@param limit integer|nil bytes (padrão 1 MiB)
---@return string|nil content, string|nil err
function M.read_limited(path, limit)
  limit = limit or 1024 * 1024
  local stat = vim.uv.fs_stat(path)
  if not stat then
    return nil, 'não existe: ' .. path
  end
  if stat.size > limit then
    return nil, ('arquivo grande demais para configuração (%d bytes): %s')
      :format(stat.size, path)
  end
  local f = io.open(path, 'r')
  if not f then
    return nil, 'não foi possível ler: ' .. path
  end
  local content = f:read('*a')
  f:close()
  return content, nil
end

---@param path string
---@return string caminho absoluto sem barra final
function M.normalize(path)
  path = vim.fn.fnamemodify(path, ':p')
  path = path:gsub('/+$', '')
  return path == '' and '/' or path
end

--- Contenção com symlink resolvido: o alvo (ou o ancestral
--- existente mais próximo, para destino ainda inexistente) precisa
--- estar dentro do root canônico. Symlink dentro do projeto
--- apontando para fora não contorna CRUD, sessão nem substituição.
---@param root string
---@param path string
---@return boolean inside, string resolved
function M.inside_root(root, path)
  local real_root = vim.uv.fs_realpath(M.normalize(root))
    or M.normalize(root)
  local target = M.normalize(path)
  local suffix = ''
  local current = target
  while true do
    local real = vim.uv.fs_realpath(current)
    if real then
      local resolved = M.normalize(real .. suffix)
      return resolved == real_root
        or resolved:sub(1, #real_root + 1) == real_root .. '/', resolved
    end
    local parent = vim.fn.fnamemodify(current, ':h')
    if parent == current then
      return false, target
    end
    suffix = '/' .. vim.fn.fnamemodify(current, ':t') .. suffix
    current = parent
  end
end

return M
