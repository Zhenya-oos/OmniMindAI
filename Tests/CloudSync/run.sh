#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
python3 - "$WORK" <<'PY'
import sys
from pathlib import Path
out=Path(sys.argv[1])
s=Path('OmniMindAI/Models/AppModels.swift').read_text()
s=s[s.index('struct SearchSource'):s.index('struct LocalModelPreset')]
a=s.index('    var tintColor: Color'); b=s.index('\n}\n',a)
(out/'Models.swift').write_text('import Foundation\n'+s[:a]+s[b:])
(out/'CloudSyncService.swift').write_text(Path('OmniMindAI/Services/CloudSyncService.swift').read_text().replace('import CryptoKit\n',''))
PY
cp "$ROOT/Tests/CloudSync/Stub.swift" "$ROOT/Tests/CloudSync/Test.swift" "$WORK/"
swiftc -swift-version 5 -O "$WORK"/*.swift -o "$WORK/test"
"$WORK/test"
python3 Tests/Update52/AccountHarness.py "$WORK/Login.swift"
swiftc -swift-version 5 "$WORK/Login.swift" Tests/Update52/Account.swift -o "$WORK/login"
"$WORK/login"
