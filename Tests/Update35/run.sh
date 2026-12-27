#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# Extract the portable enum, avoiding UIKit and URLSession platform differences.
sed '/^final class TavilyService/,$d' OmniMindAI/Services/TavilyService.swift OmniMindAI/Services/APIRequestJournal.swift > "$WORK/TavilyDepth.swift"
swiftc -swift-version 5 OmniMindAI/Services/{AnyModelCatalog,MediaGenerationPolicy,AnyModelRequestPolicy,ChatMediaCommand,CitationMarkup,AssistantContext,GoogleLiveProtocol,SearchPlanningPolicy}.swift "$WORK/TavilyDepth.swift" Tests/Update35/Test.swift -o "$WORK/test"
"$WORK/test"
