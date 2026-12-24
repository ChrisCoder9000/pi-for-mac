#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/harness-cracore.sh
/usr/bin/python3 -B - "${CRACORE[@]}" <<'PY'
from tempfile import TemporaryDirectory
from pathlib import Path
import os, subprocess, sys
with TemporaryDirectory(prefix="pi-sharing-") as folder:
    tmp = Path(folder)
    controller = Path('Sources/Cra/UI/Windows/MainWindowController+PageWindows.swift').read_text()
    start = controller.index('    func shareTabInstead(')
    switch = controller[start:controller.index('\n    }',start)+6]
    start = controller.index('    func browserManagerTabSharingChanged()')
    status = controller[start:controller.index('    func browserManagerDevToolsChanged()',start)]
    harness = tmp/'Sharing.swift'
    harness.write_text(Path('Tests/PiTabSharingTests.swift').read_text() + '\nextension Window {\n'+switch+'\n'+status+'\n}\n')
    subprocess.run(["xcrun","swiftc","-swift-version","5","-parse-as-library",*sys.argv[1:],
        "Sources/Cra/UI/Sidebar/PiTabSharing.swift",harness,"-o",tmp/"run"],check=True)
    env = dict(os.environ, HOME=folder, CFFIXED_USER_HOME=folder, CRA_DATA_DIR=folder, PI_DATA_DIR=folder)
    subprocess.run([tmp/"run"],check=True,env=env)
PY
