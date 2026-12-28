"""Native Stop and Cancel on one disposable Pi, with a durable Chromium result."""
import json
import itertools
import mmap
import os
from pathlib import Path
import runpy
import shutil
import sqlite3
import subprocess
import sys
import time

if not __debug__ or not os.environ.get("CRA_APP"):
    raise SystemExit("Require an explicit local ad hoc Pi and enabled assertions")
here = Path(__file__).resolve().parent
session = runpy.run_path(str(here.parent / "pi16-windows/session.py"))
fixture = runpy.run_path(str(here.parent / "pi20-history/interrupt.py"))
# Keep the native sheet openable on a fast machine, with small synthetic URLs.
total = 180_000
exe = session["exe"]
assert exe.is_file() and "Applications" not in exe.parts and "System" not in exe.parts
with exe.open("rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as image:
    assert image.find(b"PiHistoryDelivery") >= 0, "Expected an ad hoc build with cancellable history delivery"


def idle():
    for line in subprocess.check_output(["ps", "-A", "-o", "ppid=,comm="], text=True).splitlines():
        ppid, command = line.strip().split(None, 1)
        if command.endswith("/Pi.app/Contents/MacOS/Pi") and (ppid != "1" or command == str(exe)):
            raise SystemExit("Another Pi test process is running")


def source():
    yield from itertools.islice(fixture["batch"](), 2)
    for i in range(total):
        yield (f"https://bulk.example/row/{i}", f"Entry {i}", 13, 7, fixture["STAMP"] - i - 1)
    yield (f'https://{fixture["LATE"]}.example/', "End", 12, 4, fixture["STAMP"] - total - 1)


def persisted(store):
    result = []
    for directory, seed in [("Default", fixture["PREVIOUS"]), ("Profile " + fixture["WORK"], fixture["OTHER"])]:
        path = store / "Chromium" / directory / "History"
        assert path.is_file() and not path.is_symlink() and path.resolve().is_relative_to(store)
        with sqlite3.connect(path.as_uri() + "?mode=ro", uri=True) as db:
            assert db.execute("PRAGMA quick_check").fetchone() == ("ok",)
            existing = db.execute("SELECT url,title,visit_count,typed_count,last_visit_time FROM urls WHERE url=?", (seed[0],))
            assert existing.fetchall() == [seed], "The pre-existing URL changed"
            # Every synthetic visit that made it into Chromium must correspond
            # to the next ordered source record, without duplicates or holes.
            rows = db.execute("""SELECT u.url,u.title,u.visit_count,u.typed_count,u.last_visit_time,v.visit_time
                FROM urls u LEFT JOIN visits v ON v.url=u.id
                WHERE u.url LIKE 'https://%.example/%' AND u.url<>?
                ORDER BY u.last_visit_time DESC""", (seed[0],))
            expected = source()
            next(expected)
            count = 0
            for row in rows:
                original = next(expected)
                assert row == (*original, original[4]), "Skipped, duplicated or changed history"
                count += 1
            result.append(count)
    return result


def test(base):
    assert base.is_relative_to(Path(os.environ["PI_TEST_ROOT"]).resolve()) and base.name.startswith("history-stop.")
    assert os.environ["CRA_TEST_SCREEN"] == "Cra Test Display"
    press = base / "press"
    subprocess.run([press, "0", "preflight", exe], check=True)
    store = base / "profile"
    shutil.copytree(session["seed"], store)
    (store / "settings.json").write_text(json.dumps(dict(hasSeenImportPrompt=True, toolbarDefaultMigrated=True,
        showToolbar=False, autoArchiveEnabled=False, searchSuggestions=False, restoreWindows=False)))
    env = session["environment"](base, store, False)
    env.update(CRA_TEST_SCREEN="Cra Test Display", CRA_TEST_LITTLE_SCREEN="Cra Test Display", TMPDIR=str(base) + "/")
    assert env["PI_DATA_DIR"] == str(store) and env["CRA_TEST_BACKGROUND"] == "1"
    queue = store / "History Import"
    queue.mkdir(mode=0o700)
    fixture["add"](queue, fixture["WORK"], 1, [fixture["OTHER"]])
    fixture["add"](queue, "Default", 2, [fixture["PREVIOUS"]])
    stopped = None
    for phase in ("prime", "stop", "restart"):
        idle()
        if phase == "stop":
            bulk = fixture["add"](queue, "Default", 3, source())
        commands = base / f"{phase}.commands"
        commands.touch()
        log = base / f"{phase}.log"
        env.update(CRA_COMMAND_FILE=str(commands), CRA_HITCH_LOG=str(base / f"{phase}.hitches"))
        with log.open("wb") as stream:
            child = subprocess.Popen([exe, "--disable-background-networking", "--host-resolver-rules=MAP * ~NOTFOUND"],
                                     env=env, cwd=base, stdout=stream, stderr=subprocess.STDOUT)
        def until(predicate, description, seconds=18):
            end = time.monotonic() + seconds
            while child.poll() is None and time.monotonic() < end:
                if predicate():
                    return
                time.sleep(.025)
            raise AssertionError(f"{phase}: {description}, status={child.poll()}")

        def send(command):
            start = log.stat().st_size
            with commands.open("a") as out:
                print("cra://" + command, file=out)
            return start

        def wait(text, start=0):
            until(lambda: text in log.read_bytes()[start:].decode(errors="replace"), text)

        def search(word):
            start = send("debug?chromiumHistory=" + word)
            prefix = "chromium history " + word + ": "
            wait(prefix, start)
            return log.read_bytes()[start:].decode(errors="replace").split(prefix, 1)[1].splitlines()[0]

        def action(mode):
            end = time.monotonic() + 5
            reason = "The disposable browser exited"
            while time.monotonic() < end and child.poll() is None:
                result = subprocess.run([press, str(child.pid), mode, exe], capture_output=True, timeout=5)
                if result.returncode == 0:
                    return
                reason = result.stderr.decode(errors="replace")[:180]
                if result.returncode == 3 and mode in ("confirm", "cancel"):
                    print(reason.strip())
                    return
                if result.returncode != 1:
                    raise AssertionError(f"Native {mode} failed or target was unsafe. {reason}")
                time.sleep(.055)
            raise AssertionError(f"Native {mode} did not become ready: {reason}")

        try:
            wait(f"pid {child.pid} reads commands from CRA_COMMAND_FILE")
            launched = time.monotonic()
            send("open?url=data:text/html,workspace")
            time.sleep(.8)
            if phase == "prime":
                send("action/nextSpace")
                time.sleep(.6)
                send("open?url=data:text/html,work")
                time.sleep(.6)
                send("action/nextSpace")
                until(lambda: len(list(queue.glob("*.sqlite.uncommitted"))) == 2, "both prior profiles acknowledged")
            elif phase == "stop":
                send("action/importData")
                time.sleep(.45)
                start = send("debug?importList=stop")
                wait("import list stop: ", start)
                action("pending")
                time.sleep(.5)
                action("cancel")
                action("dismissed")
                assert bulk.is_file(), "Cancel removed pending history"
                print("PASS native Cancel preserved a waiting import")
                until(lambda: fixture["EARLY"] + ".example/" in search(fixture["EARLY"]), "early URL in Chromium")
                assert bulk.is_file(), "Job finished before the stop action"
                action("open")
                time.sleep(.5)
                action("confirm")
                until(lambda: not bulk.exists(), "stopped job removed", 3)
                assert not list(queue.iterdir()), "Stopped history entered the retry or acknowledgement queue"
                assert search(fixture["LATE"]) == "none", "Chromium reached the final URL after Stop"
                print("PASS matched an active Default row, confirmed Stop Import and observed no pending or replay copy")
            else:
                time.sleep(11)
                assert "pages into the profile" not in log.read_text(errors="replace")
                assert fixture["EARLY"] + ".example/" in search(fixture["EARLY"])
                assert search(fixture["LATE"]) == "none"
            # The first-run filter rules finish publishing after history has
            # loaded. Give them time to settle before asking Chromium to exit.
            time.sleep(max(0, launched + (24 if phase == "prime" else 15) - time.monotonic()))
            start = send("debug?checkStore=1")
            wait("store checked", start)
            time.sleep(.8)
            send("debug?quit=1")
            status = child.wait(timeout=25)
            assert status == 0, f"{phase} returned {status} at quit"
            assert not list(queue.iterdir())
            assert "fault:" not in log.read_text(errors="replace")
        except Exception:
            for line in log.read_text(errors="replace").splitlines()[-30:]:
                if any(term in line for term in ("import:", "fault:", "watchdog", "store checked", "Cra quits")):
                    print(line[:180])
            raise
        finally:
            if child.poll() is None:
                child.kill()
                child.wait(timeout=10)
        default, work = persisted(store)
        assert work == 0
        if phase == "prime":
            assert default == 0
            print("PASS established distinct prior rows at the same URL in Default and Work")
        elif phase == "stop":
            assert 0 < default < total + 2
            stopped = default
            print(f"PASS Chromium committed exactly the first {stopped} new URLs, retaining both prior rows")
        else:
            assert default == stopped
            print(f"PASS cold launch left the stopped prefix at {stopped} URLs and the retry queue empty")


idle()
if sys.argv[1] != "--preflight":
    test(Path(sys.argv[1]).resolve())
