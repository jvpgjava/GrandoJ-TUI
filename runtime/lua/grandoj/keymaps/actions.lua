--- Acoes de edicao e navegacao chamadas pelos perfis de keymap.
--- Feature de fase futura nunca e fingida: ou aponta para o
--- equivalente nativo real, ou nasce indisponivel com a fase dona.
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

local function recent_files()
  local files = {}
  for _, path in ipairs(vim.v.oldfiles or {}) do
    if vim.fn.filereadable(path) == 1 then
      files[#files + 1] = path
    end
    if #files >= 30 then
      break
    end
  end
  if #files == 0 then
    return notify('nenhum arquivo recente ainda')
  end
  vim.ui.select(files, { prompt = 'Arquivos recentes' }, function(choice)
    if choice then
      vim.cmd('edit ' .. vim.fn.fnameescape(choice))
    end
  end)
  return #files
end

local function unavailable(id, description, capability, phase)
  return {
    id = id,
    description = description,
    capability = capability,
    enabled = false,
    unavailable = ('%s ainda nao existe: chega na %s'):format(description, phase),
    callback = function()
      return notify(('%s ainda nao existe: chega na %s'):format(description, phase))
    end,
  }
end

function M.register_all()
  local actions = require('grandoj.core.actions')
  local function register(action)
    local ok, err = actions.register(action)
    if not ok and not err:match('ja registrada') then
      error(err)
    end
  end
  local editor = {
    { 'grandoj.editor.save', 'Salvar arquivo', save },
    { 'grandoj.editor.undo', 'Desfazer', function() vim.cmd('undo') return true end },
    { 'grandoj.editor.redo', 'Refazer', function() vim.cmd('redo') return true end },
    { 'grandoj.editor.cut', 'Recortar selecao ou linha', cut },
    { 'grandoj.editor.copy', 'Copiar selecao ou linha', copy },
    { 'grandoj.editor.paste', 'Colar', paste },
    { 'grandoj.editor.select_all', 'Selecionar tudo', function() feed('<Esc>ggVG') return true end },
    { 'grandoj.editor.duplicate_line', 'Duplicar linha ou selecao', duplicate },
    { 'grandoj.editor.delete_line', 'Excluir linha', delete_line },
    { 'grandoj.editor.move_line_up', 'Mover linha para cima', function() return move_line(-1) end },
    { 'grandoj.editor.move_line_down', 'Mover linha para baixo', function() return move_line(1) end },
    { 'grandoj.editor.comment', 'Comentar ou descomentar linha', comment },
    { 'grandoj.editor.find', 'Buscar no arquivo', function() feed('<Esc>/') return true end },
    { 'grandoj.editor.replace', 'Substituir no arquivo', function() feed('<Esc>:%s/') return true end },
    { 'grandoj.editor.goto_line', 'Ir para a linha', goto_line },
    { 'grandoj.buffer.next', 'Proximo buffer', function() return pcall(vim.cmd, 'bnext') end },
    { 'grandoj.buffer.previous', 'Buffer anterior', function() return pcall(vim.cmd, 'bprevious') end },
    { 'grandoj.search.open_file', 'Abrir arquivo por nome (nativo :find, universal na GJ07)',
      function() feed('<Esc>:find ') return true end },
    { 'grandoj.search.project', 'Pesquisar texto no projeto (nativo :grep, universal na GJ07)',
      function() feed('<Esc>:grep ') return true end },
    { 'grandoj.search.recent', 'Arquivos recentes', recent_files },
    { 'grandoj.code.declaration', 'Ir para a declaracao (LSP ou gd nativo)', function()
      if lsp_client() then
        vim.lsp.buf.definition()
      else
        feed('gd')
      end
      return true
    end },
    { 'grandoj.code.quickfix', 'Correcoes rapidas (code action ou diagnostico)', function()
      if lsp_client() then
        vim.lsp.buf.code_action()
      else
        vim.diagnostic.open_float()
      end
      return true
    end },
    { 'grandoj.code.format', 'Formatar (LSP ou indentacao nativa)', function()
      if lsp_client() then
        vim.lsp.buf.format()
        return 'lsp'
      end
      local pos = vim.api.nvim_win_get_cursor(0)
      vim.cmd('normal! gg=G')
      vim.api.nvim_win_set_cursor(0, pos)
      return 'indentacao nativa'
    end },
    { 'grandoj.terminal.toggle', 'Alternar terminal inferior', function()
      return require('grandoj.ui.layout').toggle_bottom('terminal')
    end },
  }
  for _, item in ipairs(editor) do
    register({ id = item[1], description = item[2], context = 'editor', callback = item[3] })
  end
  register(unavailable('grandoj.code.references', 'Encontrar referencias', 'lsp', 'GJ08 (LSP)'))
  register(unavailable('grandoj.code.rename', 'Renomear simbolo', 'lsp', 'GJ08 (LSP)'))
  register(unavailable('grandoj.tasks.run', 'Executar projeto ou testes', 'tasks', 'GJ09 (tarefas)'))
  register(unavailable('grandoj.debug.start', 'Iniciar depuracao', 'dap', 'GJ13 (debug)'))
  register(unavailable('grandoj.debug.breakpoint', 'Alternar breakpoint', 'dap', 'GJ13 (debug)'))
  register(unavailable('grandoj.debug.step_over', 'Step over', 'dap', 'GJ13 (debug)'))
  register(unavailable('grandoj.debug.step_into', 'Step into', 'dap', 'GJ13 (debug)'))
  register(unavailable('grandoj.debug.step_out', 'Step out', 'dap', 'GJ13 (debug)'))
end

return M
