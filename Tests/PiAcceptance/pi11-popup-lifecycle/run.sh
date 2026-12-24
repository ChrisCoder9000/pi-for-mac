#!/bin/bash
set -euo pipefail
umask 077
unset CRA_SNAPSHOT_RECORD
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
plutil -extract CFBundleShortVersionString raw "$CRA_APP/Contents/Info.plist"
root="${PI_TEST_ROOT:-$PWD/build}"
mkdir -p "$root"
work="$(mktemp -d "$(cd "$root" && pwd -P)/pi11-popup.XXXXXX")"
echo "Picker test results in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home" "$work/Tests/Fixtures/Pages" "$work/Tests/Fixtures/Arc"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures/{Extension,PopupContextExtension} "$work/Tests/Fixtures/"
cp Tests/Fixtures/Pages/{page.html,dialogs.html,extension-context.html} "$work/Tests/Fixtures/Pages/"
cp Tests/Scenarios/{extensions-hidden-sidebar,extension-picker,extension-shared-popup-profile,site-controls-extension-menu,extension-popup-close-reason,extension-popup-press-only-closes,quit-leave-site}.scenario "$work/Tests/Scenarios/"
cd "$work"
python3 -IS "$here/../pi11-picker/scenarios.py"
python3 -IS "$here/prepare.py"
if [[ $# == 0 ]]; then
    set -- pi11-popup-replace pi11-popup-quit pi11-popup-private-quit pi11-popup-private-closed \
        extension-popup-close-reason extension-popup-press-only-closes quit-leave-site
fi
for name in "$@"; do
    bash test-local.sh "$name"
    python3 -IS "$here/verify.py" "$name"
done
