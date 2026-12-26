#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-shared-documents.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/Services/{PiDocumentArchive,PiViewer,PiSharedDocument,CloudSyncTransport,CloudSyncMirror,CloudKitSyncTransport,PiSharedCloud}.swift \
    Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/UI/Settings/PiSharedDocuments.swift \
    Tests/PiSharedDocumentWindowTypes.swift Tests/PiSharedDocumentTests.swift -o "$tmp/t"
"$tmp/t" "$tmp"
