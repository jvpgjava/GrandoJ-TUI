local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api

local fake_cj = vim.fn.getcwd()
  .. '/test/functional/grandoj/fake_creatingj.py'

-- Fixtures geradas na hora (png mínimo válido, pdf, office zip+xml,
-- corrompido, protegido): nenhum binário entra no repositório.
local fixture_python = [=[
import pathlib, struct, sys, zipfile, zlib
d = pathlib.Path(sys.argv[1]); d.mkdir(parents=True, exist_ok=True)
def chunk(kind, data):
    return (struct.pack('>I', len(data)) + kind + data
            + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff))
ihdr = struct.pack('>IIBBBBB', 2, 3, 8, 2, 0, 0, 0)
raw = b''.join(b'\x00' + b'\x00\xff\x00' * 2 for _ in range(3))
png = (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr)
       + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
(d / 'print.png').write_bytes(png)
for i in range(1, 6):
    (d / ('print%d.png' % i)).write_bytes(png)
(d / 'print.bmp').write_bytes(
    b'BM' + struct.pack('<IHHI', 54, 0, 0, 54)
    + struct.pack('<IiiHH', 40, 4, 5, 1, 24) + b'\x00' * 24)
def z(name, entries):
    with zipfile.ZipFile(d / name, 'w') as f:
        for k, v in entries.items():
            f.writestr(k, v)
z('relatorio.docx', {
  'word/document.xml': '<w:document xmlns:w="x"><w:body>'
    '<w:p><w:r><w:t>Relatorio trimestral DOCX</w:t></w:r></w:p>'
    '<w:p><w:r><w:t>Vendas subiram</w:t></w:r></w:p>'
    '</w:body></w:document>',
  'docProps/app.xml': '<Properties><Pages>3</Pages></Properties>'})
z('grande.docx', {
  'word/document.xml': '<w:document xmlns:w="x"><w:body><w:p><w:r>'
    '<w:t>' + 'palavra ' * 3000 + '</w:t></w:r></w:p>'
    '</w:body></w:document>'})
z('planilha.xlsx', {
  'xl/workbook.xml': '<workbook xmlns:r="x"><sheets>'
    '<sheet name="Vendas" r:id="rId1"/></sheets></workbook>',
  'xl/_rels/workbook.xml.rels': '<Relationships>'
    '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/>'
    '</Relationships>',
  'xl/sharedStrings.xml': '<sst><si><t>Produto</t></si>'
    '<si><t>Caneta</t></si></sst>',
  'xl/worksheets/sheet1.xml': '<worksheet><sheetData>'
    '<row><c r="A1" t="s"><v>0</v></c><c r="B1"><v>42</v></c></row>'
    '<row><c r="A2" t="s"><v>1</v></c><c r="B2"><v>7</v></c></row>'
    '</sheetData></worksheet>'})
z('slides.pptx', {
  'ppt/slides/slide1.xml': '<p:sld xmlns:a="x"><a:p><a:r>'
    '<a:t>Abertura da apresentacao</a:t></a:r></a:p></p:sld>',
  'ppt/slides/slide2.xml': '<p:sld xmlns:a="x"><a:p><a:r>'
    '<a:t>Numeros finais</a:t></a:r></a:p></p:sld>'})
z('texto.odt', {
  'content.xml': '<office:document-content xmlns:text="x">'
    '<office:body><office:text><text:p>Texto do ODT</text:p>'
    '</office:text></office:body></office:document-content>',
  'meta.xml': '<office:document-meta xmlns:meta="x"><office:meta>'
    '<meta:document-statistic meta:page-count="2"/>'
    '</office:meta></office:document-meta>'})
z('dados.ods', {
  'content.xml': '<office:document-content xmlns:text="x" '
    'xmlns:table="y"><office:body><office:spreadsheet>'
    '<table:table table:name="Estoque"><table:table-row>'
    '<table:table-cell><text:p>Item</text:p></table:table-cell>'
    '<table:table-cell><text:p>9</text:p></table:table-cell>'
    '</table:table-row></table:table>'
    '</office:spreadsheet></office:body></office:document-content>'})
z('quadro.odp', {
  'content.xml': '<office:document-content xmlns:text="x" '
    'xmlns:draw="y"><office:body><office:presentation>'
    '<draw:page><text:p>Slide ODP um</text:p></draw:page>'
    '<draw:page><text:p>Slide ODP dois</text:p></draw:page>'
    '</office:presentation></office:body>'
    '</office:document-content>'})
content = (b'BT /F1 24 Tf 72 720 Td (Ola PDF de teste) Tj '
           b'T* (Segunda linha do PDF) Tj ET')
comp = zlib.compress(content)
objs = [b'<</Type/Catalog/Pages 2 0 R>>',
        b'<</Type/Pages/Kids[3 0 R]/Count 1>>',
        b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]'
        b'/Resources<</Font<</F1 5 0 R>>>>/Contents 4 0 R>>',
        b'<</Length ' + str(len(comp)).encode()
        + b'/Filter/FlateDecode>>stream\n' + comp + b'\nendstream',
        b'<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>']
