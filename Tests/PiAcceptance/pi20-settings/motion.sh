#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"/../../..
source scripts/harness-cracore.sh
suite=Tests/PiAcceptance/pi20-settings
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi20-smiley.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$suite/Timeline.swift" -o "$tmp/timing"
"$tmp/timing" | python3 -I -S "$suite/compare.py" "${1:-/Applications/Arc.app}"
