#!/bin/bash
# Real picker cancellation and local file delivery in two isolated browser windows.
set -euo pipefail
cd "$(dirname "$0")/../../.."
suite=Tests/PiAcceptance/pi16-upload
tmp="$(mktemp -d /tmp/pi-upload.XXXXXXXX)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home"
xcrun swiftc -swift-version 5 -parse-as-library Sources/Cra/Services/DragPasteboardPromises.swift \
    "$suite/Promise.swift" -o "$tmp/cleanup"
"$tmp/cleanup"
python3 -uIS "$suite/check.py"
