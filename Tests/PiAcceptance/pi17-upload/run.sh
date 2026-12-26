#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi17-upload
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-promise.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home"
xcrun swiftc -swift-version 5 -parse-as-library Sources/Cra/Services/DragPasteboardPromises.swift \
    Sources/Cra/UI/Windows/PageFileDrop.swift "$fixture/NativeDrop.swift" -o "$tmp/check"
CRA_COMMAND_FILE="$tmp/commands" "$tmp/check"
