local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it, before_each = t.describe, t.it, t.before_each
local clear, fn, eq = n.clear, n.fn, t.eq
local api = n.api

describe('GrandoJ TUI GJ02', function()
  before_each(clear)

  it('bootstrap define versao propria', function()
    -- harness usa -u NONE: carrega o plugin de bootstrap explicitamente
    api.nvim_command('runtime plugin/grandoj.lua')
    eq('0.1.0-dev', api.nvim_get_var('grandoj_version'))
    eq('Neovim v0.13.0', api.nvim_get_var('grandoj_base'))
  end)

  it('stdpath usa appname grandoj por padrao', function()
    for _, what in ipairs({ 'config', 'data', 'cache', 'state' }) do
      local path = fn.stdpath(what)
      eq(true, path:match('grandoj') ~= nil, what .. ': ' .. path)
      eq(nil, path:match('/nvim$'))
    end
  end)

  it('modulo grandoj expoe versao', function()
    eq('0.1.0-dev', fn.luaeval("require('grandoj').version"))
  end)
end)
