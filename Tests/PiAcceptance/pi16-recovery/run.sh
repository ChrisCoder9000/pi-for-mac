#!/bin/bash
# Render the real recovery sheet in an offscreen, nonactivating test window.
set -euo pipefail
cd "$(dirname "$0")/../../.."
source scripts/harness-cracore.sh
suite=Tests/PiAcceptance/pi16-recovery
tmp="$(mktemp -d "$PWD/build/pi-recovery-ui.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
output="${1:-$PWD/build/pi16-recovery-screens}"
mkdir -p "$tmp/home" "$output"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" CRA_DATA_DIR="$tmp/home" PI_DATA_DIR="$tmp/home"
cat Sources/Cra/UI/Recovery/PiDocumentRecovery.swift "$suite/Check.in" > "$tmp/Check.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
   Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/{PiDocumentArchive,PiImportCounts,PiDocumentReader,BoostStore,PiDocumentTransaction}.swift \
   Tests/Support/PiUnusedSpaces.swift Tests/PiDocumentRecoveryBridge.swift "$tmp/Check.swift" -o "$tmp/t"
"$tmp/t" "$CRA_DATA_DIR" "$output" -AppleLanguages '(en)' -AppleLocale en_US
