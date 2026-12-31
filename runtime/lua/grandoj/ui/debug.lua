--- Painel de debug: sessão, breakpoints, stack, variáveis,
--- watches e console. F5 continua/inicia, F10/F11/Shift+F11 steps
--- dentro do painel; ações globais nos atalhos do perfil.
local M = {}

local state = { buf = nil, line_target = {} }

local function dap()
  return require('grandoj.dap')
end

function M.refresh()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local root = require('grandoj.workspace.project').root()
  local session = dap().session()
  local lines = {}
  state.line_target = {}
  local function push(line, target)
    lines[#lines + 1] = line
    if target then state.line_target[#lines] = target end
  end
  push(('Debug de %s'):format(root))
  push('F5 iniciar/continuar · F10 step over · F11 step into · Shift+F11 step out'
    .. ' · F6 pausar · Shift+F5 parar · w watch · e avaliar · R atualiza')
  if session then
    push(('sessão: %s%s'):format(session.state,
      session.stop_reason and (' (' .. session.stop_reason .. ')') or ''))
    if session.current then
      push(('  parado em %s:%d'):format(session.current.file, session.current.line),
        { file = session.current.file, line = session.current.line })
    end
    push(('— Stack (%d) —'):format(#(session.stack or {})))
    for _, frame in ipairs(session.stack or {}) do
      push(('  %s %s:%d'):format(frame.name,
        frame.source and frame.source.path or '?', frame.line or 0),
        frame.source and { file = frame.source.path, line = frame.line } or nil)
    end
    push(('— Variáveis (%d) —'):format(#(session.variables or {})))
    for _, var in ipairs(session.variables or {}) do
      push(('  %s = %s%s'):format(var.name, var.value,
        var.type and (' (' .. var.type .. ')') or ''))
    end
    local watches = dap().list_watches()
    if #watches > 0 then
      push(('— Watches (%d) —'):format(#watches))
      for _, expr in ipairs(watches) do
        push(('  %s = %s'):format(expr,
          (session.watch_values or {})[expr] or '...'))
      end
    end
    push('— Console —')
    for _, line in ipairs(session.console or {}) do
      push('  ' .. line)
    end
  else
    push('nenhuma sessão ativa')
    push('[Depurar] clique inicia · Shift+F9/F5 também · [×] fecha')
    push('adaptador ausente vira diagnóstico com instrução, sem download automático')
  end
  local bps = dap().list_breakpoints(root)
  push(('— Breakpoints (%d) — Ctrl+F8 alterna no editor'):format(#bps))
  for _, bp in ipairs(bps) do
    push(('  ● %s:%d'):format(vim.fn.fnamemodify(bp.file, ':~:.'), bp.line),
      { file = bp.file, line = bp.line })
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[buf].modifiable = false
  require('grandoj.ui.layout').update_winbar()
end

local function start_with(config, file, root)
  local ok, err = dap().start({ config = config, file = file, root = root })
  if not ok then
    require('grandoj.ui.layout').notify(tostring(err), vim.log.levels.WARN)
    require('grandoj.ui.layout').open_bottom('debug')
    return false
  end
  require('grandoj.ui.layout').open_bottom('debug')
  return true
end

function M.start_or_continue()
  if dap().session() then
    return dap().continue()
  end
  require('grandoj.ui.layout').focus_editor()
  local file = vim.api.nvim_buf_get_name(0)
  local root = require('grandoj.workspace.project').find_root(
    file ~= '' and file or nil)
  -- .grandoj/launch.json (só em workspace confiável) vira escolha
  -- de verdade; sem ele, o adaptador da linguagem decide
  local configs, err = dap().launch_configs(root)
  if err then
    require('grandoj.ui.layout').notify(tostring(err), vim.log.levels.WARN)
    require('grandoj.ui.layout').open_bottom('debug')
    return false
  end
  if configs and #configs > 0 then
    local items = {}
    for _, cfg in ipairs(configs) do
      items[#items + 1] = cfg
    end
    items[#items + 1] = { name = 'Padrão do adaptador da linguagem',
      __grandoj_default = true }
    vim.ui.select(items, {
      prompt = 'Configuração de debug (.grandoj/launch.json):',
      format_item = function(cfg)
        if cfg.__grandoj_default then
          return cfg.name
        end
        return ('%s (%s/%s)'):format(cfg.name or 'sem nome',
          tostring(cfg.type), tostring(cfg.request))
      end,
    }, function(choice)
      if not choice then
        return
      end
      start_with(choice.__grandoj_default and nil or choice, file, root)
    end)
    return true
  end
  return start_with(nil, file, root)
end

---@param pos table getmousepos()
function M.click(pos)
  if pos.line > 0 and state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and pos.line <= vim.api.nvim_buf_line_count(state.buf) then
    if vim.api.nvim_win_is_valid(pos.winid) then
      vim.api.nvim_set_current_win(pos.winid)
      vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
    end
    local target = state.line_target[pos.line]
    if target and target.file then
      require('grandoj.ui.layout').focus_editor()
      vim.cmd('edit ' .. vim.fn.fnameescape(target.file))
      pcall(vim.api.nvim_win_set_cursor, 0, { target.line, 0 })
    end
  end
end

---@param buf integer
function M.attach(buf)
  state.buf = buf
  local opts = { buffer = buf, silent = true, nowait = true }
  local function map(key, fn, desc)
    vim.keymap.set('n', key, fn,
      vim.tbl_extend('force', opts, { desc = desc }))
  end
  map('<CR>', function()
    local target = state.line_target[vim.api.nvim_win_get_cursor(0)[1]]
    if target and target.file then
      require('grandoj.ui.layout').focus_editor()
      vim.cmd('edit ' .. vim.fn.fnameescape(target.file))
      pcall(vim.api.nvim_win_set_cursor, 0, { target.line, 0 })
    end
  end, 'GrandoJ Debug: ir ao local')
  -- clique: roteador central em ui/mouse.lua (primeiro clique age)
  map('<F5>', function() M.start_or_continue() end, 'GrandoJ Debug: iniciar/continuar')
  map('<S-F5>', function() dap().disconnect() M.refresh() end, 'GrandoJ Debug: parar')
  map('<F6>', function() dap().pause() end, 'GrandoJ Debug: pausar')
  map('<F10>', function() dap().step_over() end, 'GrandoJ Debug: step over')
  map('<F11>', function() dap().step_into() end, 'GrandoJ Debug: step into')
  map('<S-F11>', function() dap().step_out() end, 'GrandoJ Debug: step out')
  map('w', function()
    vim.ui.input({ prompt = 'Watch: ' }, function(expr)
      if expr and expr ~= '' then
        dap().add_watch(expr)
        M.refresh()
      end
    end)
  end, 'GrandoJ Debug: adicionar watch')
  map('e', function()
    vim.ui.input({ prompt = 'Avaliar: ' }, function(expr)
      if expr and expr ~= '' then
        dap().evaluate(expr)
      end
    end)
  end, 'GrandoJ Debug: avaliar expressão')
  map('R', function() M.refresh() end, 'GrandoJ Debug: atualizar')
  map('q', function()
    require('grandoj.ui.layout').close_bottom()
  end, 'GrandoJ Debug: fechar painel')
end

function M.state()
  return { line_target = state.line_target }
end

function M.teardown()
  state.buf = nil
  state.line_target = {}
end

return M
