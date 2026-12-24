#!/bin/bash
# Keep the original scenario, commands and budgets. Run outside the main test tree.
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi10-capture
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test -x "$CRA_APP/Contents/MacOS/Pi"
test "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
unset CRA_TEST_INPUT_WINDOW PI_DATA_DIR CRA_DATA_DIR CRA_ARC_DIR CRA_DIA_DIR CRA_SCENARIO_DATA CRA_SCENARIO_SCREEN CRA_FLAGS CRA_MCP_ENABLED CRA_SHARING_ENDPOINT CRA_BUDGETS
base="${PI_TEST_ROOT:-$PWD/build}"
mkdir -p "$base"
base="$(cd "$base" && pwd -P)"
root="$(mktemp -d "$base/pi10-capture.XXXXXXXX")"
mkdir -p "$root/Tests/Scenarios"
echo "Isolated capture root $root"
cp -R scripts "$root/"
cp -R Tests/Fixtures "$root/Tests/"
cp Tests/Scenarios/pi8-capture-*.scenario "$root/Tests/Scenarios/"
cat Tests/Scenarios/pi8-capture-menu-stays.scenario "$fixture/resume.scenario.in" >"$root/Tests/Scenarios/pi10-capture-resume.scenario"
for key in return cmds; do
    code='%0D,36,0'
    number=36
    if [ "$key" = cmds ]; then code='s,1,1048576'; number=1; fi
    {
        cat Tests/Scenarios/pi8-capture-menu-stays.scenario
        sed "s/KEYSTROKE/$code/;s/KEYCODE/$number/" "$fixture/keys.scenario.in"
    } > "$root/Tests/Scenarios/pi10-capture-$key.scenario"
done
cp "$fixture/check-file.py" "$root/"

cd "$root"
if [ "$#" = 0 ]; then
    set -- pi8-capture-menu-stays pi10-capture-resume pi10-capture-return pi10-capture-cmds \
        pi8-capture-save-to-library pi8-capture-editor-text pi8-capture-pick pi8-capture-while-waiting
fi
status=0
for name; do
    case "$name" in pi8-capture-*|pi10-capture-resume|pi10-capture-return|pi10-capture-cmds) ;; *) exit 2 ;; esac
    [[ "$name" =~ ^[a-z0-9-]+$ ]] && test -f "Tests/Scenarios/$name.scenario" || exit 2
    home="$(mktemp -d "$root/$name.XXXXXXXX")"
    mkdir -p "$home/Library/Logs/DiagnosticReports"
    unset CRA_SCENARIO_DATA
    if [[ "$name" == pi10-capture-return || "$name" == pi10-capture-cmds ]]; then
        # An older build ignores target=captureSheet and could send Cmd-S to a browser.
        if ! LC_ALL=C grep -aFq 'capture sheet key unavailable' "$CRA_APP/Contents/MacOS/Pi"; then
            echo "FAIL $name. This build lacks explicit capture sheet routing."
            status=1
            continue
        fi
        # Save only the output. Chromium's profile stays in its short temporary path.
        mkdir -p "$home/downloads"
        printf 'env CRA_TEST_DOWNLOADS_DIR=%s\nenv CRA_TEST_PASTEBOARD=local.pi.synthetic.%s.%s\n' \
            "$home/downloads" "$name" "$$" >>"Tests/Scenarios/$name.scenario"
    fi
    if env HOME="$home" CFFIXED_USER_HOME="$home" CRA_TEST_PASTEBOARD="local.pi.qa.$$.$name" \
         bash scripts/scenario.sh "$name" >"$home/result.log" 2>&1 && grep -Fq "$name: passed" "$home/result.log"; then
        echo "PASS $name"
        if [[ "$name" == pi10-capture-return || "$name" == pi10-capture-cmds ]]; then
            python3 -IS check-file.py "$home" "build/scenarios/$name/cra.log" || status=1
        fi
    else
        echo "FAIL $name"
        status=1
    fi
    tail -14 "$home/result.log"
    if [ -f "build/scenarios/$name/hitch.log" ]; then
        awk '$2=="mark" && $3 ~ /captureMenu=.*run=Save\.\.\./ { start = $1; end=0 }
            $2=="mark" && start && !end && $1 > start && $3 ~ /^cra:/ { end=$1 }
            $2=="stall" && $3 > worst { worst = $3 }
            $2=="stall" && start && $1 >= start && (!end || $1-$3/1000 <= end) && $3 > save { save=$3 }
            END {if (start) printf "    Save command peak %.1f ms. Overall peak %.1f ms.\n", save, worst}' \
            "build/scenarios/$name/hitch.log"
    fi
done
exit "$status"
