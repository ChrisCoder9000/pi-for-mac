#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p build
tmp="$(mktemp -d "$PWD/build/pi-review.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
source scripts/harness-cracore.sh
{
    cat Sources/Cra/UI/Settings/PiSharedDocuments.swift
    sed -n '/^@MainActor private final class PiSharedCloud:/,/^}$/p' Tests/PiAcceptance/pi8-presence/Checks.in
    sed '/^#if PI_ACCESS_EXPIRY/,$d' Tests/PiAcceptance/pi9-presence/Checks.in
    cat Tests/PiAcceptance/pi14-share/Checks.in
} > "$tmp/Checks.swift"
sed 's,URL(fileURLWithPath: "/tmp/unused"),URL(fileURLWithPath: ProcessInfo.processInfo.environment["PI_DATA_DIR"]!),g' \
    Tests/PiSharedDocumentWindowTypes.swift > "$tmp/Types.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/Services/{PiDocumentArchive,PiSharedDocument}.swift \
    Sources/Cra/UI/Notes/PiNoteStore.swift "$tmp/Types.swift" "$tmp/Checks.swift" -o "$tmp/t"
nm -u "$tmp/t" > "$tmp/symbols"
if grep -E 'CKContainer|URLSession|_SecItem|_NSPasteboard' "$tmp/symbols"; then exit 8; fi
"$tmp/t"
