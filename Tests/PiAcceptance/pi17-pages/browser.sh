#!/bin/bash
# B04/U45. Separate local documents and a throwaway profile. No printer jobs.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
work=$(mktemp -d "${PI_BROWSER_ROOT:-$PWD/build}/pi-pages.XXXXXX")
echo "Page evidence in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
cd "$work"
python3 -IS "$suite/fixture.py"
if [[ $# = 0 ]]; then set -- export cancel contexts drop; fi
for operation in "$@"; do
    case "$operation" in export|cancel|contexts|drop|print) ;; *) exit 2 ;; esac
    name="pi17-page-$operation"
    bash test-local.sh "$name"
    if [[ "$operation" = export || "$operation" = drop ]]; then
        xcrun swift "$suite/PDF.swift" "build/scenarios/$name/cra.log"
    elif [[ "$operation" = contexts ]]; then
        python3 -IS - "build/scenarios/$name/stdout.log" <<'PY'
from pathlib import Path
import sys
menus = [s.split("Cra menu shown: ",1)[1] for s in Path(sys.argv[1]).read_text().splitlines()
         if 'Cra menu shown: ' in s and not s.endswith('waiting')]
assert len(menus) == 6, menus
for title, start in [('Left',0),('Right',3)]:
    link, image, text = menus[start:start+3]
    assert 'Copy Link Address' in link and 'Save Link As' in link and 'Link '+title in link, link
    assert 'Save Image As' in image and 'Copy Image Address' in image and 'Capture Image' in image, image
    assert title+' sheet 1' in text and 'Copy|' in text and 'Print' in text, text
    print('PASS', title, 'link, image and selected-text menus')
PY
    fi
done
