#!/bin/bash
# Offscreen synthetic controls only. Does not launch a browser or use a profile.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/harness-cracore.sh
/usr/bin/python3 -B - "${CRACORE[@]}" <<'PY'
from tempfile import TemporaryDirectory
from pathlib import Path
import os, subprocess, sys
with TemporaryDirectory(dir="build",prefix="pi-classic-settings-") as folder:
    tmp = Path(folder).resolve()
    src = Path('Sources/Cra/UI/Settings')
    member = (src / 'MemberCardView.swift').read_text()
    card = tmp / 'Card.swift'
    card.write_text("import AppKit\nimport SwiftUI\n"+member[member.index('struct MemberCardFace: View'):member.index('/// '+chr(96)+'cra://debug?memberCardHover=')])
    sources = [src / 'PiClassicSettings.swift',src / 'SettingsKit.swift',card,'Tests/PiClassicSettingsTests.swift']
    subprocess.run(["xcrun","swiftc","-swift-version","5","-parse-as-library",*sys.argv[1:],*sources,"-o",tmp/"run"],check=True)
    env = dict(os.environ, HOME=str(tmp), CFFIXED_USER_HOME=str(tmp), CRA_DATA_DIR=str(tmp), PI_DATA_DIR=str(tmp))
    dest = Path('build/pi-classic-previews').resolve()
    dest.mkdir(exist_ok=True)
    subprocess.run([tmp/"run",dest],check=True,env=env)
PY
