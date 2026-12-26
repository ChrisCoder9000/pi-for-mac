#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")/../../.."
suite=Tests/PiAcceptance/pi7-boost
tmp="$(mktemp -d "${TMPDIR:-/tmp}/boost-boundaries.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/Library/Caches/ms-playwright}"
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" TMPDIR="$tmp" PI_DATA_DIR="$tmp/data" CRA_DATA_DIR="$tmp/data"
mkdir -p "$CRA_DATA_DIR"
if [[ -n "$PI_BOOST_CORE" ]]; then
    core="$PI_BOOST_CORE"
    CRACORE=(Sources/Cra/App/CraCoreExports.swift -I "$core" -L "$core" -lCraCore -Xlinker -rpath -Xlinker "$core")
else
    source scripts/harness-cracore.sh
fi
python3 -I -S "$suite/assemble.py" "$tmp/Probe.swift"
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$tmp/cache" "${CRACORE[@]}" \
    Sources/Cra/Services/Persistence.swift Sources/Cra/Perf/Perf.swift Sources/Cra/Services/CraLog.swift \
    Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/PiDocumentArchive.swift \
    Sources/Cra/Services/BoostStore.swift Sources/Cra/Services/PiDocumentTransaction.swift Tests/Support/PiUnusedSpaces.swift "$tmp/Probe.swift" "$suite/Checks.swift" -o "$tmp/review"
for stage in add inspect remove restart; do
    "$tmp/review" "$stage"
done
if [[ -n "$PI_PLAYWRIGHT_CORE" ]]; then node "$suite/media.js" "$tmp/data"; fi
