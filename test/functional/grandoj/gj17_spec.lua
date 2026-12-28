local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code)
  return api.nvim_exec_lua(code, {})
end

-- Raiz do repositorio a partir do cwd da suite ou do runtime em uso.
local function repo_root()
  local candidates = {
    vim.fn.getcwd(),
    vim.fn.fnamemodify(vim.env.VIMRUNTIME or '', ':h'),
    vim.fn.fnamemodify(vim.env.VIMRUNTIME or '', ':h:h'),
    vim.fn.fnamemodify(vim.env.VIMRUNTIME or '', ':h:h:h'),
  }
  for _, dir in ipairs(candidates) do
    if dir ~= '' and vim.fn.filereadable(dir .. '/VERSION') == 1
      and vim.fn.filereadable(dir .. '/Jenkinsfile') == 1 then
      return dir
    end
  end
  return nil
end

local function read(path)
  return table.concat(vim.fn.readfile(path), '\n')
end

describe('grandoj distribuicao e jenkins', function()
  before_each(function()
    clear()
    lua([[require('grandoj.core').setup({ splash = false })]])
  end)

  it('versao tem fonte unica e bate em VERSION, Lua e binario', function()
    local root = repo_root()
    eq(true, root ~= nil)
    local version = vim.trim(read(root .. '/VERSION'))
    eq(true, version:match('^%d+%.%d+%.%d+') ~= nil)
    eq(version, lua([[return require('grandoj').version]]))
    local shown = lua([[return vim.fn.execute('version')]])
    eq(true, shown:find('GrandoJ TUI ' .. version, 1, true) ~= nil)
    eq(true, shown:find('NVIM v', 1, true) ~= nil)
    local changelog = read(root .. '/CHANGELOG.md')
    eq(true, changelog:find(version, 1, true) ~= nil)
  end)

  it('scripts de pacote existem, sao executaveis e conferem checksum', function()
    local root = repo_root()
    eq(true, root ~= nil)
    for _, script in ipairs({ 'package.sh', 'install.sh', 'uninstall.sh' }) do
      local path = root .. '/scripts/grandoj/' .. script
      eq(1, vim.fn.filereadable(path))
      eq(1, vim.fn.executable(path))
    end
    local package = read(root .. '/scripts/grandoj/package.sh')
    eq(true, package:find('sha256sum', 1, true) ~= nil)
    eq(true, package:find('dpkg-deb', 1, true) ~= nil)
    eq(true, package:find('install.sh', 1, true) ~= nil)
    -- Nenhum download silencioso no empacotamento.
    eq(nil, package:find('curl ', 1, true))
    eq(nil, package:find('wget ', 1, true))
    local install = read(root .. '/scripts/grandoj/install.sh')
    eq(true, install:find('install-manifest.txt', 1, true) ~= nil)
    local uninstall = read(root .. '/scripts/grandoj/uninstall.sh')
    eq(true, uninstall:find('install-manifest.txt', 1, true) ~= nil)
  end)

  it('pacote carrega desktop, icone e manual proprios', function()
    local root = repo_root()
    eq(true, root ~= nil)
    eq(1, vim.fn.filereadable(root .. '/runtime/org.grandoj.grandoj.desktop'))
    eq(1, vim.fn.filereadable(root .. '/runtime/grandoj.png'))
    local desktop = read(root .. '/runtime/org.grandoj.grandoj.desktop')
    eq(true, desktop:find('Exec=grandoj', 1, true) ~= nil)
    eq(true, desktop:find('Icon=grandoj', 1, true) ~= nil)
    eq(true, desktop:find('Terminal=true', 1, true) ~= nil)
  end)

  it('jenkinsfile declara agentes, sem docker e sem segredo embutido', function()
    local root = repo_root()
    eq(true, root ~= nil)
    local jenkins = read(root .. '/Jenkinsfile')
    eq(true, jenkins:find("label 'linux'", 1, true) ~= nil)
    eq(true, jenkins:find("label 'macos'", 1, true) ~= nil)
    eq(true, jenkins:find("label 'windows'", 1, true) ~= nil)
    eq(true, jenkins:find('archiveArtifacts', 1, true) ~= nil)
    eq(true, jenkins:find('sha256sum -c', 1, true) ~= nil)
    eq(true, jenkins:find('package.sh', 1, true) ~= nil)
    eq(nil, jenkins:find('docker {', 1, true))
    eq(nil, jenkins:find('password', 1, true))
    eq(nil, jenkins:find('credentials(', 1, true))
  end)
end)
