#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d "$PWD/isolated.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" TMPDIR="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data" CLANG_MODULE_CACHE_PATH="$tmp/clang-cache" CRA_TEST_PASTEBOARD=isolated
if [[ -d ../../../Sources/Cra ]]; then
    root="$(cd ../../.. && pwd)"
else
    root="$(cd ../../pi && pwd)"
fi
rel="Sources/Cra/Services/SuggestionEngine.swift"
mkdir -p "$tmp/$(dirname "$rel")"
cp "$root/$rel" "$tmp/$rel"
case "$*" in
  "") ;;
  --patched)
    if ! grep -q 'private var enginesReadScope:' "$tmp/$rel"; then
        patch -F0 -f -d "$tmp" -p1 < Pi-paste.patch
    fi ;;
  --baseline)
    if grep -q 'private var enginesReadScope:' "$tmp/$rel"; then
        patch -F0 -f -R -d "$tmp" -p1 < Pi-paste.patch
    fi ;;
  *) exit 2 ;;
esac
python3 -I -S assemble.py "$root" "$tmp"
OLD_ROOT="$PWD"
cd "$root"
source scripts/harness-cracore.sh
cd "$OLD_ROOT"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" -module-cache-path "$tmp/swift-cache" "$tmp/Paste.swift" "$tmp/Toast.swift" -o "$tmp/probe"
"$tmp/probe" "$@"
