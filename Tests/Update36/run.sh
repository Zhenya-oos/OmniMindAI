#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swiftc -swift-version 5 OmniMindAI/Services/{StreamPresentationPolicy,MarkdownTextPolicy,SearchIntentPolicy,SearchQueryPolicy,AnyModelCatalog,MediaGenerationPolicy,MediaHistoryStore}.swift Tests/Update36/Test.swift -o "$WORK/test"
"$WORK/test"
