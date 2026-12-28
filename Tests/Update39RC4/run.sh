#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swiftc -swift-version 5 OmniMindAI/Services/{AnyModelCatalog,MediaGenerationPolicy,ModelCatalogPolicy,SearchQueryPolicy,SearchIntentPolicy,MarkdownTextPolicy,ChatToolPolicy}.swift Tests/Update39RC4/Test.swift -o "$WORK/test"
"$WORK/test"

python3 Tests/Update39RC4/integration.py
