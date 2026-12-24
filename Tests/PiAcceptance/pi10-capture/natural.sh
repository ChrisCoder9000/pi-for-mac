#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi10-capture
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-capture-natural.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
export CRA_TEST_PASTEBOARD=local.pi.synthetic.pi-ten-natural CRA_TEST_DOWNLOADS_DIR="$tmp/downloads"
mkdir -p "$CRA_TEST_DOWNLOADS_DIR"
source scripts/harness-cracore.sh
{
    echo 'import AppKit'
    echo 'import CraCore'
    sed -n '/^\/\/\/ A local save sheet/,/^}/p' "${PI_TEST_CAPTURE_SOURCE:-Sources/Cra/UI/Windows}/PageCommands.swift" | sed 's/let picker = NSOpenPanel()/let picker = FolderChooser()/'
    cat "$fixture/Natural.in"
} > "$tmp/main.swift"
if grep -q 'NSOpenPanel(' "$tmp/main.swift"; then exit 8; fi
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$tmp/main.swift" -o "$tmp/PiCaptureNatural"
status=0
for action in return blur chooser button cmds escape folder folderSave other shift; do
    "$tmp/PiCaptureNatural" "$action" >"$tmp/$action.log" || status=1
    cat "$tmp/$action.log"
    if ! grep -Fq "PASS C10 $action " "$tmp/$action.log"; then
        echo "FAIL C10 $action was not confirmed"
        status=1
    fi
done
exit "$status"
