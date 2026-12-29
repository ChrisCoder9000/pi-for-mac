#!/usr/bin/env python3
"""B10. Exercise Pi's direct controls on two real, same-ID Chromium downloads."""

import argparse
from contextlib import closing
from hashlib import sha256
from http.client import HTTPConnection
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import runpy
import sqlite3
import subprocess
import tempfile
import threading
import time


HERE = Path(__file__).resolve().parent
SIDEBAR = HERE.parents[1] / "Fixtures/TwoProfiles/sidebar.json"
BLOCK = 65536
PROGRESS = "65.5/262.1 KB"
CASES = ("both", "cancel", "cancel-reverse", "shared-folder", "interrupted")
EXISTING = b"previously saved report"


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path in ("/A", "/B"):
            body = f'<!doctype html><a href="/file{self.path}">report.bin</a>'.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path not in ("/file/A", "/file/B"):
            self.send_error(404)
            return
        code = self.path[-1]
        self.server.requests.append(code)
        self.send_response(200)
        self.send_header("Content-Disposition", 'attachment; filename="report.bin"')
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(BLOCK * 4))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        block = code.encode() * BLOCK
        try:
            self.wfile.write(block)
            self.wfile.flush()
            if self.server.gates[code].wait(120):
                if self.server.interrupted and code == "B":
                    # The declared body is four blocks. End the response at
                    # one block while the first profile is still downloading.
                    self.close_connection = True
                    return
                self.wfile.write(block * 3)
            else:
                self.server.errors.append("timeout " + code)
        except (BrokenPipeError, ConnectionResetError):
            if code != "B" or not self.server.cancel:
                self.server.errors.append("disconnected " + code)


def fixture_only(server):
    responses = {}
    for code in "AB":
        conn = HTTPConnection("127.0.0.1", server.server_port, timeout=3)
        conn.request("GET", "/" + code)
        assert f'href="/file/{code}"'.encode() in conn.getresponse().read()
        conn.request("GET", "/file/" + code)
        response = conn.getresponse()
        assert response.status == 200 and response.length == BLOCK * 4
        assert response.getheader("Content-Disposition") == 'attachment; filename="report.bin"'
        assert response.read(BLOCK) == code.encode() * BLOCK
        responses[code] = (conn, response)
    for code in "BA":
        server.gates[code].set()
        conn, response = responses[code]
        assert response.read() == code.encode() * (3 * BLOCK)
        conn.close()


def seed(base, reverse, shared=False):
    store = base / "profile"
    store.mkdir()
    sidebar = SIDEBAR.read_bytes()
    (store / "sidebar.json").write_bytes(sidebar)
    spaces = json.loads(sidebar)["spaces"]
    assert len(spaces) == 2 and not spaces[0].get("profileID") and spaces[1]["profileID"]
    assignments = {}
    locations = {}
    for code, space in zip("AB", spaces[::-1] if reverse else spaces):
        key = space.get("profileID", "Default")
        owner = "Default" if key == "Default" else "Profile " + key
        folder = base / "files" / ("shared" if shared else owner)
        folder.mkdir(parents=True, exist_ok=shared)
        if shared and code == "A":
            (folder / "report.bin").write_bytes(EXISTING)
        locations[key] = {"folder": str(folder), "askWhereToSave": False}
        # A is already in progress when B starts. Both must avoid the
        # existing file and B must also avoid A's reserved destination.
        name = f"report ({1 if code == 'A' else 2}).bin" if shared else "report.bin"
        assignments[code] = (space["id"], owner, folder / name)
    settings = dict(hasSeenImportPrompt=True, toolbarDefaultMigrated=True, showToolbar=False,
                    autoArchiveEnabled=False, searchSuggestions=False, downloadLocations=locations)
    (store / "settings.json").write_text(json.dumps(settings))
    return store, assignments


