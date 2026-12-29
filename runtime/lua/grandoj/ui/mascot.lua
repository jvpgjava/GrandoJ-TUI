--- Mascote CreatingJ do chat lateral: pixel art original
--- fornecida pelo dono (pacote CreatingJ-Terminal-Mascot),
--- preservada byte a byte em
--- runtime/assets/creatingj-mascot/compact.json (20x10 células,
--- 20x20 pixels, paleta ciano/branco/azul-marinho, '.' =
--- transparente). Aqui nada é redesenhado: o desenho exibido é
--- recorte da margem transparente + redução por amostragem dos
--- pixels originais (16x7 células no tamanho normal, 10x4 no
--- mini de tela estreita), com meio bloco Unicode e a paleta
--- verde de exibição. Os GIFs originais de referência do
--- pacote não são versionados nem decodificados aqui.
---
--- Estados: idle/thinking/working/responding em loop,
--- success/error uma reprodução e volta para idle, sempre no
--- durationMs de cada frame do arquivo original. Um único
--- timer de um disparo reagendado por frame; quem desenha é o
--- chat, só nas linhas do mascote (sem redesenhar o editor).
--- Pausa com chat fechado, fora de foco, app sem foco, modo
--- Lite, reduced_motion, ai_mascot = false, NO_COLOR,
--- icons = 'ascii' ou terminal dumb.
local M = {}

local STATE_ORDER = {
  'idle', 'thinking', 'working', 'responding', 'success', 'error',
}
local FALLBACK_LABELS = {
  idle = 'Aguardando entrada',
  thinking = 'Pensando',
  working = 'Executando tarefas',
  responding = 'Respondendo',
  success = 'Concluído',
  error = 'Algo deu errado',
}
-- Paleta de exibição: mantém os índices e os quadros originais.
local DISPLAY_PALETTE = {
  ['0'] = '#10291c', ['1'] = '#1b3b28', ['2'] = '#285d3f',
  ['3'] = '#278b53', ['4'] = '#37b66d', ['5'] = '#54ce83',
  ['6'] = '#78e3a1', ['7'] = '#b2f4cb', ['8'] = '#91bca0',
  ['9'] = '#d2ebdd', A = '#f4fff7',
}

-- aproximação cterm (256 cores) da paleta de exibição
local CTERM = {
  ['0'] = 234, ['1'] = 235, ['2'] = 22, ['3'] = 29, ['4'] = 71,
  ['5'] = 78, ['6'] = 115, ['7'] = 158, ['8'] = 109,
  ['9'] = 253, A = 231,
}
local SIZES = {
  normal = { cols = 16, pixel_rows = 14 },
  mini = { cols = 10, pixel_rows = 8 },
}

local data = nil ---@type table|nil JSON original decodificado
local data_err = nil ---@type string|nil
local bbox = nil ---@type table|nil recorte da margem transparente
local render_cache = {}
local hl_defined = {}

local current = 'idle'
local frame_index = 1
local timer = nil
local pause_reasons = {} ---@type table<string, boolean>
local render_callback = nil
local ticks = 0

local function config()
  local ok, core = pcall(require, 'grandoj.core')
  if ok then
    local ok_state, state = pcall(core.state)
    if ok_state and type(state.config) == 'table' then
      return state.config
    end
  end
  return {}
end

