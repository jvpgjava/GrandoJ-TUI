local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local fake_browser = [[
#!/bin/sh
for arg in "$@"; do
  case "$arg" in
    --dump-dom) echo '<html><body>OK</body></html>' ;;
    --screenshot=*) printf 'PNGFAKE' > "${arg#--screenshot=}" ;;
    --print-to-pdf=*) printf 'PDFFAKE' > "${arg#--print-to-pdf=}" ;;
  esac
done
exit 0
]]

local preamble = ([[
  local function fixture()
    local base = vim.fn.tempname()
    local root = base .. '/projeto'
    vim.fn.mkdir(root, 'p')
    local browser = base .. '/fake-chrome'
    vim.fn.writefile(vim.split(%q, '\n'), browser)
    vim.fn.setfperm(browser, 'rwxr-xr-x')
    return base, root, browser, base .. '/state.json'
  end
]]):format(fake_browser)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj e2e evidência local escolhida', function()
  before_each(function()
    clear()
  end)

  it('padrão do projeto, lembra escolha e cancelar não gera', function()
    local out = lua([[
      local base, root, browser, state = fixture()
      local e2e = require('grandoj.e2e')
      local prompts, chosen = {}, nil
      e2e.choose_output({ root = root, state_path = state,
        select = function(items, opts, cb)
          prompts[#prompts + 1] = opts.prompt
          prompts[#prompts + 1] = items[1].label
          cb(items[1])
        end }, function(output) chosen = output end)
      local remembered = e2e.remembered_output(root,
        { state_path = state })
      local cancelled = 'não chamou'
      e2e.choose_output({ root = root, state_path = state,
        select = function(_, _, cb) cb(nil) end },
        function(output) cancelled = output end)
      return { chosen = chosen, remembered = remembered,
        default = e2e.default_output(root),
        cancelled = cancelled, prompts = prompts,
        created = vim.uv.fs_stat(chosen) ~= nil }
    ]])
    eq(out.default, out.chosen)
    eq(out.default, out.remembered)
    eq(nil, out.cancelled)
    eq(false, out.created)
    eq(true, out.prompts[1]:find('nesta máquina', 1, true) ~= nil)
    eq(true, out.prompts[2]:find('.grandoj/evidence', 1, true)
      ~= nil)
  end)

  it('fora do projeto confirma caminho resolvido', function()
    local out = lua([[
      local base, root, browser, state = fixture()
      local e2e = require('grandoj.e2e')
      local outside = base .. '/evidencias-fora'
      local messages, denied, accepted = {}, 'não chamou', nil
      local function choose(confirm, done)
        e2e.choose_output({ root = root, state_path = state,
          select = function(items, _, cb) cb(items[3]) end,
          input = function(_, cb) cb(outside) end,
          confirm = function(message)
            messages[#messages + 1] = message
            return confirm
          end }, done)
      end
      choose(false, function(output) denied = output end)
      choose(true, function(output) accepted = output end)
      return { denied = denied, accepted = accepted,
        outside = outside, message = messages[1],
        remembered = e2e.remembered_output(root,
          { state_path = state }) }
    ]])
    eq(nil, out.denied)
    eq(out.outside, out.accepted)
    eq(out.outside, out.remembered)
    eq(true, out.message:find('fora do projeto', 1, true) ~= nil)
    eq(true, out.message:find(out.outside, 1, true) ~= nil)
    eq(true, out.message:find('Nada é enviado', 1, true) ~= nil)
  end)

  it('caminho relativo e seletor só de pastas', function()
    local out = lua([[
      local base, root, browser, state = fixture()
      vim.fn.mkdir(root .. '/saida', 'p')
      vim.fn.writefile({ 'x' }, root .. '/arquivo.txt')
      local e2e = require('grandoj.e2e')
      local relative
      e2e.choose_output({ root = root, state_path = state,
        select = function(items, _, cb) cb(items[3]) end,
        input = function(_, cb) cb('saida/evidencias') end },
        function(output) relative = output end)
      local picker = require('grandoj.ui.file_picker')
      local picked
      picker.open({ title = 'Onde salvar', directories_only = true,
        start_dir = root, project = root,
        on_pick = function(path) picked = path end })
      local st = picker.state()
      local only_dirs = true
      for _, entry in ipairs(st.visible) do
        only_dirs = only_dirs and entry.dir
      end
      local used = picker.pick_current()
      return { relative = relative,
        expected = root .. '/saida/evidencias',
        only_dirs = only_dirs, used = used, picked = picked,
        title = st.lines[1],
        button = table.concat(st.lines, '\n')
          :find('[Usar esta pasta]', 1, true) ~= nil }
    ]])
    eq(out.expected, out.relative)
    eq(true, out.only_dirs)
    eq(true, out.used)
    eq(true, out.picked:find('/projeto', 1, true) ~= nil)
    eq('Onde salvar', out.title)
    eq(true, out.button)
  end)

  it('run grava na pasta escolhida, não no padrão', function()
    local out = lua([[
      local base, root, browser, state = fixture()
      local output = base .. '/minhas-evidencias'
      local result, err = require('grandoj.e2e').run({
        root = root, output_dir = output,
        config = { e2e_browser = browser },
        steps = { { action = 'goto', url = 'http://127.0.0.1:9/',
          name = 'home' } },
      })
      assert(result, err)
      return { output = result.output_dir, dir = result.dir,
        png = vim.fn.filereadable(result.dir .. '/01-home.png') == 1,
        pdf = result.pdf ~= nil,
        default_created = vim.uv.fs_stat(
          root .. '/.grandoj/evidence') ~= nil }
    ]])
    eq(true, out.dir:sub(1, #out.output) == out.output)
    eq(true, out.png)
    eq(true, out.pdf)
    eq(false, out.default_created)
  end)
end)
