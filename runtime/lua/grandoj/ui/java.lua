--- Painel Java/Spring: projeto detectado, endpoints e beans
--- reconhecidos nas anotações, arquivos de configuração e perfis.
--- Enter navega para o arquivo:linha; R atualiza a varredura.
local M = {}

local state = {
  buf = nil,
  line_target = {},
}

---@param buf integer
function M.attach(buf)
  state.buf = buf
  local opts = { buffer = buf, silent = true, nowait = true }
  vim.keymap.set('n', '<CR>', function()
    M.activate()
  end, opts)
  -- clique: roteador central em ui/mouse.lua (primeiro clique age)
  vim.keymap.set('n', 'R', function()
    M.refresh()
  end, opts)
end

---@param pos table getmousepos()
function M.click(pos)
  if pos.line > 0 and state.buf and vim.api.nvim_buf_is_valid(state.buf)
      and pos.line <= vim.api.nvim_buf_line_count(state.buf) then
    if vim.api.nvim_win_is_valid(pos.winid) then
      vim.api.nvim_set_current_win(pos.winid)
      vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
    end
    M.activate(pos.line)
  end
end

function M.refresh()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local java = require('grandoj.java')
  local root = require('grandoj.workspace.project').root()
  local info = java.detect(root)
  local lines = {}
  state.line_target = {}
  local function push(line, target)
    lines[#lines + 1] = line
    if target then
      state.line_target[#lines] = target
    end
    return #lines
  end

  if not info.is_java then
    push('Nenhum projeto Java detectado em ' .. root)
    push('Abra um projeto com pom.xml, build.gradle ou src/main/java.')
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
    vim.bo[buf].modifiable = false
    return
  end

  local trust = require('grandoj.workspace.trust').status(root)
  push(('Java/Spring de %s (confiança: %s)'):format(root, trust))
  push('Enter navega · R atualiza · :GrandoJJava para ações (criar, perfil, teste)')
  local tool = info.build_tool == 'maven' and 'Maven'
    or info.build_tool == 'gradle' and ('Gradle' .. (info.gradle_dsl and (' ' .. info.gradle_dsl) or ''))
    or 'sem build conhecido'
  push(('— Projeto: %s%s · Spring Boot %s%s —'):format(
    tool,
    info.wrapper and ' (wrapper)' or '',
    info.spring.detected and 'detectado' or 'não detectado',
    info.spring.version and (' ' .. info.spring.version) or ''))
  if #info.modules > 0 then
    push('  módulos: ' .. table.concat(info.modules, ', '))
  end
  local jdk = info.jdk
  push('  JDK: ' .. (jdk.present
    and ((jdk.version and ('versão ' .. jdk.version) or 'presente')
      .. (jdk.home and (' em ' .. jdk.home) or ''))
    or 'ausente (veja :GrandoJHealth)'))
  if info.declared_java then
    push('  Java declarado no projeto: ' .. info.declared_java)
  end
  local active = java.active_profiles(root)
  push('  perfil ativo na execução: ' .. (active ~= '' and active or '(nenhum)'))

  local scan = java.scan(root)
  push(('— Endpoints (%d) —'):format(#scan.endpoints))
  if #scan.endpoints == 0 then
    push('  nenhum @GetMapping/@PostMapping/... reconhecido em src/main/java')
  end
  for _, endpoint in ipairs(scan.endpoints) do
    push(('  %-6s %-40s %s.%s'):format(
      endpoint.method, endpoint.path, endpoint.class, endpoint.handler),
      { file = endpoint.file, lnum = endpoint.lnum })
  end

  push(('— Beans e componentes (%d) —'):format(#scan.beans))
  if #scan.beans == 0 then
    push('  nenhum @RestController/@Service/... reconhecido')
  end
  for _, bean in ipairs(scan.beans) do
    push(('  %-16s %s'):format(bean.annotation, bean.fqcn),
      { file = bean.file, lnum = bean.lnum })
  end

  push('— Configuração (application*) —')
  if #info.config_files == 0 then
    push('  nenhum application.properties/yml em src/main/resources')
  end
  for _, entry in ipairs(info.config_files) do
    push(('  %s%s'):format(entry.name,
      entry.profile ~= '' and (' (perfil ' .. entry.profile .. ')') or ''),
      { file = entry.file, lnum = 1 })
  end
  push(('Reconhecimento textual de anotações em %d arquivo(s)%s;'
    .. ' constantes/meta-anotações quem resolve é o jdtls.')
    :format(scan.files_scanned, scan.truncated and ' (limite atingido)' or ''))

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    require('grandoj.security').lines(lines))
  vim.bo[buf].modifiable = false
  require('grandoj.ui.layout').update_winbar()
end

---@param line integer|nil
---@return boolean
function M.activate(line)
  line = line or vim.api.nvim_win_get_cursor(0)[1]
  local target = state.line_target[line]
  if not target then
    return false
  end
  require('grandoj.ui.layout').focus_editor()
  vim.cmd('edit ' .. vim.fn.fnameescape(target.file))
  pcall(vim.api.nvim_win_set_cursor, 0, { target.lnum, 0 })
  return true
end

---@return table line_target (testes)
function M.mappings()
  return state.line_target
end

function M.teardown()
  state.buf = nil
  state.line_target = {}
end

return M
