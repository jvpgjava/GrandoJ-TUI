--- Detecção ampla de formatos: linguagens, configs, env, Docker,
--- Jenkinsfile e CI/CD. Usa o filetype upstream quando existe e
--- regras próprias só onde falta, sem quebrar a detecção upstream.
--- Framework/biblioteca quem conhece é o servidor da linguagem e os
--- arquivos do projeto; o editor garante filetype, root e edição.
local M = {}

-- Nome exato -> filetype (quando o upstream não cobre ou é genérico).
M.by_filename = {
  ['Dockerfile'] = 'dockerfile',
  ['Containerfile'] = 'dockerfile',
  ['Jenkinsfile'] = 'groovy',
  ['Makefile'] = 'make',
  ['CMakeLists.txt'] = 'cmake',
  ['.env'] = 'dotenv',
  ['.gitignore'] = 'gitignore',
  ['.dockerignore'] = 'gitignore',
  ['docker-compose.yml'] = 'yaml.docker-compose',
  ['docker-compose.yaml'] = 'yaml.docker-compose',
  ['compose.yml'] = 'yaml.docker-compose',
  ['compose.yaml'] = 'yaml.docker-compose',
  ['.gitlab-ci.yml'] = 'yaml.gitlab',
  ['.gitlab-ci.yaml'] = 'yaml.gitlab',
  ['pom.xml'] = 'xml',
  ['build.gradle'] = 'groovy',
  ['settings.gradle'] = 'groovy',
  ['gradle.properties'] = 'properties',
  ['application.properties'] = 'properties',
  ['nginx.conf'] = 'nginx',
  ['DESCRIPTION'] = 'r',
  ['cpanfile'] = 'perl',
  ['.envrc'] = 'dotenv',
  ['BUILD'] = 'bzl',
  ['WORKSPACE'] = 'bzl',
  ['MODULE.bazel'] = 'bzl',
  ['BUILD.bazel'] = 'bzl',
  ['Chart.yaml'] = 'yaml',
  ['playbook.yml'] = 'yaml.ansible',
  ['playbook.yaml'] = 'yaml.ansible',
}

M.by_extension = {
  properties = 'properties',
  env = 'dotenv',
  tf = 'terraform',
  tfvars = 'terraform',
  graphql = 'graphql',
  gql = 'graphql',
  proto = 'proto',
  http = 'http',
  bru = 'bru',
  rest = 'http',
  adoc = 'asciidoc',
  csv = 'csv',
  tsv = 'csv',
  jsonc = 'jsonc',
  gradle = 'groovy',
  kts = 'kotlin',
  ps1 = 'ps1',
  zsh = 'zsh',
  scala = 'scala',
  sc = 'scala',
  sbt = 'scala',
  cs = 'cs',
  php = 'php',
  rb = 'ruby',
  sql = 'sql',
  toml = 'toml',
  ini = 'dosini',
  cfg = 'dosini',
  conf = 'dosini',
  mdx = 'mdx',
  postcss = 'css',
  astro = 'astro',
  ex = 'elixir', exs = 'elixir', heex = 'heex',
  erl = 'erlang', hrl = 'erlang', hs = 'haskell', lhs = 'lhaskell',
  dart = 'dart', swift = 'swift', vue = 'vue', svelte = 'svelte',
  zig = 'zig', nim = 'nim', nimble = 'nim', cr = 'crystal',
  jl = 'julia', sol = 'solidity', prisma = 'prisma', nix = 'nix',
  ipynb = 'json', envrc = 'dotenv',
}

-- Comentário correto por filetype quando o upstream não define.
M.commentstrings = {
  dotenv = '# %s',
  properties = '# %s',
  dockerfile = '# %s',
  ['yaml.docker-compose'] = '# %s',
  ['yaml.github'] = '# %s',
  ['yaml.gitlab'] = '# %s',
  terraform = '# %s',
  http = '# %s',
  csv = '# %s',
  groovy = '// %s',
  graphql = '# %s',
  proto = '// %s',
  asciidoc = '// %s',
  astro = '<!-- %s -->',
  mdx = '{/* %s */}',
  svelte = '<!-- %s -->',
  vue = '<!-- %s -->',
  lhaskell = '-- %s',
  eelixir = '<!-- %s -->',
  crystal = '# %s', fsharp = '// %s', helm = '{{/* %s */}}',
  ['yaml.ansible'] = '# %s', prisma = '// %s', nix = '# %s',
  solidity = '// %s', zig = '// %s', nim = '# %s', julia = '# %s',
  r = '# %s', perl = '# %s', ocaml = '(* %s *)', asm = '; %s',
  bzl = '# %s',
}

