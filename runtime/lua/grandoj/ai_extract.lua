--- Extração local de documentos para anexo de IA: PDF, DOCX,
--- XLSX, PPTX, ODT, ODS, ODP, RTF, HTML, XML, CSV e TSV viram
--- texto rotulado com a origem, sem download e sem executar
--- macro nem código do documento. Ferramentas do sistema são
--- detectadas e declaradas: pdftotext (PDF), python3 ou unzip
--- (abrir o zip dos formatos Office/OpenDocument; o XML é
--- interpretado aqui, em Lua). Sem ferramenta, o fallback de
--- PDF lê streams sem compressão e declara o que faltou.
--- Corrompido, protegido por senha ou só-imagem (sem OCR)
--- devolve erro honesto — nunca texto inventado.
local M = {}

local doc_ext = {
  pdf = 'pdf', docx = 'docx', xlsx = 'xlsx', pptx = 'pptx',
  odt = 'odt', ods = 'ods', odp = 'odp', rtf = 'rtf',
  html = 'html', htm = 'html', xml = 'xml',
  csv = 'csv', tsv = 'tsv',
  doc = 'ole', xls = 'ole', ppt = 'ole', ipynb = 'ipynb',
}

---@return table ferramentas locais detectadas
function M.tools()
  return {
    pdftotext = vim.fn.executable('pdftotext') == 1,
    python3 = vim.fn.executable('python3') == 1,
    unzip = vim.fn.executable('unzip') == 1,
  }
end

---@param name string
---@param head string primeiros bytes
---@return string|nil tipo de documento
function M.classify(name, head)
  head = head or ''
  if head:sub(1, 5) == '%PDF-' then
    return 'pdf'
  end
  if head:sub(1, 4) == '\208\207\17\224' then
    return 'ole'
  end
  local ext = (name or ''):lower():match('%.([%w]+)$')
  if ext and doc_ext[ext] then
    -- Office/OpenDocument é zip: extensão sem PK é arquivo trocado
    if ext:match('^[dxpo]') and ext ~= 'pdf'
        and head:sub(1, 2) ~= 'PK' and ext ~= 'odt'
        and ext ~= 'ods' and ext ~= 'odp' then
      return doc_ext[ext]
    end
    return doc_ext[ext]
  end
  if head:sub(1, 2) == 'PK' then
    return 'zip'
  end
  if head:match('^%s*{\\rtf') then
    return 'rtf'
  end
  local lower = head:sub(1, 512):lower()
  if lower:find('<!doctype html', 1, true)
      or lower:find('<html', 1, true) then
    return 'html'
  end
  return nil
end


--- Roda ferramenta local separando stdout de stderr (aviso do
--- pdftotext não pode virar "texto do documento").
---@param argv string[]
---@return string stdout, integer codigo
local function run(argv)
  if vim.system then
    local result = vim.system(argv, { text = true }):wait()
    return result.stdout or '', result.code or 1
  end
  local out = vim.fn.system(argv)
  return out, vim.v.shell_error
end

local function read_all(path, limit)
  local f = io.open(path, 'rb')
  if not f then
    return nil
  end
  local data = f:read(limit or '*a')
  f:close()
  return data
end

local function decode_entities(text)
  text = text:gsub('&#[xX](%x+);', function(hex)
    local code = tonumber(hex, 16)
    return code and vim.fn.nr2char(code) or ''
  end)
  text = text:gsub('&#(%d+);', function(dec)
    local code = tonumber(dec)
    return code and vim.fn.nr2char(code) or ''
  end)
  local named = {
    lt = '<', gt = '>', amp = '&', quot = '"', apos = "'",
    nbsp = ' ', eacute = 'é', egrave = 'è', aacute = 'á',
    agrave = 'à', acirc = 'â', ecirc = 'ê', icirc = 'î',
    ocirc = 'ô', ucirc = 'û', atilde = 'ã', otilde = 'õ',
    ccedil = 'ç', Eacute = 'É', Aacute = 'Á', Ccedil = 'Ç',
    Atilde = 'Ã', Otilde = 'Õ', mdash = '—', ndash = '–',
    hellip = '…', laquo = '«', raquo = '»',
  }
  return (text:gsub('&([%a]+);', function(name)
    return named[name] or ('&' .. name .. ';')
  end))
