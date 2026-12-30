--- Tema original do GrandoJ: superfícies neutras na linguagem das
--- IDEs modernas (referência de design system, sem copiar assets
--- ou marca de terceiros), verde da logo como acento, variantes
--- escura e clara, contraste WCAG AA e aproximação cterm.
local M = {}

M.palettes = {
  dark = {
    background = 'dark',
    bg = '#1e1f22',
    bg_panel = '#2b2d30',
    bg_float = '#2b2d30',
    fg = '#dfe1e5',
    fg_muted = '#a8adb5',
    accent = '#22c55e',
    accent_strong = '#4ade80',
    accent_bg = '#14532d',
    accent_fg = '#f0fdf4',
    border = '#393b40',
    selection = '#1d3a27',
    cursorline = '#26282c',
    error = '#f87171',
    warning = '#fbbf24',
    info = '#7dd3fc',
    hint = '#a8adb5',
    string = '#86efac',
    number = '#fcd34d',
    keyword = '#4ade80',
    type = '#7dd3fc',
    func = '#bef264',
    comment = '#8b919a',
    chat_user_bg = '#212b24',
    chat_chip_bg = '#1d3a27',
    chat_chip_fg = '#bbf7d0',
    chat_input_bg = '#1e1f22',
    chat_border = '#757c87',
    chat_error_bg = '#3a1d1d',
    chat_diff_add_bg = '#14532d',
    chat_diff_del_bg = '#5b2121',
    chat_card_bg = '#232529',
    cterm = { bg = 232, fg = 255, accent = 42, muted = 108, panel = 234, border = 238 },
  },
  light = {
    background = 'light',
    bg = '#fbfcfd',
    bg_panel = '#f2f3f5',
    bg_float = '#ffffff',
    fg = '#1e1f22',
    fg_muted = '#4b5058',
    accent = '#15803d',
    accent_strong = '#166534',
    accent_bg = '#14532d',
    accent_fg = '#f0fdf4',
    border = '#d3d5db',
    selection = '#dcfce7',
    cursorline = '#f5f6f8',
    error = '#b91c1c',
    warning = '#92400e',
    info = '#0369a1',
    hint = '#4b5058',
    string = '#166534',
    number = '#92400e',
    keyword = '#15803d',
    type = '#0369a1',
    func = '#3f6212',
    comment = '#4b6653',
    chat_user_bg = '#e7f6ec',
    chat_chip_bg = '#dcfce7',
    chat_chip_fg = '#14532d',
    chat_input_bg = '#ffffff',
    chat_border = '#6b7280',
    chat_error_bg = '#fee2e2',
    chat_diff_add_bg = '#dcfce7',
    chat_diff_del_bg = '#fee2e2',
    chat_card_bg = '#ffffff',
    cterm = { bg = 255, fg = 234, accent = 28, muted = 65, panel = 194, border = 151 },
  },
}

local function hl(group, opts)
  vim.api.nvim_set_hl(0, group, opts)
end

