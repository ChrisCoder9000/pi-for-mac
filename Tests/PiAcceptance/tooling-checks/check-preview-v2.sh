#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
if [[ -f "$d/../../../scripts/harness-cracore.sh" ]]; then
    cd "$d/../../.."
else
    cd "$d/../../pi"
fi
export HOME="$(mktemp -d "$d/preview.XXXXXX")"
trap 'rm -rf "$HOME"' EXIT
export CFFIXED_USER_HOME="$HOME" CRA_DATA_DIR="$HOME" PI_DATA_DIR="$HOME" TMPDIR="$HOME/"
source scripts/harness-cracore.sh
{
echo 'import Foundation'
sed -n '1,/^    private static func visibleText/ { /^    private static func visibleText/!p; }' Tests/LinkSummaryServiceTests.swift
sed -n '/^    private static func cancelledModelCannotCache()/,/^    }$/p; /^    private static func cancelledTitleCannotStartFetching()/,/^    }$/p' Tests/LinkSummaryServiceTests.swift
cat "$d/PreviewV2.in"
sed -n '/^    private func linkHovered(/,/^        let revision = rt.navigationRevision/ { /^        let revision = rt.navigationRevision/!p; }' Sources/Cra/UI/Windows/MainWindowController.swift
echo '        if LinkSummaryPolicy.kind(link:url,page:page,shiftHeld:shift,arcLink:false) == .summary { captured = request }'
echo '    }'
echo '}'
} >"$HOME/Preview.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
 Sources/Cra/Services/{Scheduler,LanguageModelFailure}.swift Sources/Cra/Services/LinkSummary{Fetch,ImageFetch,Service}.swift Tests/Support/ManualScheduler.swift \
 Tests/LinkSummarySupport/ModelAvailability.swift Tests/LinkSummaryFetchTests.swift "$HOME/Preview.swift" -o "$HOME/t"
"$HOME/t"
