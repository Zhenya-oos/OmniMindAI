#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swiftc -O -swift-version 5 OmniMindAI/Services/{ModelCatalogPolicy,MediaGenerationPolicy,AnyModelCatalog}.swift Tests/Update39RC2/Test.swift -o "$WORK/test"
"$WORK/test"
python3 Tests/Update39RC2/integration.py
