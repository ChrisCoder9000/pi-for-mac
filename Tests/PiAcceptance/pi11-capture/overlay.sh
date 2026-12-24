#!/bin/bash
# Keep the existing 279 assertions and add the picker to the same captures.
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi11-capture
scratch="$(mktemp -d "${TMPDIR:-/tmp}/pi-picker.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
unset PI_TEST_CAPTURE_SOURCE
python3 -IS - "$scratch" "$fixture" <<'PY'
from pathlib import Path
import sys
scratch,here = map(Path, sys.argv[1:])
suite = (here.parent/'pi10-capture'/'destinations.sh').read_text()
def replace_once(before, after):
    global suite
    assert suite.count(before)==1, before
    suite=suite.replace(before,after)
replace_once('cd "$(dirname "$0")/../../.."','')
replace_once('local.pi.synthetic.pi-ten-destinations','local.pi.synthetic.pi-eleven-picker')
replace_once("support=Path(\"Tests/CaptureOverlaySupport/AppServices.swift\").read_text()", """
support=Path("Tests/CaptureOverlaySupport/AppServices.swift").read_text()
support=support[:support.index('// The base overlay harness')]
""")
needle="assert 'NSSharingService' not in support"
replace_once(needle, """
extra=fixtures.parent/'pi11-capture'
picker=(windows/'CaptureImagePicker.swift').read_text()
picker=picker.replace('NSSharingServicePicker','RecordingPicker').replace('NSSharingService','RecordingService')
support += (extra/'Recorder.in').read_text() + picker
""" + needle)
needle="(tmp/'CaptureOverlayTests.swift').write_text(test)"
replace_once(needle, """
test += (extra/'Share.in').read_text()
def insert(before, call):
    global test
    assert test.count(before) == 1
    test=test.replace(before,call + chr(10) + before)
insert('        expect(!FileManager.default.fileExists(atPath:url.path), "cancelled attachment removed")',
       '        checkPicker(fixtures,overlay:overlay,panel:panel,copied:copied)')
insert('        print("Completed local destination checks for " + (ordinary ? "Little Window" : "Peek"))',
       '        checkPickerClosed(fixtures, overlay:overlay)')
""" + needle)
(scratch/'test.sh').write_text(suite)
PY
# AppKit compiles the original picker separately as well. The executable fixture
# below replaces both sharing services and refuses any direct system references.
cp "$fixture/Native.in" "$scratch/main.swift"
xcrun swiftc -swift-version 5 -parse-as-library Sources/Cra/UI/Windows/CaptureImagePicker.swift \
    "$scratch/main.swift" -o "$scratch/native"
env HOME="$scratch" CFFIXED_USER_HOME="$scratch" "$scratch/native"
bash "$scratch/test.sh" | tee "$scratch/output.log"
grep -q 'Capture overlay: [3-9][0-9][0-9] checks, 0 failed' "$scratch/output.log"
test "$(grep -c '^PASS C10 explicit Share' "$scratch/output.log")" -eq 2
