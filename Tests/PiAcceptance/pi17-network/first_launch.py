"""Measure engine URL requests before navigation in Pi with a fresh test profile.

The first run uses an empty data directory. No raw NetLog, paths, query strings
or headers leave the temporary directory. A local positive control proves that
the engine is logging requests. This does not observe non-Chromium URLSession.
"""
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
        ("www.google.com", "/generate_204", "connectivity check"),
        ("www.google.com", "/complete/search", "search suggestions"),
        ("www.google.com", "/async/ddljson", "search artwork"),
    ):
        if url.hostname == host and (url.path == prefix or url.path.startswith(prefix + "/")):
            return family
    return "unclassified"


def run(base, port):
    profile = base / "profile"
    profile.mkdir()
    (base / "tmp").mkdir()
    commands = base / "commands"
    commands.touch()
    trace, log = base / "net.json", base / "app.log"
    env = session.environment(base, profile, False)
    env.update(CRA_COMMAND_FILE=str(commands), TMPDIR=str(base / "tmp") + "/")
    with log.open("wb") as stream:
        child = subprocess.Popen(
            [str(session.exe), "--log-net-log=" + str(trace),
             "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1"],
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
        time.sleep(10)
        assert trace.is_file(), "No engine NetLog"
        command(f"open?url=http://127.0.0.1:{port}/pi-network-control")
        time.sleep(4)
    finally:
        if child.poll() is None:
            command("debug?quit=1")
            try:
                child.wait(timeout=25)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
    assert child.returncode == 0, "Pi did not exit cleanly"
    data = json.loads(trace.read_text())
    events = data["events"]
    kinds = data["constants"]["logEventTypes"]
    requests = kinds["URL_REQUEST_START_JOB"]
    end = data["constants"]["logEventPhase"]["PHASE_END"]
    errors = {number: name for name, number in data["constants"]["netError"].items()}
    starts = {}
    families = {}
    outcomes = {}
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
    print(f"Chromium trace, {len(events)} events, {len(starts)} HTTP(S) or WebSocket jobs before navigation")
    assert control is not None, "No loopback control in engine log"
    assert "loaded 127.0.0.1 (HTTP 200)" in log.read_text(errors="replace"), "Loopback control did not load"
    print("PASS traced control and loaded the local page")
    for host in sorted(set(starts.values())):
        attempts = Counter((families[key], outcomes.get(key, "pending"))
                           for key, name in starts.items() if host == name)
        for (family, result), count in sorted(attempts.items()):
            print(f"Startup destination {host}, {family}, {count} job(s), status {result}")
    if starts:
        raise SystemExit("FAIL engine attempted automatic requests before user navigation")
    print("PASS no engine HTTP(S) or WebSocket jobs observed before navigation")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi-engine-launch.") as folder:
        with http.server.ThreadingHTTPServer(("127.0.0.1", 0), session.Page) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                run(Path(folder), server.server_port)
            finally:
                server.shutdown()
