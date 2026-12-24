#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d "$PWD/isolated.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" TMPDIR="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data" CLANG_MODULE_CACHE_PATH="$tmp/clang-cache" CRA_TEST_PASTEBOARD=isolated
rel=Sources/Cra/UI/Windows/LittleWindowController+Profile.swift
mkdir -p "$tmp/$(dirname "$rel")"
if [[ -d ../../../Sources/Cra ]]; then
    root="$(cd ../../.. && pwd)"
else
    root="$(cd ../../pi && pwd)"
fi
cp "$root/$rel" "$tmp/$rel"
case "$*" in
    "") echo "Testing current source, expecting fixed behavior." ;;
    --patched)
        if ! grep -q 'let clean = CleanURL.withoutTrackers(currentURL)' "$tmp/$rel"; then
            patch -F0 -f -d "$tmp" -p1 < Pi-copy.patch
        fi
        echo "Testing patched behavior." ;;
    --baseline)
        if grep -q 'let clean = CleanURL.withoutTrackers(currentURL)' "$tmp/$rel"; then
            patch -F0 -f -R -d "$tmp" -p1 < Pi-copy.patch
        fi
        echo "Reproducing the pre-fix defect against a Swift test double." ;;
    *) echo "Use --patched, --baseline, or no arguments."; exit 2 ;;
esac
python3 assemble.py "$tmp/Probe.swift" "$tmp/$rel" "$root"
OLD_ROOT="$PWD"
cd "$root"
source scripts/harness-cracore.sh
cd "$OLD_ROOT"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" -module-cache-path "$tmp/swift-cache" "$tmp/Probe.swift" -o "$tmp/probe"
"$tmp/probe" "$@"
