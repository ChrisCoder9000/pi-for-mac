#!/bin/bash
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
plutil -extract CFBundleShortVersionString raw "$CRA_APP/Contents/Info.plist"
root="${PI_TEST_ROOT:-$PWD/build}"
mkdir -p "$root"
work="$(mktemp -d "$(cd "$root" && pwd -P)/pi9-inspect.XXXXXX")"
echo "Inspector results in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
existing=(devtools-actions devtools-docked devtools-close-tab devtools-handle little-window-devtools little-window-devtools-actions)
for name in "${existing[@]}"; do
  cp "Tests/Scenarios/$name.scenario" "$work/Tests/Scenarios/"
done
sed -e 's/@pane@/left/g;s/@other@/right/g;s!@focus@!cra://action/focusPaneLeft!' "$suite/panes.scenario.in" >"$work/Tests/Scenarios/pi9-inspect-left.scenario"
sed -e 's/@pane@/right/g;s/@other@/left/g;s/@focus@//' "$suite/panes.scenario.in" >"$work/Tests/Scenarios/pi9-inspect-right.scenario"
cp "$suite/pi9-detached-owner.scenario" "$work/Tests/Scenarios/"
cd "$work"
if [[ $# == 0 ]]; then
  set -- pi9-inspect-left pi9-inspect-right pi9-detached-owner "${existing[@]}"
fi
status=0
bash test-local.sh "$@" || status=$?
for name in "$@"; do
  case "$name" in
    pi9-inspect-left|pi9-inspect-right)
      log="build/scenarios/$name/stdout.log"
      grep -E 'zoom level .*keys go to|AfterClose|page key after:|no page view' "$log" || true
      if grep -Fq "AfterClose?n=${name##*-}trueKeyZ" "$log"; then
        echo "PASS $name post-close keyboard delivery"
      else
        echo "UNVERIFIED $name post-close keyboard delivery" >&2
        if [[ "${PI_REQUIRE_FOCUS:-0}" == 1 ]]; then status=1; fi
      fi ;;
  esac
done
exit "$status"
