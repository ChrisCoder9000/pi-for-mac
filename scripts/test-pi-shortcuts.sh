#!/bin/bash
# Compile only the keyboard registry, importer and synthetic app-store adapter.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
TEST_DIR="$(mktemp -d "$PWD/build/pi-shortcut-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
  "${CRACORE[@]}" Sources/Cra/Perf/Perf.swift \
  Sources/Cra/App/KeyBindings.swift Sources/Cra/App/PiShortcut*.swift Sources/Cra/Services/PiImportCounts.swift \
  Sources/Cra/App/PiNewWindowChooser.swift \
  Sources/Cra/App/PiClassicControls.swift Sources/Cra/App/PiClassicEditing.swift Sources/Cra/App/PiClassicEmail.swift \
  Sources/Cra/UI/Sidebar/List/PiSidebarClick.swift \
  Sources/Cra/Services/KeyboardLayoutCharacters.swift Sources/Cra/Services/Persistence.swift \
  Sources/Cra/Services/CraLog.swift Tests/PiShortcutTests.swift Tests/PiClassicActionTests.swift -o "$TEST_DIR/run"
mkdir -p "$TEST_DIR/data" "$TEST_DIR/home"
HOME="$TEST_DIR/home" CFFIXED_USER_HOME="$TEST_DIR/home" CRA_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/run"
