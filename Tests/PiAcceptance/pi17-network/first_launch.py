"""Measure engine URL requests before navigation in Pi with a fresh test profile.

The first run uses an empty data directory. No raw NetLog, paths, query strings
or headers leave the temporary directory. A local positive control proves that
the engine is logging requests. This does not observe non-Chromium URLSession.
"""
import argparse
import http.server
from collections import Counter
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time
from urllib.parse import urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "pi16-windows"))
import session


def endpoint_family(url):
    """Keep unknown paths, session tokens and query values out of the report."""
    for host, prefix, family in (
        ("accounts.google.com", "/ListAccounts", "account list"),
        ("accounts.google.com", "/CheckConnection", "account connectivity"),
        ("doh.opendns.com", "/dns-query", "DNS over HTTPS"),
        ("update.googleapis.com", "/service/update2", "update service"),
        ("www.google.com", "/async/folae", "Google async request"),
        ("translate.googleapis.com", "/translate_a/l", "translation languages"),
        ("www.google.com", "/generate_204", "connectivity check"),
        ("www.google.com", "/complete/search", "search suggestions"),
        ("www.google.com", "/async/ddljson", "search artwork"),
    ):
        if url.hostname == host and (url.path == prefix or url.path.startswith(prefix + "/")):
            return family
    return "unclassified"


