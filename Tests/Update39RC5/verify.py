from pathlib import Path
import sys, zipfile, xml.etree.ElementTree as ET
for ext,part in [('docx','word/document.xml'),('xlsx','xl/worksheets/sheet1.xml'),('pptx','ppt/slides/slide1.xml')]:
    with zipfile.ZipFile(Path(sys.argv[1])/('test.'+ext)) as f:
        assert f.testzip() is None
        for name in f.namelist():
            if name.endswith(('.xml','.rels')): ET.fromstring(f.read(name))
        data=f.read(part).decode()
        assert 'кодингом' not in data and 'создан из' not in data
        if ext == 'docx': assert 'Итог_789' in data and 'w(a)=-1' in data and 'x_1=42' in data
        if ext == 'xlsx': assert '>1<' in data and '>2<' in data and 'Итог_789' in data and 'w(a)=-1' in data
print("RC5: DOCX, XLSX and PPTX containers and XML passed")
for path in ['project.yml','.github/workflows/build-ipa.yml','codemagic.yaml']:
    config = Path(path).read_text()
    assert 'path: Vendor/LLM' in config
    if path != 'project.yml':
        for suffix in ['RC3','RC4','RC5']:
            assert 'bash Tests/Update39'+suffix+'/run.sh' in config
assert 'b11556' in Path('Vendor/LLM/Package.swift').read_text()
assert 'GenerationLimit.check(tokenBuffer' in Path('Vendor/LLM/Sources/LLM/LLM.swift').read_text()
assert 'AnswerExportPicker(request: request)' in Path('OmniMindAI/Views/ChatView.swift').read_text()
print("RC5: package, CI and picker connected")

with zipfile.ZipFile(Path(sys.argv[1])/'science.pptx') as z:
    assert z.testzip() is None
    for name in z.namelist():
        if name.endswith(('.xml','.rels')): ET.fromstring(z.read(name))
    assert 'cx="12192000"' in z.read('ppt/presentation.xml').decode()
    slides = [z.read(f'ppt/slides/slide{i}.xml').decode() for i in [1,2,3,4]]
    assert "Потенциал поля" in slides[-1] and "245664" in slides[-1]
    assert all('prst="ellipse"' in x for x in slides)
    content=''.join(slides)
    for symbol in ['Λ','ρ','φ','≠','baseline="-24000"','eff']:
        assert symbol in content,symbol
    assert '$' not in content and '\\Lambda' not in content and '• •' not in content
print('4.0: scientific presentation, Unicode, indices, backgrounds, widescreen passed')