--- Carrega (uma vez, sob demanda) o compact.json original.
---@return table|nil data, string|nil err
function M.load()
  if data or data_err then return data, data_err end
  local paths = vim.api.nvim_get_runtime_file(
    'assets/creatingj-mascot/compact.json', false)
  local path = paths[1]
  if not path and vim.env.VIMRUNTIME then
    path = vim.env.VIMRUNTIME
      .. '/assets/creatingj-mascot/compact.json'
  end
  local file = path and io.open(path, 'rb') or nil
  if not file then
    data_err = 'mascote CreatingJ não encontrado no runtime'
    return nil, data_err
  end
  local raw = file:read('*a')
  file:close()
  local ok, decoded = pcall(vim.json.decode, raw)
  if not ok or type(decoded) ~= 'table'
      or type(decoded.states) ~= 'table'
      or type(decoded.palette) ~= 'table' then
    data_err = 'compact.json do mascote CreatingJ inválido'
    return nil, data_err
  end
  for _, name in ipairs(STATE_ORDER) do
    local state = decoded.states[name]
    if type(state) ~= 'table' or type(state.frames) ~= 'table'
        or #state.frames == 0 then
      data_err = 'compact.json sem estado ' .. name
      return nil, data_err
    end
    for _, frame in ipairs(state.frames) do
      if type(frame.pixels) ~= 'table'
          or type(frame.durationMs) ~= 'number'
          or frame.durationMs <= 0 then
        data_err = 'frame inválido do mascote em ' .. name
        return nil, data_err
      end
    end
  end
  data = decoded
  -- recorte honesto: união dos pixels não transparentes de
  -- todos os frames/estados (margem '.' fora, desenho intacto)
  local min_x, max_x, min_y, max_y
  for _, name in ipairs(STATE_ORDER) do
    for _, frame in ipairs(data.states[name].frames) do
      for y, row in ipairs(frame.pixels) do
        for x = 1, #row do
          if row:sub(x, x) ~= '.' then
            min_x = math.min(min_x or x, x)
            max_x = math.max(max_x or x, x)
            min_y = math.min(min_y or y, y)
            max_y = math.max(max_y or y, y)
          end
        end
      end
    end
  end
  bbox = { x0 = min_x, x1 = max_x, y0 = min_y, y1 = max_y }
  return data, nil
end

---@return string|nil motivo quando o mascote não aparece
local function hidden_reason()
  local cfg = config()
  if cfg.ai_mascot == false then return 'ai_mascot=false' end
  if cfg.ai_mascot_size == 'hidden' then
    return 'ai_mascot_size=hidden'
  end
  if cfg.mode == 'lite' or cfg.optional_features == false then
    return 'lite'
  end
  if cfg.icons == 'ascii' then return 'ascii' end
  if vim.env.NO_COLOR ~= nil then return 'NO_COLOR' end
  if vim.env.TERM == 'dumb' then return 'TERM=dumb' end
  return nil
end

---@return boolean aparece no chat (mesmo parado/estático)
function M.visible()
  return hidden_reason() == nil
end

---@return string|nil 'normal'|'mini' conforme config e tela
function M.size()
  if not M.visible() then return nil end
  local cfg = config()
  if cfg.ai_mascot_size == 'normal'
      or cfg.ai_mascot_size == 'mini' then
    return cfg.ai_mascot_size
  end
  -- auto: 80x24 (e qualquer tela estreita/baixa) usa o mini
  if vim.o.columns < 100 or vim.o.lines < 30 then
    return 'mini'
  end
  return 'normal'
end

---@return integer cols, integer rows ocupadas no chat
function M.dimensions()
  local size = M.size()
  if not size then return 0, 0 end
  local spec = SIZES[size]
  return spec.cols, math.ceil(spec.pixel_rows / 2)
end

---@return boolean reduced_motion ligado (frame estático)
function M.reduced_motion()
  return config().reduced_motion == true
end

---@return string estado atual
function M.current_state()
  return current
end

---@return string rótulo humano do estado atual
function M.label()
  if data and data.states[current]
      and data.states[current].label then
    return data.states[current].label
  end
  return FALLBACK_LABELS[current] or current
end

local function stop_timer()
  if timer then
    timer:stop()
    if not timer:is_closing() then timer:close() end
    timer = nil
  end
end

---@return boolean animação pode rodar agora
local function can_animate()
  if not M.visible() or M.reduced_motion() then return false end
  for _ in pairs(pause_reasons) do return false end
  return true
end

local function notify_render()
  if render_callback then
    local ok, err = pcall(render_callback)
    if not ok then
      -- desenho falhou: para o timer em vez de repetir o erro
      stop_timer()
      vim.schedule(function()
        vim.notify('mascote CreatingJ: ' .. tostring(err),
          vim.log.levels.WARN)
      end)
    end
  end
