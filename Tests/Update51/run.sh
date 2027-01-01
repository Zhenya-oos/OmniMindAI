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
PY
if [[ "$(uname -s)" == Darwin ]]; then export MACOSX_DEPLOYMENT_TARGET=13.0; fi
python3 Tests/Update51/Harness.py "$work"
swiftc -swift-version 5 "$work"/Integration.swift OmniMindAI/ViewModels/OmniContinuity.swift OmniMindAI/Services/{OmniCore,OmniMemory,OmniIntents,OmniHistory}.swift "$work"/Models.swift Tests/Update51/Test.swift -o "$work/check"
"$work/check" "$work"
