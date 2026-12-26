#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swiftc -swift-version 5 OmniMindAI/Services/{ModelCatalogPolicy,MediaGenerationPolicy,AnyModelCatalog,ChatMediaCommand,MarkdownTextPolicy,CitationMarkup,AssistantContext}.swift Tests/Update38/Test.swift -o "$WORK/test"
"$WORK/test"
python3 Tests/Update38/integration.py
