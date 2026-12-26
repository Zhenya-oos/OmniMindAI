#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swiftc -swift-version 5 OmniMindAI/Services/{SearchIntentPolicy,SearchQueryPolicy,GGUFFilePolicy,MathMarkup,StreamPresentationPolicy,GoogleLiveProtocol}.swift Tests/Update33/Test.swift -o "$WORK/test"
"$WORK/test"
