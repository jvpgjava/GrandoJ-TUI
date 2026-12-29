--- Preview de imagem e de diagrama Mermaid no terminal.
--- Imagem: protocolo gráfico detectado pelo ambiente (kitty,
--- iTerm2, sixel); sem protocolo, ou formato que o protocolo não
--- aceita direto, o preview é metadados + ASCII quando há
--- decodificador próprio (PPM/PGM/BMP sem compressão) — e diz
--- isso, sem fingir que desenhou. Não há decodificador PNG/JPEG
--- embutido: converter é trabalho de ferramenta externa, que
--- aqui não é chamada sem o usuário pedir.
--- Mermaid: bloco ```mermaid renderiza em texto com renderizador
--- próprio simples (fluxograma e sequência); se o mmdc estiver
--- no PATH e o workspace for confiável, ele gera PNG e o preview
--- de imagem assume — o caminho usado é sempre declarado.
local M = {}

local state = { config = nil }

local function echo(msg, level)
  vim.api.nvim_echo({ { require('grandoj.security').display(msg),
    level } }, true, {})
end

--- Protocolo gráfico pelo ambiente. Detecção é por variável de
--- ambiente apenas: consultar o terminal (DA/XTWINOPS) exigiria
--- falar com o tty por fora da TUI e pode travar terminal mudo.
---@param env table|nil injetável (testes); padrão: ambiente real
---@return 'kitty'|'iterm'|'sixel'|nil protocol, string como
function M.detect_protocol(env)
  env = env or vim.fn.environ()
  local term = env.TERM or ''
  if env.KITTY_WINDOW_ID or term:find('kitty', 1, true) then
    return 'kitty', 'TERM/KITTY_WINDOW_ID'
  end
  if env.TERM_PROGRAM == 'iTerm.app'
      or env.LC_TERMINAL == 'iTerm2' then
    return 'iterm', 'TERM_PROGRAM/LC_TERMINAL'
  end
  if env.TERM_PROGRAM == 'WezTerm' then
    return 'iterm', 'WezTerm (protocolo iTerm2)'
  end
  if term:find('sixel', 1, true) or env.GRANDOJ_SIXEL == '1' then
    return 'sixel', 'TERM/GRANDOJ_SIXEL'
  end
  return nil, 'nenhum protocolo gráfico detectado no ambiente'
end

local function read_bytes(path, limit)
  local f = io.open(path, 'rb')
  if not f then
    return nil
  end
  local data = f:read(limit or (8 * 1024 * 1024))
  f:close()
  return data
end

local function be32(s, i)
  local a, b, c, d = s:byte(i, i + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

local function le16(s, i)
  local a, b = s:byte(i, i + 1)
  return a + b * 256
end

local function le32(s, i)
  local a, b, c, d = s:byte(i, i + 3)
  return ((d * 256 + c) * 256 + b) * 256 + a
end

--- Metadados pelo cabeçalho do arquivo (sem decodificar pixels).
---@param path string
---@return table|nil info { format, width, height, bytes }, string|nil err
function M.image_info(path)
  local stat = vim.uv.fs_stat(path)
  if not stat or stat.type ~= 'file' then
    return nil, 'arquivo não encontrado: ' .. tostring(path)
  end
  local data = read_bytes(path, 262144)
  if not data or #data < 8 then
    return nil, 'arquivo curto demais para ser imagem: ' .. path
  end
  local info = { bytes = stat.size, path = path }
  if data:sub(1, 8) == '\137PNG\r\n\26\n' and #data >= 24 then
    info.format = 'png'
    info.width, info.height = be32(data, 17), be32(data, 21)
  elseif data:sub(1, 3) == '\255\216\255' then
    info.format = 'jpeg'
    local i = 3
    while i + 9 <= #data do
      if data:byte(i) ~= 0xFF then break end
      local marker = data:byte(i + 1)
      local len = data:byte(i + 2) * 256 + data:byte(i + 3)
      if marker >= 0xC0 and marker <= 0xCF
          and marker ~= 0xC4 and marker ~= 0xC8
          and marker ~= 0xCC then
        info.height = data:byte(i + 5) * 256 + data:byte(i + 6)
        info.width = data:byte(i + 7) * 256 + data:byte(i + 8)
        break
      end
      i = i + 2 + len
    end
  elseif data:sub(1, 6) == 'GIF87a' or data:sub(1, 6) == 'GIF89a' then
    info.format = 'gif'
    info.width, info.height = le16(data, 7), le16(data, 9)
  elseif data:sub(1, 2) == 'BM' and #data >= 26 then
    info.format = 'bmp'
    info.width = le32(data, 19)
    info.height = math.abs(le32(data, 23) > 2 ^ 31
      and le32(data, 23) - 2 ^ 32 or le32(data, 23))
  elseif data:sub(1, 4) == 'RIFF' and data:sub(9, 12) == 'WEBP' then
    info.format = 'webp'
    local chunk = data:sub(13, 16)
    if chunk == 'VP8X' and #data >= 30 then
      info.width = le16(data, 25) + data:byte(27) * 65536 + 1
      info.height = le16(data, 28) + data:byte(30) * 65536 + 1
    elseif chunk == 'VP8L' and #data >= 25 then
      local b1, b2, b3, b4 = data:byte(22, 25)
      info.width = b1 + (b2 % 64) * 256 + 1
      info.height = math.floor(b2 / 64) + (b3 % 16) * 4
        + math.floor(b4 % 4) * 1024 + 1
    end
  elseif data:sub(1, 2) == 'P6' or data:sub(1, 2) == 'P3' then
    info.format = 'ppm'
  elseif data:sub(1, 2) == 'P5' or data:sub(1, 2) == 'P2' then
    info.format = 'pgm'
  elseif data:find('<svg', 1, true) then
    info.format = 'svg'
    local tag = data:match('<svg[^>]*>') or ''
    info.width = tonumber(tag:match('width="([%d%.]+)'))
    info.height = tonumber(tag:match('height="([%d%.]+)'))
    if not info.width then
      local _, _, w, h = tag:match(
        'viewBox="[%d%.%-]+ [%d%.%-]+ ([%d%.]+) ([%d%.]+)"')
      info.width, info.height = tonumber(w), tonumber(h)
    end
  else
    return nil, 'formato de imagem não reconhecido: ' .. path
  end
  if (info.format == 'ppm' or info.format == 'pgm')
      and not info.width then
    local pixels = M.decode_pixels(path)
    if pixels then
      info.width, info.height = pixels.width, pixels.height
    end
  end
  return info
end

--- Decodificador próprio mínimo: PPM/PGM (P2/P3/P5/P6) e BMP
--- 24/32 bits sem compressão. É o que alimenta ASCII e sixel;
--- PNG/JPEG/WebP não são decodificados aqui.
---@param path string
---@return table|nil { width, height, rgb=function(x,y)->r,g,b }
function M.decode_pixels(path)
  local data = read_bytes(path)
  if not data then
    return nil
  end
  local magic = data:sub(1, 2)
  if magic == 'P6' or magic == 'P5' or magic == 'P3'
      or magic == 'P2' then
    local pos, fields = 3, {}
    while #fields < 3 do
      local _, e, tok = data:find('(%S+)', pos)
      if not tok then return nil end
      if tok:sub(1, 1) == '#' then
        pos = (data:find('\n', e, true) or #data) + 1
      else
        fields[#fields + 1] = tonumber(tok)
        pos = e + 1
      end
    end
    local width, height, maxval = fields[1], fields[2], fields[3]
    if not width or width < 1 or height < 1
        or width * height > 4000000 then
      return nil
    end
    local channels = (magic == 'P6' or magic == 'P3') and 3 or 1
    local samples = {}
    if magic == 'P6' or magic == 'P5' then
      local start = pos + 1 -- um whitespace depois do maxval
      for i = 0, width * height * channels - 1 do
        samples[i + 1] = (data:byte(start + i) or 0) * 255 / maxval
      end
    else
      for tok in data:sub(pos):gmatch('%d+') do
        samples[#samples + 1] = tonumber(tok) * 255 / maxval
        if #samples >= width * height * channels then break end
      end
    end
    return { width = width, height = height,
      rgb = function(x, y)
        local base = (y * width + x) * channels
        if channels == 3 then
          return samples[base + 1] or 0, samples[base + 2] or 0,
            samples[base + 3] or 0
        end
        local v = samples[base + 1] or 0
        return v, v, v
      end }
  end
  if magic == 'BM' and #data >= 54 then
    local offset = le32(data, 11)
    local width = le32(data, 19)
    local raw_h = le32(data, 23)
    local height = raw_h > 2 ^ 31 and raw_h - 2 ^ 32 or raw_h
    local bpp = le16(data, 29)
    if (bpp ~= 24 and bpp ~= 32) or width < 1
        or math.abs(height) < 1 or width * math.abs(height) > 4000000
        or le32(data, 31) ~= 0 then
      return nil
    end
    local top_down = height < 0
    height = math.abs(height)
    local stride = math.floor((bpp * width + 31) / 32) * 4
    return { width = width, height = height,
      rgb = function(x, y)
        local row = top_down and y or (height - 1 - y)
        local i = offset + row * stride + x * (bpp / 8) + 1
        return data:byte(i + 2) or 0, data:byte(i + 1) or 0,
          data:byte(i) or 0
      end }
  end
  return nil
end

local ASCII_RAMP = ' .:-=+*#%@'

---@param path string
---@param cols integer|nil largura em células (padrão 64)
---@return string[]|nil lines, string|nil err
function M.ascii_preview(path, cols)
  local pixels = M.decode_pixels(path)
  if not pixels then
    return nil, 'sem decodificador próprio para este formato'
      .. ' (ASCII só para PPM/PGM/BMP sem compressão)'
  end
  cols = math.max(8, math.min(cols or 64, 160))
  -- célula do terminal é ~2x mais alta que larga
  local rows = math.max(1, math.floor(
    cols * pixels.height / pixels.width / 2))
  rows = math.min(rows, 60)
  local lines = {}
  for row = 0, rows - 1 do
    local chars = {}
    for col = 0, cols - 1 do
      local x = math.floor(col * pixels.width / cols)
      local y = math.floor(row * pixels.height / rows)
      local r, g, b = pixels.rgb(x, y)
      local lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255
      local idx = math.min(#ASCII_RAMP,
        math.floor(lum * #ASCII_RAMP) + 1)
      chars[#chars + 1] = ASCII_RAMP:sub(idx, idx)
    end
    lines[#lines + 1] = table.concat(chars)
  end
  return lines
end

local B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
  .. 'abcdefghijklmnopqrstuvwxyz0123456789+/'

local function base64(data)
  local out = {}
  for i = 1, #data, 3 do
    local a, b, c = data:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    out[#out + 1] = B64:sub(math.floor(n / 262144) % 64 + 1,
      math.floor(n / 262144) % 64 + 1)
    out[#out + 1] = B64:sub(math.floor(n / 4096) % 64 + 1,
      math.floor(n / 4096) % 64 + 1)
    out[#out + 1] = b and B64:sub(math.floor(n / 64) % 64 + 1,
      math.floor(n / 64) % 64 + 1) or '='
    out[#out + 1] = c and B64:sub(n % 64 + 1, n % 64 + 1) or '='
  end
  return table.concat(out)
end

--- Codificador sixel próprio: paleta fixa 6x6x6, sem dither.
--- Qualidade honesta de preview, não de edição.
---@param pixels table de decode_pixels
---@param max_cols integer|nil
---@return string sequência sixel
function M.sixel_encode(pixels, max_cols)
  local scale = math.min(1, (max_cols or 480) / pixels.width)
  local width = math.max(1, math.floor(pixels.width * scale))
  local height = math.max(1, math.floor(pixels.height * scale))
  local parts = { '\27Pq"1;1;' .. width .. ';' .. height }
  for r = 0, 5 do
    for g = 0, 5 do
      for b = 0, 5 do
        parts[#parts + 1] = ('#%d;2;%d;%d;%d'):format(
          r * 36 + g * 6 + b, r * 20, g * 20, b * 20)
      end
    end
  end
  local function color_at(x, y)
    local sx = math.floor(x / scale)
    local sy = math.floor(y / scale)
    local r, g, b = pixels.rgb(
      math.min(sx, pixels.width - 1),
      math.min(sy, pixels.height - 1))
    return math.floor(r / 51 + 0.5) * 36
      + math.floor(g / 51 + 0.5) * 6 + math.floor(b / 51 + 0.5)
  end
  for band = 0, height - 1, 6 do
    local by_color = {}
    for x = 0, width - 1 do
      for dy = 0, 5 do
        local y = band + dy
        if y < height then
          local color = color_at(x, y)
          by_color[color] = by_color[color] or {}
          by_color[color][x] = (by_color[color][x] or 0) + 2 ^ dy
        end
      end
    end
    local first = true
    for color, columns in pairs(by_color) do
      if not first then parts[#parts + 1] = '$' end
      first = false
      parts[#parts + 1] = '#' .. color
      local run_char, run_len = nil, 0
      local function flush()
        if run_len == 0 then return end
        if run_len > 3 then
          parts[#parts + 1] = '!' .. run_len .. run_char
        else
          parts[#parts + 1] = run_char:rep(run_len)
        end
      end
      for x = 0, width - 1 do
        local ch = string.char(63 + (columns[x] or 0))
        if ch == run_char then
          run_len = run_len + 1
        else
          flush()
          run_char, run_len = ch, 1
        end
      end
      flush()
    end
    parts[#parts + 1] = '-'
  end
  parts[#parts + 1] = '\27\\'
  return table.concat(parts)
end

--- Sequência de escape para desenhar a imagem, ou nil + motivo
--- honesto quando o protocolo não aceita o formato direto.
--- kitty: só PNG direto (f=100); iTerm2: PNG/JPEG/GIF/WebP;
--- sixel: pixels decodificados aqui (PPM/PGM/BMP).
---@param path string
---@param protocol string
---@param opts table|nil { cols=integer, rows=integer }
---@return string|nil sequence, string|nil err
function M.escape_sequence(path, protocol, opts)
  opts = opts or {}
  local info, err = M.image_info(path)
  if not info then
    return nil, err
  end
  if protocol == 'sixel' then
    local pixels = M.decode_pixels(path)
    if not pixels then
      return nil, 'sixel aqui só desenha PPM/PGM/BMP'
        .. ' (sem decodificador ' .. info.format .. ' embutido)'
    end
    return M.sixel_encode(pixels, (opts.cols or 64) * 8)
  end
  if protocol == 'kitty' and info.format ~= 'png' then
    return nil, 'kitty direto só aceita PNG aqui; '
      .. info.format .. ' precisaria de conversão externa'
  end
  if protocol == 'iterm'
      and not ({ png = 1, jpeg = 1, gif = 1, webp = 1 })[info.format] then
    return nil, 'iTerm2 direto não aceita ' .. info.format
      .. ' neste preview'
  end
  if protocol ~= 'kitty' and protocol ~= 'iterm' then
    return nil, 'protocolo desconhecido: ' .. tostring(protocol)
  end
  if info.bytes > 16 * 1024 * 1024 then
    return nil, 'imagem grande demais para desenhar direto ('
      .. info.bytes .. ' bytes; limite 16 MiB)'
  end
  local data = read_bytes(path, 16 * 1024 * 1024)
  if not data then
    return nil, 'não consegui ler ' .. path
  end
  local encoded = base64(data)
  if protocol == 'iterm' then
    return ('\27]1337;File=name=%s;inline=1;width=%d;height=%d:%s\7')
      :format(base64(vim.fn.fnamemodify(path, ':t')),
        opts.cols or 64, opts.rows or 24, encoded)
  end
  -- kitty: APC _G em pedaços de 4096 bytes de base64
  local parts = {}
  local first = true
  for i = 1, #encoded, 4096 do
    local chunk = encoded:sub(i, i + 4095)
    local more = i + 4096 <= #encoded and 1 or 0
    if first then
      parts[#parts + 1] = ('\27_Gf=100,a=T,c=%d,r=%d,m=%d;%s\27\\')
        :format(opts.cols or 64, opts.rows or 24, more, chunk)
      first = false
    else
      parts[#parts + 1] = ('\27_Gm=%d;%s\27\\'):format(more, chunk)
    end
  end
  return table.concat(parts)
end

---@param info table
---@return string[]
function M.format_info(info)
  local lines = {
    ('arquivo: %s'):format(info.path),
    ('formato: %s · tamanho: %d bytes'):format(
      info.format, info.bytes),
  }
  if info.width then
    lines[#lines + 1] = ('dimensões: %s x %s px'):format(
      tostring(info.width), tostring(info.height or '?'))
  else
    lines[#lines + 1] = 'dimensões: não lidas do cabeçalho'
  end
  return lines
end

--- Linhas do preview de imagem e o modo real usado:
--- 'kitty'|'iterm'|'sixel' (sequência pronta em .sequence),
--- 'ascii' ou 'metadados'. Nunca anuncia desenho que não fez.
---@param path string
---@param opts table|nil { env=table, cols=integer, rows=integer }
---@return table|nil preview, string|nil err
function M.image_preview(path, opts)
  opts = opts or {}
  local info, err = M.image_info(path)
  if not info then
    return nil, err
  end
  local protocol, how = M.detect_protocol(opts.env)
  local lines = M.format_info(info)
  if protocol then
    local sequence, seq_err = M.escape_sequence(path, protocol, opts)
    if sequence then
      lines[#lines + 1] = ('desenho: protocolo %s (%s)')
        :format(protocol, how)
      return { mode = protocol, info = info, lines = lines,
        sequence = sequence }
    end
    lines[#lines + 1] = 'desenho: ' .. tostring(seq_err)
  else
    lines[#lines + 1] = 'desenho: ' .. how
  end
  local ascii = M.ascii_preview(path, opts.cols)
  if ascii then
    lines[#lines + 1] = 'preview ASCII (decodificador próprio):'
    vim.list_extend(lines, ascii)
    return { mode = 'ascii', info = info, lines = lines }
  end
  lines[#lines + 1] = 'preview: só metadados — sem protocolo'
    .. ' gráfico utilizável e sem decodificador '
    .. info.format .. ' embutido'
  return { mode = 'metadados', info = info, lines = lines }
end

-- ── Mermaid ──────────────────────────────────────────────────

---@param lines string[]
---@return table[] blocks { first, last, lines } (1-based, sem cercas)
function M.extract_mermaid_blocks(lines)
  local blocks, current = {}, nil
  for i, line in ipairs(lines) do
    if current then
      if line:match('^%s*```%s*$') then
        current.last = i - 1
        blocks[#blocks + 1] = current
        current = nil
      else
        current.lines[#current.lines + 1] = line
      end
    elseif line:match('^%s*```%s*mermaid%s*$') then
      current = { first = i + 1, last = #lines, lines = {} }
    end
  end
  if current then
    blocks[#blocks + 1] = current
  end
  return blocks
end

local function clean_label(text)
  text = vim.trim(text or '')
  text = text:gsub('^"', ''):gsub('"$', '')
  return require('grandoj.security').display(text)
end

--- Renderizador de texto próprio, simples e declarado: entende
--- flowchart/graph (nós e setas com rótulo), sequenceDiagram
--- (participantes e mensagens) e lista o resto como está.
---@param block_lines string[]
---@return string[]
function M.render_mermaid_text(block_lines)
  local kind = 'diagrama'
  local nodes, node_order, edges, messages = {}, {}, {}, {}
  local function node(id, label)
    id = vim.trim(id)
    if id == '' then return nil end
    if not nodes[id] then
      nodes[id] = label and clean_label(label) or id
      node_order[#node_order + 1] = id
    elseif label then
      nodes[id] = clean_label(label)
    end
    return id
  end
  local function parse_node(token)
    token = vim.trim(token)
    local id, label = token:match('^([%w_%-]+)%s*%[(.-)%]$')
    if not id then
      id, label = token:match('^([%w_%-]+)%s*%((.-)%)$')
    end
    if not id then
      id, label = token:match('^([%w_%-]+)%s*{(.-)}$')
    end
    if not id then
      id = token:match('^([%w_%-]+)$')
    end
    return id and node(id, label) or nil
  end
  for _, raw in ipairs(block_lines) do
    local line = vim.trim(raw)
    if line ~= '' and not line:match('^%%') then
      local head = line:match('^(%w+)')
      if head == 'flowchart' or head == 'graph' then
        kind = 'fluxograma (' .. line .. ')'
      elseif head == 'sequenceDiagram' then
        kind = 'diagrama de sequência'
      elseif head == 'classDiagram' or head == 'stateDiagram'
          or head == 'stateDiagram-v2' or head == 'erDiagram'
          or head == 'gantt' or head == 'pie' then
        kind = line .. ' (renderização textual simples)'
        messages[#messages + 1] = line
      else
        local who, alias = line:match(
          '^participant%s+([%w_%-]+)%s+as%s+(.+)$')
        local solo = line:match('^participant%s+([%w_%-]+)$')
        local from, arrow, to, text = line:match(
          '^([%w_%-]+)%s*(%-%->>?)%s*([%w_%-]+)%s*:%s*(.*)$')
        if who then
          node(who, alias)
        elseif solo then
          node(solo)
        elseif from and kind:find('sequência', 1, true) then
          node(from)
          node(to)
          messages[#messages + 1] = ('%s ──▶ %s: %s'):format(
            nodes[from], nodes[to], clean_label(text))
        else
          -- setas de fluxograma: A --> B, A -- rótulo --> B,
          -- A -->|rótulo| B, A --- B, A -.-> B, A ==> B
          local left, label, right = line:match(
            '^(.-)%s*%-%-%s*(.-)%s*%-%->%s*(.+)$')
          if not left then
            left, label, right = line:match(
              '^(.-)%s*[%-%=%.]+[%-=]>?%s*|([^|]*)|%s*(.+)$')
          end
          if not left then
            left, right = line:match(
              '^(.-)%s*[%-%=%.]+[%-=]>%s*(.+)$')
            label = nil
          end
          if not left then
            left, right = line:match('^(.-)%s*%-%-%-%s*(.+)$')
          end
          local a = left and parse_node(left)
          local b = right and parse_node(right)
          if a and b then
            edges[#edges + 1] = { from = a, to = b,
              label = label and clean_label(label) or nil }
          elseif parse_node(line) then
            -- nó solto já registrado
          else
            messages[#messages + 1] = clean_label(line)
          end
        end
      end
    end
  end
  local out = { 'Mermaid · ' .. kind
    .. ' · renderização em texto (própria, simples)' }
  if #node_order > 0 then
    out[#out + 1] = ''
    out[#out + 1] = 'nós/participantes:'
    for _, id in ipairs(node_order) do
      out[#out + 1] = nodes[id] == id
        and ('  [%s]'):format(id)
        or ('  [%s] %s'):format(id, nodes[id])
    end
  end
  if #edges > 0 then
    out[#out + 1] = ''
    out[#out + 1] = 'ligações:'
    for _, edge in ipairs(edges) do
      out[#out + 1] = ('  %s ──▶ %s%s'):format(
        nodes[edge.from], nodes[edge.to],
        edge.label and edge.label ~= ''
          and ('  (' .. edge.label .. ')') or '')
    end
  end
  if #messages > 0 then
    out[#out + 1] = ''
    vim.list_extend(out, messages)
  end
  if #node_order == 0 and #edges == 0 and #messages == 0 then
    out[#out + 1] = '(bloco Mermaid vazio ou não reconhecido)'
  end
  return require('grandoj.security').lines(out)
end

---@return boolean
function M.mmdc_available()
  return vim.fn.executable('mmdc') == 1
end

--- Renderiza Mermaid: mmdc (se presente, workspace confiável e
--- não desligado) gera PNG temporário para o preview de imagem;
--- qualquer falha cai para o texto próprio, declarando o motivo.
---@param block_lines string[]
---@param opts table|nil { root=string, use_mmdc=boolean }
---@return table result { mode='mmdc'|'texto', lines, png?, note }
function M.render_mermaid(block_lines, opts)
  opts = opts or {}
  local note = nil
  if opts.use_mmdc ~= false and M.mmdc_available() then
    local root = opts.root or vim.fn.getcwd()
    if require('grandoj.workspace.trust').is_trusted(root) then
      local tmp = vim.fn.tempname()
      local input, output = tmp .. '.mmd', tmp .. '.png'
      vim.fn.writefile(block_lines, input)
      -- mmdc roda Chromium headless: só em workspace confiável,
      -- entrada é o bloco, saída é temporária nossa
      local result = vim.system(
        { 'mmdc', '-i', input, '-o', output, '-b', 'transparent' },
        { text = true, cwd = root }):wait(60000)
      vim.fn.delete(input)
      if result.code == 0 and vim.uv.fs_stat(output) then
        return { mode = 'mmdc', png = output,
          note = 'renderizado com mmdc (Chromium headless)',
          lines = { 'Mermaid · renderizado com mmdc' } }
      end
      vim.fn.delete(output)
      note = 'mmdc falhou (código ' .. result.code
        .. '); usando texto próprio'
    else
      note = 'mmdc presente, mas workspace não confiável;'
        .. ' usando texto próprio'
    end
  elseif opts.use_mmdc ~= false then
    note = 'mmdc ausente no PATH; usando texto próprio'
  end
  local lines = M.render_mermaid_text(block_lines)
  if note then
    table.insert(lines, 2, note)
  end
  return { mode = 'texto', lines = lines, note = note }
end

local function show_float(title, lines)
  return require('grandoj.ui.float').open(title, lines)
end

--- Desenha a sequência no tty, na posição do float. Fora de um
--- terminal de verdade (headless/teste) não escreve nada e diz.
---@param preview table de image_preview
---@param win integer
---@return boolean drawn, string|nil err
function M.draw(preview, win)
  if not preview.sequence then
    return false, 'sem sequência gráfica neste preview'
  end
  if #vim.api.nvim_list_uis() == 0 then
    return false, 'sem interface de terminal para desenhar'
  end
  local tty = io.open('/dev/tty', 'wb')
  if not tty then
    return false, 'sem acesso ao /dev/tty para desenhar'
  end
  local pos = vim.api.nvim_win_get_position(win)
  tty:write(('\27[s\27[%d;%dH'):format(pos[1] + 2, pos[2] + 2))
  tty:write(preview.sequence)
  tty:write('\27[u')
  tty:flush()
  tty:close()
  return true
end

---@param path string
---@param opts table|nil
---@return table|nil preview, string|nil err
function M.open_image(path, opts)
  local preview, err = M.image_preview(path, opts)
  if not preview then
    echo(tostring(err), 'WarningMsg')
    return nil, err
  end
  local win, buf = show_float(
    'Preview · ' .. vim.fn.fnamemodify(path, ':t'), preview.lines)
  vim.keymap.set('n', 'q', function()
    vim.api.nvim_win_close(0, true)
  end, { buffer = buf, nowait = true })
  if preview.sequence then
    vim.schedule(function()
      if vim.api.nvim_win_is_valid(win) then
        local drawn, draw_err = M.draw(preview, win)
        if not drawn then
          echo('imagem não desenhada: ' .. tostring(draw_err),
            'WarningMsg')
        end
      end
    end)
  end
  return preview
end

---@param block_lines string[]
---@param opts table|nil
---@return table result
function M.open_mermaid(block_lines, opts)
  local result = M.render_mermaid(block_lines, opts)
  if result.mode == 'mmdc' and result.png then
    local preview = M.open_image(result.png, opts)
    if preview then
      echo(result.note)
      return result
    end
  end
  local _, buf = show_float('Preview · Mermaid', result.lines)
  vim.keymap.set('n', 'q', function()
    vim.api.nvim_win_close(0, true)
  end, { buffer = buf, nowait = true })
  return result
end

local IMAGE_EXT = { png = 1, jpg = 1, jpeg = 1, gif = 1, webp = 1,
  bmp = 1, svg = 1, ppm = 1, pgm = 1 }

--- Sem argumento: imagem do buffer atual, bloco Mermaid sob o
--- cursor (ou o primeiro) em markdown, ou arquivo .mmd inteiro.
---@param path string|nil
function M.open(path)
  if path and path ~= '' then
    path = vim.fn.expand(path)
    if path:match('%.mmd$') or path:match('%.mermaid$') then
      return M.open_mermaid(vim.fn.readfile(path))
    end
    return M.open_image(path)
  end
  local name = vim.api.nvim_buf_get_name(0)
  local ext = name:match('%.([%w]+)$')
  if ext and IMAGE_EXT[ext:lower()] then
    return M.open_image(name)
  end
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  if name:match('%.mmd$') or name:match('%.mermaid$')
      or vim.bo.filetype == 'mermaid' then
    return M.open_mermaid(lines)
  end
  local blocks = M.extract_mermaid_blocks(lines)
  if #blocks == 0 then
    echo('nada para preview: abra uma imagem, um .mmd ou um'
      .. ' markdown com bloco ```mermaid', 'WarningMsg')
    return nil
  end
  local cursor = vim.api.nvim_win_get_cursor(0)[1]
  for _, block in ipairs(blocks) do
    if cursor >= block.first - 1 and cursor <= block.last + 1 then
      return M.open_mermaid(block.lines)
    end
  end
  return M.open_mermaid(blocks[1].lines)
end

---@return string[]
function M.health_lines()
  local protocol, how = M.detect_protocol()
  return {
    protocol
      and ('preview de imagem: protocolo %s (%s)')
        :format(protocol, how)
      or ('preview de imagem: ' .. how
        .. ' — fallback metadados/ASCII (PPM/PGM/BMP)'),
    M.mmdc_available()
      and 'mermaid: mmdc presente (só roda em workspace confiável)'
      or 'mermaid: mmdc ausente — renderização em texto própria',
  }
end

M.actions = {
  { id = 'grandoj.preview.open',
    description = 'Preview de imagem ou Mermaid',
    callback = function() M.open() end },
}

---@param config table|nil
function M.setup(config)
  state.config = config
  vim.api.nvim_create_user_command('GrandoJPreview', function(cmd)
    M.open(cmd.fargs[1])
  end, { nargs = '?', desc = 'Preview de imagem/Mermaid do GrandoJ',
    complete = 'file' })
  local ok, registry = pcall(require, 'grandoj.core.actions')
  if ok then
    for _, action in ipairs(M.actions) do
      registry.register(action)
    end
  end
  return M
end

return M
