local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local function run_pkg(portable)
  return api.nvim_exec_lua(([[
    local portable = %s
    local base = (vim.fn.has('win32') == 1 and vim.fn.expand('$TEMP') or '/tmp')
      .. '/grandoj-portatil-' .. vim.fn.getpid() .. '-' .. math.floor(vim.uv.hrtime() / 1000)
    local pkg, home = base .. '/pkg', base .. '/home'
    vim.fn.mkdir(pkg .. '/bin', 'p')
    vim.fn.mkdir(home, 'p')
    local exe = vim.v.progpath
    local dst = pkg .. '/bin/' .. vim.fn.fnamemodify(exe, ':t')
    vim.uv.fs_copyfile(exe, dst)
    vim.uv.fs_chmod(dst, 493)
    if portable then vim.fn.writefile({ 'portatil' }, pkg .. '/portable') end
    local env = { HOME = home, XDG_CONFIG_HOME = home .. '/.config',
      XDG_DATA_HOME = home .. '/.local/share', XDG_STATE_HOME = home .. '/.local/state',
      XDG_CACHE_HOME = home .. '/.cache', NVIM_APPNAME = 'grandoj' }
    local out = vim.system({ dst, '--headless', '-u', 'NONE', '-i', 'NONE',
      '+lua io.write(table.concat({ vim.fn.stdpath("config"), vim.fn.stdpath("data"), vim.fn.stdpath("state"), vim.fn.stdpath("cache"), vim.env.GRANDOJ_PORTABLE_ROOT or "-" }, "|"))', '+qa!' },
      { env = env, text = true }):wait()
    local home_files = vim.fn.glob(home .. '/**', false, true)
    return { code = out.code, out = out.stdout, pkg = pkg, home = home,
      home_files = #home_files }
  ]]):format(tostring(portable)), {})
end

describe('GrandoJ modo portatil', function()
  before_each(function() clear() end)

  it('com marcador, tudo vive na pasta e nada escreve na home', function()
    local r = run_pkg(true)
    eq(0, r.code)
    local parts = vim.split(r.out, '|', { plain = true })
    eq(5, #parts)
    for i = 1, 4 do
      eq(true, vim.startswith(parts[i], r.pkg .. '/data/'))
    end
    eq(r.pkg, parts[5])
    eq(0, r.home_files)
  end)

  it('sem marcador, comportamento normal nas pastas do sistema', function()
    local r = run_pkg(false)
    eq(0, r.code)
    local parts = vim.split(r.out, '|', { plain = true })
    eq(true, vim.startswith(parts[1], r.home))
    eq('-', parts[5])
  end)
end)
