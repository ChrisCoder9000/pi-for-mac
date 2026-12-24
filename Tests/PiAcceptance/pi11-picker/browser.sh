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
work="$(mktemp -d "$(cd "$root" && pwd -P)/pi11-picker.XXXXXX")"
echo "Picker test results in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home" "$work/Tests/Fixtures/Pages" "$work/Tests/Fixtures/Arc"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures/{Extension,SidePanelExtension,CommandsExtension,PopupContextExtension,PopupLayoutExtension,TabsCreateExtension,TabsQueryExtension,PageShortcutExtension,ShortcutOverCraExtension,KeptStateExtension} "$work/Tests/Fixtures/"
cp Tests/Fixtures/Pages/{page.html,extension-context.html} "$work/Tests/Fixtures/Pages/"
cp Tests/Scenarios/{extensions-hidden-sidebar,extension-picker,extension-shared-popup-profile,extension-site-access,extension-split-window-context,extension-little-window-context,extension-badge-grid,incognito-extension-list,little-window-extensions,webkit-extension-popups,extension-shortcut-in-page,extension-side-panel-active-tab,extension-state-kept,toolbar-extension-menu,site-controls-extension-menu,extension-shortcut-popup}.scenario "$work/Tests/Scenarios/"
cd "$work"
python3 -IS "$here/scenarios.py"
for scenario in "$@"; do
    case "$scenario" in
        pi10-picker-allowed|pi10-picker-access|pi10-picker-explicit|pi11-picker-withheld|pi11-picker-repeat|pi11-picker-smoke|pi11-picker-no-popup)
            [[ $# == 1 ]] || { echo "Run the popup instrumentation in its own fixture directory." >&2; exit 2; }
            cat "$here/telemetry.js" >> Tests/Fixtures/PopupContextExtension/popup.js
            cat "$here/content.js" >> Tests/Fixtures/PopupContextExtension/origin.js
            if [[ "$scenario" == pi11-picker-no-popup ]]; then
                cp "$here/no-popup.js" Tests/Fixtures/PopupContextExtension/
                python3 -IS - <<'END'
from pathlib import Path
import json
manifest = Path('Tests/Fixtures/PopupContextExtension/manifest.json')
value = json.loads(manifest.read_text())
assert value['action'].pop('default_popup') == 'popup.html'
value['background'] = dict(service_worker='no-popup.js')
manifest.write_text(json.dumps(value))
END
            fi
            ;;
    esac
done
if [[ $# == 0 ]]; then
    set -- extensions-hidden-sidebar pi9-hidden-default pi9-hidden-priority extension-picker \
        pi10-picker-held pi10-picker-release pi10-picker-escape pi10-picker-remapped \
        pi10-picker-priority-web pi10-picker-priority-both
fi
bash test-local.sh "$@"
python3 -IS "$here/verify.py" "$@"