---@param path string
---@return string|nil filetype regra do GrandoJ, se houver
function M.detect(path)
  local name = vim.fn.fnamemodify(path, ':t')
  local normalized = path:gsub('\\', '/')
  if normalized:match('/templates/[^/]+%.ya?ml$')
      or name == '_helpers.tpl' then
    return 'helm'
  end
  if normalized:match('/roles/[^/]+/tasks/[^/]+%.ya?ml$')
      or name:match('^playbook%.ya?ml$') then
    return 'yaml.ansible'
  end
  if normalized:match('/%.github/workflows/[^/]+%.ya?ml$') then
    return 'yaml.github'
  end
  if name:match('^Dockerfile%.') or name:match('%.dockerfile$') then
    return 'dockerfile'
  end
  if name:match('^Jenkinsfile%.') then
    return 'groovy'
  end
  if name:match('^%.env%.') or name:match('%.env$') then
    return 'dotenv'
  end
  if M.by_filename[name] then
    return M.by_filename[name]
  end
  local ext = name:match('%.([^.]+)$')
  if ext and M.by_extension[ext] then
    return M.by_extension[ext]
  end
  return nil
end

function M.setup()
  vim.filetype.add({
    filename = M.by_filename,
    extension = M.by_extension,
    pattern = {
      ['.*/%.github/workflows/.*%.ya?ml'] = 'yaml.github',
      ['Dockerfile%..*'] = 'dockerfile',
      ['.*%.dockerfile'] = 'dockerfile',
      ['Jenkinsfile%..*'] = 'groovy',
      ['%.env%..*'] = { 'dotenv', { priority = 20 } },
      ['.*%.env'] = { 'dotenv', { priority = 20 } },
      ['.*/templates/.*%.ya?ml'] = { 'helm', { priority = 20 } },
      ['.*/_helpers%.tpl'] = { 'helm', { priority = 20 } },
      ['.*/roles/.*/tasks/.*%.ya?ml'] =
        { 'yaml.ansible', { priority = 20 } },
    },
  })
  local group = vim.api.nvim_create_augroup('grandoj_filetypes', { clear = true })
  vim.api.nvim_create_autocmd('FileType', {
    group = group,
    desc = 'GrandoJ: commentstring dos formatos de configuração',
    callback = function(args)
      local cs = M.commentstrings[vim.bo[args.buf].filetype]
      if cs and (vim.bo[args.buf].commentstring == '' or vim.bo[args.buf].commentstring == '/*%s*/') then
        vim.bo[args.buf].commentstring = cs
      end
    end,
  })
end

function M.teardown()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_filetypes')
end

--- .env é editável normalmente; valor nunca vai para log/health e
--- a máscara opcional esconde o valor sem travar a edição.
---@param bufnr integer
---@param enabled boolean
function M.mask_env(bufnr, enabled)
  if not bufnr or bufnr == 0 then bufnr = vim.api.nvim_get_current_buf() end
  local ns = vim.api.nvim_create_namespace('grandoj_env_mask')
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  if not enabled then
    return 0
  end
  for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
    vim.wo[win].conceallevel = 2
    vim.wo[win].concealcursor = 'nvic'
  end
  local masked = 0
  for lnum, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    local _, value_start = line:find('^%s*export%s+[%w_.-]+%s*=%s*')
    if not value_start then
      _, value_start = line:find('^%s*[%w_.-]+%s*=%s*')
    end
    if value_start and #line > value_start then
      vim.api.nvim_buf_set_extmark(bufnr, ns, lnum - 1, value_start, {
        end_col = #line,
        conceal = '•',
      })
      masked = masked + 1
    end
  end
  return masked
end

return M
