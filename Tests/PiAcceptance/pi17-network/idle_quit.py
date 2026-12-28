"""Duplicate starts, crash release and native quit with a disposable Pi profile."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "pi16-windows"))
import session

def verify(base):
    profile = base / "profile"
    profile.mkdir()
    (profile / "settings.json").write_text('{"hasSeenImportPrompt":true}')
    env = session.environment(base, profile, False)
    command = base / "commands"
    env["CRA_COMMAND_FILE"] = str(command)
    trace = base / "trace.json"
    args = [str(session.exe), "--log-net-log=" + str(trace), "--host-resolver-rules=MAP * ~NOTFOUND"]
    for phase in ("interrupted", "normal", "reopened"):
        log = base / phase
        with log.open("wb") as stream:
            child = subprocess.Popen(args, env=env, cwd=base, stdout=stream, stderr=subprocess.STDOUT)
        try:
            end = time.monotonic() + 22
            while f"pid {child.pid} reads commands" not in log.read_text(errors="replace"):
                if child.poll() is not None or time.monotonic() >= end:
                    raise RuntimeError(f"No command channel on {phase} launch")
                time.sleep(.1)
            assert "Pi empty window ready before Chromium" in log.read_text(errors="replace")
            if phase == "interrupted":
                duplicate = subprocess.run(args, cwd=base, env=env, timeout=15, capture_output=True)
                assert duplicate.returncode == os.EX_TEMPFAIL
                assert b"already starting with this profile" in duplicate.stderr
                assert child.poll() is None
                child.kill()
                child.wait()
                print("PASS concurrent launch stopped before the profile was opened twice")
            else:
                with command.open("a") as out:
                    print("cra://debug?quit=1", file=out)
                assert child.wait(timeout=12) == 0
                assert "Pi empty window quit before Chromium" in log.read_text(errors="replace")
            assert not trace.exists() and not (profile / "Chromium/Local State").exists()
            print(f"PASS {phase} idle exit, no engine trace or Local State")
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()

if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Assertions required")
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi-idle-quit.") as tmp:
        verify(Path(tmp))