end

local schedule_next
--- Avança um frame (loop ou once->idle). Público para testes.
---@return string estado depois do avanço
function M.advance()
  local loaded = M.load()
  if not loaded then return current end
  local state = loaded.states[current]
  if frame_index < #state.frames then
    frame_index = frame_index + 1
  elseif state.loop then
    frame_index = 1
  else
    current = 'idle'
    frame_index = 1
  end
  return current
end

schedule_next = function()
  stop_timer()
  if not can_animate() then return end
  local loaded = M.load()
  if not loaded then return end
  local frame = loaded.states[current].frames[frame_index]
  timer = vim.uv.new_timer()
  timer:start(frame.durationMs, 0, vim.schedule_wrap(function()
    ticks = ticks + 1
    if not can_animate() then
      stop_timer()
      return
    end
    M.advance()
    notify_render()
    schedule_next()
  end))
end

--- Registra quem desenha as linhas do mascote no chat.
---@param fn function|nil
function M.set_render_callback(fn)
  render_callback = fn
end

--- Troca o estado (mesmo estado em loop não reinicia; estado
--- once repetido recomeça a reprodução).
---@param name string idle|thinking|working|responding|success|error
---@return boolean aceito
function M.set_state(name)
  if not FALLBACK_LABELS[name] then return false end
  if name == current then
    local loaded = data
    if loaded and loaded.states[name].loop then
      schedule_next()
      return true
    end
    if not loaded then return true end
  end
  current = name
  frame_index = 1
  notify_render()
  schedule_next()
  return true
end

--- Pausa por motivo nomeado (chat fechado, fora de foco...).
---@param reason string
function M.pause(reason)
  pause_reasons[reason] = true
  stop_timer()
end

---@param reason string
function M.resume(reason)
  if pause_reasons[reason] then
    pause_reasons[reason] = nil
    schedule_next()
  end
end

--- Reavalia config/foco e liga/desliga o timer sem trocar estado.
function M.sync()
  if can_animate() then
    if not timer then schedule_next() end
  else
    stop_timer()
  end
end

function M.teardown()
  stop_timer()
  pause_reasons = {}
  render_callback = nil
  current = 'idle'
  frame_index = 1
end

--- Fundo do painel do chat (nil = transparente segue terminal).
---@return string|nil hex
local function panel_bg()
  if config().transparent_background then return nil end
  local ok, hl = pcall(vim.api.nvim_get_hl, 0,
    { name = 'GrandoJPanel', link = false })
  if ok and hl and hl.bg then
    return ('#%06x'):format(hl.bg)
  end
  return nil
end

local function ensure_hl(top, bottom, bg)
  -- top/bottom: índice da paleta ou '.'; célula '▀' pinta o
  -- pixel de cima com fg e o de baixo com bg ('▄' quando só
  -- o de baixo existe, fg = pixel de baixo)
  local key = top .. bottom .. (bg or 'none')
  local name = 'GrandoJMascot_' .. key:gsub('[^%w]', '_')
  if hl_defined[key] then return name end
  local opts = {}
  if top ~= '.' then
    opts.fg = DISPLAY_PALETTE[top]
    opts.ctermfg = CTERM[top]
  elseif bottom ~= '.' then
    opts.fg = DISPLAY_PALETTE[bottom]
    opts.ctermfg = CTERM[bottom]
  end
  if top ~= '.' and bottom ~= '.' then
    opts.bg = DISPLAY_PALETTE[bottom]
    opts.ctermbg = CTERM[bottom]
  elseif bg then
    opts.bg = bg
  end
  vim.api.nvim_set_hl(0, name, opts)
  hl_defined[key] = true
  return name
end

-- tema trocou: grupos com fundo do painel precisam nascer de novo
vim.api.nvim_create_autocmd('ColorScheme', {
  group = vim.api.nvim_create_augroup('grandoj_mascot',
    { clear = true }),
  callback = function()
    hl_defined = {}
    render_cache = {}
  end,
})

