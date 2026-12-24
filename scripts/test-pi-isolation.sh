#!/bin/bash
# Static checks only. Do not start a browser or touch a user's data.
set -euo pipefail
cd "$(dirname "$0")/.."
plist="${1:-resources/Info.plist}"
plutil -lint "$plist"
for key in SUFeedURL SUPublicEDKey SUEnableAutomaticChecks SUAutomaticallyUpdate; do
    if /usr/libexec/PlistBuddy -c "Print :$key" "$plist" >/dev/null 2>&1; then
        echo "Unexpected updater key $key" >&2
        exit 1
    fi
done
updater=Sources/Cra/Services/SoftwareUpdater.swift
reporter=Sources/Cra/Services/SharingService.swift
if grep -nE 'SPUUpdater\(|CRA_UPDATE_FEED|SUFeedURL|URLSession|github\.com/crabrowser/cra/releases' "$updater" ||
   grep -nE 'URLSession|URLRequest|CRA_SHARING_ENDPOINT' "$reporter"; then
    echo "Unexpected distribution or reporting transport" >&2
    exit 1
fi
grep -Fq 'var mayReport: Bool { false }' "$reporter"
grep -Fq 'private var feedURL: String? { nil }' "$updater"
echo "PASS — Pi has no upstream updater or reporting transport in these services"