def check_disk(base, store, assignments, origin, cancel, interrupted):
    # Read the profile-local IDs directly. A fresh profile alone does not prove a collision.
    ids, guids, expected = [], set(), {}
    for code, (_, owner, path) in assignments.items():
        history = store / "Chromium" / owner / "History"
        assert history.is_file() and store in history.resolve().parents, owner
        with closing(sqlite3.connect(history.as_uri() + "?mode=ro", uri=True)) as db:
            rows = db.execute("""
                SELECT d.id, d.guid, d.state, u.url FROM downloads d
                JOIN downloads_url_chains u ON d.id = u.id WHERE u.chain_index = 0
            """).fetchall()
        if interrupted and code == "B":
            # DownloadHistory::NeedToUpdateDownloadHistory stores an interrupted
            # transfer in Chromium's in-progress DB, not its terminal History.
            assert not rows, (owner, rows)
            assert not path.exists(), "a truncated file was published"
            continue
        assert len(rows) == 1, (owner, rows)
        raw, guid, state, url = rows[0]
        cancelled = cancel and code == "B"
        assert raw > 0 and guid and url == origin + "/file/" + code, (owner, rows)
        assert state == (2 if cancelled else 1), (owner, rows)
        ids.append(raw)
        guids.add(guid)
        if not cancelled:
            data = path.read_bytes()
            assert data == code.encode() * BLOCK * 4, (owner, code)
            print(f"{code} {owner} sha256={sha256(data).hexdigest()}")
            expected[str(path)] = owner
    if not interrupted:
        assert ids[0] == ids[1] and len(guids) == 2, f"Expected two distinct items with the same raw ID, got {ids}"
    actual = {str(p) for p in (base / "files").rglob("*") if p.is_file()}
    expected_files = set(expected)
    if interrupted:
        partial = assignments["B"][2].with_suffix(".bin.crdownload")
        if partial.exists():
            assert partial.read_bytes() == b"B" * BLOCK
            expected_files.add(str(partial))
    if assignments["A"][2].parent == assignments["B"][2].parent:
        original = base / "files/shared/report.bin"
        assert original.read_bytes() == EXISTING
        expected_files.add(str(original))
    assert actual == expected_files, actual
    assert not list((base / "home/Downloads").iterdir()), "unexpected default download"
    saved = json.loads((store / "downloads.json").read_text())
    assert len(saved) == len(expected) and {i["path"]: i["profile"] for i in saved} == expected, saved
    return ids[0]


