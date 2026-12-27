#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
python3 - "$WORK/Source.swift" <<'PY'
import sys
from pathlib import Path
s=Path('OmniMindAI/Models/AppModels.swift').read_text()
s=s[s.index('struct SearchSource'):s.index('enum MessageRole')]
Path(sys.argv[1]).write_text('import Foundation\n'+s)
PY
swiftc -swift-version 5 OmniMindAI/Services/{ModelCatalogPolicy,SearchIntentPolicy,SearchQueryPolicy,SearchPlanningPolicy,TavilyService,APIRequestJournal,AnyModelCatalog,MediaGenerationPolicy,MarkdownTextPolicy,ChatMediaCommand,CitationMarkup,AssistantContext,StreamPresentationPolicy}.swift "$WORK/Source.swift" Tests/Update39RC3/Test.swift -o "$WORK/test"
"$WORK/test"