def run(base, port, *, returning=False, warm=False, idle_seconds=10, after_seconds=4):
    profile = base / "profile"
    profile.mkdir()
    if returning:
        (profile / "settings.json").write_text(json.dumps({"hasSeenImportPrompt": True}))
    (base / "tmp").mkdir()
    commands = base / "commands"
    commands.touch()
    trace, log = base / "net.json", base / "app.log"
    env = session.environment(base, profile, False)
    env.update(CRA_COMMAND_FILE=str(commands), TMPDIR=str(base / "tmp") + "/")
    resolver = "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1"
    state = profile / "Chromium/Local State"
    if warm:
        # Launch the same profile once, let Chromium finish initializing without
        # creating a tab, and wait for an orderly shutdown before measuring.
        with log.open("wb") as stream:
            seed = subprocess.Popen([str(session.exe), resolver], env=env, cwd=base,
                                    stdout=stream, stderr=subprocess.STDOUT)
        try:
            for expected, line in ((f"pid {seed.pid} reads commands", "cra://debug?checkStore=1"),
                                   ("secure dns: automatic", "cra://debug?quit=1")):
                deadline = time.monotonic() + 25
                while expected not in log.read_text(errors="replace"):
                    if seed.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError(f"Warm-up failed waiting for {expected}")
                    time.sleep(.1)
                with commands.open("a") as out:
                    print(line, file=out)
            assert seed.wait(timeout=25) == 0 and state.is_file(), "No persisted Chromium profile"
        finally:
            if seed.poll() is None:
                seed.kill()
                seed.wait()
        commands.write_bytes(b"")
    initial = state.stat() if warm else None
    with log.open("wb") as stream:
        child = subprocess.Popen(
            [str(session.exe), "--log-net-log=" + str(trace), resolver],
            env=env, cwd=base, stdout=stream, stderr=subprocess.STDOUT,
        )

    def command(value):
        with commands.open("a") as out:
            print("cra://" + value, file=out)

    try:
        until = time.monotonic() + 22
        while f"pid {child.pid} reads commands" not in log.read_text(errors="replace"):
            if child.poll() is not None or time.monotonic() > until:
                raise RuntimeError("The isolated browser did not enter the test session")
            time.sleep(.2)
        # A first-run preview is native. Do not equate an absent log with a
        # pass. Prove the browser can start and record the control below.
        screen = "empty window" if returning else "welcome"
        assert f"Pi {screen} ready before Chromium" in log.read_text(errors="replace"), f"No native {screen}"
        for _ in range(5 * idle_seconds):
            time.sleep(.2)
            assert child.poll() is None, "Pi exited while idle"
            assert not trace.exists(), "Chromium started before the first action"
            assert (state.stat() if state.exists() else None) == initial, "Engine touched Local State before first action"
        print(f"PASS native {screen} idle for {idle_seconds} seconds without engine NetLog or changes to Local State")
        command(f"open?url=http://127.0.0.1:{port}/pi-network-control")
        deadline = time.monotonic() + 15
        while "loaded 127.0.0.1 (HTTP 200)" not in log.read_text(errors="replace"):
            if child.poll() is not None or time.monotonic() >= deadline:
                raise RuntimeError("Loopback control did not load")
            time.sleep(.1)
        assert trace.is_file(), "No engine NetLog"
        time.sleep(after_seconds)
    finally:
        if child.poll() is None:
            command("debug?quit=1")
            try:
                child.wait(timeout=25)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
    assert child.returncode == 0, "Pi did not exit cleanly"
    assert "secure dns: automatic, no provider (system resolver)" in log.read_text(errors="replace"), \
        "Engine did not retain the default automatic Secure DNS setting"
    print("PASS automatic Secure DNS on browser handoff")
    data = json.loads(trace.read_text())
    events = data["events"]
    kinds = data["constants"]["logEventTypes"]
    requests = kinds["URL_REQUEST_START_JOB"]
    end = data["constants"]["logEventPhase"]["PHASE_END"]
    errors = {number: name for name, number in data["constants"]["netError"].items()}
    starts = {}
    families = {}
    outcomes = {}
    later = Counter()
    control = None
    for event in events:
        if event["type"] != requests:
            continue
        key = event["source"]["id"]
        params = event.get("params", {})
        if event["phase"] == end:
            outcomes[key] = errors.get(params.get("net_error"), "no recorded error")
            continue
        url = urlsplit(params.get("url", ""))
        if url.hostname == "127.0.0.1" and url.port == port and url.path == "/pi-network-control":
            control = key
            continue
        if control is None and url.scheme in ("http", "https", "ws", "wss"):
            starts[key] = url.hostname
            families[key] = endpoint_family(url)
        elif control is not None and url.scheme in ("http", "https", "ws", "wss") and url.hostname != "127.0.0.1":
            later[(url.hostname, endpoint_family(url))] += 1
    print(f"Chromium trace, {len(events)} events, {len(starts)} HTTP(S) or WebSocket jobs before navigation")
    assert control is not None, "No loopback control in engine log"
    assert "loaded 127.0.0.1 (HTTP 200)" in log.read_text(errors="replace"), "Loopback control did not load"
    print("PASS traced control and loaded the local page")
    for (host, family), count in sorted(later.items()):
        print(f"After navigation {host}, {family}, {count} job(s)")
    for host in sorted(set(starts.values())):
        attempts = Counter((families[key], outcomes.get(key, "pending"))
                           for key, name in starts.items() if host == name)
        for (family, result), count in sorted(attempts.items()):
            print(f"Startup destination {host}, {family}, {count} job(s), status {result}")
    if starts:
        raise SystemExit("FAIL engine attempted automatic requests before user navigation")
    print("PASS no engine HTTP(S) or WebSocket jobs observed before navigation")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--returning", action="store_true", help="skip onboarding using a pre-existing settings file")
    parser.add_argument("--warm", action="store_true", help="repeat with a persisted, empty Chromium profile")
    parser.add_argument("--idle-seconds", type=int, default=10)
    parser.add_argument("--after-seconds", type=int, default=4)
    args = parser.parse_args()
    if args.idle_seconds < 10 or args.after_seconds < 4:
        parser.error("observe at least 10 seconds before navigation and 4 seconds after")
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi-engine-launch.") as folder:
        with http.server.ThreadingHTTPServer(("127.0.0.1", 0), session.Page) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                run(Path(folder), server.server_port, returning=args.returning or args.warm, warm=args.warm,
                    idle_seconds=args.idle_seconds, after_seconds=args.after_seconds)
            finally:
                server.shutdown()
