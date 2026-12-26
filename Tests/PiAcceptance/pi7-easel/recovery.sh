#!/bin/bash
# Real reader, SwiftUI sheets, BoostStore and DownloadHistory.reconnect.
# Only in-memory browser adapters and a synthetic temporary data directory.
set -euo pipefail
cd "$(dirname "$0")/../../.."
source scripts/harness-cracore.sh
/usr/bin/python3 -B - "${CRACORE[@]}" <<'PY'
from tempfile import TemporaryDirectory
from pathlib import Path
import os, subprocess, sys
with TemporaryDirectory(dir="build",prefix="pi-recovery-tests-") as folder:
    tmp = Path(folder).resolve()
    history = Path('Sources/Cra/Services/DownloadHistory.swift').read_text()
    start = history.index('    func reconnect(_ replacement:')
    method = history[start:history.index('    /// A renamed',start)]
    bridge = tmp / 'Connection.swift'
    bridge.write_text("extension DownloadHistory {\n"+method+"}\n")
    sources = [
        "Sources/Cra/UI/Notes/PiNoteStore.swift",
        "Sources/Cra/Services/PiDocumentArchive.swift",
        "Sources/Cra/Services/PiImportCounts.swift", "Sources/Cra/Services/PiDocumentReader.swift",
        "Sources/Cra/Services/BoostStore.swift",
        "Sources/Cra/Services/PiDocumentTransaction.swift", "Tests/Support/PiUnusedSpaces.swift",
        "Sources/Cra/UI/Recovery/PiDocumentRecovery.swift",
        "Sources/Cra/UI/Recovery/PiMediaRecovery.swift",
        "Tests/PiDocumentRecoveryBridge.swift", bridge, "Tests/PiAcceptance/pi7-easel/Recovery.swift"
    ]
    subprocess.run(["xcrun","swiftc","-swift-version","5","-parse-as-library",*sys.argv[1:],*sources,"-o",tmp/"run"],check=True)
    env = dict(os.environ, HOME=str(tmp), CFFIXED_USER_HOME=str(tmp), CRA_DATA_DIR=str(tmp), PI_DATA_DIR=str(tmp))
    subprocess.run([tmp/"run",tmp],check=True,env=env)
PY
