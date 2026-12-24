#!/bin/bash
# Test only the copied Arc fixture. No user folder, account sign-in or remote
# provider is needed. The real import sheet commits into a temporary profile.
set -euo pipefail
cd "$(dirname "$0")/../../.."
sourceRoot="$PWD"
app="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test -x "$app/Contents/MacOS/Pi"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
unset PI_DATA_DIR CRA_DATA_DIR CRA_ARC_DIR CRA_DIA_DIR CRA_SCENARIO_SCREEN CRA_FLAGS CRA_MCP_ENABLED CRA_SHARING_ENDPOINT
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
testRoot="$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)"
run="$(mktemp -d "$testRoot/pi8-preferences.XXXXXX")"
echo "Testing settings in $run"
cd "$run"
export CRA_APP="$app" CRA_SCENARIO_DATA="$run/data"
export HOME="$run/data/home" TMPDIR="$run/" CFFIXED_USER_HOME="$run/data/home" CRA_BUDGETS=report
mkdir -p "$HOME/Library/Logs/DiagnosticReports" Tests/Scenarios
cp -R "$sourceRoot/scripts" .
cp -R "$sourceRoot/Tests/Fixtures" Tests/
name=pi8-import-preferences
python3 -I - <<'PY'
from pathlib import Path
import plistlib, json
root = Path("Tests/Fixtures/Arc")
preferences = root / "company.thebrowser.Browser.plist"
window = root / "StorableWindows.json"
assert all(f.is_file() and not f.is_symlink() for f in [preferences, window])
values = {
    'topBarURLEnabled':True, 'toolbarShowFullURLsEnabledPreference':True, 'autoArchiveTimeThreshold':'sevenDays',
    'modalEnabled':False, 'shiftClickModalEntryPointEnabled':False, 'disableShiftClickToOpenLinksInModal':False,
    'globalLittleBrowserHotkeyEnabled':False, 'optionCommandClickLittleArcEntryPointEnabled':False,
    'tidyTabsEnabled':False, 'renamePinnedTabsEnabled':True, 'renameDownloadsEnabled':True,
    'hoverCardsEnabled':True, 'askOnPageEnabled':True, 'instantLinksEnabled':True, 'shouldWarnBeforeQuitting':False,
    'unknownText':'pi-hidden-text', 'unsupportedFlag':False, 'otherNumber':42,
    'nested':{'url':'https://pi-hidden-host.invalid/'},'hiddenList':['pi-hidden-list'],
    'authToken':'pi-hidden-session', 'sitePermissions':True, 'syncEnabled':True, 'externalAppsEnabled':True,
    'domainToProfilePreferences':42
}
preferences.write_bytes(plistlib.dumps(values))
window.write_text(json.dumps({'sidebarViewPreferences':{'sidebarWidth':312, 'extraStyle':13}}))
PY
cat > "Tests/Scenarios/$name.scenario" <<'SCENARIO'
home
budget rss=1500 stalls50=100
pace 0.4
env CRA_DIA_DIR=${FIXTURES}/Dia
arg --disable-background-networking
arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost
seed settings.json {"hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"showToolbar":false,"toolbarShowsFullURL":false,"autoArchive":"thirtyDays","warnBeforeQuitting":true,"instantLinks":false,"askOnPage":false,"fiveSecondPreviews":false,"allowAppleEventsJavaScript":false}
wait 1
cra://action/importData
wait 1
cra://debug?importList=order
until-log cra://debug?importPreview=pick import preview pick: step=source favorites=[0-9]+
cra://debug?importPreview=show
wait 1
cra://debug?importPreview=preferenceOnly
expect-log import preview preferenceOnly: unknown=10 invalid=1 conflicts=1 selected=8 providers=0$
cra://debug?importPreview=review
until-log cra://debug?importPreview=learningReady import preview learningReady: ready=true$
cra://debug?importPreview=back
expect-log import preview back: review=false spaces=0 tabs=0 folders=0 archive=0 history=false enabled=true step=spaces$
cra://debug?importPreview=preferenceState
expect-log import preview preferenceState: width=[0-9]+ toolbar=false full=false archive=thirtyDays switches=[01]+$
cra://debug?importPreview=review
wait 1
cra://debug?importPreview=confirmFixture
expect-log import preview confirmFixture: review=true .*step=progress
wait 2
until-log cra://debug?importPreview=preferenceState import preview preferenceState: width=312 toolbar=true full=false archive=sevenDays switches=00000110101$
relaunch
wait 1
cra://action/importData
wait 1
cra://debug?importList=order
until-log cra://debug?importPreview=preferenceState import preview preferenceState: width=312 toolbar=true full=false archive=sevenDays switches=00000110101$
reject-log (^|[[:space:]])fault:
reject-log pi-hidden-
SCENARIO
scripts/scenario.sh "$name" > "$run/run.log" 2>&1 || { tail -18 "$run/run.log"; exit 1; }
grep -F "$name: passed" "$run/run.log"
python3 -I - <<'PY'
from pathlib import Path
import json
p=Path("data/settings.json")
values=json.loads(p.read_bytes())
assert not any(k in values and values[k] for k in ('instantLinks','fiveSecondPreviews','allowAppleEventsJavaScript','externalAppsEnabled','syncEnabled'))
assert 'pi-hidden-' not in p.read_text()
assert 'pi-hidden-' not in Path('build/scenarios/pi8-import-preferences/stdout.log').read_text()
print("PASS conflicting switches, explicit false, excluded settings, archive timing, toolbar, restart, grants withheld and hidden values")
PY