out = b'%PDF-1.4\n'; offsets = []
for i, o in enumerate(objs, 1):
    offsets.append(len(out))
    out += str(i).encode() + b' 0 obj' + o + b'endobj\n'
xref = len(out); out += b'xref\n0 6\n0000000000 65535 f \n'
for off in offsets:
    out += ('%010d 00000 n \n' % off).encode()
out += (b'trailer<</Size 6/Root 1 0 R>>\nstartxref\n'
        + str(xref).encode() + b'\n%%EOF')
(d / 'manual.pdf').write_bytes(out)
(d / 'protegido.pdf').write_bytes(
    out.replace(b'/Root 1 0 R', b'/Root 1 0 R/Encrypt 9 0 R'))
(d / 'quebrado.docx').write_bytes(b'PK\x03\x04lixo-corrompido')
(d / 'antigo.doc').write_bytes(b'\xd0\xcf\x11\xe0' + b'\x00' * 64)
z('pacote.zip', {'a.txt': 'dentro do zip'})
(d / 'dados.csv').write_text('nome;valor\ncaneta;7\n', encoding='utf-8')
(d / 'doc.rtf').write_text(
    r"{\rtf1\ansi{\fonttbl{\f0 Arial;}}Ola RTF\par segunda linha}")
(d / 'pagina.html').write_text(
    '<html><head><title>Minha Pagina</title></head><body>'
    '<h1>Titulo HTML</h1><p>Paragrafo do corpo</p>'
    '<script>segredo()</script></body></html>', encoding='utf-8')
(d / 'binario.dat').write_bytes(b'abc\x00def\x00ghi')
]=]

