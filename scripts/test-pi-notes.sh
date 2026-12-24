#!/bin/bash
# Offscreen synthetic notes only. Link neither the app nor Chromium.
set -euo pipefail
cd "$(dirname "$0")/.."
/usr/bin/python3 -B - <<'PY'
from pathlib import Path
from tempfile import TemporaryDirectory
import os, subprocess
source = Path("Sources/Cra/UI/Notes")
with TemporaryDirectory(prefix="pi-notes-tests-") as directory:
    tmp = Path(directory)
    (tmp / "module.modulemap").write_text('module CraEngine { header "' +
        str(Path("Sources/CraEngine/include/CraEngine.h").resolve()) + '" export * }\n')
    compiler = ["xcrun", "swiftc", "-swift-version", "5", "-parse-as-library"]
    subprocess.run(compiler + ["-typecheck", "-I", directory, "Tests/PiNotesBridgeTypes.swift",
                               *sorted(source.glob("*.swift"))], check=True)
    print("PASS  Browser bridge typecheck using the CraEngine header and narrow window/store types", flush=True)
    # Exercise the actual policy declarations without starting a sync service.
    sync_file = Path("Sources/Cra/Services/SettingsSyncService.swift").read_text()
    sync_policy = sync_file[sync_file.index("private enum PiNoteSyncFilter {"):]
    removal = Path("Packages/CraCore/Sources/CraCore/SyncAutoArchive.swift").read_text()
    removal = removal[removal.index("    func removing(_ ids:"):removal.index("    /// When each tab was last")]
    policy = tmp / "privacy.swift"
    policy.write_text(Path("Tests/PiNotesPrivacyTests.swift").read_text() + "\n" + sync_policy +
                      "\nextension SidebarDocument {\n" + removal + "\n}\n")
    subprocess.run(compiler + [policy, "-o", tmp / "privacy-tests"], check=True)
    subprocess.run([tmp / "privacy-tests"], check=True)
    binary = tmp / "notes-tests"
    subprocess.run(compiler + ["Tests/PiNotesTests.swift", *sorted(
        path for path in source.glob("*.swift") if path.name != "PiNotes.swift"), "-o", binary], check=True)
    env = dict(os.environ, HOME=directory, CFFIXED_USER_HOME=directory, CRA_DATA_DIR=directory, PI_DATA_DIR=directory)
    subprocess.run([binary, directory], check=True, env=env)
PY
