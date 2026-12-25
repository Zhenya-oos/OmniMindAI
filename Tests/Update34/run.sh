#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swiftc -swift-version 5 OmniMindAI/Services/{AnyModelCatalog,MediaGenerationPolicy,GoogleLiveProtocol,StreamPresentationPolicy}.swift Tests/Update34/Test.swift -o "$WORK/test"
"$WORK/test"
