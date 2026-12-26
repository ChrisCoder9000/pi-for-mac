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
    Sources/Cra/Services/{PiDocumentArchive,PiViewer,PiSharedDocument}.swift \
    Sources/Cra/UI/Notes/PiNoteStore.swift "$tmp/Types.swift" "$tmp/Checks.swift" -o "$tmp/t"
nm -u "$tmp/t" > "$tmp/symbols"
if grep -E 'CKContainer|URLSession|_SecItem|_NSPasteboard' "$tmp/symbols"; then exit 8; fi
"$tmp/t"
# Optional recipient test. Requires playwright-core and installed Chromium and WebKit binaries.
# Set PLAYWRIGHT_BROWSERS_PATH to an absolute cache, or PI_CHROMIUM_EXECUTABLE and
# PI_WEBKIT_EXECUTABLE to existing test browser paths. All profiles are disposable.
if [[ "${1:-}" == "--offline-viewers" ]]; then
    results="$(mktemp -d "$PWD/build/pi-offline.XXXXXXXX")"
    echo "Offline viewer evidence $results"
    for kind in Note Easel; do
        cp "$tmp/control.Pi $kind.html" "$results/$kind.html"
    done
    mkdir "$tmp/recipient"
    export HOME="$tmp/recipient" CFFIXED_USER_HOME="$tmp/recipient" TMPDIR="$tmp/recipient/"
    node Tests/PiAcceptance/pi14-share/offline.cjs "$results"
fi
