#!/bin/bash
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
work="$(mktemp -d "$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)/pi10-downloads.XXXXXXXX")"
echo "Download notice in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
cd "$work"
cat > Tests/Scenarios/pi10-private-notice.scenario <<'SCENARIO'
home
arg --disable-background-networking
arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost
budget rss=1000 stalls50=35
seed settings.json {"hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"showToolbar":false}
cra://open?url=${PAGE}?n=main
expect-log loaded 127\.0\.0\.1
cra://action/viewDownloads
expect-log library covers the tab list
wait 2
cra://debug?snapshot=LibraryListView&out=${DATA}/normal.png
wait 1
cra://action/newIncognitoWindow
wait 3
cra://debug?key=%1B,53,0
wait 1
cra://action/viewDownloads
wait 2
cra://debug?snapshot=LibraryListView&out=${DATA}/private.png
wait 1
reject-log fault:
SCENARIO
sed -i '' "s|\${DATA}/|$work/|g" Tests/Scenarios/pi10-private-notice.scenario
bash test-local.sh pi10-private-notice
test -s normal.png && test -s private.png
xcrun swift "$suite/Read.swift" normal.png private.png
