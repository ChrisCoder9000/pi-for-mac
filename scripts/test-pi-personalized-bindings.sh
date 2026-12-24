#!/bin/bash
# Four new processes share a disposable store. No Carbon registration or browser.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
tmp="$(mktemp -d "$PWD/build/pi-bindings.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/data"
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data"
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} "${CRACORE[@]}" \
    Sources/Cra/Perf/Perf.swift Sources/Cra/App/{KeyBindings,PiShortcutFile,PiShortcutPlan,PiClassicControls}.swift \
    Sources/Cra/UI/Windows/EssentialShortcutsWindow.swift \
    Sources/Cra/Services/{GlobalHotkey,KeyboardLayoutCharacters,Persistence,CraLog}.swift \
    Tests/PiPersonalizedBindingTests.swift -o "$tmp/probe"
for phase in apply clear reset fresh; do "$tmp/probe" "$phase"; done