end

local function clean_lines(text)
  text = text:gsub('\r\n?', '\n')
  text = text:gsub('[ \t]+\n', '\n')
  text = text:gsub('\n\n\n+', '\n\n')
  return vim.trim(text)
end

--- Texto de um bloco XML: concatena os nós de texto pedidos.
local function block_text(block, text_tag)
  local parts = {}
  local pattern = '<' .. text_tag .. '[^>]*>(.-)</' .. text_tag .. '>'
  for chunk in block:gmatch(pattern) do
    parts[#parts + 1] = decode_entities(chunk:gsub('<[^>]+>', ''))
  end
  return table.concat(parts)
end

local function paragraphs(xml, block_tag, text_tag)
  local out = {}
  local pattern = '<' .. block_tag .. '[%s>].-</' .. block_tag .. '>'
  for block in xml:gmatch(pattern) do
    local text = block_text(block, text_tag)
    text = text:gsub('<[^>]+>', '')
    if vim.trim(text) ~= '' then
      out[#out + 1] = text
    end
  end
  return out
end

-- Zip (Office/OpenDocument) ---------------------------------------------
-- Só leitura de entradas XML; macro (vbaProject) é declarada e
-- ignorada, nunca executada. Entrada cifrada/corrompida = erro.

local zip_python = [[
import json, sys, zipfile
path = sys.argv[1]
try:
    zf = zipfile.ZipFile(path)
except Exception as e:
    print('ERRO-ZIP: ' + str(e), file=sys.stderr); sys.exit(3)
names = zf.namelist()
entries, total, truncated = {}, 0, False
for info in zf.infolist():
    name = info.filename
    if not (name.endswith('.xml') or name.endswith('.rels')):
        continue
    if info.file_size > 4 * 1024 * 1024 or total > 16 * 1024 * 1024:
        truncated = True; continue
    try:
        data = zf.read(name)
    except RuntimeError as e:
        print('ERRO-SENHA: ' + str(e), file=sys.stderr); sys.exit(4)
    except Exception as e:
        print('ERRO-ZIP: ' + str(e), file=sys.stderr); sys.exit(3)
    total += len(data)
    entries[name] = data.decode('utf-8', 'replace')
print(json.dumps({'names': names, 'entries': entries,
  'truncated': truncated,
  'macro': any('vbaProject' in n for n in names)}))
]]

---@param path string
---@param opts table|nil { zip_tool = 'python3'|'unzip'|'none' }
---@return table|nil { names, entries, macro, truncated }, string|nil err
local function zip_read(path, opts)
  opts = opts or {}
  local tools = M.tools()
  local tool = opts.zip_tool
    or (tools.python3 and 'python3')
    or (tools.unzip and 'unzip') or 'none'
  if tool == 'python3' and tools.python3 then
    local out, code = run({ 'python3', '-c', zip_python, path })
    if code ~= 0 then
      if out:find('ERRO-SENHA', 1, true) then
        return nil, 'documento protegido por senha: não dá para '
          .. 'extrair o texto sem a senha'
      end
      return nil, 'arquivo corrompido ou não é um documento '
        .. 'Office/OpenDocument válido (zip ilegível)'
    end
    local ok, parsed = pcall(vim.json.decode, out)
    if not ok or type(parsed) ~= 'table' then
      return nil, 'não foi possível ler o documento (zip ilegível)'
    end
    return parsed
  end
  if tool == 'unzip' and tools.unzip then
    local listing_text, list_code = run(
      { 'unzip', '-Z1', '--', path })
    local listing = vim.split(listing_text, '\n', { plain = true })
    if list_code ~= 0 then
      return nil, 'arquivo corrompido ou não é um documento '
        .. 'Office/OpenDocument válido (zip ilegível)'
    end
    local entries, truncated, macro = {}, false, false
    for _, name in ipairs(listing) do
      if name:find('vbaProject', 1, true) then
        macro = true
      end
      if (name:match('%.xml$') or name:match('%.rels$'))
          and not name:find('%.%.', 1, false) then
        if #vim.tbl_keys(entries) >= 200 then
          truncated = true
        else
          local content, entry_code = run(
            { 'unzip', '-p', '--', path, name })
          if entry_code ~= 0 then
            return nil, 'documento protegido por senha ou '
              .. 'corrompido (entrada ilegível: ' .. name .. ')'
          end
          if #content > 4 * 1024 * 1024 then
            truncated = true
          else
            entries[name] = content
          end
        end
      end
    end
    return { names = listing, entries = entries, macro = macro,
      truncated = truncated }
  end
  return nil, 'extrair documento Office/OpenDocument precisa de '
    .. 'python3 ou unzip na máquina (nenhum encontrado); nada foi '
    .. 'baixado nem instalado'
end

local function macro_note(zip)
  return zip.macro
    and ' · contém macro (ignorada, nunca executada)' or ''
end

local function extract_docx(zip)
  local xml = zip.entries['word/document.xml']
  if not xml then
    return nil, 'não é um DOCX válido (falta word/document.xml); '
      .. 'arquivo corrompido ou trocado'
  end
  xml = xml:gsub('<w:tab[^>]*/>', '\t'):gsub('<w:br[^>]*/>', '\n')
  local lines = paragraphs(xml, 'w:p', 'w:t')
  for _, part in ipairs({ 'word/footnotes.xml', 'word/endnotes.xml' }) do
    if zip.entries[part] then
      local notes = paragraphs(zip.entries[part], 'w:p', 'w:t')
      if #notes > 0 then
        lines[#lines + 1] = '[notas]'
        vim.list_extend(lines, notes)
      end
    end
  end
  local meta = 'documento Word (DOCX)'
  local app = zip.entries['docProps/app.xml'] or ''
  local pages = app:match('<Pages>(%d+)</Pages>')
  if pages then
    meta = meta .. (' · %s página(s)'):format(pages)
  end
  return table.concat(lines, '\n'), meta .. macro_note(zip)
end

local function column_index(ref)
  local letters = ref:match('^([A-Z]+)')
  if not letters then
    return 1
  end
  local index = 0
  for i = 1, #letters do
    index = index * 26 + (letters:byte(i) - 64)
  end
  return index
end

local function extract_xlsx(zip)
  local workbook = zip.entries['xl/workbook.xml']
  if not workbook then
    return nil, 'não é um XLSX válido (falta xl/workbook.xml); '
      .. 'arquivo corrompido ou trocado'
  end
  local shared = {}
  local shared_xml = zip.entries['xl/sharedStrings.xml']
  if shared_xml then
    for si in shared_xml:gmatch('<si[ >].-</si>') do
      shared[#shared + 1] = block_text(si, 't')
    end
  end
  local rels = {}
  local rels_xml = zip.entries['xl/_rels/workbook.xml.rels'] or ''
  for id, target in rels_xml:gmatch('Id="([^"]+)"[^>]*Target="([^"]+)"') do
    rels[id] = target
  end
  for target, id in rels_xml:gmatch('Target="([^"]+)"[^>]*Id="([^"]+)"') do
    rels[id] = rels[id] or target
  end
  local sheets = {}
  for attrs in workbook:gmatch('<sheet%s+([^>]+)/?>') do
    local name = attrs:match('name="([^"]+)"') or 'planilha'
    local rid = attrs:match('r:id="([^"]+)"')
    local target = rid and rels[rid] or nil
    local entry = nil
    if target then
      target = target:gsub('^/', ''):gsub('^xl/', '')
      entry = zip.entries['xl/' .. target]
        or zip.entries[target]
    end
    sheets[#sheets + 1] = { name = decode_entities(name), xml = entry }
  end
  if #sheets == 0 then
    return nil, 'XLSX sem planilhas legíveis (corrompido?)'
  end
  local out = {}
  for _, sheet in ipairs(sheets) do
    out[#out + 1] = ('[planilha: %s]'):format(sheet.name)
    if not sheet.xml then
      out[#out + 1] = '(planilha ilegível no arquivo)'
    else
      for row in sheet.xml:gmatch('<row[%s>].-</row>') do
        local cells, max_col = {}, 0
        for attrs, inner in row:gmatch('<c%s+([^>]*)>(.-)</c>') do
          local ref = attrs:match('r="([^"]+)"') or ''
          local kind = attrs:match('t="([^"]+)"')
          local value = inner:match('<v>(.-)</v>')
          local text = ''
          if kind == 's' and value then
            text = shared[tonumber(value) + 1] or ''
          elseif kind == 'inlineStr' then
            text = block_text(inner, 't')
          elseif value then
            text = decode_entities(value)
          end
          local col = column_index(ref)
          cells[col] = text
          max_col = math.max(max_col, col)
        end
        local fields = {}
        for col = 1, max_col do
          fields[col] = cells[col] or ''
        end
        local line = table.concat(fields, '\t')
        if vim.trim(line) ~= '' then
          out[#out + 1] = line
        end
      end
    end
  end
  local names = {}
  for _, sheet in ipairs(sheets) do
    names[#names + 1] = sheet.name
  end
  return table.concat(out, '\n'),
    ('planilha Excel (XLSX) · %d planilha(s): %s'):format(
      #sheets, table.concat(names, ', ')) .. macro_note(zip)
end

local function extract_pptx(zip)
  local slides = {}
  for name in pairs(zip.entries) do
    local num = name:match('^ppt/slides/slide(%d+)%.xml$')
    if num then
      slides[#slides + 1] = { num = tonumber(num), name = name }
    end
  end
  if #slides == 0 then
    return nil, 'não é um PPTX válido (sem slides); arquivo '
      .. 'corrompido ou trocado'
  end
  table.sort(slides, function(a, b) return a.num < b.num end)
  local out = {}
  for index, slide in ipairs(slides) do
    out[#out + 1] = ('[slide %d]'):format(index)
    vim.list_extend(out,
      paragraphs(zip.entries[slide.name], 'a:p', 'a:t'))
  end
  return table.concat(out, '\n'),
    ('apresentação PowerPoint (PPTX) · %d slide(s)'):format(#slides)
      .. macro_note(zip)
end

local function odf_block_text(block)
  local text = block:gsub('<text:s[^>]*/>', ' ')
    :gsub('<text:tab[^>]*/>', '\t')
    :gsub('<text:line%-break[^>]*/>', '\n')
  text = text:gsub('<[^>]+>', '')
  return decode_entities(text)
end

local function extract_odf(zip, kind)
  local xml = zip.entries['content.xml']
  if not xml then
    return nil, 'não é um documento OpenDocument válido '
      .. '(falta content.xml); arquivo corrompido ou trocado'
  end
  local labels = {
    odt = 'documento OpenDocument (ODT)',
    ods = 'planilha OpenDocument (ODS)',
    odp = 'apresentação OpenDocument (ODP)',
  }
  local meta = labels[kind]
  local meta_xml = zip.entries['meta.xml'] or ''
  local pages = meta_xml:match('meta:page%-count="(%d+)"')
  if pages then
    meta = meta .. (' · %s página(s)'):format(pages)
  end
  local out = {}
  if kind == 'ods' then
    local tables = 0
    for attrs, table_xml in xml:gmatch(
        '<table:table%s+([^>]*)>(.-)</table:table>') do
      tables = tables + 1
      local name = attrs:match('table:name="([^"]+)"')
      out[#out + 1] = ('[planilha: %s]'):format(
        decode_entities(name or ('tabela ' .. tables)))
      for row in table_xml:gmatch(
          '<table:table%-row[^>]*>(.-)</table:table%-row>') do
        local cells = {}
        for cell in row:gmatch(
            '<table:table%-cell[^>]*>(.-)</table:table%-cell>') do
          local cell_lines = {}
          for block in cell:gmatch(
              '<text:p[^>]*>(.-)</text:p>') do
            cell_lines[#cell_lines + 1] = odf_block_text(block)
          end
          cells[#cells + 1] = table.concat(cell_lines, ' ')
        end
        local line = table.concat(cells, '\t')
        if vim.trim(line) ~= '' then
          out[#out + 1] = line
        end
      end
    end
    meta = meta .. (' · %d planilha(s)'):format(tables)
  else
    if kind == 'odp' then
      local count = 0
      for _ in xml:gmatch('<draw:page[%s>]') do
        count = count + 1
      end
      if count > 0 then
        meta = meta .. (' · %d slide(s)'):format(count)
      end
    end
    for block in xml:gmatch('<text:[ph][^>]*>(.-)</text:[ph]>') do
      local text = odf_block_text(block)
      if vim.trim(text) ~= '' then
        out[#out + 1] = text
      end
    end
  end
  return table.concat(out, '\n'), meta .. macro_note(zip)
end

-- RTF -------------------------------------------------------------------

local function extract_rtf(data)
  local skip_groups = {
    fonttbl = true, colortbl = true, stylesheet = true,
    info = true, pict = true, object = true, header = true,
    footer = true, footnote = false, generator = true,
    themedata = true, colorschememapping = true, datastore = true,
    latentstyles = true, listtable = true, listoverridetable = true,
    rsidtbl = true, mmathPr = true, wgrffmtfilter = true,
  }
  local out, i, depth, skip_depth = {}, 1, 0, nil
  local uc_skip = 1
  while i <= #data do
    local ch = data:sub(i, i)
    if ch == '{' then
      depth = depth + 1
      i = i + 1
    elseif ch == '}' then
      if skip_depth and depth == skip_depth then
        skip_depth = nil
      end
      depth = depth - 1
      i = i + 1
    elseif ch == '\\' then
      local nxt = data:sub(i + 1, i + 1)
      if nxt == "'" then
        local hex = data:sub(i + 2, i + 3)
        local byte = tonumber(hex, 16)
        if byte and not skip_depth then
          out[#out + 1] = vim.fn.nr2char(byte)
        end
        i = i + 4
      elseif nxt == '{' or nxt == '}' or nxt == '\\' then
        if not skip_depth then
          out[#out + 1] = nxt
        end
        i = i + 2
      elseif nxt == '*' then
        -- destino ignorável {\*\...}: pula o grupo inteiro
        if not skip_depth then
          skip_depth = depth
        end
        i = i + 2
      elseif nxt == '~' then
        if not skip_depth then out[#out + 1] = ' ' end
        i = i + 2
      else
        local word, arg, consumed = data:sub(i + 1)
          :match('^(%a+)(-?%d*) ?()')
        if not word then
          i = i + 2
        else
          if skip_groups[word] and not skip_depth then
            skip_depth = depth
          elseif not skip_depth then
            if word == 'par' or word == 'line' or word == 'sect' then
              out[#out + 1] = '\n'
            elseif word == 'tab' then
              out[#out + 1] = '\t'
            elseif word == 'uc' then
              uc_skip = tonumber(arg) or 1
            elseif word == 'u' and arg ~= '' then
              local code = tonumber(arg)
              if code and code < 0 then code = code + 65536 end
              if code then
                out[#out + 1] = vim.fn.nr2char(code)
              end
              -- pula o caractere substituto seguinte
              local rest = data:sub(i + consumed)
              local sub = rest:match("^\\'..") or rest:match('^.')
              i = i + consumed + (uc_skip > 0 and #(sub or '') or 0) - 1
            end
          end
          i = i + consumed
        end
      end
    else
      if not skip_depth and ch ~= '\r' and ch ~= '\n' then
        out[#out + 1] = ch
      end
      i = i + 1
    end
  end
  return clean_lines(table.concat(out)), 'documento RTF'
end

-- HTML/XML ---------------------------------------------------------------

local function extract_markup(data, kind)
  local text = data
  text = text:gsub('<%!%-%-.-%-%->', '')
  text = text:gsub('<[Hh][Ee][Aa][Dd].-</[Hh][Ee][Aa][Dd]>', '')
  text = text:gsub('<[Ss][Cc][Rr][Ii][Pp][Tt].-</[Ss][Cc][Rr][Ii][Pp][Tt]>', '')
  text = text:gsub('<[Ss][Tt][Yy][Ll][Ee].-</[Ss][Tt][Yy][Ll][Ee]>', '')
  text = text:gsub('<[Bb][Rr][^>]*>', '\n')
  text = text:gsub('</[Pp][^>]*>', '\n\n')
  text = text:gsub('</[Dd][Ii][Vv][^>]*>', '\n')
  text = text:gsub('</[Hh][1-6][^>]*>', '\n\n')
  text = text:gsub('<[Ll][Ii][^>]*>', '\n- ')
  text = text:gsub('</[Tt][DdHh][^>]*>', '\t')
  text = text:gsub('</[Tt][Rr][^>]*>', '\n')
  text = text:gsub('<[^>]+>', '')
  text = decode_entities(text)
  local title = data:match('<[Tt][Ii][Tt][Ll][Ee][^>]*>(.-)</[Tt][Ii][Tt][Ll][Ee]>')
  local meta = kind == 'html' and 'página HTML' or 'documento XML'
  if title and vim.trim(title) ~= '' then
    meta = meta .. ' · título: ' .. vim.trim(decode_entities(title))
  end
  return clean_lines(text), meta
end

-- PDF --------------------------------------------------------------------
-- pdftotext quando presente; senão parser mínimo: streams
-- FlateDecode inflam via python3/zlib (declarado) e o texto sai
-- dos operadores Tj/TJ. Sem pdftotext e sem python3, só stream
-- sem compressão é lido — o erro diz exatamente o que faltou.

local pdf_inflate_python = [[
import json, re, sys, zlib
data = open(sys.argv[1], 'rb').read()
streams = []
for m in re.finditer(rb'stream\r?\n(.*?)endstream', data, re.S):
    raw = m.group(1).rstrip(b'\r\n')
    dict_part = data[max(0, m.start() - 600):m.start()]
    if b'FlateDecode' in dict_part:
        try:
            raw = zlib.decompress(raw)
        except Exception:
            continue
    if b'Tj' in raw or b'TJ' in raw:
        streams.append(raw.decode('latin-1'))
print(json.dumps(streams))
]]

local function latin1_to_utf8(text)
  local winansi = {
    [0x80] = '€', [0x85] = '…', [0x91] = '‘', [0x92] = '’',
    [0x93] = '“', [0x94] = '”', [0x96] = '–', [0x97] = '—',
    [0x95] = '•',
  }
  return (text:gsub('[\128-\255]', function(ch)
    local byte = ch:byte()
    return winansi[byte] or vim.fn.nr2char(byte)
  end))
end

local function pdf_string(content, i)
  -- content[i] == '(' ; devolve texto e posição após ')'
  local out, depth = {}, 1
  i = i + 1
  while i <= #content and depth > 0 do
    local ch = content:sub(i, i)
    if ch == '\\' then
      local nxt = content:sub(i + 1, i + 1)
      local escapes = { n = '\n', r = '\r', t = '\t',
        ['('] = '(', [')'] = ')', ['\\'] = '\\' }
      if escapes[nxt] then
        out[#out + 1] = escapes[nxt]
        i = i + 2
      elseif nxt:match('%d') then
        local octal = content:sub(i + 1, i + 3):match('^%d%d?%d?')
        out[#out + 1] = string.char(tonumber(octal, 8) % 256)
        i = i + 1 + #octal
      else
        i = i + 2
      end
    elseif ch == '(' then
      depth = depth + 1
      out[#out + 1] = ch
      i = i + 1
    elseif ch == ')' then
      depth = depth - 1
      if depth > 0 then
        out[#out + 1] = ch
      end
      i = i + 1
    else
      out[#out + 1] = ch
      i = i + 1
    end
  end
  return table.concat(out), i
end

local function pdf_content_text(content)
  local out, i = {}, 1
  local pending = {}
  while i <= #content do
    local ch = content:sub(i, i)
    if ch == '(' then
      local text
      text, i = pdf_string(content, i)
      pending[#pending + 1] = text
    elseif ch == '[' then
      local parts = {}
      i = i + 1
      while i <= #content and content:sub(i, i) ~= ']' do
        if content:sub(i, i) == '(' then
          local text
          text, i = pdf_string(content, i)
          parts[#parts + 1] = text
        else
          local num = content:sub(i):match('^(-?%d+%.?%d*)')
          if num then
            if tonumber(num) and tonumber(num) < -120 then
              parts[#parts + 1] = ' '
            end
            i = i + #num
          else
            i = i + 1
          end
        end
      end
      i = i + 1
      pending[#pending + 1] = table.concat(parts)
    else
      local word = content:sub(i):match('^([%a%*\'"]+)')
      if word then
        if word == 'Tj' or word == 'TJ' or word == "'"
            or word == '"' then
          if word == "'" or word == '"' then
            out[#out + 1] = '\n'
          end
          out[#out + 1] = table.concat(pending)
          pending = {}
        elseif word == 'T*' or word == 'Td' or word == 'TD' then
          out[#out + 1] = '\n'
          pending = {}
        elseif word == 'ET' then
          out[#out + 1] = '\n'
          pending = {}
        end
        i = i + #word
      else
        i = i + 1
      end
    end
  end
  return latin1_to_utf8(table.concat(out))
end

local function extract_pdf(path, data, opts)
  if data:find('/Encrypt', 1, true) then
    return nil, 'PDF protegido por senha: não dá para extrair '
      .. 'o texto sem a senha'
  end
  local pages = 0
  for _ in data:gmatch('/Type%s*/Page[^s]') do
    pages = pages + 1
  end
  local tools = M.tools()
  local tool = opts.pdf_tool
    or (tools.pdftotext and 'pdftotext') or 'lua'
  local text, how = nil, nil
  if tool == 'pdftotext' and tools.pdftotext then
    local out, code = run({ 'pdftotext', '-raw',
      '-enc', 'UTF-8', '--', path, '-' })
    if code == 0 then
      text, how = out, 'pdftotext'
    end
    if vim.fn.executable('pdfinfo') == 1 then
      local info = run({ 'pdfinfo', '--', path })
      local counted = info:match('Pages:%s*(%d+)')
      if counted then
        pages = tonumber(counted)
      end
    end
  end
  if not text then
    local streams = {}
    if tools.python3 and tool ~= 'none' then
      local out, code = run(
        { 'python3', '-c', pdf_inflate_python, path })
      if code == 0 then
        local ok, parsed = pcall(vim.json.decode, out)
        if ok and type(parsed) == 'table' then
          streams = parsed
          how = 'parser local (streams FlateDecode via python3/zlib)'
        end
      end
    end
    if #streams == 0 then
      -- sem python3: só stream sem compressão, direto em Lua
      for stream in data:gmatch('stream\r?\n(.-)endstream') do
        if stream:find('Tj', 1, true)
            or stream:find('TJ', 1, true) then
          streams[#streams + 1] = stream
        end
      end
      if #streams > 0 then
        how = 'parser local (stream sem compressão)'
      end
    end
    if #streams == 0 then
      return nil, 'não consegui extrair texto deste PDF: '
        .. 'sem pdftotext na máquina e os streams são '
        .. 'comprimidos (precisa de python3 para inflar) — '
        .. 'nada foi baixado nem instalado'
    end
    local parts = {}
    for _, stream in ipairs(streams) do
      parts[#parts + 1] = pdf_content_text(stream)
    end
    text = table.concat(parts, '\n')
  end
  text = clean_lines(text)
  if text == '' then
    return nil, 'PDF sem texto extraível (provavelmente '
      .. 'escaneado/imagem; o GrandoJ não faz OCR) — anexe o '
      .. 'print da página como imagem ou o texto colado'
  end
  local meta = 'documento PDF'
  if pages > 0 then
    meta = meta .. (' · %d página(s)'):format(pages)
  end
  meta = meta .. ' · extração local: ' .. how
  return text, meta
end

---@param path string caminho resolvido do documento
---@param name string nome para classificar
---@param opts table|nil { max_chars?, pdf_tool?, zip_tool? }
---@return table|nil { text, meta, doc_type, truncated }, string|nil err
function M.extract(path, name, opts)
  opts = opts or {}
  local head = read_all(path, 8192) or ''
  local kind = M.classify(name, head)
  if not kind then
    return nil, 'formato de documento não reconhecido: ' .. name
  end
  if kind == 'ole' then
    return nil, 'formato antigo do Office (.doc/.xls/.ppt '
      .. 'binário) não é extraído localmente; salve como '
      .. '.docx/.xlsx/.pptx ou PDF e anexe esse'
  end
  if kind == 'zip' then
    return nil, 'arquivo .zip genérico não é anexado como '
      .. 'documento; anexe os arquivos de dentro dele '
      .. '(documento, imagem ou texto)'
  end
  local text, meta
  if kind == 'docx' or kind == 'xlsx' or kind == 'pptx'
      or kind == 'odt' or kind == 'ods' or kind == 'odp' then
    if head:sub(1, 2) ~= 'PK' then
      return nil, ('%s não é um %s válido (não é zip): arquivo '
        .. 'corrompido ou trocado'):format(name, kind:upper())
    end
    local zip, err = zip_read(path, opts)
    if not zip then
      return nil, err
    end
    if kind == 'docx' then
      text, meta = extract_docx(zip)
    elseif kind == 'xlsx' then
      text, meta = extract_xlsx(zip)
    elseif kind == 'pptx' then
      text, meta = extract_pptx(zip)
    else
      text, meta = extract_odf(zip, kind)
    end
    if text and zip.truncated then
      meta = meta .. ' · partes grandes demais foram puladas '
        .. 'na extração'
    end
  else
    local data = read_all(path, 32 * 1024 * 1024)
    if not data then
      return nil, 'não foi possível ler: ' .. name
    end
    if kind == 'pdf' then
      text, meta = extract_pdf(path, data, opts)
    elseif kind == 'rtf' then
      text, meta = extract_rtf(data)
    elseif kind == 'html' or kind == 'xml' then
      text, meta = extract_markup(data, kind)
    elseif kind == 'ipynb' then
      local ok, nb = pcall(vim.json.decode, data)
      if not ok or type(nb) ~= 'table' or type(nb.cells) ~= 'table' then
        return nil, name .. ' não é um notebook Jupyter válido'
      end
      local parts, code_cells, md_cells = {}, 0, 0
      for index, cell in ipairs(nb.cells) do
        local source = type(cell.source) == 'table'
          and table.concat(cell.source) or tostring(cell.source or '')
        if cell.cell_type == 'markdown' then
          md_cells = md_cells + 1
          parts[#parts + 1] = ('[célula %d · markdown]\n%s')
            :format(index, source)
        elseif cell.cell_type == 'code' then
          code_cells = code_cells + 1
          local lang = nb.metadata and nb.metadata.kernelspec
            and nb.metadata.kernelspec.language or 'código'
          parts[#parts + 1] = ('[célula %d · %s]\n%s')
            :format(index, lang, source)
          for _, output in ipairs(cell.outputs or {}) do
            local txt = output.text
              or (output.data and output.data['text/plain'])
            if type(txt) == 'table' then txt = table.concat(txt) end
            if type(txt) == 'string' and vim.trim(txt) ~= '' then
              parts[#parts + 1] = '[saída]\n' .. txt:sub(1, 2000)
            end
          end
        end
      end
      text = table.concat(parts, '\n\n')
      meta = ('notebook Jupyter · %d célula(s) de código, '
        .. '%d de markdown; imagens/base64 omitidos')
        :format(code_cells, md_cells)
    elseif kind == 'csv' or kind == 'tsv' then
      text = clean_lines(data)
      local rows = 0
      for _ in data:gmatch('\n') do rows = rows + 1 end
      meta = ('%s · %d linha(s)'):format(
        kind == 'csv' and 'planilha CSV' or 'planilha TSV',
        rows + (data:sub(-1) == '\n' and 0 or 1))
    end
  end
  if not text then
    return nil, meta or ('não consegui extrair texto de ' .. name)
  end
  text = clean_lines(text)
  if text == '' then
    return nil, ('%s não tem texto extraível (documento vazio '
      .. 'ou só imagem)'):format(name)
  end
  local max_chars = opts.max_chars or 60000
  local truncated = #text > max_chars
  if truncated then
    text = text:sub(1, max_chars)
  end
  return {
    text = text, meta = meta, doc_type = kind,
    truncated = truncated,
  }
end

return M
