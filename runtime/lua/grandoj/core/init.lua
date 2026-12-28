--- Nucleo do GrandoJ: lifecycle idempotente, estado e ações padrão.
--- Setup repetido não duplica autocmds, comandos nem ações.
local M = {}

local state = nil

local function default_actions()
  local actions = require('grandoj.core.actions')
  local trust = require('grandoj.workspace.trust')
  local function register(action)
    local ok, err = actions.register(action)
    if not ok and not err:match('já registrada') then
      error(err)
    end
  end
  register({
    id = 'grandoj.health',
    description = 'Mostrar diagnóstico do GrandoJ',
    callback = function()
      local lines = require('grandoj.health').report()
      vim.api.nvim_echo({ { table.concat(lines, '\n') } }, true, {})
      return lines
    end,
  })
  register({
    id = 'grandoj.actions',
    description = 'Listar ações registradas',
    callback = function()
      local lines = {}
      for _, action in ipairs(actions.list()) do
        lines[#lines + 1] = ('%s - %s'):format(action.id, action.description)
      end
      vim.api.nvim_echo({ { table.concat(lines, '\n') } }, true, {})
      return lines
    end,
  })
  register({
    id = 'grandoj.trust.status',
    description = 'Mostrar confiança do workspace atual',
    context = 'workspace',
    callback = function(root)
      return trust.status(root or vim.fn.getcwd())
    end,
  })
  register({
    id = 'grandoj.trust.allow',
    description = 'Confiar no workspace atual',
    context = 'workspace',
    callback = function(root)
      return trust.allow(root or vim.fn.getcwd())
    end,
  })
  register({
    id = 'grandoj.trust.deny',
    description = 'Negar confiança ao workspace atual',
    context = 'workspace',
    callback = function(root)
      return trust.deny(root or vim.fn.getcwd())
    end,
  })
  register({
    id = 'grandoj.trust.revoke',
    description = 'Revogar decisão de confiança do workspace atual',
    context = 'workspace',
    callback = function(root)
      return trust.revoke(root or vim.fn.getcwd())
    end,
  })
end

local function create_commands()
  local actions = require('grandoj.core.actions')
  local function run(id, args)
    return actions.run(id, {
      optional_features = state.config.optional_features,
      args = args,
    })
  end
  vim.api.nvim_create_user_command('GrandoJHealth', function()
    run('grandoj.health')
  end, { desc = 'Diagnóstico do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJActions', function()
    run('grandoj.actions')
  end, { desc = 'Listar ações do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJTrust', function(cmd)
    local sub = cmd.fargs[1] or 'status'
    local root = cmd.fargs[2] or vim.fn.getcwd()
    local ids = {
      status = 'grandoj.trust.status',
      allow = 'grandoj.trust.allow',
      deny = 'grandoj.trust.deny',
      revoke = 'grandoj.trust.revoke',
    }
    if not ids[sub] then
      vim.api.nvim_echo(
        { { 'Uso: :GrandoJTrust [status|allow|deny|revoke] [caminho]', 'ErrorMsg' } },
        true,
        {}
      )
      return
    end
    local ok, result = run(ids[sub], root)
    local msg = ok and ('confiança (%s): %s'):format(sub, tostring(result))
      or ('confiança: ' .. tostring(result))
    vim.api.nvim_echo({ { msg } }, true, {})
  end, {
    nargs = '*',
    complete = function()
      return { 'status', 'allow', 'deny', 'revoke' }
    end,
    desc = 'Confiança do workspace',
  })
  vim.api.nvim_create_user_command('GrandoJLsp', function(cmd)
    local sub = cmd.fargs[1] or 'status'
    local lsp = require('grandoj.lsp')
    if sub == 'restart' then
      vim.api.nvim_echo({ { 'LSP: reiniciando ' .. lsp.restart() .. ' cliente(s)' } }, true, {})
    elseif sub == 'start' then
      local _, state = lsp.maybe_start(0)
      vim.api.nvim_echo({ { 'LSP: ' .. tostring(state) } }, true, {})
    elseif sub == 'status' then
      vim.api.nvim_echo({ { table.concat(lsp.health_lines(), '\n') } }, true, {})
    else
      vim.api.nvim_echo({ { 'Uso: :GrandoJLsp [status|start|restart]', 'ErrorMsg' } }, true, {})
    end
  end, {
    nargs = '?',
    complete = function()
      return { 'status', 'start', 'restart' }
    end,
    desc = 'Servidores LSP do GrandoJ',
  })
  local function show_float(title, lines)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].bufhidden = 'wipe'
    local width = math.min(100, vim.o.columns - 4)
    local wrapped = 0
    for _, line in ipairs(lines) do
      wrapped = wrapped + math.max(1, math.ceil(vim.fn.strdisplaywidth(line) / width))
    end
    local win = vim.api.nvim_open_win(buf, true, {
      relative = 'editor', width = width,
      height = math.min(wrapped, vim.o.lines - 4),
      col = math.floor((vim.o.columns - width) / 2),
      row = math.floor((vim.o.lines - math.min(wrapped, vim.o.lines - 4)) / 2),
      style = 'minimal', border = 'rounded', title = ' ' .. title .. ' ',
    })
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true
    for _, key in ipairs({ 'q', '<Esc>' }) do
      vim.keymap.set('n', key, '<cmd>close<CR>', { buffer = buf, silent = true })
    end
  end
  local function echo(msg, level)
    vim.api.nvim_echo({ { msg, level } }, true, {})
  end
  vim.api.nvim_create_user_command('GrandoJAngular', function(cmd)
    local angular = require('grandoj.angular')
    local sub = cmd.fargs[1] or 'info'
    local root = require('grandoj.workspace.project').root()
    if sub == 'info' or sub == 'routes' then
      show_float('Angular/TypeScript', angular.info_lines(root))
    elseif sub == 'related' then
      if vim.bo.buftype ~= '' then require('grandoj.ui.layout').focus_editor() end
      local path, err = angular.goto_related(cmd.fargs[2])
      if err then echo(err, 'WarningMsg') end
      return path
    elseif sub == 'generate' then
      local kind, name = cmd.fargs[2], cmd.fargs[3]
      if not kind or not name then
        echo('Uso: :GrandoJAngular generate component|service <nome>', 'ErrorMsg')
        return
      end
      local choice = vim.fn.confirm(
        ('Gerar %s %s neste projeto?'):format(kind, name), '&Sim\n&Não', 2)
      if choice ~= 1 then return end
      local result, err = angular.generate(kind, name, { root = root, confirm = true })
      if type(result) == 'table' and result.cmd then
        result.available = vim.fn.executable(result.cmd[1]) == 1
          or vim.uv.fs_stat(result.cmd[1]) ~= nil
        result.cwd, result.env, result.destructive = root, {}, false
        require('grandoj.ui.tasks').run_task(result)
      elseif type(result) == 'table' then
        echo('criado (template de dados, ng ausente): ' .. table.concat(result, ', '))
      else
        echo(tostring(err), 'WarningMsg')
      end
    else
      echo('Uso: :GrandoJAngular [info|routes|related [template|style|spec]|'
        .. 'generate component|service <nome>]', 'ErrorMsg')
    end
  end, { nargs = '*', desc = 'Angular e TypeScript do GrandoJ',
    complete = function() return { 'info', 'routes', 'related', 'generate' } end })
  vim.api.nvim_create_user_command('GrandoJKotlin', function(cmd)
    local kotlin = require('grandoj.kotlin')
    local sub = cmd.fargs[1] or 'info'
    local root = require('grandoj.workspace.project').root()
    if sub == 'info' then
      show_float('Kotlin/KMP', kotlin.health_lines(root))
    elseif sub == 'goto-test' then
      if vim.bo.buftype ~= '' then require('grandoj.ui.layout').focus_editor() end
      local path, err = kotlin.goto_counterpart()
      if err then echo(err, 'WarningMsg') end
      return path
    else
      echo('Uso: :GrandoJKotlin [info|goto-test]', 'ErrorMsg')
    end
  end, { nargs = '*', desc = 'Kotlin e KMP do GrandoJ',
    complete = function() return { 'info', 'goto-test' } end })
  vim.api.nvim_create_user_command('GrandoJLang', function(cmd)
    local langs = require('grandoj.langs')
    local sub = cmd.fargs[1] or 'info'
    local root = require('grandoj.workspace.project').root()
    if sub == 'info' then
      show_float('Linguagens', langs.health_lines(root))
    elseif sub == 'validate' then
      local err = langs.validate(0)
      if err then
        vim.api.nvim_win_set_cursor(0, { err.lnum, 0 })
        echo(err.message, 'WarningMsg')
      else
        echo('arquivo válido (JSON/YAML)')
      end
    elseif sub == 'format' then
      local ok, err = langs.format(0)
      echo(ok and 'formatado com prettier' or tostring(err),
        ok and nil or 'WarningMsg')
    else
      echo('Uso: :GrandoJLang [info|validate|format]', 'ErrorMsg')
    end
  end, { nargs = '*', desc = 'Demais linguagens do GrandoJ',
    complete = function() return { 'info', 'validate', 'format' } end })

  vim.api.nvim_create_user_command('GrandoJGit', function(cmd)
    local sub = cmd.fargs[1] or 'panel'
    local ui = require('grandoj.ui.git')
    local layout = require('grandoj.ui.layout')
    if sub == 'panel' or sub == 'status' then
      layout.open_bottom('git')
    elseif sub == 'commit' then
      ui.commit_editor(false)
    elseif sub == 'amend' then
      ui.commit_editor(true)
    elseif sub == 'fetch' or sub == 'pull' or sub == 'push' then
      ui.remote(sub, cmd.fargs[2] == 'force')
    elseif sub == 'log' then
      layout.open_bottom('git')
      ui.show_log()
    elseif sub == 'blame' or sub == 'history' then
      local file = vim.api.nvim_buf_get_name(0)
      if file == '' then
        echo('buffer sem arquivo', 'WarningMsg')
        return
      end
      local root = ui.root()
      local rel = root and require('grandoj.git').validate_path(root, file)
      if not rel then
        echo('arquivo fora do repositório', 'WarningMsg')
        return
      end
      layout.open_bottom('git')
      if sub == 'blame' then ui.show_blame(rel) else ui.show_history(rel) end
    elseif sub == 'branch' then
      if cmd.fargs[2] then
        local root = ui.root()
        local ok, err = root and require('grandoj.git').checkout(root, cmd.fargs[2])
        echo(ok and ('branch atual: ' .. cmd.fargs[2]) or tostring(err),
          ok and nil or 'WarningMsg')
        layout.refresh_bottom()
        layout.refresh_sidebar()
      else
        layout.open_bottom('git')
      end
    else
      echo('Uso: :GrandoJGit [panel|commit|amend|fetch|pull|push [force]|'
        .. 'log|blame|history|branch [nome]]', 'ErrorMsg')
    end
  end, { nargs = '*', desc = 'Git integrado do GrandoJ',
    complete = function()
      return { 'panel', 'commit', 'amend', 'fetch', 'pull', 'push',
        'log', 'blame', 'history', 'branch' }
    end })

  vim.api.nvim_create_user_command('GrandoJDebug', function(cmd)
    local sub = cmd.fargs[1] or 'panel'
    local dap = require('grandoj.dap')
    local ui = require('grandoj.ui.debug')
    if sub == 'panel' then
      require('grandoj.ui.layout').open_bottom('debug')
    elseif sub == 'start' or sub == 'continue' then
      ui.start_or_continue()
    elseif sub == 'stop' then
      dap.disconnect()
      ui.refresh()
    elseif sub == 'pause' then dap.pause()
    elseif sub == 'step-over' then dap.step_over()
    elseif sub == 'step-into' then dap.step_into()
    elseif sub == 'step-out' then dap.step_out()
    elseif sub == 'breakpoint' then
      local active = dap.toggle_breakpoint()
      echo(active and 'breakpoint definido' or 'breakpoint removido')
      ui.refresh()
    elseif sub == 'watch' and cmd.fargs[2] then
      dap.add_watch(table.concat(cmd.fargs, ' ', 2))
      require('grandoj.ui.layout').open_bottom('debug')
    elseif sub == 'eval' and cmd.fargs[2] then
      dap.evaluate(table.concat(cmd.fargs, ' ', 2))
    else
      echo('Uso: :GrandoJDebug [panel|start|continue|stop|pause|step-over|'
        .. 'step-into|step-out|breakpoint|watch <expr>|eval <expr>]', 'ErrorMsg')
    end
  end, { nargs = '*', desc = 'Depuração DAP do GrandoJ',
    complete = function()
      return { 'panel', 'start', 'continue', 'stop', 'pause', 'step-over',
        'step-into', 'step-out', 'breakpoint', 'watch', 'eval' }
    end })
  vim.api.nvim_create_user_command('GrandoJTests', function()
    require('grandoj.ui.layout').open_bottom('testes')
  end, { desc = 'Painel de testes do GrandoJ' })
  vim.api.nvim_create_user_command('GrandoJJava', function(cmd)
    -- módulo Java só carrega quando o comando é usado (GJ10)
    local java = require('grandoj.java')
    local sub = cmd.fargs[1] or 'panel'
    local root = require('grandoj.workspace.project').root()
    if sub == 'goto-test' or sub == 'create' or sub == 'imports'
        or sub == 'test-class' or sub == 'test-method' or sub == 'run-main' then
      -- a partir de um painel, o arquivo alvo é o do editor
      if vim.bo.buftype ~= '' then
        require('grandoj.ui.layout').focus_editor()
      end
    end
    local function echo(msg, level)
      vim.api.nvim_echo({ { msg, level } }, true, {})
    end
    local function show_lines(title, lines)
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      vim.bo[buf].modifiable = false
      vim.bo[buf].bufhidden = 'wipe'
      local width = math.min(100, vim.o.columns - 4)
      local wrapped = 0
      for _, line in ipairs(lines) do
        wrapped = wrapped + math.max(1, math.ceil(vim.fn.strdisplaywidth(line) / width))
      end
      local height = math.min(wrapped, vim.o.lines - 4)
      local win = vim.api.nvim_open_win(buf, true, {
        relative = 'editor',
        width = width,
        height = height,
        col = math.floor((vim.o.columns - width) / 2),
        row = math.floor((vim.o.lines - height) / 2),
        style = 'minimal',
        border = 'rounded',
        title = ' ' .. title .. ' ',
      })
      vim.wo[win].wrap = true
      vim.wo[win].linebreak = true
      for _, key in ipairs({ 'q', '<Esc>' }) do
        vim.keymap.set('n', key, '<cmd>close<CR>', { buffer = buf, silent = true })
      end
    end
    if sub == 'panel' or sub == 'endpoints' or sub == 'beans' then
      require('grandoj.ui.layout').open_bottom('java')
    elseif sub == 'info' then
      show_lines('Java/Spring Boot', java.health_lines(root))
    elseif sub == 'goto-test' then
      local _, err = java.goto_counterpart()
      if err then echo(err, 'WarningMsg') end
    elseif sub == 'create' then
      local kind, name = cmd.fargs[2], cmd.fargs[3]
      if not kind or not name then
        echo('Uso: :GrandoJJava create class|interface|record|enum|test <Nome>', 'ErrorMsg')
        return
      end
      local path, err = java.create_type(kind, name, { root = root })
      echo(path and ('criado: ' .. path) or tostring(err), path and nil or 'WarningMsg')
    elseif sub == 'imports' then
      local summary, err = java.organize_imports(0)
      if summary then
        echo(('imports: %d -> %d (ordenados, duplicados e não usados óbvios'
          .. ' removidos; wildcard/static ficam sem o jdtls)')
          :format(summary.before, summary.after))
      else
        echo(tostring(err), 'WarningMsg')
      end
    elseif sub == 'profile' then
      if cmd.fargs[2] == nil then
        local active = java.active_profiles(root)
        echo('perfil Spring ativo: ' .. (active ~= '' and active or '(nenhum)'))
      else
        local name = cmd.fargs[2] == 'none' and '' or cmd.fargs[2]
        local saved, err = java.set_profiles(root, name)
        echo(saved ~= nil and ('perfil Spring ativo: '
          .. (saved ~= '' and saved or '(nenhum)')) or tostring(err),
          saved ~= nil and nil or 'WarningMsg')
      end
    elseif sub == 'test-class' or sub == 'test-method' or sub == 'run-main' then
      local file = vim.api.nvim_buf_get_name(0)
      local task, err
      if sub == 'run-main' then
        task, err = java.run_main_task(root, file)
      else
        task, err = java.test_filter_task(root, file,
          { method = sub == 'test-method' and nil or false })
      end
      if not task then
        echo(tostring(err), 'WarningMsg')
        return
      end
      local tasks = require('grandoj.tasks')
      -- disponibilidade da ferramenta, como na descoberta
      task.available = vim.fn.executable(task.cmd[1]) == 1
        or vim.uv.fs_stat(task.cmd[1]) ~= nil
      task.missing = not task.available and task.cmd[1] or nil
      task.cwd, task.env, task.destructive = root, task.env or {}, false
      require('grandoj.ui.tasks').run_task(task)
    elseif sub == 'properties' then
      local info = java.detect(root)
      if #info.config_files == 0 then
        echo('nenhum application.properties/yml neste projeto', 'WarningMsg')
        return
      end
      local lines = {}
      for _, entry in ipairs(info.config_files) do
        lines[#lines + 1] = entry.name
        for _, key in ipairs(java.properties_keys_in_file(entry.file)) do
          lines[#lines + 1] = '  ' .. key.key
        end
      end
      lines[#lines + 1] = 'completar chaves conhecidas: Ctrl+X Ctrl+O no arquivo'
      show_lines('Configuração Spring', lines)
    else
      echo('Uso: :GrandoJJava [panel|info|goto-test|create <tipo> <Nome>|'
        .. 'imports|profile [nome|none]|test-class|test-method|run-main|properties]',
        'ErrorMsg')
    end
  end, {
    nargs = '*',
    complete = function(_, line)
      local parts = vim.split(line, '%s+')
      if #parts <= 2 then
        return { 'panel', 'info', 'goto-test', 'create', 'imports', 'profile',
          'test-class', 'test-method', 'run-main', 'properties' }
      elseif parts[2] == 'create' and #parts == 3 then
        return { 'class', 'interface', 'record', 'enum', 'test' }
      end
      return {}
    end,
    desc = 'Java e Spring Boot do GrandoJ',
  })
end

---@param opts table|nil configuração do usuário (ver grandoj.config)
---@return table state
function M.setup(opts)
  local config_mod = require('grandoj.config')
  local errors = {}
  if opts == nil and state == nil then
    local file_opts, file_err = config_mod.load_user_file()
    opts = file_opts
    if file_err then
      errors[#errors + 1] = file_err
    end
  end
  local config, validate_errors = config_mod.validate(opts)
  vim.list_extend(errors, validate_errors)

  local first = state == nil
  state = { config = config, errors = errors, started = true }

  vim.g.grandoj_version = require('grandoj').version
  vim.g.grandoj_base = require('grandoj').base
  vim.g.grandoj_mode = config.mode

  default_actions()
  create_commands()

  local group = vim.api.nvim_create_augroup('grandoj_core', { clear = true })
  if config.optional_features then
    vim.api.nvim_create_autocmd('FileType', {
      group = group,
      pattern = { 'properties', 'yaml' },
      desc = 'GrandoJ: completar chaves Spring em application*',
      callback = function(args)
        local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(args.buf), ':t')
        if name:match('^application.*%.properties$')
            or name:match('^application.*%.ya?ml$') then
          vim.bo[args.buf].omnifunc = "v:lua.require'grandoj.java'.complete_properties"
        end
      end,
    })
    vim.api.nvim_create_autocmd('DirChanged', {
      group = group,
      desc = 'Atualizar estado de confiança do workspace',
      callback = function()
        state.cwd = vim.fn.getcwd()
        state.trust_status = require('grandoj.workspace.trust').status(state.cwd)
      end,
    })
  end
  state.cwd = vim.fn.getcwd()
  state.trust_status = require('grandoj.workspace.trust').status(state.cwd)
  state.first_setup = first
  require('grandoj.filetypes').setup()
  require('grandoj.ui').setup(config)
  require('grandoj.keymaps').setup(config)
  require('grandoj.lsp').setup(config)
  require('grandoj.editing').setup(config)
  require('grandoj.tasks').setup(config)
  require('grandoj.ui.terminal').setup(config)
  require('grandoj.dap').setup()
  return state
end

function M.teardown()
  require('grandoj.dap').teardown()
  require('grandoj.tasks').teardown()
  require('grandoj.editing').teardown()
  require('grandoj.lsp').teardown()
  require('grandoj.filetypes').teardown()
  require('grandoj.keymaps').teardown()
  require('grandoj.ui').teardown()
  pcall(vim.api.nvim_del_augroup_by_name, 'grandoj_core')
  for _, cmd in ipairs({ 'GrandoJHealth', 'GrandoJActions', 'GrandoJTrust', 'GrandoJLsp', 'GrandoJJava', 'GrandoJAngular', 'GrandoJKotlin', 'GrandoJLang', 'GrandoJGit', 'GrandoJDebug', 'GrandoJTests' }) do
    pcall(vim.api.nvim_del_user_command, cmd)
  end
  require('grandoj.core.actions').clear()
  state = nil
end

---@return table
function M.state()
  if state == nil then
    return M.setup()
  end
  return state
end

return M
