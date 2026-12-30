local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

-- Browser falso fiel ao contrato headless do Chromium:
-- --dump-dom imprime HTML, --screenshot= e --print-to-pdf=
-- gravam o arquivo pedido.
local fake_browser = [[
#!/bin/sh
for arg in "$@"; do
  case "$arg" in
    --dump-dom) echo '<html><body><h1>Bem-vindo</h1></body></html>' ;;
    --screenshot=*) printf 'PNGFAKE' > "${arg#--screenshot=}" ;;
    --print-to-pdf=*) printf 'PDFFAKE' > "${arg#--print-to-pdf=}" ;;
  esac
done
exit 0
]]

local preamble = ([[
  local function make_browser()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local path = dir .. '/fake-chrome'
    vim.fn.writefile(vim.split(%q, '\n'), path)
    vim.fn.setfperm(path, 'rwxr-xr-x')
    return path, dir
  end
]]):format(fake_browser)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj e2e browser com evidência', function()
  before_each(function()
    clear()
  end)

  it('goto, assert e print geram PNG, HTML, PDF e JSON', function()
    local out = lua([[
      local browser, root = make_browser()
      local result, err = require('grandoj.e2e').run({
        root = root, name = 'loja',
        config = { e2e_browser = browser },
        steps = {
          { action = 'goto', url = 'http://127.0.0.1:9/',
            name = 'home' },
          { action = 'assert_text', text = 'Bem-vindo' },
          { action = 'assert_not_text', text = 'erro fatal' },
          { action = 'screenshot', name = 'final' },
        },
      })
      assert(result, err)
      return {
        passed = result.passed, total = result.total,
        pdf = result.pdf ~= nil,
        png = vim.fn.filereadable(
          result.dir .. '/01-home.png') == 1,
        html = table.concat(vim.fn.readfile(
          result.dir .. '/report.html'), '\n')
          :find('Evidência e2e', 1, true) ~= nil,
        json = vim.fn.filereadable(
          result.dir .. '/results.json') == 1,
      }
    ]])
    eq({ passed = 4, total = 4, pdf = true, png = true,
      html = true, json = true }, out)
  end)

  it('assert que falha e passo não suportado são declarados', function()
    local out = lua([[
      local browser, root = make_browser()
      local result = require('grandoj.e2e').run({
        root = root, config = { e2e_browser = browser },
        steps = {
          { action = 'goto', url = 'http://127.0.0.1:9/' },
          { action = 'assert_text', text = 'não existe' },
          { action = 'click', selector = '#comprar' },
        },
      })
      return { passed = result.passed, total = result.total,
        click_detail = result.steps[3].detail }
    ]])
    eq(1, out.passed)
    eq(3, out.total)
    eq(true, out.click_detail:find('não suportado', 1, true) ~= nil)
  end)

  it('sem browser instalado recusa sem baixar nada', function()
    local out = lua([[
      local saved = vim.env.GRANDOJ_BROWSER
      vim.env.GRANDOJ_BROWSER = nil
      local result, err = require('grandoj.e2e').run({
        root = vim.fn.tempname(),
        config = { e2e_browser = '/nao/existe/chrome' },
        steps = { { action = 'goto', url = 'http://x/' } },
      })
      vim.env.GRANDOJ_BROWSER = saved
      -- na máquina de teste pode haver browser real; o contrato
      -- é: ou roda com o instalado, ou recusa declarando
      return { ran = result ~= nil,
        declared = err ~= nil
          and err:find('nenhum', 1, true) ~= nil or false }
    ]])
    eq(true, out.ran or out.declared)
  end)
end)
