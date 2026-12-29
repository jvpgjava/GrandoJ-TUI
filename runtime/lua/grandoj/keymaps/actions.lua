--- Ações de edição e navegação chamadas pelos perfis de keymap.
--- Feature de fase futura nunca e fingida: ou aponta para o
--- equivalente nativo real, ou nasce indisponível com a fase dona.
local M = {}

local function mode()
  return vim.api.nvim_get_mode().mode:sub(1, 1)
end

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'mi', false)
end

local function clipboard_register()
  return vim.fn.has('clipboard') == 1 and '+' or '"'
end

local function notify(msg)
  vim.api.nvim_echo({ { msg, 'WarningMsg' } }, true, {})
  return msg
end

local function lsp_client()
  return #vim.lsp.get_clients({ bufnr = 0 }) > 0
end

local function save()
  if vim.api.nvim_buf_get_name(0) == '' then
    vim.ui.input({ prompt = 'Salvar como: ' }, function(path)
      if path and path ~= '' then
        vim.cmd('write ' .. vim.fn.fnameescape(path))
      end
    end)
    return 'aguardando nome do arquivo'
  end
  vim.cmd('write')
  return vim.api.nvim_buf_get_name(0)
end

local function copy()
  local reg = clipboard_register()
  if mode() == 'v' or mode() == 'V' or mode() == '\22' then
    vim.cmd(('normal! "%sy'):format(reg))
    feed('gv')
  else
    local pos = vim.api.nvim_win_get_cursor(0)
    vim.cmd(('normal! "%syy'):format(reg))
    vim.api.nvim_win_set_cursor(0, pos)
  end
  return reg
end

local function cut()
  local reg = clipboard_register()
  if mode() == 'v' or mode() == 'V' or mode() == '\22' then
    vim.cmd(('normal! "%sd'):format(reg))
  else
    vim.cmd(('normal! "%sdd'):format(reg))
  end
  return reg
end

local function paste()
  local reg = clipboard_register()
  local text = vim.fn.getreg(reg)
  if text == '' then
    return notify('nada para colar')
  end
  if mode() == 'v' or mode() == 'V' or mode() == '\22' then
    vim.cmd('normal! "_d')
  end
  vim.api.nvim_paste(text, false, -1)
  return reg
end

local function duplicate()
  if mode() == 'v' or mode() == 'V' or mode() == '\22' then
    local start_line = vim.fn.line('v')
    local end_line = vim.fn.line('.')
    if start_line > end_line then
      start_line, end_line = end_line, start_line
    end
    local lines = vim.api.nvim_buf_get_lines(0, start_line - 1, end_line, false)
    vim.api.nvim_buf_set_lines(0, end_line, end_line, false, lines)
    feed('<Esc>')
  else
    vim.cmd('copy .')
  end
  return true
end

local function delete_line()
  local row = vim.api.nvim_win_get_cursor(0)[1]
  local total = vim.api.nvim_buf_line_count(0)
  if total == 1 then
    vim.api.nvim_buf_set_lines(0, 0, 1, false, { '' })
  else
    vim.api.nvim_buf_set_lines(0, row - 1, row, false, {})
  end
  return row
end

local function move_line(direction)
  if mode() == 'v' or mode() == 'V' or mode() == '\22' then
    local cmd = direction > 0 and ":move '>+1" or ":move '<-2"
    local ok = pcall(vim.cmd, cmd)
    feed('gv=gv')
    return ok
  end
  local cmd = direction > 0 and 'move .+1' or 'move .-2'
  return pcall(vim.cmd, cmd)
end

local function comment()
  local toggle = require('vim._comment').toggle_lines
  if mode() == 'v' or mode() == 'V' or mode() == '\22' then
    local start_line = vim.fn.line('v')
    local end_line = vim.fn.line('.')
    if start_line > end_line then
      start_line, end_line = end_line, start_line
    end
    toggle(start_line, end_line, vim.api.nvim_win_get_cursor(0))
    feed('<Esc>')
  else
    local row = vim.api.nvim_win_get_cursor(0)[1]
    toggle(row, row, vim.api.nvim_win_get_cursor(0))
  end
  return true
end

