local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local fake = vim.fn.getcwd()
  .. '/test/functional/grandoj/fake_creatingj.py'

local preamble = ([==[
  local fake = %q
  local function start_fake()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local port_file, state_file = dir .. '/port', dir .. '/state.json'
    local job = vim.fn.jobstart({ 'python3', fake, port_file, state_file })
    assert(vim.wait(5000, function()
      return vim.fn.filereadable(port_file) == 1
    end), 'CreatingJ falso não subiu')
    return {
      job = job, state_file = state_file,
      base_url = 'http://127.0.0.1:' .. vim.fn.readfile(port_file)[1],
    }
  end
  local function read_state(server)
    local f = io.open(server.state_file, 'r')
    if not f then return {} end
    local content = f:read('*a') f:close()
    local ok, data = pcall(vim.json.decode, content)
    return ok and data or {}
  end
  local function setup(server, trusted)
    for _, name in ipairs({ 'grandoj-creatingj-state.json',
        'grandoj-creatingj-session.json',
        'grandoj-ai-consent.json' }) do
      vim.uv.fs_unlink(vim.fn.stdpath('state') .. '/' .. name)
    end
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, 'p')
    vim.fn.writefile({ '{}' }, root .. '/package.json')
    vim.fn.writefile({ 'conteudo do anexo' }, root .. '/nota.txt')
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    if trusted ~= false then
      require('grandoj.workspace.trust').allow(root)
    end
    require('grandoj.core').setup({
      splash = false, layout_restore = false,
      ai = { base_url = server.base_url } })
    local ai = require('grandoj.ai')
    ai.login('joao@creatingj.dev', 'senha-falsa')
    ai.set_enabled(true, { confirm = function() return true end })
    return ai, root
  end
  local yes = function() return true end
  local no = function() return false end
]==]):format(fake)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj CreatingJ modos cota projeto agente', function()
  before_each(function()
    clear()
  end)

  it('modo e projectId associado enviados no chat', function()
    local out = lua([==[
      local server = start_fake()
      local ai = setup(server)
      local cj = require('grandoj.creatingj')
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      local panel = table.concat(ui.state().lines, '\n')
      cj.set_mode('EDU')
      -- sem associação: projectId não vai; associado: vai
      -- (liga RAG/regras do projeto no servidor)
      local root = vim.fn.getcwd()
      local function send_and_read()
        local finished = false
        ai.chat('oi', { context = 'none', root = root, callbacks = {
          on_done = function() finished = true end,
          on_error = function() finished = true end } })
        vim.wait(5000, function() return finished end)
        return read_state(server).last_chat_body
      end
      local without_project = send_and_read()
      cj.associate(root, 'proj-1', 'Projeto Existente')
      local done = false
      ai.chat('oi', { context = 'none', root = root, callbacks = {
        on_done = function() done = true end,
        on_error = function() done = true end } })
      vim.wait(5000, function() return done end)
      local state = read_state(server)
      local stat = vim.uv.fs_stat(vim.fn.stdpath('state')
        .. '/grandoj-creatingj-state.json')
      return {
        selector = panel:find('[● Padrão]', 1, true) ~= nil
          and panel:find('[○ Edu]', 1, true) ~= nil
          and panel:find('[○ Arquiteto]', 1, true) ~= nil,
        sent = state.last_chat_body
          and state.last_chat_body.assistantMode,
        project_sent = state.last_chat_body
          and state.last_chat_body.projectId,
        project_absent_before = without_project
          and without_project.projectId == nil,
        persisted = cj.mode(),
        private = stat ~= nil and stat.mode % 512 == 384,
        cycle = cj.cycle_mode(),
      }
    ]==])
    eq(true, out.selector)
    eq('EDU', out.sent)
    eq('proj-1', out.project_sent)
    eq(true, out.project_absent_before)
    eq('EDU', out.persisted)
    eq(true, out.private)
    eq('ARCHITECT', out.cycle)
  end)

  it('cota exibida logado, erro honesto sem login, health da CLI', function()
    local out = lua([==[
      local server = start_fake()
      local ai = setup(server)
      local cj = require('grandoj.creatingj')
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      local ok = ui.refresh_usage()
      local panel = table.concat(ui.state().lines, '\n')
      local health = table.concat(ai.health_lines(), '\n')
      ai.logout()
      local usage, err = cj.usage()
      return {
        ok = ok,
        shown = panel:find('cota:', 1, true) ~= nil
          and panel:find('tokens usados 1200', 1, true) ~= nil
          and panel:find('restam 48800', 1, true) ~= nil
          and panel:find('pedidos usados 3', 1, true) ~= nil
          and panel:find('restam 97', 1, true) ~= nil
          and panel:find('registros recentes: 2', 1, true) ~= nil,
        health_cli = health:find('CLI local creatingj:', 1, true)
          ~= nil and (health:find('presente', 1, true)
            or health:find('ausente no PATH', 1, true)) ~= nil,
        health_version = cj.cli_health_line({
          executable = function() return true end,
          runner = function(tokens)
            if tokens[2] == '--version' then
              return { code = 0, lines = { 'creatingj 1.2.3' } }
            end
            return { code = 1, lines = {} }
          end }):find('creatingj %-%-version: creatingj 1.2.3')
          ~= nil,
        health_status = cj.cli_health_line({
          executable = function() return true end,
          runner = function(tokens)
            if tokens[2] == 'status' then
              return { code = 0, lines = { 'ok' } }
            end
            return { code = 1, lines = {} }
          end }):find('creatingj status: ok', 1, true) ~= nil,
        health_path_fallback = cj.cli_health_line({
          executable = function() return true end,
          runner = function() return { code = 1, lines = {} } end,
        }):find('presente no PATH', 1, true) ~= nil
          and cj.cli_health_line({
            executable = function() return true end,
            runner = function() return nil end,
          }):find('--version/status não responderam', 1, true)
            ~= nil,
        no_playwright = (panel .. health):lower()
          :find('playwright', 1, true) == nil,
        err_honest = usage == nil
          and tostring(err):find('login', 1, true) ~= nil,
        cli_fake = cj.cli_present({
          executable = function() return true end }),
        cli_absent = cj.cli_present({
          executable = function() return false end }),
      }
    ]==])
    eq(true, out.ok)
    eq(true, out.shown)
    eq(true, out.health_cli)
    eq(true, out.health_version)
    eq(true, out.health_status)
    eq(true, out.health_path_fallback)
    eq(true, out.no_playwright)
    eq(true, out.err_honest)
    eq(true, out.cli_fake)
    eq(false, out.cli_absent)
  end)

  it('projeto listar criar associar ao workspace', function()
    local out = lua([==[
      local server = start_fake()
      local ai, root = setup(server)
      local cj = require('grandoj.creatingj')
      local ui = require('grandoj.ui.ai')
      local projects = cj.list_projects()
      local created = cj.create_project('Meu Projeto')
      ui.associate_project(created)
      require('grandoj.ui.layout').open_ai()
      ui.refresh()
      local panel = table.concat(ui.state().lines, '\n')
      local assoc = cj.project_for(root)
      return {
        listed = #projects == 1
          and projects[1].name == 'Projeto Existente',
        created = created.name,
        assoc_id = assoc and assoc.id,
        assoc_name = assoc and assoc.name,
        panel = panel:find('Projeto CreatingJ: Meu Projeto',
          1, true) ~= nil,
      }
    ]==])
    eq(true, out.listed)
    eq('Meu Projeto', out.created)
    eq('proj-2', out.assoc_id)
    eq('Meu Projeto', out.assoc_name)
    eq(true, out.panel)
  end)

  it('agente plano propostas política aprovar rejeitar cancelar', function()
    local out = lua([==[
      local server = start_fake()
      local ai, root = setup(server)
      local cj = require('grandoj.creatingj')
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      ui.attach_path('nota.txt')
      -- sem projeto associado recusa honesta
      local refused = ui.agent_plan('rode os testes',
        { no_prompt = true })
      ui.associate_project({ id = 'proj-1',
        name = 'Projeto Existente' })
      local ok = ui.agent_plan('rode os testes',
        { no_prompt = true })
      local panel = table.concat(ui.state().lines, '\n')
      local approved = ui.decide_proposal(1, true)
      local rejected = ui.decide_proposal(4, false)
      local cancelled = ui.cancel_agent_run()
      local state = read_state(server)
      return {
        refused = refused == false,
        ok = ok,
        proposals = #ui.state().creatingj.proposals,
        panel = panel:find('#1 RUN_COMMAND npm test', 1, true)
            ~= nil
          and panel:find('PENDING', 1, true) ~= nil
          and panel:find('motivo: rodar a suíte', 1, true) ~= nil
          and panel:find('política:', 1, true) ~= nil
          and panel:find('REQUIRES_CONFIRMATION', 1, true) ~= nil
          and panel:find('execução local confirmada', 1, true)
            ~= nil
          and panel:find('executa nesta máquina', 1, true) ~= nil
          and panel:find('[Executar aqui]', 1, true) ~= nil
          and panel:lower():find('playwright', 1, true) == nil,
        payload = state.last_agent_body ~= nil
          and state.last_agent_body.goal == 'rode os testes'
          and state.last_agent_body.includeProjectRag == true
          and state.last_agent_body.ragTopK == 5
          and state.last_agent_body.instruction == nil
          and state.last_agent_body.contextFiles == nil
          and state.last_agent_body.assistantMode == nil
          and #(state.last_agent_body.workspaceFiles or {}) == 1
          and state.last_agent_body.workspaceFiles[1].path
            == 'nota.txt'
          and state.last_agent_body.workspaceFiles[1].content
            :find('conteudo do anexo', 1, true) ~= nil,
        sorted = ui.state().creatingj.proposals[1].step_index == 1
          and ui.state().creatingj.proposals[8].step_index == 8
          and ui.state().creatingj.proposals[1].tool_name
            == 'RUN_COMMAND'
          and ui.state().creatingj.proposals[2].target_path
            == 'nota.txt',
        approved = approved, rejected = rejected,
        cancelled = cancelled,
        decisions = #(state.decisions or {}),
        first_decision = state.decisions
          and state.decisions[1].body.action,
        second_decision = state.decisions
          and state.decisions[2].body.action,
      }
    ]==])
    eq(true, out.refused)
    eq(true, out.ok)
    eq(8, out.proposals)
    eq(true, out.panel)
    eq(true, out.payload)
    eq(true, out.sorted)
    eq(true, out.approved)
    eq(true, out.rejected)
    eq(true, out.cancelled)
    eq(2, out.decisions)
    eq('APPROVE', out.first_decision)
    eq('REJECT', out.second_decision)
  end)

  it('comando só após confirmação e trust; recusas honestas', function()
    local out = lua([==[
      local server = start_fake()
      local ai, root = setup(server)
      local cj = require('grandoj.creatingj')
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      ui.associate_project({ id = 'proj-1',
        name = 'Projeto Existente' })
      ui.agent_plan('rode os testes', { no_prompt = true })
      local ran = {}
      local runner = function(tokens)
        ran[#ran + 1] = table.concat(tokens, ' ')
        return { code = 0, lines = { 'saida local ok' } }
      end
      -- sem confirmação: nada roda
      local ok_no = ui.execute_proposal(1,
        { confirm = no, runner = runner })
      -- com confirmação + trust: roda aqui, evidência local
      local ok_yes, evidence = ui.execute_proposal(1,
        { confirm = yes, runner = runner })
      -- leitura e busca locais exibidas
      local ok_read, read_ev = ui.execute_proposal(2,
        { confirm = yes, runner = runner })
      local ok_search, search_ev = ui.execute_proposal(3,
        { confirm = yes, runner = runner })
      -- WRITE_FILE sem conteúdo: não aplicável
      local ok_write, write_err = ui.execute_proposal(4,
        { confirm = yes, runner = runner })
      -- workspace não confiável: recusa antes de rodar
      local other = vim.fn.tempname()
      vim.fn.mkdir(other, 'p')
      local ok_untrusted, untrusted_err = cj.execute_local(
        ui.state().creatingj.proposals[1],
        { root = other, confirm = yes, runner = runner })
      -- comando fora da lista permitida
      ui.agent_plan('perigoso', { no_prompt = true })
      local ok_bad, bad_err = ui.execute_proposal(1,
        { confirm = yes, runner = runner })
      return {
        ok_no = ok_no, ok_yes = ok_yes,
        ran = ran,
        evidence = evidence:find('evidência local', 1, true) ~= nil
          and evidence:find('saida local ok', 1, true) ~= nil,
        read = ok_read and read_ev:find('conteudo do anexo',
          1, true) ~= nil,
        search = ok_search
          and search_ev:find('nota.txt', 1, true) ~= nil,
        write_refused = ok_write == false
          and write_err:find('sem conteúdo', 1, true) ~= nil,
        untrusted = ok_untrusted == false
          and untrusted_err:find('GrandoJTrust', 1, true) ~= nil,
        bad = ok_bad == false
          and bad_err:find('lista permitida', 1, true) ~= nil,
      }
    ]==])
    eq(false, out.ok_no)
    eq(true, out.ok_yes)
    eq({ 'npm test' }, out.ran)
    eq(true, out.evidence)
    eq(true, out.read)
    eq(true, out.search)
    eq(true, out.write_refused)
    eq(true, out.untrusted)
    eq(true, out.bad)
  end)

  it('browser e2e desktop pela CLI creatingj com --json; ausente recusa', function()
    local out = lua([==[
      local server = start_fake()
      local ai, root = setup(server)
      local ui = require('grandoj.ui.ai')
      require('grandoj.ui.layout').open_ai()
      ui.associate_project({ id = 'proj-1',
        name = 'Projeto Existente' })
      ui.agent_plan('teste tudo', { no_prompt = true })
      -- screenshot real (PNG mínimo) para virar chip anexável
      local png = vim.base64.decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=')
      local shot = io.open(root .. '/tela.png', 'wb')
      shot:write(png) shot:close()
      local ran = {}
      local runner = function(tokens)
        ran[#ran + 1] = table.concat(tokens, ' ')
        if tokens[2] == 'browser' then
          return { code = 0, lines = { vim.json.encode({
            status = 'ok', screenshot = 'tela.png' }) } }
        end
        return { code = 0, lines = { vim.json.encode({
          status = 'ok', passed = 3 }) } }
      end
      local present = function() return true end
      local absent = function() return false end
      -- CLI presente: e2e/browser/desktop executam por ela
      local ok_e2e = ui.execute_proposal(5, { confirm = yes,
        runner = runner, executable = present })
      local ok_browser, browser_ev = ui.execute_proposal(6,
        { confirm = yes, runner = runner, executable = present })
      local ok_desktop = ui.execute_proposal(7, { confirm = yes,
        runner = runner, executable = present })
      -- CLI ausente: recusa honesta nomeando a ferramenta
      local ok_absent, absent_err = ui.execute_proposal(5,
        { confirm = yes, runner = runner, executable = absent })
      -- performance sem k6: recusa honesta
      local ok_perf, perf_err = ui.execute_proposal(8,
        { confirm = yes, runner = runner, executable = absent })
      -- CLI antiga sem --json: recusa a flag e roda sem ela
      local legacy_ran = {}
      local legacy = function(tokens)
        legacy_ran[#legacy_ran + 1] = table.concat(tokens, ' ')
        for _, token in ipairs(tokens) do
          if token == '--json' then
            return { code = 2,
              lines = { 'unknown option: --json' } }
          end
        end
        return { code = 0, lines = { 'saida em texto' } }
      end
      local ok_legacy, legacy_ev = ui.execute_proposal(5,
        { confirm = yes, runner = legacy, executable = present })
      -- flag fora da lista permitida recusa
      local cj = require('grandoj.creatingj')
      local flag_refused = cj.command_allowed({ 'creatingj',
        'browser', 'snapshot', '--exec', 'x' }) == false
      -- evidência anexável ao chat para revisar e enviar:
      -- screenshot vira chip de imagem, texto vai ao campo
      ui.execute_proposal(6, { confirm = yes,
        runner = runner, executable = present })
      local attached = ui.attach_evidence({
        confirm_outside = yes, confirm_untrusted = yes })
      local chips = ui.state().attachments
      local input = table.concat(ui.state().input, '\n')
      return {
        ok_e2e = ok_e2e, ok_browser = ok_browser,
        ok_desktop = ok_desktop, ran = ran,
        absent = ok_absent == false
          and absent_err:find('CLI local creatingj', 1, true) ~= nil
          and absent_err:lower():find('playwright', 1, true) == nil,
        perf = ok_perf == false
          and perf_err:find('k6', 1, true) ~= nil,
        browser_json = browser_ev:find(
            'resultado (JSON da CLI):', 1, true) ~= nil
          and browser_ev:find('status=ok', 1, true) ~= nil
          and browser_ev:find(
            'screenshot (anexável ao chat): tela.png', 1, true)
            ~= nil,
        legacy = ok_legacy
          and #legacy_ran == 2
          and legacy_ran[2]:find('--json', 1, true) == nil
          and legacy_ev:find('não suporta --json', 1, true) ~= nil
          and legacy_ev:find('saida em texto', 1, true) ~= nil,
        flag_refused = flag_refused,
        attached = attached
          and input:find('screenshot (anexável ao chat): tela.png',
            1, true) ~= nil,
        shot_chip = #chips >= 1
          and chips[#chips].kind == 'image',
      }
    ]==])
    eq(true, out.ok_e2e)
    eq(true, out.ok_browser)
    eq(true, out.ok_desktop)
    eq({ 'creatingj e2e run login --json',
      'creatingj browser snapshot http://localhost:3000 '
        .. '--screenshot --json',
      'creatingj desktop windows --json',
      'creatingj browser snapshot http://localhost:3000 '
        .. '--screenshot --json' }, out.ran)
    eq(true, out.browser_json)
    eq(true, out.legacy)
    eq(true, out.flag_refused)
    eq(true, out.shot_chip)
    eq(true, out.absent)
    eq(true, out.perf)
    eq(true, out.attached)
  end)
end)
