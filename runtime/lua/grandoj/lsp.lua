--- LSP do GrandoJ sobre o cliente upstream (vim.lsp).
--- Servidor conhecido só inicia se o binário já existir: instalação
--- nunca é automática. Servidor configurado pelo projeto
--- (.grandoj/lsp.json) só roda em workspace confiável (GJ03).
local M = {}

-- Servidores conhecidos: configuração, não promessa de suporte
-- completo da linguagem (Java/Spring profundo é a GJ10).
M.known = {
  jdtls = {
    cmd = { 'jdtls' },
    filetypes = { 'java' },
    -- o jdtls importa e constrói o projeto: só em workspace
    -- confiável; a configuração completa vem de grandoj.java
    requires_trust = true,
    install = 'instale o Eclipse JDT LS e deixe o comando jdtls no PATH',
  },
  typescript = {
    cmd = { 'typescript-language-server', '--stdio' },
    filetypes = { 'typescript', 'typescriptreact', 'javascript', 'javascriptreact' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale typescript-language-server (npm) e deixe-o no PATH',
  },
  angular = {
    cmd = { 'ngserver', '--stdio' },
    filetypes = { 'htmlangular', 'html', 'typescript', 'typescriptreact' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale @angular/language-server e deixe o comando ngserver no PATH',
  },
  python = {
    cmd = { 'pyright-langserver', '--stdio' },
    filetypes = { 'python' },
    install = 'instale o pyright e deixe pyright-langserver no PATH',
  },
  pylsp = {
    cmd = { 'pylsp' },
    filetypes = { 'python' },
    install = 'alternativa: pip install python-lsp-server (comando pylsp)',
  },
  rust = {
    cmd = { 'rust-analyzer' },
    filetypes = { 'rust' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale o rust-analyzer e deixe-o no PATH',
  },
  go = {
    cmd = { 'gopls' },
    filetypes = { 'go', 'gomod' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale o gopls e deixe-o no PATH',
  },
  lua = {
    cmd = { 'lua-language-server' },
    filetypes = { 'lua' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale o lua-language-server e deixe-o no PATH',
  },
  kotlin = {
    cmd = { 'kotlin-language-server' },
    filetypes = { 'kotlin' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale o kotlin-language-server e deixe-o no PATH',
  },
  clangd = {
    cmd = { 'clangd' },
    filetypes = { 'c', 'cpp', 'objc', 'objcpp', 'cuda' },
    requires_trust = true, -- lê compile_commands/.clangd do projeto
    install = 'instale o clangd e deixe-o no PATH',
  },
  csharp = {
    cmd = { 'csharp-ls' },
    filetypes = { 'cs' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale o csharp-ls (dotnet tool) e deixe-o no PATH',
  },
  omnisharp = {
    cmd = { 'OmniSharp', '--languageserver' },
    filetypes = { 'cs' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'alternativa: instale o OmniSharp e deixe-o no PATH',
  },
  php = {
    cmd = { 'intelephense', '--stdio' },
    filetypes = { 'php' },
    install = 'instale o intelephense (npm) e deixe-o no PATH',
  },
  ruby = {
    cmd = { 'ruby-lsp' },
    filetypes = { 'ruby' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale a gem ruby-lsp e deixe ruby-lsp no PATH',
  },
  scala = {
    cmd = { 'metals' },
    filetypes = { 'scala', 'sbt' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale o Metals e deixe o comando metals no PATH',
  },
  yaml = {
    cmd = { 'yaml-language-server', '--stdio' },
    settings = { yaml = { schemaStore = { enable = false },
      schemas = {} } },
    filetypes = { 'yaml', 'yaml.docker-compose', 'yaml.github', 'yaml.gitlab' },
    install = 'instale yaml-language-server (npm) e deixe-o no PATH',
  },
  json = {
    cmd = { 'vscode-json-language-server', '--stdio' },
    settings = { json = { schemaDownload = { enable = false } } },
    filetypes = { 'json', 'jsonc' },
    install = 'instale vscode-langservers-extracted (npm) e deixe-o no PATH',
  },
  docker = {
    cmd = { 'docker-langserver', '--stdio' },
    filetypes = { 'dockerfile' },
    install = 'instale dockerfile-language-server-nodejs (npm) e deixe docker-langserver no PATH',
  },
  terraform = {
    cmd = { 'terraform-ls', 'serve' },
    filetypes = { 'terraform' },
    requires_trust = true, -- importa/constroi/carrega o projeto
    install = 'instale o terraform-ls e deixe-o no PATH',
  },
  bash = {
    cmd = { 'bash-language-server', 'start' },
    filetypes = { 'sh', 'bash', 'zsh' },
    install = 'instale bash-language-server (npm) e deixe-o no PATH',
  },
  html = {
    cmd = { 'vscode-html-language-server', '--stdio' },
    filetypes = { 'html' },
    install = 'instale vscode-langservers-extracted (npm) e deixe-o no PATH',
  },
  css = {
    cmd = { 'vscode-css-language-server', '--stdio' },
    filetypes = { 'css', 'scss', 'less' },
    install = 'instale vscode-langservers-extracted (npm) e deixe-o no PATH',
  },
  xml = {
    cmd = { 'lemminx' },
    filetypes = { 'xml' },
    requires_trust = true, -- pode baixar schema remoto do arquivo
    install = 'instale o LemMinx e deixe o comando lemminx no PATH',
  },
  groovy = {
    cmd = { 'groovy-language-server' },
    filetypes = { 'groovy' },
    install = 'instale o groovy-language-server e deixe-o no PATH (Jenkinsfile edita sem ele)',
  },
  vue = {
    cmd = { 'vue-language-server', '--stdio' },
    filetypes = { 'vue' }, requires_trust = true,
    install = 'instale @vue/language-server (npm) e deixe vue-language-server no PATH',
  },
  svelte = {
    cmd = { 'svelteserver', '--stdio' },
    filetypes = { 'svelte' }, requires_trust = true,
    install = 'instale svelte-language-server (npm) e deixe svelteserver no PATH',
  },
  astro = {
    cmd = { 'astro-ls', '--stdio' },
    filetypes = { 'astro' }, requires_trust = true,
    install = 'instale @astrojs/language-server (npm) e deixe astro-ls no PATH',
  },
  deno = {
    cmd = { 'deno', 'lsp' },
    filetypes = { 'typescript', 'typescriptreact', 'javascript', 'javascriptreact' },
    requires_trust = true, only_with = { 'deno.json', 'deno.jsonc' },
    install = 'instale o Deno (traz deno lsp)',
  },
  dart = {
    cmd = { 'dart', 'language-server', '--protocol=lsp' },
    filetypes = { 'dart' }, requires_trust = true,
    install = 'instale o Dart/Flutter SDK e deixe dart no PATH',
  },
  swift = {
    cmd = { 'sourcekit-lsp' },
    filetypes = { 'swift' }, requires_trust = true,
    install = 'instale o toolchain Swift (sourcekit-lsp)',
  },
  elixir = {
    cmd = { 'elixir-ls' },
    filetypes = { 'elixir', 'eelixir', 'heex' }, requires_trust = true,
    install = 'instale o ElixirLS e deixe elixir-ls no PATH',
  },
  erlang = {
    cmd = { 'erlang_ls' },
    filetypes = { 'erlang' }, requires_trust = true,
    install = 'instale o erlang_ls e deixe-o no PATH',
  },
  haskell = {
    cmd = { 'haskell-language-server-wrapper', '--lsp' },
    filetypes = { 'haskell', 'lhaskell' }, requires_trust = true,
    install = 'instale o Haskell Language Server via ghcup',
  },
  toml = {
    cmd = { 'taplo', 'lsp', 'stdio' },
    filetypes = { 'toml' },
    install = 'instale o taplo e deixe-o no PATH',
  },
  sql = {
    cmd = { 'sqls' },
    filetypes = { 'sql' },
    install = 'instale o sqls e deixe-o no PATH',
  },
  markdown = {
    cmd = { 'marksman', 'server' },
    filetypes = { 'markdown', 'mdx' },
    install = 'instale o marksman e deixe-o no PATH',
  },
  powershell = {
    cmd = { 'pwsh', '-NoLogo', '-NoProfile', '-Command',
      'Import-Module PowerShellEditorServices; Start-EditorServices -Stdio' },
    filetypes = { 'ps1' }, requires_trust = true,
    install = 'instale o PowerShell + módulo PowerShellEditorServices',
  },
  cmake = {
    cmd = { 'cmake-language-server' },
    filetypes = { 'cmake' },
    install = 'instale cmake-language-server (pip) e deixe-o no PATH',
  },
  eslint = {
    cmd = { 'vscode-eslint-language-server', '--stdio' },
    filetypes = { 'javascript', 'javascriptreact', 'typescript',
      'typescriptreact', 'vue', 'svelte' },
    requires_trust = true, only_with = { 'eslint.config.js',
      'eslint.config.mjs', '.eslintrc.json', '.eslintrc.js' },
    install = 'instale vscode-langservers-extracted (npm)',
  },
  zig = { cmd = { 'zls' }, filetypes = { 'zig' },
    install = 'instale o zls e deixe-o no PATH' },
  nim = { cmd = { 'nimlangserver' }, filetypes = { 'nim' },
    install = 'instale o nimlangserver e deixe-o no PATH' },
  crystal = { cmd = { 'crystalline' }, filetypes = { 'crystal' },
    install = 'instale o crystalline e deixe-o no PATH' },
  julia = { cmd = { 'julia', '--project=@.', '-e',
      'using LanguageServer; runserver()' },
    filetypes = { 'julia' }, requires_trust = true,
    install = 'instale o LanguageServer.jl no ambiente Julia' },
  r = { cmd = { 'R', '--slave', '-e', 'languageserver::run()' },
    filetypes = { 'r' }, requires_trust = true,
    install = 'instale o pacote R languageserver' },
  perl = { cmd = { 'perlnavigator', '--stdio' },
    filetypes = { 'perl' },
    install = 'instale o perlnavigator (npm) e deixe-o no PATH' },
  ocaml = { cmd = { 'ocamllsp' }, filetypes = { 'ocaml', 'dune' },
    install = 'instale o ocaml-lsp-server (opam) e deixe-o no PATH' },
  fsharp = { cmd = { 'fsautocomplete', '--background-service-enabled' },
    filetypes = { 'fsharp' },
    install = 'instale o FsAutoComplete (dotnet tool)' },
  solidity = { cmd = { 'solidity-language-server', '--stdio' },
    filetypes = { 'solidity' }, requires_trust = true,
    install = 'instale @nomicfoundation/solidity-language-server (npm)' },
  asm = { cmd = { 'asm-lsp' }, filetypes = { 'asm' },
    install = 'instale o asm-lsp e deixe-o no PATH' },
  prisma = { cmd = { 'prisma-language-server', '--stdio' },
    filetypes = { 'prisma' },
    install = 'instale @prisma/language-server (npm)' },
  graphql = { cmd = { 'graphql-ls', 'server', '-m', 'stream' },
    filetypes = { 'graphql' },
    install = 'instale graphql-language-service-cli (npm)' },
  proto = { cmd = { 'protols' }, filetypes = { 'proto' },
    install = 'instale o protols e deixe-o no PATH' },
  tailwind = { cmd = { 'tailwindcss-language-server', '--stdio' },
    filetypes = { 'html', 'css', 'javascript', 'typescript',
      'javascriptreact', 'typescriptreact', 'vue', 'svelte' },
    requires_trust = true,
    only_with = { 'tailwind.config.js', 'tailwind.config.ts',
      'tailwind.config.mjs', 'tailwind.config.cjs' },
    install = 'instale @tailwindcss/language-server (npm)' },
  helm = { cmd = { 'helm_ls', 'serve' }, filetypes = { 'helm' },
    install = 'instale o helm-ls e deixe-o no PATH' },
  ansible = { cmd = { 'ansible-language-server', '--stdio' },
    filetypes = { 'yaml.ansible' }, requires_trust = true,
    install = 'instale @ansible/ansible-language-server (npm)' },
  bazel = { cmd = { 'starlark-language-server' },
    filetypes = { 'bzl' },
    install = 'instale um servidor Starlark/Bazel e deixe-o no PATH' },
  nix = { cmd = { 'nil' }, filetypes = { 'nix' },
    install = 'instale o nil (ou nixd via registro do usuário)' },
}

local config = {}
local statuses = {} -- [nome@root] = { state, detail, root, name }
local notified = {}

local function notify(msg, level)
  require('grandoj.ui.layout').notify(msg, level)
end

local function set_status(name, root, state, detail)
  statuses[name .. '@' .. root] = { name = name, root = root, state = state, detail = detail }
end

---@return table[] estados conhecidos (rodando, ausente, bloqueado, falhou)
function M.statuses()
  local out = {}
  for _, status in pairs(statuses) do
    out[#out + 1] = status
  end
  table.sort(out, function(a, b)
    return (a.name .. a.root) < (b.name .. b.root)
  end)
  return out
end

--- Servidores definidos pelo projeto em .grandoj/lsp.json.
--- Retorna tabela vazia se o arquivo não existir ou for inválido.
local function string_list(value, cap)
  if type(value) ~= 'table' or #value == 0 or #value > (cap or 32) then
    return nil
  end
  local out = {}
  for _, item in ipairs(value) do
    if type(item) ~= 'string' or item == '' or item:find('%z') then
      return nil
    end
    out[#out + 1] = item
  end
  return out
end

local function project_servers(root)
  local path = root .. '/.grandoj/lsp.json'
  if vim.fn.filereadable(path) ~= 1 then
    return {}, false
  end
  local content = require('grandoj.security').read_limited(path)
  local ok, decoded = false, nil
  if content then
    ok, decoded = pcall(vim.json.decode, content)
  end
  if not ok or type(decoded) ~= 'table' or type(decoded.servers) ~= 'table' then
    return {}, true
  end
  local servers = {}
  local count = 0
  for name, spec in pairs(decoded.servers) do
    count = count + 1
    if count > 32 then
      break
    end
    if type(name) == 'string' and name:match('^[%w][%w%._%-]*$')
        and type(spec) == 'table' then
      local cmd = string_list(spec.cmd, 16)
      local filetypes = string_list(spec.filetypes, 32)
      if cmd and filetypes then
        servers[name] = { cmd = cmd, filetypes = filetypes,
          from_project = true }
      end
    end
  end
  return servers, true
end

--- Todos os servidores candidatos para um root: conhecidos +
--- configuração do usuário + projeto (marcado from_project).
function M.servers_for(root)
  local servers = vim.deepcopy(M.known)
  for name, spec in pairs(config.lsp_servers or {}) do
    if type(spec) == 'table' and spec.cmd then
      local clean = vim.tbl_extend('force', servers[name] or {}, spec)
      clean.cmd = string_list(spec.cmd, 16) or clean.cmd
      if spec.filetypes ~= nil then
        clean.filetypes = string_list(spec.filetypes, 32)
          or (servers[name] and servers[name].filetypes) or {}
      end
      if type(clean.cmd) == 'table' then
        servers[name] = clean
      end
    elseif spec == false then
      servers[name] = nil
    end
  end
  local from_project, has_file = project_servers(root)
  for name, spec in pairs(from_project) do
    servers[name] = spec
  end
  return servers, has_file
end

local function on_attach(client, bufnr)
  set_status(client.name, client.config.root_dir or '', 'rodando', 'cliente ' .. client.id)
  if client:supports_method('textDocument/completion') then
    -- Completar só por ação explícita: sem autotrigger e sem
    -- roubar o Enter; aceite é decisão do usuário.
    pcall(vim.lsp.completion.enable, true, client.id, bufnr, { autotrigger = false })
  end
end

---@param bufnr integer|nil
---@return integer|nil client_id, string|nil state
function M.maybe_start(bufnr)
  if not bufnr or bufnr == 0 then bufnr = vim.api.nvim_get_current_buf() end
  if config.lsp_enabled == false or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil, 'desligado'
  end
  if require('grandoj.perf').is_large(bufnr) then
    return nil, 'arquivo grande (LSP desligado neste buffer)'
  end
  local filetype = vim.bo[bufnr].filetype
  if filetype == '' or vim.bo[bufnr].buftype ~= '' then
    return nil, 'sem filetype'
  end
  local name = vim.api.nvim_buf_get_name(bufnr)
  local root = require('grandoj.workspace.project').find_root(name ~= '' and name or nil)
  local servers = M.servers_for(root)
  local trust = require('grandoj.workspace.trust')
  local names = vim.tbl_keys(servers)
  table.sort(names)
  local absent = nil
  local blocked = nil
  local first_client = nil
  -- alternativas p/ mesmo filetype: só a primeira presente sobe
  local alternatives = { pylsp = 'python', omnisharp = 'csharp' }
  local started = {}
  for _, server_name in ipairs(names) do
    local spec = servers[server_name]
    local gated = false
    if server_name == 'angular' and not spec.from_project
        and vim.fn.filereadable(root .. '/angular.json') ~= 1 then
      gated = true -- Angular Language Service só em projeto Angular
    end
    if spec.only_with and not spec.from_project then
      gated = true
      for _, marker in ipairs(spec.only_with) do
        if vim.fn.filereadable(root .. '/' .. marker) == 1 then
          gated = false break
        end
      end
    end
    if alternatives[server_name] and started[alternatives[server_name]] then
      gated = true -- alternativa já atendida pelo servidor preferido
    end
    if gated then
      -- servidor fora do contexto deste projeto
    elseif vim.tbl_contains(spec.filetypes or {}, filetype) then
      if (spec.from_project or spec.requires_trust) and not trust.is_trusted(root) then
        -- bloqueado não impede outro servidor disponível para o
        -- mesmo filetype; o diagnóstico fica registrado
        local detail = spec.from_project
          and 'servidor do projeto em workspace não confiável; use :GrandoJTrust allow'
          or 'servidor que importa/constrói o projeto só roda em workspace'
            .. ' confiável; use :GrandoJTrust allow'
        set_status(server_name, root, 'bloqueado', detail)
        blocked = blocked or server_name
      else
        local binary = spec.cmd and spec.cmd[1]
        -- binário local do projeto (node_modules/.bin) vale com
        -- confiança: é o caminho normal de ngserver/tsserver
        local local_bin = binary and not binary:find('/', 1, true)
          and (root .. '/node_modules/.bin/' .. binary) or nil
        if local_bin and vim.fn.executable(local_bin) == 1
            and trust.is_trusted(root) then
          binary = local_bin
        end
        local resolved = binary and vim.fn.exepath(binary) or ''
        if resolved ~= '' and not trust.is_trusted(root)
            and require('grandoj.security').inside_root(root, resolved) then
          -- binário de dentro do projeto (PATH relativo ou cmd
          -- apontando para o repo) é código do projeto
          set_status(server_name, root, 'bloqueado',
            'binário dentro do projeto em workspace não confiável; '
              .. 'use :GrandoJTrust allow')
          blocked = blocked or server_name
        elseif not binary or vim.fn.executable(binary) ~= 1 then
          -- Ausente não bloqueia outro servidor disponível para o
          -- mesmo filetype; o diagnóstico fica registrado.
          local hint = spec.install or ('instale o servidor ' .. server_name .. ' e deixe-o no PATH')
          set_status(server_name, root, 'ausente', hint)
          absent = absent or { name = server_name, hint = hint }
        else
          local cmd, settings, init_options, cmd_env =
            vim.deepcopy(spec.cmd), spec.settings, spec.init_options, spec.cmd_env
          if binary ~= spec.cmd[1] then cmd[1] = binary end
          if server_name == 'angular' and not spec.from_project
              and not spec.settings then
            local angular = require('grandoj.angular').server_config(root)
            if angular then cmd = angular.cmd end
          end
          if server_name == 'jdtls' and not spec.from_project
              and not spec.settings then
            local jdtls = require('grandoj.java').jdtls_config(root)
            cmd = spec.cmd[1] == 'jdtls' and jdtls.cmd or spec.cmd
            settings, init_options, cmd_env =
              jdtls.settings, jdtls.init_options, jdtls.cmd_env
          end
          set_status(server_name, root, 'iniciando',
            require('grandoj.security').display_cmd(cmd))
          local client_id = vim.lsp.start({
            name = server_name,
            cmd = cmd,
            cmd_env = cmd_env,
            settings = settings,
            init_options = init_options,
            root_dir = root,
            capabilities = vim.lsp.protocol.make_client_capabilities(),
            on_attach = on_attach,
            on_exit = function(code)
              set_status(server_name, root, code == 0 and 'parado' or 'falhou',
                'código de saída ' .. tostring(code))
            end,
          }, { bufnr = bufnr })
          if not client_id then
            set_status(server_name, root, 'falhou', 'vim.lsp.start recusou o servidor')
          else
            -- mais de um servidor pode atender o buffer (ex.:
            -- TypeScript + Angular); inicia todos os disponíveis
            first_client = first_client or client_id
            started[server_name] = true
          end
        end
      end
    end
  end
  if first_client then
    return first_client, 'iniciando'
  end
  if blocked and not absent then
    return nil, 'bloqueado'
  end
  if absent then
    -- uma vez por sessão e servidor, curto e sem bloquear a abertura;
    -- a instrução completa fica no :GrandoJHealth
    if not notified[absent.name] then
      notified[absent.name] = true
      notify(('LSP %s ausente — como instalar: :GrandoJHealth')
        :format(absent.name), vim.log.levels.WARN)
    end
    return nil, 'ausente'
  end
  return nil, 'sem servidor conhecido para ' .. filetype
end

function M.setup(cfg)
  config = cfg or {}
  local group = vim.api.nvim_create_augroup('grandoj_lsp', { clear = true })
  if config.lsp_enabled == false then
    return
  end
  vim.api.nvim_create_autocmd('FileType', {
    group = group,
    desc = 'GrandoJ: iniciar LSP conhecido quando o binário existe',
    callback = function(args)
      M.maybe_start(args.buf)
    end,
  })
  vim.api.nvim_create_autocmd('DiagnosticChanged', {
    group = group,
    desc = 'GrandoJ: painel de problemas acompanha diagnósticos',
    callback = function()
      require('grandoj.ui.layout').refresh_problemas()
    end,
  })
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      M.maybe_start(buf)
    end
  end
end

function M.teardown()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_lsp')
  for _, client in ipairs(vim.lsp.get_clients()) do
    if statuses[client.name .. '@' .. (client.config.root_dir or '')] then
      client:stop()
    end
  end
  statuses, notified = {}, {}
end

function M.restart()
  local bufnr = vim.api.nvim_get_current_buf()
  local stopped = 0
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
    client:stop()
    stopped = stopped + 1
  end
  vim.defer_fn(function()
    M.maybe_start(bufnr)
  end, 150)
  return stopped
end

-- Pedidos síncronos com timeout: usados pelas ações e pelos testes.
local function request_sync(method, params, bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local results = vim.lsp.buf_request_sync(bufnr, method, params, 3000)
  local out = {}
  for _, response in pairs(results or {}) do
    if response.result ~= nil then
      out[#out + 1] = response.result
    end
  end
  return out
end

local function position_params(bufnr)
  return vim.lsp.util.make_position_params(0, 'utf-16')
end

local function locations_to_items(results)
  local items = {}
  for _, result in ipairs(results) do
    local locations = vim.islist(result) and result or { result }
    for _, loc in ipairs(locations) do
      local uri = loc.uri or loc.targetUri
      local range = loc.range or loc.targetSelectionRange or loc.targetRange
      if uri and range then
        items[#items + 1] = {
          filename = vim.uri_to_fname(uri),
          lnum = range.start.line + 1,
          col = range.start.character + 1,
          text = '',
        }
      end
    end
  end
  return items
end

---@return table[] itens de quickfix das referências
function M.references()
  local params = position_params()
  params.context = { includeDeclaration = true }
  local items = locations_to_items(request_sync('textDocument/references', params))
  if #items > 0 then
    vim.fn.setqflist({}, ' ', { title = 'Referências', items = items })
    vim.cmd('copen')
  else
    notify('nenhuma referência encontrada (ou servidor sem a capacidade)', vim.log.levels.WARN)
  end
  return items
end

---@return table|nil item da declaração
function M.declaration()
  local items = locations_to_items(request_sync('textDocument/definition', position_params()))
  if #items == 0 then
    return nil
  end
  local item = items[1]
  vim.cmd('edit ' .. vim.fn.fnameescape(item.filename))
  vim.api.nvim_win_set_cursor(0, { item.lnum, math.max(0, item.col - 1) })
  return item
end

--- Preview do rename: pede a edição sem aplicar.
---@param new_name string
---@return table|nil edit, table summary { files, edits, lines }
function M.rename_preview(new_name)
  local params = position_params()
  params.newName = new_name
  local results = request_sync('textDocument/rename', params)
  local edit = results[1]
  if not edit then
    return nil, { files = 0, edits = 0, lines = {} }
  end
  local lines, files, edits = {}, 0, 0
  local function count(uri, text_edits)
    files = files + 1
    edits = edits + #text_edits
    lines[#lines + 1] = ('%s: %d edição(ões)'):format(vim.fn.fnamemodify(vim.uri_to_fname(uri), ':~:.'), #text_edits)
  end
  for uri, text_edits in pairs(edit.changes or {}) do
    count(uri, text_edits)
  end
  for _, change in ipairs(edit.documentChanges or {}) do
    if change.textDocument and change.edits then
      count(change.textDocument.uri, change.edits)
    end
  end
  table.sort(lines)
  return edit, { files = files, edits = edits, lines = lines }
end

--- Edição do servidor só dentro do projeto: rename/code action
--- não escreve, cria nem apaga arquivo fora do root sem decisão
--- explícita de quem chama (opts.allow_outside).
---@param edit table
---@param opts table|nil
---@return boolean ok, string|nil err
function M.apply_edit(edit, opts)
  opts = opts or {}
  if type(edit) ~= 'table' then
    return false, 'edição inválida do servidor'
  end
  if not opts.allow_outside then
    local root = require('grandoj.workspace.project').root()
    local security = require('grandoj.security')
    local uris = {}
    for uri in pairs(edit.changes or {}) do
      uris[#uris + 1] = uri
    end
    for _, change in ipairs(edit.documentChanges or {}) do
      if type(change) == 'table' then
        if change.textDocument and change.textDocument.uri then
          uris[#uris + 1] = change.textDocument.uri
        end
        if change.uri then uris[#uris + 1] = change.uri end
        if change.oldUri then uris[#uris + 1] = change.oldUri end
        if change.newUri then uris[#uris + 1] = change.newUri end
      end
    end
    for _, uri in ipairs(uris) do
      if type(uri) ~= 'string' or uri:sub(1, 7) ~= 'file://' then
        return false, 'edição do servidor fora de arquivo local recusada'
      end
      local path = vim.uri_to_fname(uri)
      if not security.inside_root(root, path) then
        return false, 'edição do servidor fora do projeto recusada: '
          .. security.display(path)
      end
    end
  end
  vim.lsp.util.apply_workspace_edit(edit, 'utf-16')
  return true
end

---@return table[] code actions disponíveis na posição
function M.code_actions()
  local params = vim.lsp.util.make_range_params(0, 'utf-16')
  params.context = { diagnostics = vim.diagnostic.get(0) }
  local actions = {}
  for _, result in ipairs(request_sync('textDocument/codeAction', params)) do
    for _, action in ipairs(result) do
      actions[#actions + 1] = action
    end
  end
  return actions
end

function M.apply_code_action(action)
  if action.edit then
    M.apply_edit(action.edit)
  end
  if action.command then
    local clients = vim.lsp.get_clients({ bufnr = 0 })
    if clients[1] then
      clients[1]:exec_cmd(action.command)
    end
  end
  return action.title
end

local function flatten_symbols(symbols, uri, out, prefix)
  for _, symbol in ipairs(symbols or {}) do
    if type(symbol) ~= 'table' or type(symbol.name) ~= 'string' then
      goto continue
    end
    local range = symbol.range or (symbol.location and symbol.location.range)
    local symbol_uri = (symbol.location and symbol.location.uri) or uri
    local name = prefix and (prefix .. '.' .. symbol.name) or symbol.name
    if range and symbol_uri then
      out[#out + 1] = {
        kind = 'symbol',
        label = name,
        detail = symbol.detail or '',
        path = vim.uri_to_fname(symbol_uri),
        lnum = range.start.line + 1,
        col = range.start.character + 1,
      }
    end
    flatten_symbols(symbol.children, uri, out, name)
    ::continue::
  end
  return out
end

--- Símbolos do documento atual e do workspace, para a busca universal.
---@param query string
---@return table[]
function M.symbol_items(query)
  local items = {}
  if #vim.lsp.get_clients({ bufnr = 0 }) == 0 then
    return items
  end
  local uri = vim.uri_from_bufnr(0)
  for _, result in ipairs(request_sync('textDocument/documentSymbol', { textDocument = { uri = uri } })) do
    flatten_symbols(result, uri, items)
  end
  if query and query ~= '' then
    for _, result in ipairs(request_sync('workspace/symbol', { query = query })) do
      flatten_symbols(result, nil, items)
    end
  end
  local seen, unique = {}, {}
  for _, item in ipairs(items) do
    local key = item.path .. ':' .. item.lnum .. ':' .. item.label
    if not seen[key]
      and (not query or query == '' or item.label:lower():find(query:lower(), 1, true)) then
      seen[key] = true
      unique[#unique + 1] = item
    end
  end
  return unique
end

--- Linhas de diagnóstico LSP para o :GrandoJHealth.
---@return string[]
function M.health_lines()
  local lines = {}
  local clients = vim.lsp.get_clients()
  lines[#lines + 1] = 'LSP: ' .. (#clients > 0 and (#clients .. ' cliente(s) rodando') or 'nenhum cliente rodando')
  for _, status in ipairs(M.statuses()) do
    lines[#lines + 1] = require('grandoj.security').display(
      ('  %s em %s: %s (%s)'):format(status.name, status.root,
        status.state, status.detail or ''))
  end
  if #M.statuses() == 0 then
    lines[#lines + 1] = '  nenhum servidor tentado ainda; abra um arquivo de linguagem conhecida'
  end
  return lines
end

return M