--- Reduz os pixels originais amostrando o pixel central de
--- cada bloco (maioria apagava o rosto claro e o J; o centro
--- preserva o desenho, sem inventar cor nenhuma).
---@param pixels string[] matriz original 20x20
---@param cols integer largura alvo em pixels
---@param rows integer altura alvo em pixels
---@return string[] matriz reduzida
local function downsample(pixels, cols, rows)
  local width = bbox.x1 - bbox.x0 + 1
  local height = bbox.y1 - bbox.y0 + 1
  local out = {}
  for oy = 0, rows - 1 do
    local y = bbox.y0
      + math.floor((oy + 0.5) * height / rows)
    local row = pixels[y] or ''
    local chars = {}
    for ox = 0, cols - 1 do
      local x = bbox.x0
        + math.floor((ox + 0.5) * width / cols)
      local c = row:sub(x, x)
      chars[#chars + 1] = c ~= '' and c or '.'
    end
    out[#out + 1] = table.concat(chars)
  end
  return out
end

---@class MascotRender
---@field lines string[] texto de cada linha (meio bloco/espaço)
---@field spans table[] por linha: { {s, e, hl}, ... } em bytes
---@field cols integer
---@field rows integer

--- Frame atual renderizado no tamanho vigente (com cache por
--- estado/frame/tamanho/fundo: o tick só reaplica extmarks).
---@return MascotRender|nil
function M.render()
  local size = M.size()
  if not size then return nil end
  local loaded, err = M.load()
  if not loaded then
    vim.notify(tostring(err), vim.log.levels.WARN)
    return nil
  end
  local bg = panel_bg()
  local key = table.concat(
    { size, current, frame_index, bg or 'none' }, ':')
  if render_cache[key] then return render_cache[key] end
  local spec = SIZES[size]
  local frame = loaded.states[current].frames[frame_index]
  local grid = downsample(frame.pixels, spec.cols,
    spec.pixel_rows)
  local lines, spans = {}, {}
  for row = 1, spec.pixel_rows, 2 do
    local top_row = grid[row]
    local bottom_row = grid[row + 1]
      or string.rep('.', spec.cols)
    local chars, line_spans = {}, {}
    local byte = 0
    for col = 1, spec.cols do
      local top = top_row:sub(col, col)
      local bottom = bottom_row:sub(col, col)
      local char = ' '
      if top ~= '.' then
        char = '▀'
      elseif bottom ~= '.' then
        char = '▄'
      end
      chars[#chars + 1] = char
      if char ~= ' ' then
        local hl = ensure_hl(top, bottom, bg)
        local last = line_spans[#line_spans]
        if last and last[3] == hl and last[2] == byte then
          last[2] = byte + #char
        else
          line_spans[#line_spans + 1] =
            { byte, byte + #char, hl }
        end
      end
      byte = byte + #char
    end
    lines[#lines + 1] = table.concat(chars)
    spans[#spans + 1] = line_spans
  end
  local rendered = {
    lines = lines, spans = spans,
    cols = spec.cols, rows = #lines,
  }
  render_cache[key] = rendered
  return rendered
end

---@return table estado observável (testes, health, benchmark)
function M.state()
  local reasons = {}
  for reason in pairs(pause_reasons) do
    reasons[#reasons + 1] = reason
  end
  table.sort(reasons)
  local cols, rows = M.dimensions()
  return {
    state = current,
    label = M.label(),
    frame = frame_index,
    frames = data and #data.states[current].frames or nil,
    loop = data and data.states[current].loop == true or false,
    duration_ms = data
      and data.states[current].frames[frame_index].durationMs
      or nil,
    visible = M.visible(),
    hidden_reason = hidden_reason(),
    size = M.size(),
    cols = cols,
    rows = rows,
    animating = timer ~= nil,
    paused_reasons = reasons,
    reduced_motion = M.reduced_motion(),
    ticks = ticks,
    loaded = data ~= nil,
    load_error = data_err,
    bbox = bbox and vim.deepcopy(bbox) or nil,
  }
end

--- Só para testes: volta ao início sem descarregar o original.
function M._reset()
  M.teardown()
  ticks = 0
end

return M
