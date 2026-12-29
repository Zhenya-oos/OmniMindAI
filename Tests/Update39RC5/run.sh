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
python3 Tests/Update39RC5/Harness.py "$work"
swiftc -swift-version 5 Vendor/LLM/Sources/LLM/GenerationLimit.swift OmniMindAI/Services/{AnswerExport,ChatToolPolicy,GGUFFilePolicy,MathMarkup,PptxTemplate}.swift "$work"/*.swift Tests/Update39RC5/Test.swift -o "$work/test"
"$work/test" "$work"
python3 Tests/Update39RC5/verify.py "$work"