---@param variant string dark|light|variante registrada
---@param opts table|nil { transparent?: boolean }
function M.apply(variant, opts)
  local transparent = opts and opts.transparent
  if transparent == nil and package.loaded['grandoj.core'] then
    local ok, state = pcall(require('grandoj.core').state)
    transparent = ok and state.config.transparent_background or false
  end
  M.transparent = transparent == true
  local p = M.palettes[variant] or M.palettes.dark
  -- Sem limpar colors_name, trocar 'background' recarrega o tema
  -- anterior por cima deste e o fundo do editor fica o do tema velho.
  vim.g.colors_name = nil
  vim.o.background = p.background
  vim.cmd('highlight clear')
  if vim.fn.exists('syntax_on') == 1 then
    vim.cmd('syntax reset')
  end
  vim.g.colors_name = variant == 'light' and 'grandoj-light'
    or (M.palettes[variant] and variant ~= 'dark' and ('grandoj-' .. variant) or 'grandoj')

  hl('Normal', { fg = p.fg, bg = p.bg, ctermfg = p.cterm.fg, ctermbg = p.cterm.bg })
  hl('NormalNC', { fg = p.fg, bg = p.bg, ctermfg = p.cterm.fg, ctermbg = p.cterm.bg })
  hl('Terminal', { fg = p.fg, bg = p.bg_panel })
  hl('WinBar', { fg = p.fg, bg = p.bg_panel })
  hl('WinBarNC', { fg = p.fg_muted, bg = p.bg_panel })
  hl('Whitespace', { fg = p.border, bg = p.bg })
  hl('NormalFloat', { fg = p.fg, bg = p.bg_float })
  hl('FloatBorder', { fg = p.border, bg = p.bg_float })
  hl('FloatTitle', { fg = p.accent_strong, bg = p.bg_float, bold = true })
  hl('Cursor', { fg = p.bg, bg = p.accent })
  hl('CursorLine', { bg = p.cursorline })
  hl('CursorLineNr', { fg = p.accent_strong, bold = true })
  hl('LineNr', { fg = p.fg_muted })
  hl('SignColumn', { fg = p.fg_muted, bg = p.bg })
  hl('FoldColumn', { fg = p.fg_muted, bg = p.bg })
  hl('Visual', { bg = p.selection })
  hl('Search', { fg = p.accent_fg, bg = p.accent_bg })
  hl('IncSearch', { fg = p.bg, bg = p.accent, bold = true })
  hl('MatchParen', { fg = p.accent_strong, bold = true, underline = true })
  hl('StatusLine', { fg = p.fg, bg = p.bg_panel, ctermfg = p.cterm.fg, ctermbg = p.cterm.panel })
  hl('StatusLineNC', { fg = p.fg_muted, bg = p.bg_panel })
  hl('WinSeparator', { fg = p.border, bg = p.bg, ctermfg = p.cterm.border })
  hl('TabLine', { fg = p.fg_muted, bg = p.bg_panel })
  hl('TabLineSel', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  hl('TabLineFill', { fg = p.fg_muted, bg = p.bg_panel })
  hl('Pmenu', { fg = p.fg, bg = p.bg_float })
  hl('PmenuSel', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  hl('PmenuSbar', { bg = p.bg_panel })
  hl('PmenuThumb', { bg = p.border })
  hl('WildMenu', { fg = p.accent_fg, bg = p.accent_bg })
  hl('MsgArea', { fg = p.fg, bg = p.bg })
  hl('ErrorMsg', { fg = p.error, bold = true })
  hl('WarningMsg', { fg = p.warning, bold = true })
  hl('MoreMsg', { fg = p.accent_strong })
  hl('Question', { fg = p.accent_strong, bold = true })
  hl('Directory', { fg = p.accent_strong, bold = true })
  hl('Title', { fg = p.accent_strong, bold = true })
  hl('NonText', { fg = p.border, bg = p.bg })
  hl('SpecialKey', { fg = p.fg_muted, bg = p.bg })
  hl('EndOfBuffer', { fg = p.border, bg = p.bg })

  hl('Comment', { fg = p.comment, italic = true })
  hl('Constant', { fg = p.number })
  hl('String', { fg = p.string })
  hl('Character', { fg = p.string })
  hl('Number', { fg = p.number })
  hl('Boolean', { fg = p.number, bold = true })
  hl('Identifier', { fg = p.fg })
  hl('Function', { fg = p.func })
  hl('Statement', { fg = p.keyword, bold = true })
  hl('Keyword', { fg = p.keyword, bold = true })
  hl('Operator', { fg = p.fg_muted })
  hl('PreProc', { fg = p.info })
  hl('Type', { fg = p.type })
  hl('Special', { fg = p.accent_strong })
  hl('Delimiter', { fg = p.fg_muted })
  hl('Todo', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  hl('Error', { fg = p.error, bold = true })

  hl('DiagnosticError', { fg = p.error })
  hl('DiagnosticWarn', { fg = p.warning })
  hl('DiagnosticInfo', { fg = p.info })
  hl('DiagnosticHint', { fg = p.hint })
  hl('DiagnosticUnderlineError', { undercurl = true, sp = p.error })
  hl('DiagnosticUnderlineWarn', { undercurl = true, sp = p.warning })
  hl('DiagnosticUnderlineInfo', { undercurl = true, sp = p.info })
  hl('DiagnosticUnderlineHint', { undercurl = true, sp = p.hint })

  hl('DiffAdd', { fg = p.accent_fg, bg = p.accent_bg })
  hl('DiffChange', { fg = p.fg, bg = p.selection })
  hl('DiffDelete', { fg = p.error, bg = p.bg_panel })
  hl('DiffText', { fg = p.accent_fg, bg = p.accent_bg, bold = true })

  hl('GrandoJAccent', { fg = p.accent, ctermfg = p.cterm.accent, bold = true })
  hl('GrandoJMuted', { fg = p.fg_muted, ctermfg = p.cterm.muted })
  hl('GrandoJPanel', { fg = p.fg, bg = p.bg_panel })
  hl('GrandoJPanelTitle', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  hl('GrandoJTabActive', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  hl('GrandoJTabInactive', { fg = p.fg_muted, bg = p.bg_panel })
  hl('GrandoJStatusMode', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  hl('GrandoJStatusAccent', { fg = p.accent_strong, bg = p.bg_panel, bold = true })
  hl('GrandoJSplashLogo', { fg = p.accent, ctermfg = p.cterm.accent, bold = true })
  hl('GrandoJSplashTitle', { fg = p.fg, bold = true })
  hl('GrandoJSplashMuted', { fg = p.fg_muted })
  hl('GrandoJPaletteSel', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  -- Chrome estilo IDE: toolbar, tool windows, breadcrumbs, abas
  hl('GrandoJToolbar', { fg = p.fg, bg = p.bg_panel })
  hl('GrandoJToolbarProject', { fg = p.fg, bg = p.bg_panel, bold = true })
  hl('GrandoJToolbarButton', { fg = p.fg_muted, bg = p.bg_panel })
  hl('GrandoJToolbarRun', { fg = p.accent_strong, bg = p.bg_panel, bold = true })
  hl('GrandoJToolWindowBar', { fg = p.fg_muted, bg = p.bg_panel })
  hl('GrandoJToolWindowActive', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  hl('GrandoJBreadcrumb', { fg = p.fg_muted, bg = p.bg })
  hl('GrandoJBreadcrumbFile', { fg = p.fg, bg = p.bg, bold = true })
  hl('GrandoJTabClose', { fg = p.fg_muted, bg = p.bg_panel })
  hl('GrandoJTabModified', { fg = p.accent_strong, bg = p.bg_panel, bold = true })
  hl('GrandoJDiagError', { fg = p.error, bg = p.bg_panel, bold = true })
  hl('GrandoJDiagWarn', { fg = p.warning, bg = p.bg_panel, bold = true })
  -- Chat lateral de IA: usuário em superfície sutil com barra
  -- verde, resposta da IA em fluxo de documento (sem bolha),
  -- chips de anexo/contexto, compositor com borda arredondada.
  -- Pares texto/fundo medidos >= 4.5 (WCAG AA) nos dois temas.
  hl('GrandoJChatTitle', { fg = p.fg, bg = p.bg_panel, bold = true })
  hl('GrandoJChatUser', { fg = p.fg, bg = p.chat_user_bg })
  hl('GrandoJChatUserLabel', { fg = p.accent_strong, bg = p.chat_user_bg, bold = true })
  hl('GrandoJChatAssistantLabel', { fg = p.accent_strong, bg = p.bg_panel, bold = true })
  hl('GrandoJChatMuted', { fg = p.fg_muted, bg = p.bg_panel })
  hl('GrandoJChatSystem', { fg = p.fg_muted, bg = p.bg_panel, italic = true })
  hl('GrandoJChatChip', { fg = p.chat_chip_fg, bg = p.chat_chip_bg })
  hl('GrandoJChatChipRemove', { fg = p.chat_chip_fg, bg = p.chat_chip_bg, bold = true, underline = true })
  hl('GrandoJChatInput', { fg = p.fg, bg = p.chat_input_bg })
  hl('GrandoJChatPlaceholder', { fg = p.fg_muted, bg = p.chat_input_bg, italic = true })
  hl('GrandoJChatBorder', { fg = p.chat_border, bg = p.bg_panel })
  hl('GrandoJChatBorderFocus', { fg = p.accent, bg = p.bg_panel, bold = true })
  hl('GrandoJChatSend', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  hl('GrandoJChatAction', { fg = p.fg_muted, bg = p.bg_panel, underline = true })
  hl('GrandoJChatError', { fg = p.error, bg = p.chat_error_bg })
  hl('GrandoJChatErrorLabel', { fg = p.error, bg = p.bg_panel, bold = true })
  hl('GrandoJChatPickerSel', { fg = p.accent_fg, bg = p.accent_bg, bold = true })
  hl('GrandoJChatStream', { fg = p.accent_strong, bg = p.bg_panel, bold = true })
  hl('GrandoJChatDiffAdd', { fg = p.fg, bg = p.chat_diff_add_bg })
  hl('GrandoJChatDiffDel', { fg = p.fg, bg = p.chat_diff_del_bg })
  hl('GrandoJChatTool', { fg = p.fg_muted, bg = p.bg_panel })
  hl('GrandoJChatToolName', { fg = p.fg, bg = p.bg_panel, bold = true })
  hl('GrandoJChatCard', { fg = p.fg, bg = p.chat_card_bg })
  hl('GrandoJChatCardBorder', { fg = p.chat_border, bg = p.chat_card_bg })
  hl('GrandoJChatCardSel', { fg = p.accent_fg, bg = p.accent_bg, bold = true })

  if M.transparent then
    -- fundo segue o terminal: superfícies sem bg próprio, só
    -- acentos/seleção/busca mantêm fundo para continuar legíveis
    for _, group in ipairs({
      'Normal', 'NormalNC', 'Terminal', 'WinBar', 'WinBarNC',
      'NormalFloat', 'FloatBorder', 'StatusLine', 'StatusLineNC',
      'TabLine', 'TabLineFill', 'Pmenu', 'MsgArea', 'SignColumn',
      'FoldColumn', 'EndOfBuffer', 'NonText', 'Whitespace',
      'GrandoJPanel', 'GrandoJToolbar', 'GrandoJToolbarProject',
      'GrandoJToolbarButton', 'GrandoJToolbarRun',
      'GrandoJToolWindowBar', 'GrandoJBreadcrumb',
      'GrandoJBreadcrumbFile', 'GrandoJTabInactive', 'GrandoJTabClose',
      'GrandoJTabModified', 'GrandoJDiagError', 'GrandoJDiagWarn',
      'GrandoJStatusAccent', 'CursorLine',
      -- chat transparente: superfícies seguem o terminal, barra
      -- verde/chips pelo texto e borda mantêm a hierarquia;
      -- só enviar/seleção do seletor conservam fundo de acento
      'GrandoJChatTitle', 'GrandoJChatUser', 'GrandoJChatUserLabel',
      'GrandoJChatAssistantLabel', 'GrandoJChatMuted',
      'GrandoJChatSystem', 'GrandoJChatChip',
      'GrandoJChatChipRemove', 'GrandoJChatInput',
      'GrandoJChatPlaceholder', 'GrandoJChatBorder',
      'GrandoJChatBorderFocus', 'GrandoJChatAction',
      'GrandoJChatError', 'GrandoJChatErrorLabel',
      'GrandoJChatStream', 'GrandoJChatTool',
      'GrandoJChatToolName', 'GrandoJChatCard',
      'GrandoJChatCardBorder',
    }) do
      local current = vim.api.nvim_get_hl(0, { name = group })
      current.bg = nil
      current.ctermbg = nil
      vim.api.nvim_set_hl(0, group, current)
    end
  end
  vim.g.terminal_color_0 = p.bg_panel
  vim.g.terminal_color_1 = p.error
  vim.g.terminal_color_2 = p.accent
  vim.g.terminal_color_3 = p.warning
  vim.g.terminal_color_4 = p.info
  vim.g.terminal_color_5 = p.type
  vim.g.terminal_color_6 = p.accent_strong
  vim.g.terminal_color_7 = p.fg
  vim.g.terminal_color_8 = p.fg_muted
  vim.g.terminal_color_9 = p.error
  vim.g.terminal_color_10 = p.accent_strong
  vim.g.terminal_color_11 = p.warning
  vim.g.terminal_color_12 = p.info
  vim.g.terminal_color_13 = p.type
  vim.g.terminal_color_14 = p.string
  vim.g.terminal_color_15 = p.fg
  -- A TUI deixa células vazias na cor padrão do terminal; sem isto o
  -- tema claro vira faixas claras sobre o fundo escuro do terminal.
  if #vim.api.nvim_list_uis() > 0 and vim.env.TERM ~= 'dumb' then
    if M.transparent then
      -- devolve o fundo ao terminal e não impõe cor nenhuma
      io.write(('\27]10;%s\7\27]111\7'):format(p.fg))
    else
      io.write(('\27]10;%s\7\27]11;%s\7'):format(p.fg, p.bg))
    end
    io.flush()
  end
  return p
end

--- Devolve as cores padrão do terminal ao sair.
function M.restore_terminal()
  if #vim.api.nvim_list_uis() > 0 and vim.env.TERM ~= 'dumb' then
    io.write('\27]110\7\27]111\7')
    io.flush()
  end
end

--- Razao de contraste WCAG entre duas cores #rrggbb.
---@param a string
---@param b string
---@return number
function M.contrast(a, b)
  local function luminance(hex)
    local r, g, bl = hex:match('#(%x%x)(%x%x)(%x%x)')
    local function channel(v)
      v = tonumber(v, 16) / 255
      return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4
    end
    return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(bl)
  end
  local la, lb = luminance(a), luminance(b)
  if la < lb then
    la, lb = lb, la
  end
  return (la + 0.05) / (lb + 0.05)
end

--- Registra variante de tema vinda de plugin/usuário: cores são
--- dados validados, contraste texto/fundo mínimo WCAG AA.
---@param name string
---@param colors table parcial sobre dark/light
---@return boolean ok, string|nil err
function M.register_variant(name, colors)
  if type(name) ~= 'string' or not name:match('^[%w][%w%._%-]*$')
      or name == 'dark' or name == 'light' then
    return false, 'nome de tema inválido ou reservado'
  end
  if type(colors) ~= 'table' then
    return false, 'cores do tema devem ser uma tabela de dados'
  end
  local base = colors.background == 'light' and M.palettes.light or M.palettes.dark
  local palette = vim.deepcopy(base)
  for key, value in pairs(colors) do
    if key == 'background' then
      if value ~= 'dark' and value ~= 'light' then
        return false, 'background deve ser dark ou light'
      end
      palette.background = value
    elseif key == 'cterm' then
      if type(value) == 'table' then
        for ck, cv in pairs(value) do
          if palette.cterm[ck] ~= nil and type(cv) == 'number'
              and cv % 1 == 0 and cv >= 0 and cv <= 255 then
            palette.cterm[ck] = cv
          end
        end
      end
    elseif palette[key] ~= nil then
      if type(value) ~= 'string' or not value:match('^#%x%x%x%x%x%x$') then
        return false, 'cor inválida para ' .. key .. ': ' .. tostring(value)
      end
      palette[key] = value
    else
      return false, 'chave de tema desconhecida: ' .. tostring(key)
    end
  end
  if M.contrast(palette.fg, palette.bg) < 4.5 then
    return false, ('contraste texto/fundo %.2f abaixo de 4.5 (WCAG AA)')
      :format(M.contrast(palette.fg, palette.bg))
  end
  M.palettes[name] = palette
  return true
end

---@return string nome da variante atual (dark|light|registrada)
function M.current()
  local name = vim.g.colors_name
  if name == 'grandoj-light' then return 'light' end
  if name == 'grandoj' or not name then return 'dark' end
  local variant = name:match('^grandoj%-(.+)$')
  return variant and M.palettes[variant] and variant or 'dark'
end

--- Comando de tema: sem argumento lista as variantes (não alterna
--- em silêncio); nome inválido avisa e mantém o tema atual.
---@param name string|nil dark|light|grandoj|grandoj-light|variante
---@return string msg, boolean ok, string|nil applied
function M.command(name)
  local variants = M.variants()
  if not name or name == '' then
    return ('temas: %s (atual: %s) — use :GrandoJTheme <nome>')
      :format(table.concat(variants, ', '), M.current()), true, nil
  end
  local variant = ({ grandoj = 'dark', ['grandoj-light'] = 'light' })[name]
    or name
  if not M.palettes[variant] then
    return ('tema desconhecido: %s — mantido %s; temas: %s')
      :format(name, M.current(), table.concat(variants, ', ')), false, nil
  end
  M.apply(variant)
  return 'tema ' .. variant .. ' aplicado', true, variant
end

---@return string[] variantes registradas
function M.variants()
  local out = {}
  for name in pairs(M.palettes) do
    out[#out + 1] = name
  end
  table.sort(out)
  return out
end

return M
