#!/bin/bash
# Run the foreground card scenario with the same events and assertions on
# an isolated screen. Keep the fixture Keychain and avoid external activation.
set -euo pipefail
cd "$(dirname "$0")/../../.."
export CRA_APP="$(cd "${CRA_APP:-build/Pi.app}" && pwd -P)"
[[ "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop ]]
codesign -dv "$CRA_APP" 2>&1 | grep 'Signature=adhoc'
work=$(mktemp -d "${TMPDIR:-/tmp}/pi-card.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Tests/Scenarios"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
casefile=Tests/Scenarios/spaces-card-edit-in-place.scenario
sed -e '/^requires screen$/d' -e 's/^env CRA_TEST_BACKGROUND=0$/env CRA_TEST_BACKGROUND=1/' \
    "$casefile" > "$work/$casefile"
printf '\narg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost\n' >> "$work/$casefile"
bash scripts/virtual-display.sh 1728 1117 2 -- bash "$work/test-local.sh" spaces-card-edit-in-place
