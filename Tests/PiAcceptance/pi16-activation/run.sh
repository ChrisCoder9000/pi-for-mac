#!/bin/bash
# Stage with the production importer and a synthetic source. Feed its exact
# published files into a local Pi process with a fresh Chromium home.
set -euo pipefail
cd "$(dirname "$0")/../../.."
suite="$PWD/Tests/PiAcceptance/pi16-activation"
work="$(mktemp -d "${PI_TEST_ROOT:-/tmp}/pi16-activation.XXXXXX")"
trap 'rm -rf "$work"' EXIT
unset CRA_FLAGS CRA_MCP_ENABLED CRA_SYNC_ICLOUD_DIR CRA_ARC_DIR CRA_DIA_DIR CRA_TEST_ACTIVATE CRA_SCENARIO_SCREEN CRA_SCENARIO_DATA
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" CRA_DATA_DIR="$work/state" PI_DATA_DIR="$work/state"
export CRA_TEST_SCREEN="${CRA_TEST_SCREEN:-Fixture monitor only}"
export CRA_TEST_LITTLE_SCREEN="$CRA_TEST_SCREEN"
mkdir -p "$HOME/Library/Logs/DiagnosticReports" "$work/state" "$work/Tests/Scenarios"
source scripts/harness-cracore.sh
# Use production approval, eligibility, assignment and pin functions unchanged.
python3 -IS "$suite/prepare.py" "$work"
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name CraEngine \
    Tests/ExtensionStoreSupport/CraEngine.swift -o "$work/libCraEngine.dylib" -Xlinker -install_name -Xlinker @rpath/libCraEngine.dylib \
    -emit-module-path "$work/CraEngine.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    -I "$work" -L "$work" -lCraEngine -Xlinker -rpath -Xlinker @executable_path \
    Sources/Cra/Services/Import/ExtensionImporter.swift Sources/Cra/Services/ExtensionStore.swift \
    Sources/Cra/Services/ExtensionStore+Containers.swift Sources/Cra/Services/UBlockOriginInstall.swift \
    Tests/ExtensionStoreSupport/AppServices.swift "$work/Stage.swift" -o "$work/stage"
mkdir -p "$work/keyless"
CRA_DATA_DIR="$work/keyless" PI_DATA_DIR="$work/keyless" "$work/stage" "$PWD/Tests/Fixtures/KeptStateExtension" keyless
for pass in 1 2; do
    CRA_DATA_DIR="$work/keyless" PI_DATA_DIR="$work/keyless" "$work/stage" "$PWD/Tests/Fixtures/KeptStateExtension" reopened
done
"$work/stage" "$PWD/Tests/Fixtures/KeptStateExtension" keyed
if [[ "${1:-}" = --stage-only ]]; then exit 0; fi
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
codesign -dv "$CRA_APP" 2>&1 | grep -Fx 'Signature=adhoc' >/dev/null
test -x "$CRA_APP/Contents/MacOS/Pi"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
published="$work/Tests/Fixtures/PiStaged"
mkdir -p "$published"
cp -R "$work/state"/{Extensions,extension-profiles.json,pinned-extensions.json} "$published/"
cd "$work"
./test-local.sh pi-activation || {
    grep -E 'extension (menu|pinned|list)|current space|cdp Runtime.evaluate|fault:' build/scenarios/pi-activation/cra.log |tail -14 |cut -c1-180
    exit 1
}
# Pi rotates its session log on relaunch. Keep the fixture evidence from
# each available launch without copying the entire temporary browser log.
grep -hE 'extension pinned|current space|cdp Runtime.evaluate.*(installs=|absent:|other-profile:|loaded:|paused:|paused-effects:|removed:|removed-effects:)' \
    build/scenarios/pi-activation/cra*.log | LC_ALL=C sort | cut -c25-
