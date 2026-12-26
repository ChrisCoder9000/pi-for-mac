#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi8-presence
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-presence.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
export CRA_SWIFTC_JOBS="${CRA_SWIFTC_JOBS:-2}"
source scripts/harness-cracore.sh
# Swift file privacy allows the assertions to exercise the unmodified panel and its labels.
cat Sources/Cra/UI/Settings/PiSharedDocuments.swift "$fixture/Checks.in" > "$tmp/Checks.swift"
sed 's,URL(fileURLWithPath: "/tmp/unused"),URL(fileURLWithPath: ProcessInfo.processInfo.environment["PI_DATA_DIR"]!),g' \
   Tests/PiSharedDocumentWindowTypes.swift > "$tmp/Types.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
   Sources/Cra/Services/{PiDocumentArchive,PiViewer,PiSharedDocument}.swift \
   Sources/Cra/UI/Notes/PiNoteStore.swift "$tmp/Types.swift" "$tmp/Checks.swift" -o "$tmp/t"
"$tmp/t"
