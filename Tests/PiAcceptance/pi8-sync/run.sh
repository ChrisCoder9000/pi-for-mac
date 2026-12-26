#!/bin/bash
# Run from any path with the extracted Pi source directory as argument.
set -euo pipefail
fixture="$(cd "$(dirname "$0")" && pwd)"
cd "${1:-$fixture/../../..}"
test -f scripts/harness-cracore.sh
home="$(mktemp -d "${TMPDIR:-/tmp}/pi8-sync.XXXXXX")"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_DATA_DIR="$home/app" PI_DATA_DIR="$home/app"
export CRA_ARC_DIR="$home/no-arc" CRA_DIA_DIR="$home/no-dia"
export CRA_SWIFTC_JOBS="${CRA_SWIFTC_JOBS:-2}"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
mkdir -p "$home/app"
source scripts/harness-cracore.sh
# Access the file-private restore path without editing production code.
cat Sources/Cra/UI/Recovery/PiDocumentRecovery.swift "$fixture/Checks.in" > "$home/Recovery.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
   Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/{PiDocumentArchive,PiImportCounts,PiDocumentReader,BoostStore,PiDocumentTransaction}.swift Tests/Support/PiUnusedSpaces.swift \
   Tests/PiDocumentRecoveryBridge.swift "$home/Recovery.swift" -o "$home/check"
"$home/check" "$home/app"