local function goto_line(args)
  local line = tonumber(args)
  if line then
    vim.api.nvim_win_set_cursor(0, { math.min(line, vim.api.nvim_buf_line_count(0)), 0 })
    return line
  end
  vim.ui.input({ prompt = 'Ir para a linha: ' }, function(input)
    local target = tonumber(input or '')
    if target then
      vim.api.nvim_win_set_cursor(0, { math.min(target, vim.api.nvim_buf_line_count(0)), 0 })
    end
  end)
  return 'aguardando linha'
end

local function unavailable(id, description, capability, phase)
  return {
    id = id,
    description = description,
    capability = capability,
    enabled = false,
    unavailable = ('%s ainda não existe: chega na %s'):format(description, phase),
    callback = function()
      return notify(('%s ainda não existe: chega na %s'):format(description, phase))
    end,
  }
end

function M.register_all()
  local actions = require('grandoj.core.actions')
  local function register(action)
    local ok, err = actions.register(action)
    if not ok and not err:match('já registrada') then
      error(err)
    end
  end
  local editor = {
    { 'grandoj.editor.save', 'Salvar arquivo', save },
    { 'grandoj.editor.undo', 'Desfazer', function() vim.cmd('undo') return true end },
    { 'grandoj.editor.redo', 'Refazer', function() vim.cmd('redo') return true end },
    { 'grandoj.editor.cut', 'Recortar seleção ou linha', cut },
    { 'grandoj.editor.copy', 'Copiar seleção ou linha', copy },
    { 'grandoj.editor.paste', 'Colar', paste },
    { 'grandoj.editor.select_all', 'Selecionar tudo', function() feed('<Esc>ggVG') return true end },
    { 'grandoj.editor.duplicate_line', 'Duplicar linha ou seleção', duplicate },
    { 'grandoj.editor.delete_line', 'Excluir linha', delete_line },
    { 'grandoj.editor.move_line_up', 'Mover linha para cima', function() return move_line(-1) end },
    { 'grandoj.editor.move_line_down', 'Mover linha para baixo', function() return move_line(1) end },
    { 'grandoj.editor.comment', 'Comentar ou descomentar linha', comment },
    { 'grandoj.editor.find', 'Buscar no arquivo', function() feed('<Esc>/') return true end },
    { 'grandoj.editor.replace', 'Substituir no arquivo', function() feed('<Esc>:%s/') return true end },
    { 'grandoj.editor.goto_line', 'Ir para a linha', goto_line },
    { 'grandoj.buffer.next', 'Próximo buffer', function() return pcall(vim.cmd, 'bnext') end },
    { 'grandoj.buffer.previous', 'Buffer anterior', function() return pcall(vim.cmd, 'bprevious') end },
    { 'grandoj.search.everywhere', 'Pesquisa universal (arquivos, conteúdo, ações, recentes)',
      function() return require('grandoj.ui.search').open('everywhere') end },
    { 'grandoj.search.open_file', 'Abrir arquivo por nome (pesquisa universal)',
      function() return require('grandoj.ui.search').open('files') end },
    { 'grandoj.search.project', 'Pesquisar texto no projeto (pesquisa universal)',
      function() return require('grandoj.ui.search').open('content') end },
    { 'grandoj.search.recent', 'Arquivos recentes (pesquisa universal)',
      function() return require('grandoj.ui.search').open('recents') end },
    { 'grandoj.search.replace_project', 'Substituir no projeto com confirmação por arquivo',
      function() return require('grandoj.ui.search').replace_prompt() end },
    { 'grandoj.code.declaration', 'Ir para a declaração (LSP ou gd nativo)', function()
      if lsp_client() then
        return require('grandoj.lsp').declaration() ~= nil
      end
      feed('gd')
      return true
    end },
    { 'grandoj.code.references', 'Encontrar referências (LSP)', function()
      if not lsp_client() then
        return notify('sem servidor LSP neste buffer: veja :GrandoJHealth')
      end
      return #require('grandoj.lsp').references()
    end },
    { 'grandoj.code.rename', 'Renomear símbolo com preview (LSP)', function()
      if not lsp_client() then
        return notify('sem servidor LSP neste buffer: veja :GrandoJHealth')
      end
      vim.ui.input({ prompt = 'Novo nome: ', default = vim.fn.expand('<cword>') }, function(new_name)
        if not new_name or new_name == '' then
          return
        end
        local lsp = require('grandoj.lsp')
        local edit, summary = lsp.rename_preview(new_name)
        if not edit then
          notify('servidor não retornou edição de rename', vim.log.levels.WARN)
          return
        end
        local choice = vim.fn.confirm(
          ('Renomear para %s?\n%d edição(ões) em %d arquivo(s):\n%s'):format(
            new_name, summary.edits, summary.files, table.concat(summary.lines, '\n')),
          '&Aplicar\n&Cancelar', 2)
        if choice == 1 then
          lsp.apply_edit(edit)
        end
      end)
      return 'aguardando novo nome'
    end },
    { 'grandoj.code.hover', 'Documentação do símbolo (LSP)', function()
      if not lsp_client() then
        return notify('sem servidor LSP neste buffer: veja :GrandoJHealth')
      end
      vim.lsp.buf.hover()
      return true
    end },
    { 'grandoj.code.signature', 'Assinatura da chamada (LSP)', function()
      if not lsp_client() then
        return notify('sem servidor LSP neste buffer: veja :GrandoJHealth')
      end
      vim.lsp.buf.signature_help()
      return true
    end },
    { 'grandoj.code.complete', 'Completar código (LSP, aceite explícito)', function()
      if not lsp_client() then
        return notify('sem servidor LSP neste buffer: veja :GrandoJHealth')
      end
      vim.lsp.completion.get()
      return true
    end },
    { 'grandoj.code.symbols', 'Símbolos do documento e do projeto (LSP)', function()
      return require('grandoj.ui.search').open('symbols')
    end },
    { 'grandoj.code.problems', 'Problemas do projeto (diagnósticos)', function()
      return require('grandoj.ui.layout').open_bottom('problemas')
    end },
    { 'grandoj.code.next_problem', 'Próximo problema', function()
      vim.diagnostic.jump({ count = 1, float = true })
      return true
    end },
    { 'grandoj.code.prev_problem', 'Problema anterior', function()
      vim.diagnostic.jump({ count = -1, float = true })
      return true
    end },
    { 'grandoj.lsp.restart', 'Reiniciar servidor LSP do buffer', function()
      return require('grandoj.lsp').restart()
    end },
    { 'grandoj.editing.snippet', 'Expandir snippet do usuário', function()
      return require('grandoj.editing').expand_snippet()
    end },
    { 'grandoj.editing.select_parent', 'Selecionar bloco estrutural (Tree-sitter)', function()
      return require('grandoj.editing').select_parent()
    end },
    { 'grandoj.env.mask', 'Alternar máscara de valores do .env', function()
      local buf = vim.api.nvim_get_current_buf()
      vim.b[buf].grandoj_env_masked = not vim.b[buf].grandoj_env_masked
      return require('grandoj.filetypes').mask_env(buf, vim.b[buf].grandoj_env_masked)
    end },
    { 'grandoj.code.quickfix', 'Correções rápidas (code action ou diagnóstico)', function()
      if lsp_client() then
        local lsp = require('grandoj.lsp')
        local actions = lsp.code_actions()
        if #actions == 0 then
          return notify('nenhuma correção rápida disponível aqui')
        end
        vim.ui.select(actions, {
          prompt = 'Correção rápida:',
          format_item = function(action) return action.title end,
        }, function(action)
          if action then
            lsp.apply_code_action(action)
          end
        end)
        return #actions
      end
      vim.diagnostic.open_float()
      return true
    end },
    { 'grandoj.code.format', 'Formatar (LSP, formatador externo ou indentação)', function()
      if lsp_client() then
        vim.lsp.buf.format()
        return 'lsp'
      end
      local ok = require('grandoj.langs').format()
      if ok then return 'formatador externo' end
      local ft = vim.bo.filetype
      if ft == 'python' or ft:match('^yaml') or ft == 'make'
          or ft == 'dotenv' or ft == 'properties' then
        notify('sem LSP/formatador para ' .. ft
          .. '; indentação automática não é segura aqui', vim.log.levels.WARN)
        return nil
      end
      local pos = vim.api.nvim_win_get_cursor(0)
      vim.cmd('normal! gg=G')
      vim.api.nvim_win_set_cursor(0, pos)
      return 'indentação nativa'
    end },
    { 'grandoj.terminal.toggle', 'Alternar terminal inferior', function()
      return require('grandoj.ui.layout').toggle_bottom('terminal')
    end },
    { 'grandoj.terminal.new', 'Nova sessão de terminal nomeada', function(name)
      return require('grandoj.ui.terminal').new_session(name).name
    end },
    { 'grandoj.terminal.next', 'Próxima sessão de terminal', function()
      return require('grandoj.ui.terminal').cycle(1).name
    end },
    { 'grandoj.terminal.previous', 'Sessão de terminal anterior', function()
      return require('grandoj.ui.terminal').cycle(-1).name
    end },
    { 'grandoj.terminal.close', 'Fechar sessão de terminal atual', function()
      return require('grandoj.ui.terminal').close_session()
    end },
    { 'grandoj.tasks.run', 'Executar projeto ou testes (tarefa principal)', function()
      local run = require('grandoj.ui.tasks').run_main()
      return run and run.task.name or nil
    end },
    { 'grandoj.tasks.build', 'Build do projeto', function()
      local run = require('grandoj.ui.tasks').run_kind('build')
      return run and run.task.name or nil
    end },
    { 'grandoj.tasks.test', 'Rodar testes do projeto', function()
      local run = require('grandoj.ui.tasks').run_kind('test')
      return run and run.task.name or nil
    end },
    { 'grandoj.tasks.test_file', 'Rodar teste do arquivo atual', function()
      local run = require('grandoj.ui.tasks').run_test_file()
      return run and run.task.name or nil
    end },
    { 'grandoj.tasks.cancel', 'Cancelar tarefa em execução', function()
      return require('grandoj.tasks').cancel()
    end },
    { 'grandoj.tasks.repeat', 'Repetir última tarefa', function()
      return require('grandoj.ui.tasks').repeat_last()
    end },
    { 'grandoj.tasks.panel', 'Painel de tarefas, build e testes', function()
      return require('grandoj.ui.layout').open_bottom('tarefas')
    end },
    { 'grandoj.java.panel', 'Painel Java/Spring (endpoints e beans)', function()
      return require('grandoj.ui.layout').open_bottom('java')
    end },
    { 'grandoj.java.goto_test', 'Alternar classe e teste correspondente', function()
      if vim.bo.buftype ~= '' then
        require('grandoj.ui.layout').focus_editor()
      end
      local path, err = require('grandoj.java').goto_counterpart()
      if err then
        return notify(err, vim.log.levels.WARN)
      end
      return path
    end },
    { 'grandoj.java.create', 'Criar classe/interface/record/enum/teste Java', function()
      local kinds = { 'class', 'interface', 'record', 'enum', 'test' }
      vim.ui.select(kinds, { prompt = 'Tipo:' }, function(kind)
        if not kind then
          return
        end
        vim.ui.input({ prompt = 'Nome (pode ser pacote.Nome): ' }, function(name)
          if name and name ~= '' then
            local path, err = require('grandoj.java').create_type(kind, name)
            notify(path and ('criado: ' .. path) or tostring(err),
              path and vim.log.levels.INFO or vim.log.levels.WARN)
          end
        end)
      end)
      return 'aguardando tipo e nome'
    end },
    { 'grandoj.java.organize_imports', 'Organizar imports Java (básico, sem LSP)', function()
      local summary, err = require('grandoj.java').organize_imports(0)
      if not summary then
        return notify(tostring(err), vim.log.levels.WARN)
      end
      notify(('imports: %d -> %d'):format(summary.before, summary.after))
      return summary.after
    end },
    { 'grandoj.java.test_method', 'Rodar teste do método atual (Java)', function()
      local root = require('grandoj.workspace.project').root()
      local file = vim.api.nvim_buf_get_name(0)
      local task, err = require('grandoj.java').test_filter_task(root, file)
      if not task then
        return notify(tostring(err), vim.log.levels.WARN)
      end
      task.available = vim.fn.executable(task.cmd[1]) == 1
        or vim.uv.fs_stat(task.cmd[1]) ~= nil
      task.missing = not task.available and task.cmd[1] or nil
      task.cwd, task.env, task.destructive = root, task.env or {}, false
      local run = require('grandoj.ui.tasks').run_task(task)
      return run and run.task.name or nil
    end },
  }
  for _, item in ipairs(editor) do
    register({ id = item[1], description = item[2], context = 'editor', callback = item[3] })
  end
  local editor_extra = {
    { 'grandoj.angular.related', 'Alternar componente/template/estilo/teste (Angular)', function()
      if vim.bo.buftype ~= '' then require('grandoj.ui.layout').focus_editor() end
      local path, err = require('grandoj.angular').goto_related()
      if err then return notify(err, vim.log.levels.WARN) end
      return path
    end },
    { 'grandoj.angular.info', 'Painel Angular (projetos, componentes, rotas)', function()
      vim.cmd('GrandoJAngular info')
      return 'angular'
    end },
    { 'grandoj.kotlin.goto_test', 'Alternar classe e teste (Kotlin)', function()
      if vim.bo.buftype ~= '' then require('grandoj.ui.layout').focus_editor() end
      local path, err = require('grandoj.kotlin').goto_counterpart()
      if err then return notify(err, vim.log.levels.WARN) end
      return path
    end },
    { 'grandoj.lang.info', 'Diagnóstico das linguagens do projeto', function()
      vim.cmd('GrandoJLang info')
      return 'linguagens'
    end },
    { 'grandoj.lang.validate', 'Validar JSON/YAML do arquivo atual', function()
      local err = require('grandoj.langs').validate(0)
      if err then
        vim.api.nvim_win_set_cursor(0, { err.lnum, 0 })
        return notify(err.message, vim.log.levels.WARN)
      end
      return notify('arquivo válido (JSON/YAML)')
    end },
  }
  for _, item in ipairs(editor_extra) do
    register({ id = item[1], description = item[2], context = 'editor', callback = item[3] })
  end
  local git_actions = {
    { 'grandoj.git.panel', 'Painel Git (status, diff, branches, stash)', function()
      return require('grandoj.ui.layout').open_bottom('git')
    end },
    { 'grandoj.git.commit', 'Commit do que está no stage (Git)', function()
      return require('grandoj.ui.git').commit_editor(false)
    end },
    { 'grandoj.git.push', 'Push para o remoto (Git)', function()
      return require('grandoj.ui.git').remote('push')
    end },
    { 'grandoj.git.pull', 'Pull do remoto (Git)', function()
      return require('grandoj.ui.git').remote('pull')
    end },
    { 'grandoj.git.fetch', 'Fetch do remoto (Git)', function()
      return require('grandoj.ui.git').remote('fetch')
    end },
    { 'grandoj.git.blame', 'Blame do arquivo atual (Git)', function()
      local file = vim.api.nvim_buf_get_name(0)
      if file == '' then return notify('buffer sem arquivo') end
      require('grandoj.ui.layout').open_bottom('git')
      local root = require('grandoj.ui.git').root()
      local rel = root and require('grandoj.git').validate_path(root, file)
      if not rel then return notify('arquivo fora do repositório') end
      require('grandoj.ui.git').show_blame(rel)
      return rel
    end },
    { 'grandoj.git.log', 'Histórico gráfico do repositório (Git)', function()
      require('grandoj.ui.layout').open_bottom('git')
      require('grandoj.ui.git').show_log()
      return 'log'
    end },
    { 'grandoj.git.file_history', 'Histórico do arquivo atual (Git)', function()
      local file = vim.api.nvim_buf_get_name(0)
      if file == '' then return notify('buffer sem arquivo') end
      require('grandoj.ui.layout').open_bottom('git')
      local root = require('grandoj.ui.git').root()
      local rel = root and require('grandoj.git').validate_path(root, file)
      if not rel then return notify('arquivo fora do repositório') end
      require('grandoj.ui.git').show_history(rel)
      return rel
    end },
  }
  for _, item in ipairs(git_actions) do
    register({ id = item[1], description = item[2], context = 'workspace', callback = item[3] })
  end
  local debug_actions = {
    { 'grandoj.debug.start', 'Iniciar ou continuar depuração (DAP)', function()
      return require('grandoj.ui.debug').start_or_continue()
    end },
    { 'grandoj.debug.stop', 'Parar depuração', function()
      local ok = require('grandoj.dap').disconnect()
      require('grandoj.ui.debug').refresh()
      return ok
    end },
    { 'grandoj.debug.pause', 'Pausar depuração', function()
      return require('grandoj.dap').pause()
    end },
    { 'grandoj.debug.breakpoint', 'Alternar breakpoint na linha', function()
      local active = require('grandoj.dap').toggle_breakpoint()
      notify(active and 'breakpoint definido' or 'breakpoint removido')
      return active
    end },
    { 'grandoj.debug.step_over', 'Step over (debug)', function()
      return require('grandoj.dap').step_over()
    end },
    { 'grandoj.debug.step_into', 'Step into (debug)', function()
      return require('grandoj.dap').step_into()
    end },
    { 'grandoj.debug.step_out', 'Step out (debug)', function()
      return require('grandoj.dap').step_out()
    end },
    { 'grandoj.debug.panel', 'Painel de debug (stack, variáveis, console)', function()
      return require('grandoj.ui.layout').open_bottom('debug')
    end },
    { 'grandoj.tests.panel', 'Painel de testes (suite e caso)', function()
      return require('grandoj.ui.layout').open_bottom('testes')
    end },
  }
  for _, item in ipairs(debug_actions) do
    register({ id = item[1], description = item[2], context = 'editor', callback = item[3] })
  end
  -- IA CreatingJ: ligada apontando a instância e fora do Lite
  -- (optional). Entrar nela sem sessão pede login direto; sem
  -- login e consentimento nenhum pedido sai.
  local ai_actions = {
    { 'grandoj.ai.panel', 'Chat de IA lateral: abrir/fechar (CreatingJ, login ao abrir)', function()
      return require('grandoj.ui.ai').toggle_panel()
    end },
    { 'grandoj.ai.toggle', 'Ligar/desligar IA opcional nesta sessão', function()
      require('grandoj.ui.layout').open_ai()
      return require('grandoj.ui.ai').toggle()
    end },
    { 'grandoj.ai.explain', 'IA: explicar seleção ou erro', function()
      return require('grandoj.ui.ai').run('explain')
    end },
    { 'grandoj.ai.explain_error', 'IA: explicar erro atual', function()
      return require('grandoj.ui.ai').run('explain_error')
    end },
    { 'grandoj.ai.generate_test', 'IA: gerar teste da seleção ou arquivo', function()
      return require('grandoj.ui.ai').run('test')
    end },
    { 'grandoj.ai.refactor', 'IA: refatorar seleção com preview', function()
      return require('grandoj.ui.ai').run('refactor')
    end },
    { 'grandoj.ai.complete', 'IA: completar sob demanda no cursor', function()
      return require('grandoj.ui.ai').run('complete')
    end },
    { 'grandoj.ai.chat', 'IA: chat com contexto escolhido', function()
      local _, login_pedido = require('grandoj.ui.ai').open()
      if not login_pedido then
        return require('grandoj.ui.ai').chat_prompt()
      end
    end },
    { 'grandoj.ai.attach', 'IA: anexar arquivo/documento/print (@ ou caminho)', function()
      local _, login_pedido = require('grandoj.ui.ai').open()
      if not login_pedido then
        return require('grandoj.ui.ai').open_picker()
      end
    end },
    { 'grandoj.ai.attach_file', 'IA: anexar pelo seletor de arquivos do computador', function()
      local _, login_pedido = require('grandoj.ui.ai').open()
      if not login_pedido then
        return require('grandoj.ui.ai').attach_file_picker()
      end
    end },
    { 'grandoj.ai.paste_image', 'IA: colar imagem da área de transferência', function()
      local _, login_pedido = require('grandoj.ui.ai').open()
      if not login_pedido then
        return require('grandoj.ui.ai').attach_clipboard()
      end
    end },
    { 'grandoj.ai.cancel', 'IA: cancelar pedido em andamento', function()
      return require('grandoj.ai').cancel()
    end },
    { 'grandoj.ai.apply_preview', 'IA: aplicar preview confirmado', function()
      local ok, message = require('grandoj.ai').apply_preview()
      return ok and message or notify(message)
    end },
  }
  for _, item in ipairs(ai_actions) do
    register({ id = item[1], description = item[2], context = 'editor',
      optional = true, callback = item[3] })
  end
  register({ id = 'grandoj.keybindings.open',
    description = 'Atalhos configuráveis (buscar, trocar, resetar)',
    context = 'editor',
    callback = function()
      return require('grandoj.keymaps.customize').open()
    end })
end

return M
