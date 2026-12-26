"""Stop only a child Pi process launched with temporary, synthetic profiles."""

import argparse
import http.server
import json
import os
import plistlib
import re
import shutil
import signal
import subprocess
import tempfile
import threading
import time
from pathlib import Path

root = Path(__file__).resolve().parents[3]
app = Path(os.environ.get("CRA_APP", root / "build/Pi.app")).resolve()
data = plistlib.loads((app / "Contents/Info.plist").read_bytes())
if data["CFBundleIdentifier"] != "local.pi.desktop" or data["CFBundleExecutable"] != "Pi":
    raise ValueError("Expected the local test build of Pi")
if (
    b"Signature=adhoc"
    not in subprocess.run(["codesign", "-dv", app], capture_output=True, check=True).stderr
):
    raise ValueError("Use an ad hoc local build with disposable storage")
exe = app / "Contents/MacOS/Pi"
seed = root / "Tests/Fixtures/TwoProfiles"


class Page(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = b'<!doctype html><meta charset=utf-8><title>Fixture</title><div style="height:6000px">Window recovery</div>'
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def check_overlay(base, child, url, send, expect):
    """Use a separate AppKit process to put a full-screen window over Pi."""
    host = base / "test-host"
    subprocess.run(
        ["xcrun", "swiftc", Path(__file__).with_name("FullScreenHost.swift"), "-o", host],
        check=True,
    )
    send("open?url=" + url + "?n=main")
    expect(r"loaded 127\.0\.0\.1 \(HTTP 200\)")
    home = str(base / "home")
    helper = subprocess.Popen(
        [host, str(child.pid)], cwd=base, env=dict(os.environ, HOME=home, CFFIXED_USER_HOME=home)
    )
    try:
        until = time.monotonic() + 16
        while not (base / "ready").exists():
            if helper.poll() is not None or time.monotonic() > until:
                raise RuntimeError("Test host did not enter full screen")
            time.sleep(0.1)
        send("debug?externalURL=" + url + "?n=little")
        time.sleep(2)
        send("debug?littleActivation=overlay")
        send("debug?littleNav=overlay")
        expect(r"little activation overlay: nonactivating=1 prevents=1 space=fullScreen")
        expect("little nav overlay: .*url=" + re.escape(url + "?n=little"))
        (base / "check").touch()
        assert helper.wait(timeout=10) == 0, "WindowServer did not show the panel over the host"
    finally:
        if helper.poll() is None:
            helper.terminate()
            helper.wait(timeout=5)
    send("debug?quit=1")
    assert child.wait(timeout=15) == 0
    print("PASS routed link in a Little Window above an independent full-screen app")


def environment(base, store, display_required):
    home = base / "home"
    (home / "Library/Logs/DiagnosticReports").mkdir(parents=True)
    (home / "Downloads").mkdir()
    env = {k: v for k, v in os.environ.items() if not k.startswith(("CRA_", "PI_"))}
    env.update(
        HOME=str(home),
        CFFIXED_USER_HOME=str(home),
        CRA_TEST_BACKGROUND="1",
        CRA_WEBKIT_HOSTS="localhost",
        CRA_TEST_DOWNLOADS_DIR=str(home / "Downloads"),
        CRA_SYNC_ICLOUD_DIR=str(base / "cloud"),
        CRA_ARC_DIR=str(base / "absent-arc"),
        CRA_DIA_DIR=str(base / "absent-dia"),
        CRA_DATA_DIR=str(store),
        PI_DATA_DIR=str(store),
        CRA_STANDARD_POPUP_LISTS="",
        CRA_TEST_PASTEBOARD="local.pi.synthetic.recovery." + str(os.getpid()) + "." + base.name,
    )
    if display_required:
        display = os.environ.get("CRA_TEST_SCREEN")
        if display != "Cra Test Display":
            raise RuntimeError("Run the foreground check via scripts/virtual-display.sh")
        subprocess.run(
            [
                "xcrun",
                "swift",
                "-e",
                'import AppKit; guard NSScreen.screens.contains(where: { $0.localizedName == "Cra Test Display" }) else { exit(2) }',
            ],
            check=True,
        )
        env.update(CRA_TEST_SCREEN=display, CRA_TEST_LITTLE_SCREEN=display)

    return env


def run(base, url, restore, overlay=False):
    store = base / "profile"
    shutil.copytree(seed, store)
    values = {
        "hasSeenImportPrompt": True,
        "toolbarDefaultMigrated": True,
        "showToolbar": False,
        "restoreWindows": restore,
        "autoArchiveEnabled": False,
        "searchSuggestions": False,
    }
    if overlay:
        values.update(defaultLinkDestination={"littleWindow": {}})
    (store / "settings.json").write_text(json.dumps(values))
    env = environment(base, store, overlay)

    def send(command):
        with commands.open("a") as f:
            print("cra://" + command, file=f)
        time.sleep(0.35)

    def expect(pattern, seconds=12):
        end = time.monotonic() + seconds
        while time.monotonic() < end and child.poll() is None:
            # A previous launch's retained log cannot satisfy a new assertion.
            lines = log.read_text(errors="replace")
            match = re.search(pattern, lines, re.MULTILINE)
            if match:
                return match
            time.sleep(0.1)
        raise AssertionError(f"Launch {stage} missing {pattern}")

    def state():
        side = json.loads((store / "sidebar.json").read_text())
        windows = json.loads((store / "windows.json").read_text())["windows"]
        expected = json.loads((seed / "sidebar.json").read_text())
        assert {s["id"]: s.get("profileID") for s in side["spaces"]} == {
            s["id"]: s.get("profileID") for s in expected["spaces"]
        }
        result = []
        for window in windows:
            space = window["focusedSpaceID"]
            # Swift Codable encodes a UUID-keyed dictionary as alternating values.
            pairs = window["selectedTabPerSpace"]
            selected = dict(zip(pairs[::2], pairs[1::2]))
            result.append((space, window.get("sidebarVisible", True), selected[space]))
        return result

    for stage in range(3):
        commands, log = base / f"commands-{stage}", base / f"launch-{stage}.log"
        commands.touch()
        env.update(CRA_COMMAND_FILE=str(commands), CRA_HITCH_LOG=str(base / f"hitch-{stage}.log"))
        with log.open("wb") as output:
            child = subprocess.Popen(
                [exe], cwd=base, env=env, stdout=output, stderr=subprocess.STDOUT
            )
        try:
            expect(f"pid {child.pid} reads commands from CRA_COMMAND_FILE")
            time.sleep(2)
            if overlay:
                return check_overlay(base, child, url, send, expect)
            if stage == 0:
                send("open?url=" + url + "?n=one")
                expect(r"loaded 127\.0\.0\.1 \(HTTP 200\)")
                send("action/newWindow")
                time.sleep(1.7)
                send("action/nextSpace")
                time.sleep(1)
                send("open?url=" + url + "?n=work")
                time.sleep(2)
                send("action/toggleSidebar")
                time.sleep(0.8)
                send(
                    "debug?cdp=Runtime.evaluate&params="
                    + json.dumps(
                        {"expression": f"location.href='{url}?n=two'", "userGesture": True},
                        separators=(",", ":"),
                    )
                )
            time.sleep(3)
            targets = [("Work", "two")]
            if stage == 0 or restore:
                targets.append(("Home", "one"))
            send(f"debug?browserWindows=session{stage}")
            expect(f"browser windows session{stage}: count={len(targets)}$")
            for space, key in targets:
                prefix = f"browser windows session{stage}: kind=normal space={space} "
                expect(prefix + ".*open=" + re.escape(url + "?n=" + key) + " page=1")
            send("debug?checkStore=1")
            expect("store checked")
            send("debug?back=work")
            expect(r"back work: selected=\S+n=two back=1 today=1")
            if stage == 0:
                original = state()
                assert len(original) == 2
                assert {x[1] for x in original} == {True, False}
                assert len({x[2] for x in original}) == 2
                assert original[0][1] is False  # Last active was Work.
                send("action/newIncognitoWindow")
                time.sleep(2)
                send("commandbar?query=" + url + "?n=private")
                send("debug?key=%0D,36,0")
                time.sleep(2)
                send("debug?browserWindows=private")
                expect(r"browser windows private: count=3$")
                expect(
                    "browser windows private: kind=incognito .*open="
                    + re.escape(url + "?n=private")
                )
                assert state() == original
                assert "?n=private" not in (store / "sidebar.json").read_text()
                # Only this child handle is stopped. Skip all quit-time flushes.
                child.kill()
                assert child.wait(timeout=8) == -signal.SIGKILL
            else:
                assert state() == (original if restore else original[:1])
                assert "?n=private" not in (store / "sidebar.json").read_text()
                if stage == 2:
                    send("action/goBack")
                    time.sleep(1.5)
                    send("debug?back=prior")
                    expect(r"back prior: selected=\S+n=work back=0 today=1")
                send("debug?quit=1")
                assert child.wait(timeout=15) == 0
            print(
                f"PASS restore={restore} launch={stage + 1} ordinary={len(targets)} "
                "Work history, sidebar states and private exclusion",
                flush=True,
            )
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()
        time.sleep(1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--overlay", action="store_true")
    args = parser.parse_args()
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Page) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            for restore in [True] if args.overlay else [True, False]:
                # Chromium profile sockets require a short path.
                with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi16-session.") as temp:
                    path = Path(temp)
                    try:
                        run(
                            path,
                            f"http://127.0.0.1:{server.server_port}/page",
                            restore,
                            args.overlay,
                        )
                    except Exception:
                        for file in sorted(path.glob("launch-*.log")):
                            for line in file.read_text(errors="replace").splitlines():
                                if re.search(
                                    r"browser windows (session|private)|back work|back prior|little (activation|nav)|fault:",
                                    line,
                                ):
                                    print(line[-350:])
                        raise
        finally:
            server.shutdown()
