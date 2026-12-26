#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p build
tmp="$(mktemp -d "$PWD/build/pi-viewer.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" PI_DATA_DIR="$tmp" CRA_DATA_DIR="$tmp"
source scripts/harness-cracore.sh
{
    cat Sources/Cra/UI/Settings/PiSharedDocuments.swift
    sed -n '/^@MainActor private final class PiSharedCloud:/,/^}$/p' Tests/PiAcceptance/pi8-presence/Checks.in
    sed '/^#if PI_ACCESS_EXPIRY/,$d' Tests/PiAcceptance/pi9-presence/Checks.in
    sed '/^@main private struct ReviewCheck/,$d' Tests/PiAcceptance/pi14-share/Checks.in
    cat Tests/PiAcceptance/pi16-viewer/Check.in
} > "$tmp/Checks.swift"
sed 's,URL(fileURLWithPath: "/tmp/unused"),URL(fileURLWithPath: ProcessInfo.processInfo.environment["PI_DATA_DIR"]!),g' \
   Tests/PiSharedDocumentWindowTypes.swift > "$tmp/Types.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/Services/{PiDocumentArchive,PiViewer,PiSharedDocument}.swift \
    Sources/Cra/UI/Notes/PiNoteStore.swift "$tmp/Types.swift" "$tmp/Checks.swift" -o "$tmp/t"
nm -u "$tmp/t" > "$tmp/symbols"
if grep -E 'CKContainer|URLSession|_SecItem|_NSPasteboard' "$tmp/symbols"; then exit 8; fi
if [[ "${1:-}" == "--host-only" ]]; then
    "$tmp/t" prepare
    trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
    python3 -I scripts/pi-viewer.py "$tmp/ViewerLinks-Default" --port 0 > "$tmp/host.log" &
    pid=$!
    for _ in {1..100}; do if [[ -s "$tmp/host.log" ]]; then break; fi; sleep 0.05; done
    for cmd in publish save update revoke republish; do "$tmp/t" "$cmd"; done
    kill "$pid"
    wait "$pid" 2>/dev/null || true
    "$tmp/t" unavailable
    "$tmp/t" revoke
    trap 'rm -rf "$tmp"' EXIT
else
    node Tests/PiAcceptance/pi16-viewer/recipient.cjs "$tmp"
fi
