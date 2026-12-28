local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function lua(code)
  return api.nvim_exec_lua(code, {})
end

describe('GrandoJ TUI GJ03', function()
  before_each(function()
    clear()
    api.nvim_command('runtime plugin/grandoj.lua')
  end)

  it('config padrao valida e modo lite desliga opcionais', function()
    eq('default', lua([[return require('grandoj.core').state().config.mode]]))
    eq(true, lua([[return require('grandoj.core').state().config.optional_features]]))
    lua([[require('grandoj').setup({ mode = 'lite' })]])
    eq('lite', lua([[return require('grandoj.core').state().config.mode]]))
    eq(false, lua([[return require('grandoj.core').state().config.optional_features]]))
    eq('lite', api.nvim_get_var('grandoj_mode'))
  end)

  it('config invalida usa fallback e registra diagnostico', function()
    lua([[require('grandoj').setup({ mode = 'turbo', keymap = 42, desconhecida = true })]])
    eq('default', lua([[return require('grandoj.core').state().config.mode]]))
    eq('intellij', lua([[return require('grandoj.core').state().config.keymap]]))
    eq(3, lua([[return #require('grandoj.core').state().errors]]))
    local report = table.concat(lua([[return require('grandoj.health').report()]]), '\n')
    eq(true, report:match('problemas de configuração') ~= nil)
  end)

  it('registro de acoes valida, lista e executa', function()
    eq(true, lua([[
      local actions = require('grandoj.core.actions')
      local ok = actions.register({
        id = 'teste.exemplo',
        description = 'Acao de teste',
        callback = function(args) return args + 1 end,
      })
      return ok
    ]]))
    eq(false, lua([[
      return (require('grandoj.core.actions').register({
        id = 'teste.exemplo', description = 'duplicada', callback = function() end,
      }))
    ]]))
    eq(false, lua([[
      return (require('grandoj.core.actions').register({
        id = 'ID Invalido', description = 'x', callback = function() end,
      }))
    ]]))
    eq(42, lua([[
      local ok, result = require('grandoj.core.actions').run('teste.exemplo', { args = 41 })
      assert(ok, result)
      return result
    ]]))
    local ids = lua([[
      local out = {}
      for _, a in ipairs(require('grandoj.core.actions').list()) do out[#out + 1] = a.id end
      return out
    ]])
    eq(true, vim.tbl_contains(ids, 'grandoj.health'))
    eq(true, vim.tbl_contains(ids, 'grandoj.trust.allow'))
  end)

  it('lifecycle repetido nao duplica autocmds nem acoes', function()
    lua([[require('grandoj').setup(); require('grandoj').setup()]])
    -- DirChanged + FileType properties/yaml (GJ10): estavel, sem duplicar
    eq(3, lua([[return #vim.api.nvim_get_autocmds({ group = 'grandoj_core' })]]))
    local count = lua([[return #require('grandoj.core.actions').list()]])
    lua([[require('grandoj').setup()]])
    eq(count, lua([[return #require('grandoj.core.actions').list()]]))
    lua([[require('grandoj').teardown()]])
    eq(0, lua([[return #require('grandoj.core.actions').list()]]))
    lua([[require('grandoj').setup()]])
    eq(count, lua([[return #require('grandoj.core.actions').list()]]))
  end)

  it('comandos de saude, acoes e confianca existem', function()
    eq(2, lua([[return vim.fn.exists(':GrandoJHealth')]]))
    eq(2, lua([[return vim.fn.exists(':GrandoJActions')]]))
    eq(2, lua([[return vim.fn.exists(':GrandoJTrust')]]))
    local report = table.concat(lua([[return require('grandoj.health').report()]]), '\n')
    eq(true, report:match('GrandoJ TUI 0%.1%.0%-dev') ~= nil)
    eq(true, report:match('ferramentas no PATH') ~= nil)
  end)

  it('trust: default deny, aprovacao, revogacao e symlink', function()
    local result = lua([[
      local trust = require('grandoj.workspace.trust')
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      local marker = root .. '/executou.txt'
      local fixture = root .. '/.nvim.lua'
      local f = assert(io.open(fixture, 'w'))
      f:write("local m = assert(io.open('" .. marker .. "', 'w')); m:write('sim'); m:close()\n")
      f:close()
      local function run_fixture()
        return trust.guard(root, function()
          assert(loadfile(fixture))()
          return true
        end)
      end
      local out = {}
      out.status_inicial = trust.status(root)
      out.negado = run_fixture()
      out.marcador_apos_negacao = vim.fn.filereadable(marker)
      local link = root .. '-link'
      vim.uv.fs_symlink(root, link)
      out.status_symlink = trust.status(link)
      out.negado_symlink = trust.guard(link, function() return true end)
      out.allow = trust.allow(root)
      out.status_apos_allow = trust.status(link)
      out.executou = run_fixture()
      out.marcador_apos_allow = vim.fn.filereadable(marker)
      out.revoke = trust.revoke(link)
      out.status_apos_revoke = trust.status(root)
      out.negado_apos_revoke = run_fixture()
      out.deny = trust.deny(root)
      out.status_apos_deny = trust.status(root)
      trust.revoke(root)
      vim.fn.delete(root, 'rf')
      vim.fn.delete(link)
      return out
    ]])
    eq('untrusted', result.status_inicial)
    eq(false, result.negado)
    eq(0, result.marcador_apos_negacao)
    eq('untrusted', result.status_symlink)
    eq(false, result.negado_symlink)
    eq(true, result.allow)
    eq('trusted', result.status_apos_allow)
    eq(true, result.executou)
    eq(1, result.marcador_apos_allow)
    eq(true, result.revoke)
    eq('untrusted', result.status_apos_revoke)
    eq(false, result.negado_apos_revoke)
    eq(true, result.deny)
    eq('denied', result.status_apos_deny)
  end)
end)