def browser(base, server, session, case):
    store, assignments = seed(base, case == "cancel-reverse", case == "shared-folder")
    origin = f"http://127.0.0.1:{server.server_port}"
    commands, log = base / "commands", base / "session.log"
    commands.touch()
    env = session["environment"](base, store, False)
    env.update(CRA_COMMAND_FILE=str(commands), TMPDIR=str(base) + "/")
    args = [session["exe"], "--disable-background-networking", "--no-proxy-server",
            "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1"]
    with log.open("wb") as stream:
        child = subprocess.Popen(args, cwd=base, env=env, stdout=stream, stderr=subprocess.STDOUT)

    def send(command):
        start = log.stat().st_size
        with commands.open("a") as out:
            print("cra://" + command, file=out)
        return start

    def expect(pattern, start=0, seconds=25):
        deadline = time.monotonic() + seconds
        while child.poll() is None and time.monotonic() < deadline:
            match = re.search(pattern, log.read_bytes()[start:].decode(errors="replace"), re.MULTILINE)
            if match:
                return match
            time.sleep(.08)
        raise AssertionError(f"Missing {pattern}, process status {child.poll()}")

    def snapshot(label, expected, finished=0):
        active = PROGRESS in expected
        flags = "running=true progress=0.250" if active else "running=false progress=none"
        deadline = time.monotonic() + 16
        while time.monotonic() < deadline:
            pos = send("debug?downloadState=" + label + "&hosts=1")
            match = expect(r"download state " + label + r": (.*?) rows=(.*?) bin=.* finished=(\d+) hosts=(.*)$", pos)
            rows = json.loads(match[2])
            if (match[1] == flags and int(match[3]) == finished and len(rows) == len(expected)
                    and all(row.startswith(prefix) for row, prefix in zip(rows, expected))
                    and json.loads(match[4]) == ["127.0.0.1"] * len(expected)):
                print(label, rows, flush=True)
                return
            time.sleep(.25)
        raise AssertionError(f"Expected {expected} at {label}, got {match[0]}")

    def control(action):
        reply = expect(r"download control: (.*)$", send("debug?download=" + action))
        assert reply[1] == action, reply[0]

    try:
        expect(f"pid {child.pid} reads commands from CRA_COMMAND_FILE")
        for code, (space, _, _) in assignments.items():
            pos = send(f"open?url={origin}/{code}&space={space}")
            expect(r"loaded 127\.0\.0\.1 \(HTTP 200\)", pos)
            params = json.dumps(dict(expression="document.querySelector('a').click();location.pathname",
                                     userGesture=True), separators=(",", ":"))
            pos = send("debug?cdp=Runtime.evaluate&params=" + params)
            expect(f'"value":"/{code}"', pos)
            snapshot("first" if code == "A" else "both", [PROGRESS] * (1 if code == "A" else 2))

        control("pause")
        snapshot("paused", [PROGRESS, "Paused"])
        control("resume")
        snapshot("resumed", [PROGRESS, PROGRESS])
        if server.cancel:
            control("cancel")
            snapshot("cancelled", [PROGRESS, "Cancelled"])
        server.gates["B"].set()
        if server.interrupted:
            snapshot("interrupted", [PROGRESS, "Failed to Download"])
        elif not server.cancel:
            snapshot("onlyA", [PROGRESS], 1)
        server.gates["A"].set()
        remaining = ["Failed to Download"] if server.interrupted else ["Cancelled"] if server.cancel else []
        snapshot("done", remaining, 1 if remaining else 2)
        send("debug?quit=1")
        assert child.wait(timeout=25) == 0
        assert "fault:" not in log.read_text(errors="replace")
        return check_disk(base, store, assignments, origin, server.cancel, server.interrupted)
    except Exception:
        # The temporary storage is removed even on failure. Retain the relevant
        # progress and control messages in the caller's test log.
        lines = log.read_text(errors="replace").splitlines()
        for line in [s for s in lines if re.search(r"download (state|control)|Download \d|fault:", s)][-8:]:
            print(line, flush=True)
        raise
    finally:
        if child.poll() is None:
            child.kill()
            child.wait()


def main():
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--fixture-only", action="store_true")
    mode.add_argument("--case", choices=CASES)
    args = parser.parse_args()
    if not args.fixture_only:
        session = runpy.run_path(str(HERE.parent / "pi16-windows/session.py"))
        assert session["app"].name == "Pi.app" and "Applications" not in session["app"].parts
    cases = [args.case] if args.case else CASES
    for case in (["fixture"] if args.fixture_only else cases):
        cancel = case in ("cancel", "cancel-reverse")
        with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
            server.requests, server.errors, server.cancel = [], [], cancel
            server.interrupted = case == "interrupted"
            server.gates = {k: threading.Event() for k in "AB"}
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi-b10.") as tmp:
                    base = Path(tmp).resolve()
                    if args.fixture_only:
                        seed(base, False)
                        fixture_only(server)
                    else:
                        raw = browser(base, server, session, case)
                # The pinned DownloadItemImpl retries an interrupted GET
                # kMaxAutoResumeAttempts (5) times. Never retry profile A.
                expected = ["A", "B"] + (["B"] * 5 if server.interrupted else [])
                assert server.requests == expected and not server.errors, (server.requests, server.errors)
            finally:
                for gate in server.gates.values():
                    gate.set()
                server.shutdown()
                thread.join()
        if args.fixture_only:
            print("PASS loopback fixture only, no browser launched")
        elif case == "interrupted":
            print("PASS B10 interrupted, failure shown, truncated file withheld, other transfer saved")
        else:
            print(f"PASS B10 {case}, colliding Chromium ID {raw}, files and owners verified")


if __name__ == "__main__":
    main()
