#!/bin/bash
set -euo pipefail
# Join Meeting keyboard routing with a fixed clock, synthetic calendar accounts
# and an in-memory browser adapter. No service access or external app requests.
cd "$(dirname "$0")/.."
mkdir -p build
location="$(mktemp -d "$PWD/build/pi-meeting.XXXXXX")"
trap 'rm -rf "$location"' EXIT
mkdir -p "$location/home" "$location/data"
export HOME="$location/home" CFFIXED_USER_HOME="$location/home" CRA_DATA_DIR="$location/data" PI_DATA_DIR="$location/data" PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name CraEngine \
  Tests/BrowserManagerSupport/CraEngine.swift -o "$location/libCraEngine.dylib" -Xlinker -install_name -Xlinker @rpath/libCraEngine.dylib \
  -emit-module-path "$location/CraEngine.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} "${CRACORE[@]}" -I "$location" -L "$location" -lCraEngine \
  Sources/Cra/Perf/Perf.swift Sources/Cra/Services/Persistence.swift Sources/Cra/Services/CraLog.swift \
  Sources/Cra/App/KeyBindings.swift Sources/Cra/Services/KeyboardLayoutCharacters.swift \
  Sources/Cra/Services/LiveCalendarClient.swift Tests/PiMeetingReview.swift -o "$location/check"
"$location/check"
