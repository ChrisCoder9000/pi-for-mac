#!/bin/bash
# Real browser integration checks in fresh test homes. Keep the fixture resolver
# local and the original scenario assertions unchanged.
set -euo pipefail
cd "$(dirname "$0")"/../../..
app="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test -x "$app/Contents/MacOS/Pi"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
case "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" in
  0.1.0-pi.12|0.1.0-pi.13|0.1.0-pi.14|0.1.0-pi.15|0.1.0-pi.16|0.1.0-pi.17|0.1.0-pi.18|0.1.0-pi.19|0.1.0-pi.20|0.1.0-pi.21) ;;
  *) echo "Expected Pi Preview 12 through 21" >&2; exit 2 ;;
esac
mkdir -p build
work="$(mktemp -d "$PWD/build/pi12-browser.XXXXXX")"
mkdir -p "$work/Tests/Scenarios"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures Tests/Snapshots "$work/Tests/"
cases=(pi12-welcome-upper pi12-welcome-lower pi-import-arc-sidebar pi-import-arc pi-import-dia pi-import-history pi-import-long
       pi-recovery-panels onboarding-import-list-order arc-import-split arc-import-whole-history sync-title-blink pi12-sync-unapproved)
if [[ $# -gt 0 ]]; then
    for name in "$@"; do
        [[ " ${cases[*]} " == *" $name "* && "$name" =~ ^[a-z0-9-]+$ ]] || exit 2
    done
    cases=("$@")
fi
for name in "${cases[@]}"; do
    src="Tests/Scenarios/$name.scenario"
    if [[ "$name" == pi12-welcome-* ]]; then src="Tests/Scenarios/onboarding-import-list-order.scenario"; fi
    if [[ "$name" == pi12-sync-unapproved ]]; then src="Tests/Scenarios/sync-title-blink.scenario"; fi
    {
        if ! grep -q '^arg --disable-background-networking' "$src"; then
            echo "arg --disable-background-networking"
            echo "arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost"
        fi
        if [[ "$name" == pi12-welcome-* ]]; then
            key=I
            if [[ "$name" == pi12-welcome-lower ]]; then key=i; fi
            awk -v key="$key" '/^cra:\/\/debug\?importList=order$/ {
                print "cra://debug?windowState=piWelcome"
                print "expect-log window state piWelcome: main0 .*sheet=1"
                print "cra://debug?key=" key ",34,1179648&target=sheet"
                print "wait 1"
                print "cra://debug?windowState=piImport"
                print "expect-log window state piImport: main0 .*sheet=0"
            } { print }' "$src"
        elif [[ "$name" == onboarding-import-list-order ]]; then
            # Pi presents its welcome sheet first. Start empty, then open
            # Import from Another Browser to check the original list.
            awk '/^cra:\/\/debug\?importList=order$/ {
                print "cra://debug?windowState=piWelcome"
                print "expect-log window state piWelcome: main0 .*sheet=1"
                print "cra://debug?key=%1B,53,0&target=sheet"
                print "wait 2"
                print "cra://debug?windowState=piEmpty"
                print "expect-log window state piEmpty: main0 .*sheet=0"
                print "cra://action/importData"
                print "wait 1"
            } { print }' "$src"
        elif [[ "$name" == sync-title-blink ]]; then
            # The imported upstream state predates device consent. Test
            # only a disposable device and a temporary local sync folder.
            echo "env CRA_SYNC_DEVICE=pi12-fixture"
            sed 's/^seed sync.json {/seed sync.json {"approvedDeviceID":"pi12-fixture",/' "$src"
        elif [[ "$name" == pi12-sync-unapproved ]]; then
            echo "env CRA_SYNC_DEVICE=pi12-fixture"
            sed 's/^expect-log sync later:.*/expect-log sync later: folder=- .* writes=0$/' "$src"
        else
            cat "$src"
        fi
    } > "$work/Tests/Scenarios/$name.scenario"
done
while IFS= read -r name; do
    case "$name" in CRA_*|PI_*) unset "$name" ;; esac
done < <(compgen -e)
cd "$work"
echo "Browser logs in $work"
CRA_APP="$app" bash test-local.sh "${cases[@]}"
