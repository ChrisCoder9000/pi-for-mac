#!/bin/bash
set -euo pipefail
arc="${1:-/Applications/Arc.app}"
if [[ ! -r "$arc/Contents/Resources/ARC_SpaceStyleEditor.bundle/Contents/Resources/automatic.json" ]]; then
    echo "Missing Arc theme editor resources at $arc" >&2
    exit 1
fi
arc="$(cd "$arc" && pwd)"
cd "$(dirname "$0")/../../.."
source scripts/harness-cracore.sh
suite=Tests/PiAcceptance/pi21-motion
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi21-glyphs.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$suite/Timeline.swift" -o "$tmp/timing"
mkdir -p "$tmp/home"
HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$tmp/timing" "$arc" | python3 -IS "$suite/compare.py" "$arc"
