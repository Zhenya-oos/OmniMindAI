#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
python3 - "$work" <<'PY'
from pathlib import Path
import sys
out=Path(sys.argv[1])
s=Path('OmniMindAI/Models/AppModels.swift').read_text()
s=s[s.index('struct SearchSource'):s.index('struct LocalModelPreset')]
s=s[:s.index('    var tintColor: Color')]+s[s.index('\n}\n',s.index('    var tintColor: Color')):]
a=s.index('    static var documentsDirectory: URL')
b=s.index('    var fileURL:',a)
(out/'Models.swift').write_text('import Foundation\n'+s[:a]+'    static var documentsDirectory: URL { URL(fileURLWithPath: CommandLine.arguments[1]) }\n'+s[b:])
s=Path('OmniMindAI/Services/DocumentExportService.swift').read_text()
s=s[s.index('final class DocumentExportService'):]
s=s[:s.index('    private func buildPDFData')]+s[s.index('    private func buildDOCXData'):]
s=s.replace('data = buildPDFData(title: title, blocks: blocks)', 'fatalError("PDF requires UIKit")')
(out/'Office.swift').write_text('import Foundation\n'+s)
PY
python3 - "$work" <<'PY'
from pathlib import Path
import sys,zipfile
out=Path(sys.argv[1])
s=Path('OmniMindAI/Services/LocalLLMService.swift').read_text()
(out/'Opening.swift').write_text('import Foundation\n'+s[s.index('private struct LocalOpening'):s.index('enum ModelDownloadPhase')].replace('private struct LocalOpening','struct LocalOpening'))
with zipfile.ZipFile(out/'sample.xlsx','w',zipfile.ZIP_DEFLATED) as z:
 z.writestr('xl/worksheets/sheet1.xml','<worksheet><row><c t="s"><v>0</v></c><c><v>42</v></c></row></worksheet>')
 z.writestr('xl/sharedStrings.xml','<sst><si><t>Измерение</t></si></sst>')
with zipfile.ZipFile(out/'sample.docx','w',zipfile.ZIP_DEFLATED) as z:
 z.writestr('word/document.xml','<w:document xmlns:w="urn:word"><w:p><w:r><w:t>Начало &amp; конец</w:t></w:r></w:p></w:document>')
with zipfile.ZipFile(out/'sample.pptx','w',zipfile.ZIP_DEFLATED) as z:
 for k in (10,2):
  z.writestr('ppt/slides/slide%d.xml'%k,'<p:sld xmlns:p="urn:p" xmlns:a="urn:a"><a:t>Слайд %d</a:t></p:sld>'%k)
with zipfile.ZipFile(out/'pages.zip','w',zipfile.ZIP_DEFLATED) as z:
 z.writestr('project.yml','name: OmniMindAI\nMARKETING_VERSION: 5.1.0\n')
 z.writestr('source.swift','// Тест 🚀\n'*17500)
 z.writestr('last.txt','last')
with zipfile.ZipFile(out/'source.zip','w',zipfile.ZIP_DEFLATED) as z:
 z.writestr('Проект/main.swift','let value = 1\n')
 z.writestr('Проект/logo.bin',bytes(range(256)))
 z.writestr('Проект/empty/',b'')
 z.writestr('Проект/.env','hidden')
 z.writestr('Проект/blank.txt',b'',compress_type=zipfile.ZIP_STORED)
 info=zipfile.ZipInfo('Проект/run.sh')
 info.external_attr=0o100755 << 16
 z.writestr(info,'echo OK')
PY
export OMNI_ZIP_FIXTURE="${OMNI_ZIP_FIXTURE:-$work/pages.zip}"
python3 Tests/Update39RC7/History.py "$work"
python3 Tests/Update39RC7/Engine.py "$work"
if [[ "$(uname -s)" == Linux ]]; then
 echo 'module CZlib [system] { header "/usr/include/zlib.h" link "z" export * }' > "$work/module.modulemap"
fi
swiftc OmniMindAI/Services/{OmniCode,CodeSite,OmniScience}.swift Tests/Update52/Code.swift -swift-version 5 -I "$work" OmniMindAI/Services/{LocalPerformance,ReleaseCatalog,DocumentInput,ProjectArchive,LocalTurnPolicy,SearchIntentPolicy,ChatToolPolicy,ChatMediaCommand,MarkdownTextPolicy,MathMarkup,GGUFFilePolicy,MediaHistoryStore,CitationMarkup,PptxTemplate,VoiceTurnPolicy}.swift "$work"/*.swift Tests/Update39RC7/Test.swift -o "$work/test"
"$work/test" "$work"
python3 - "$work" <<'PY'
from pathlib import Path
import sys,zipfile
root=Path(sys.argv[1])
with zipfile.ZipFile(root/'source.zip') as before, zipfile.ZipFile(root/'edited.zip') as after:
 assert after.testzip() is None
 assert set(after.namelist()) == set(before.namelist())|{'Проект/new.swift'}
 assert after.read('Проект/main.swift') == b'let value = 2\n'
 assert after.read('Проект/new.swift') == b'let result = value'
 assert (after.getinfo('Проект/run.sh').external_attr >> 16) & 0o111
 for name in before.namelist():
  if name != 'Проект/main.swift': assert before.read(name)==after.read(name)
PY
