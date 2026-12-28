#!/bin/bash
set -euo pipefail
arc="${1:-/Applications/Arc.app}"
if [[ ! -r "$arc/Contents/Resources/ARC_PreferencesFeature.bundle/Contents/Resources/Assets.car" ]]; then
    echo "Missing Arc preferences asset catalog at $arc" >&2
    exit 1
fi
arc="$(cd "$arc" && pwd)"
cd "$(dirname "$0")/../../.."
suite=Tests/PiAcceptance/pi21-settings
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi21-settings.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
python3 -IB "$suite/prepare.py" > "$tmp/Views.swift"
cat "$suite/Checks.in" >> "$tmp/Views.swift"
xcrun swiftc -parse-as-library -swift-version 5 "$tmp/Views.swift" -o "$tmp/probe"
mkdir "$tmp/home"
HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$tmp/probe" "$arc"
