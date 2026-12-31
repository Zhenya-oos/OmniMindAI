#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
python3 Tests/Update39RC7/Engine.py "$work"
python3 Tests/Update50/Harness.py "$work"
if [[ "$(uname -s)" == Darwin ]]; then
    export MACOSX_DEPLOYMENT_TARGET=13.0
fi
swiftc -swift-version 5 OmniMindAI/ViewModels/AgentFeedback.swift OmniMindAI/Services/{OmniCore,OmniMemory,OmniStore,OmniIntents,OmniTurn,OmniActions}.swift \
    "$work"/*.swift Tests/Update50/{Test,ActionsTest}.swift -o "$work/check"
"$work/check" "$work"
if command -v node >/dev/null && node -e 'process.exit(+process.versions.node.split(".")[0] < 18 ? 1 : 0)'; then
    node Tests/Update50/server.mjs
fi