local preamble = ([[
  local fake_cj = %q
  local fixture_python = %q
  local function start_fake()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local port_file, state_file = dir .. '/port', dir .. '/state.json'
    vim.fn.jobstart({ 'python3', fake_cj, port_file, state_file })
    assert(vim.wait(5000, function()
      return vim.fn.filereadable(port_file) == 1
    end), 'CreatingJ falso não subiu')
    return {
      state_file = state_file,
      base_url = 'http://127.0.0.1:'
        .. vim.fn.readfile(port_file)[1],
    }
  end
  local function read_state(server)
    local f = io.open(server.state_file, 'r')
    if not f then return { count = 0, paths = {} } end
    local content = f:read('*a') f:close()
    return vim.json.decode(content)
  end
  local function write(path, content)
    vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
    local f = assert(io.open(path, 'wb'))
    f:write(content) f:close()
  end
  local function project()
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. '/src', 'p')
    write(root .. '/package.json', '{}')
    write(root .. '/src/App.java', 'class App { /* MARCADOR */ }')
    write(root .. '/.env', 'SEGREDO=valor-falso')
    write(root .. '/.git/config', '[remote "origin"]\n'
      .. 'url = https://token-falso@example.invalid/repo.git\n')
    local out = vim.fn.system(
      { 'python3', '-c', fixture_python, root })
    assert(vim.v.shell_error == 0, 'fixtures falharam: ' .. out)
    vim.cmd('cd ' .. vim.fn.fnameescape(root))
    require('grandoj.workspace.trust').allow(root)
    return root
  end
  local function setup_creatingj(server, extra)
    local opts = { splash = false, layout_restore = false,
      ai = { base_url = server.base_url } }
    for k, v in pairs(extra or {}) do opts[k] = v end
    require('grandoj.core').setup(opts)
    return require('grandoj.ai')
  end
  local function login(ai)
    assert(ai.login('joao@creatingj.dev', 'senha-falsa'))
    assert(ai.set_enabled(true, { confirm = function() return true end }))
  end
  local function type_input(ui, text)
    local st = ui.state()
    vim.api.nvim_set_current_win(vim.fn.win_findbuf(st.buf)[1])
    vim.api.nvim_buf_set_lines(st.buf, st.input_start - 1,
      st.input_start, false, { '› ' .. text })
    local line = vim.api.nvim_buf_get_lines(st.buf,
      st.input_start - 1, st.input_start, false)[1]
    vim.api.nvim_win_set_cursor(0, { st.input_start, #line })
  end
  local function lines_text(ui)
    return table.concat(ui.state().lines, '\n')
  end
]]):format(fake_cj, fixture_python)

local function lua(code)
  return api.nvim_exec_lua(preamble .. code, {})
end

describe('grandoj anexos universais e chat lateral', function()
  before_each(function()
    clear()
  end)

  it('documentos extraídos localmente com metadados e origem no payload', function()
    local out = lua([[
      local server = start_fake()
      local root = project()
      local ai = setup_creatingj(server)
      login(ai)
      local attach = require('grandoj.ai_attach')
      local cases = {
        { 'relatorio.docx', 'Relatorio trimestral DOCX', '3 página' },
        { 'planilha.xlsx', 'Caneta', '1 planilha' },
        { 'slides.pptx', 'Numeros finais', '2 slide' },
        { 'texto.odt', 'Texto do ODT', '2 página' },
        { 'dados.ods', 'Item', '1 planilha' },
        { 'quadro.odp', 'Slide ODP dois', '2 slide' },
        { 'manual.pdf', 'Ola PDF de teste', '1 página' },
        { 'dados.csv', 'caneta;7', '2 linha' },
        { 'doc.rtf', 'Ola RTF', 'RTF' },
        { 'pagina.html', 'Paragrafo do corpo', 'Minha Pagina' },
      }
      local results = {}
      for _, case in ipairs(cases) do
        local att, err = attach.read_attachment(root, case[1], {})
        results[case[1] ] = att ~= nil
          and att.content:find(case[2], 1, true) ~= nil
          and (att.meta or ''):find(case[3], 1, true) ~= nil
          or ('FALHOU: ' .. tostring(err))
      end
      -- fallback de PDF sem pdftotext e zip via unzip/sem ferramenta
      local pdf_lua = attach.read_attachment(root, 'manual.pdf',
        { extract_opts = { pdf_tool = 'lua' } })
      local docx_unzip = attach.read_attachment(root,
        'relatorio.docx', { extract_opts = { zip_tool = 'unzip' } })
      local _, err_no_tool = attach.read_attachment(root,
        'relatorio.docx', { extract_opts = { zip_tool = 'none' } })
      -- truncamento de documento declarado no chip
      local grande = attach.read_attachment(root, 'grande.docx', {})
      -- corrompido, protegido, antigo, zip genérico, binário
      local errors = {}
      for _, name in ipairs({ 'quebrado.docx', 'protegido.pdf',
          'antigo.doc', 'pacote.zip', 'binario.dat' }) do
        local att, err = attach.read_attachment(root, name, {})
        errors[name] = att == nil and err or 'ANEXOU?!'
      end
      -- payload: documento extraído rotulado, sem campo attachments
      local ui = require('grandoj.ui.ai')
      ui.open()
      assert(ui.attach_path('relatorio.docx'))
      local chip = ui.state().attachments[1]
      type_input(ui, 'resume o relatorio')
      assert(ui.send())
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local body = read_state(server).last_body
      return {
        results = results,
        pdf_lua = pdf_lua and pdf_lua.content:find(
          'Segunda linha do PDF', 1, true) ~= nil
          and pdf_lua.meta:find('parser local', 1, true) ~= nil,
        docx_unzip = docx_unzip and docx_unzip.content:find(
          'Vendas subiram', 1, true) ~= nil,
        err_no_tool = err_no_tool,
        grande_truncated = grande.truncated,
        grande_bytes = grande.bytes,
        grande_label = attach.chip_label(grande),
        errors = errors,
        chip_doc = chip.doc_type, chip_meta = chip.meta,
        payload_doc = body.content:find(
          'anexo: relatorio.docx', 1, true) ~= nil
          and body.content:find('Relatorio trimestral DOCX',
            1, true) ~= nil
          and body.content:find('documento Word (DOCX)',
            1, true) ~= nil,
        payload_no_attachments = body.attachments == nil,
        bubble = lines_text(ui):find('Resposta CreatingJ', 1, true)
          ~= nil,
      }
    ]])
    for name, ok in pairs(out.results) do
      eq(true, ok, name)
    end
    eq(true, out.pdf_lua)
    eq(true, out.docx_unzip)
    eq(true, out.err_no_tool:find('python3 ou unzip', 1, true) ~= nil)
    eq(true, out.grande_truncated)
    eq(12000, out.grande_bytes)
    eq(true, out.grande_label:find('cortado', 1, true) ~= nil)
    eq(true, out.errors['quebrado.docx']:find('corrompido', 1, true)
      ~= nil)
    eq(true, out.errors['protegido.pdf']:find('protegido por senha',
      1, true) ~= nil)
    eq(true, out.errors['antigo.doc']:find('formato antigo', 1, true)
      ~= nil)
    eq(true, out.errors['pacote.zip']:find('.zip genérico', 1, true)
      ~= nil)
    eq(true, out.errors['binario.dat']:find('binário', 1, true) ~= nil)
    eq('docx', out.chip_doc)
    eq(true, out.payload_doc)
    eq(true, out.payload_no_attachments)
    eq(true, out.bubble)
  end)

  it('print vai como attachment base64 ao CreatingJ; bmp recusado com motivo e aceito no OpenAI', function()
    local out = lua([[
      local server = start_fake()
      local root = project()
      local ai = setup_creatingj(server)
      login(ai)
      local ui = require('grandoj.ui.ai')
      ui.open()
      assert(ui.attach_path('print.png'))
      assert(ui.attach_path('dados.csv'))
      local chips = ui.state().attachments
      local ok_bmp, err_bmp = ui.attach_path('print.bmp',
        { quiet = true })
      type_input(ui, 'o que tem no print e na planilha?')
      assert(ui.send())
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local state = read_state(server)
      -- bmp no provedor OpenAI-compatible: aceito, dimensões lidas
      local attach = require('grandoj.ai_attach')
      local bmp_openai = attach.read_attachment(root, 'print.bmp',
        { provider = 'openai' })
      -- limite de 4 imagens e de 5 MiB
      local current = {}
      for i = 1, 4 do
        current[i] = assert(attach.read_attachment(root,
          'print' .. i .. '.png', { current = current }))
      end
      local fifth, err_fifth = attach.read_attachment(root,
        'print5.png', { current = current })
      write(root .. '/enorme.png',
        '\137PNG\r\n\26\n' .. string.rep('\0', 5 * 1024 * 1024))
      local huge, err_huge = attach.read_attachment(root,
        'enorme.png', {})
      -- regressão: título da conversa com rótulos longos e
      -- acentos não pode partir UTF-8 (JSON inválido no backend)
      ui.new_conversation()
      assert(ui.attach_path('relatorio.docx'))
      assert(ui.attach_path('manual.pdf'))
      assert(ui.attach_path('print.png'))
      type_input(ui, 'resume os anexos')
      assert(ui.send())
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local state2 = read_state(server)
      local title = nil
      return {
        long_title_ok = lines_text(ui):find('Resposta CreatingJ',
          1, true) ~= nil,
        long_title_attachments = state2.last_attachments,
        long_title_content = state2.last_body.content:find(
          'Ola PDF de teste', 1, true) ~= nil,
        chip_kind = chips[1].kind, chip_width = chips[1].width,
        chip_height = chips[1].height, chip_label = chips[1].label,
        ok_bmp = ok_bmp, err_bmp = err_bmp,
        attachments = state.last_attachments,
        content_csv = state.last_body.content:find('caneta;7',
          1, true) ~= nil,
        content_marker = state.last_body.content:find(
          'dataBase64', 1, true) == nil,
        bmp_openai = bmp_openai and bmp_openai.mime,
        bmp_dims = bmp_openai and { bmp_openai.width,
          bmp_openai.height },
        fifth = fifth, err_fifth = err_fifth,
        huge = huge, err_huge = err_huge,
        status_image = ai.status().attachments.image,
      }
    ]])
    eq(true, out.long_title_ok)
    eq(1, #out.long_title_attachments)
    eq(true, out.long_title_content)
    eq('image', out.chip_kind)
    eq(2, out.chip_width)
    eq(3, out.chip_height)
    eq(true, out.chip_label:find('imagem 2×3', 1, true) ~= nil)
    eq(false, out.ok_bmp)
    eq(true, out.err_bmp:find('não converte bmp', 1, true) ~= nil)
    eq(1, #out.attachments)
    eq('print.png', out.attachments[1].name)
    eq('image/png', out.attachments[1].mime)
    eq({ 137, 80, 78, 71, 13, 10, 26, 10 }, out.attachments[1].head)
    eq(true, out.attachments[1].bytes > 0)
    eq(true, out.content_csv)
    eq(true, out.content_marker)
    eq('image/bmp', out.bmp_openai)
    eq({ 4, 5 }, out.bmp_dims)
    eq(nil, out.fifth)
    eq(true, out.err_fifth:find('limite de 4 imagens', 1, true) ~= nil)
    eq(nil, out.huge)
    eq(true, out.err_huge:find('limite de 5,0 MiB', 1, true) ~= nil)
    eq(true, out.status_image)
  end)

  it('caminho qualquer lugar: espaços, ~/, fora do projeto e symlink com confirmação; .git confirmação forte', function()
    local out = lua([[
      local server = start_fake()
      local root = project()
      local ai = setup_creatingj(server)
      login(ai)
      local ui = require('grandoj.ui.ai')
      ui.open()
      local outside_dir = vim.fn.tempname() .. '/pasta com espaços'
      local outside = outside_dir .. '/arquivo final.txt'
      write(outside, 'conteudo de fora do projeto')
      local summaries = {}
      local no = function(s) summaries[#summaries + 1] = s
        return false end
      local yes = function(s) summaries[#summaries + 1] = s
        return true end
      local ok_no, err_no = ui.attach_path(outside,
        { quiet = true, confirm_outside = no })
      local ok_yes = ui.attach_path(outside,
        { quiet = true, confirm_outside = yes })
      local chip = ui.state().attachments[1]
      ui.remove_attachment(1)
      -- ~/… resolve para a home
      local home = vim.fn.tempname()
      vim.fn.mkdir(home, 'p')
      write(home .. '/nota da home.txt', 'nota da home')
      local old_home = vim.env.HOME
      vim.env.HOME = home
      local ok_home = ui.attach_path('~/nota da home.txt',
        { quiet = true, confirm_outside = yes })
      local home_chip = ui.state().attachments[1]
      vim.env.HOME = old_home
      ui.remove_attachment(1)
      -- symlink dentro do projeto apontando para fora
      vim.uv.fs_symlink(outside, root .. '/atalho.txt')
      local ok_link_no, err_link = ui.attach_path('atalho.txt',
        { quiet = true, confirm_outside = no })
      local ok_link = ui.attach_path('atalho.txt',
        { quiet = true, confirm_outside = yes })
      local link_chip = ui.state().attachments[1]
      ui.remove_attachment(1)
      -- .git: confirmação forte, sem ela não anexa
      local ok_git_no, err_git = ui.attach_path('.git/config',
        { quiet = true, confirm_secret = no })
      local ok_git = ui.attach_path('.git/config',
        { quiet = true, confirm_secret = yes })
      local git_chip = ui.state().attachments[1]
      return {
        ok_no = ok_no, err_no = err_no,
        summary_outside = summaries[1],
        ok_yes = ok_yes, chip_outside = chip.outside,
        chip_label = chip.label, chip_path = chip.path,
        outside_real = vim.uv.fs_realpath(outside),
        ok_home = ok_home, home_rel = home_chip.rel,
        ok_link_no = ok_link_no, err_link = err_link,
        ok_link = ok_link, link_outside = link_chip.outside,
        link_summary = summaries[#summaries - 2],
        ok_git_no = ok_git_no, err_git = err_git,
        ok_git = ok_git, git_secret = git_chip.secret,
        git_summary = summaries[#summaries],
      }
    ]])
    eq(false, out.ok_no)
    eq(true, out.err_no:find('não confirmado', 1, true) ~= nil)
    eq(true, out.summary_outside:find('FORA do projeto', 1, true)
      ~= nil)
    eq(true, out.summary_outside:find(out.outside_real, 1, true)
      ~= nil)
    eq(true, out.ok_yes)
    eq(true, out.chip_outside)
    eq(true, out.chip_label:find('fora do projeto', 1, true) ~= nil)
    eq(out.outside_real, out.chip_path)
    eq(true, out.ok_home)
    eq('~/nota da home.txt', out.home_rel)
    eq(false, out.ok_link_no)
    eq(true, out.ok_link)
    eq(true, out.link_outside)
    eq(true, out.link_summary:find('symlink', 1, true) ~= nil)
    eq(true, out.link_summary:find(out.outside_real, 1, true) ~= nil)
    eq(false, out.ok_git_no)
    eq(true, out.err_git:find('confirmação forte', 1, true) ~= nil)
    eq(true, out.ok_git)
    eq(true, out.git_secret)
    eq(true, out.git_summary:find('CONFIRMAÇÃO FORTE', 1, true)
      ~= nil)
    eq(true, out.git_summary:find('.git', 1, true) ~= nil)
  end)

  it('chat lateral: toggle, largura persistida, foco, 80x24 overlay, tela inteira e foco no login ao abrir', function()
    local out = lua([[
      local server = start_fake()
      local root = project()
      -- isolamento: largura salva de execuções anteriores não
      -- pode empurrar o resize para o teto e quebrar o teste
      os.remove(vim.fn.stdpath('state') .. '/grandoj-layout.json')
      local ai = setup_creatingj(server, { layout_restore = true })
      local layout = require('grandoj.ui.layout')
      local ui = require('grandoj.ui.ai')
      vim.o.columns = 160
      vim.o.lines = 40
      vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/src/App.java'))
      local editor_buf = vim.api.nvim_get_current_buf()
      -- abrir sem sessão foca [Entrar], sem prompt nem rede
      local prompts = 0
      vim.ui.input = function(_, cb) prompts = prompts + 1 cb(nil) end
      local opened = ui.toggle_panel()
      local after_open = {
        open = layout.state().ai_open,
        overlay = layout.state().ai_overlay,
        width = layout.state().ai_width,
        prompts = prompts, count = read_state(server).count,
      }
      local chat_win = layout.state().ai_win
      local chat_col = vim.api.nvim_win_get_position(chat_win)[2]
      local editor_win = nil
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        if vim.api.nvim_win_get_buf(win) == editor_buf then
          editor_win = win
        end
      end
      local editor_col = vim.api.nvim_win_get_position(editor_win)[2]
      local editor_width_open =
        vim.api.nvim_win_get_width(editor_win)
      -- largura ajustável e persistida
      layout.resize_ai(8)
      local width_after = layout.state().ai_width
      local saved_width = layout.load_saved().ai_width
      -- fechar pelo toggle devolve foco ao editor e reflui
      local closed = ui.toggle_panel()
      local focus_after_close = vim.api.nvim_get_current_buf()
      local editor_width_closed =
        vim.api.nvim_win_get_width(editor_win)
      -- faixa de ferramentas e toolbar têm o botão IA
      layout.strip_activate('ia')
      local strip_opened = layout.state().ai_open
      layout.strip_activate('ia')
      local strip_closed = layout.state().ai_open
      local tabline = layout.tabline()
      local alt7 = vim.fn.maparg('<A-7>', 'n', false, true).desc
      -- logado: abrir não pede login; ação explicar vai ao chat
      login(ai)
      ui.toggle_panel()
      local prompts_logged = prompts
      layout.focus_editor()
      vim.cmd('stopinsert')
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      vim.api.nvim_buf_set_mark(editor_buf, '<', 1, 0, {})
      vim.api.nvim_buf_set_mark(editor_buf, '>', 1, 10, {})
      assert(ui.run('explain'))
      assert(vim.wait(8000, function() return not ui.state().busy end))
      local explained = lines_text(ui):find('Explique a seleção',
        1, true) ~= nil
      -- tela inteira esconde e restaura o chat lateral
      layout.enter_fullscreen()
      local fs_open = layout.state().ai_open
      layout.exit_fullscreen()
      local restored_open = layout.state().ai_open
      local restored_width = layout.state().ai_width
      ui.toggle_panel()
      -- 80x24: sobreposição, editor continua visível
      vim.o.columns = 80
      vim.o.lines = 24
      ui.toggle_panel()
      local small = {
        open = layout.state().ai_open,
        overlay = layout.state().ai_overlay,
        editor_visible = vim.api.nvim_win_is_valid(editor_win),
      }
      ui.toggle_panel()
      local focus_small = vim.api.nvim_get_current_buf()
      return {
        opened = opened, after_open = after_open,
        chat_right = chat_col > editor_col,
        editor_width_open = editor_width_open,
        width_after = width_after, saved_width = saved_width,
        closed = closed, focus_after_close = focus_after_close,
        editor_buf = editor_buf,
        editor_width_closed = editor_width_closed,
        strip_opened = strip_opened, strip_closed = strip_closed,
        tabline_has_ia = tabline:find('IA', 1, true) ~= nil,
        alt7 = alt7, prompts_logged = prompts_logged,
        explained = explained, fs_open = fs_open,
        restored_open = restored_open,
        restored_width = restored_width,
        small = small, focus_small = focus_small,
      }
    ]])
    eq(true, out.opened)
    eq(true, out.after_open.open)
    eq(false, out.after_open.overlay)
    eq(0, out.after_open.prompts)
    eq(0, out.after_open.count)
    eq(true, out.chat_right)
    eq(out.after_open.width + 8, out.width_after)
    eq(out.width_after, out.saved_width)
    eq(false, out.closed)
    eq(out.editor_buf, out.focus_after_close)
    eq(true, out.editor_width_closed > out.editor_width_open)
    eq(true, out.strip_opened)
    eq(false, out.strip_closed)
    eq(true, out.tabline_has_ia)
    eq(true, out.alt7:find('lateral', 1, true) ~= nil)
    eq(0, out.prompts_logged)
    eq(true, out.explained)
    eq(false, out.fs_open)
    eq(true, out.restored_open)
    eq(out.width_after, out.restored_width)
    eq(true, out.small.open)
    eq(true, out.small.overlay)
    eq(true, out.small.editor_visible)
    eq(out.editor_buf, out.focus_small)
  end)
end)
