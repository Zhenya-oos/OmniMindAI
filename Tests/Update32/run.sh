#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swiftc -swift-version 5 OmniMindAI/Services/{MediaGenerationPolicy,AnyModelCatalog,AssistantContext,SearchIntentPolicy,SearchQueryPolicy,GGUFFilePolicy}.swift Tests/Update32/Test.swift -o "$WORK/test"
"$WORK/test"
