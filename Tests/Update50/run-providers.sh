#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
if [[ "$(uname -s)" == Darwin ]]; then export MACOSX_DEPLOYMENT_TARGET=13.0; fi
python3 Tests/Update50/ProviderHarness.py "$work/Transport.swift"
swiftc -swift-version 5 OmniMindAI/Services/{OmniCore,OmniMemory,OmniIntents,OmniTurn,AnyModelCatalog,AnyModelRequestPolicy,MediaGenerationPolicy,AssistantContext,APIRequestJournal,StreamPresentationPolicy}.swift \
    "$work/Transport.swift" Tests/Update50/ProviderTest.swift -o "$work/check"
"$work/check"
