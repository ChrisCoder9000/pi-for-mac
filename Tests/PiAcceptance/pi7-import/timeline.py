"""Generate disposable visit histories and interrupt only our isolated store test."""
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import time

root = Path(os.environ["TEST_DIR"]).resolve()
source = Path(os.environ["CRA_ARC_DIR"]).resolve()
target = Path(os.environ["CRA_DATA_DIR"]).resolve() / "pi-visit-timeline.sqlite"
assert source.parent == root and target.parent.parent == root and root.name.startswith("pi-learning.")
stamp = 13420000000200123

def chromium(folder, extra=0):
    path = source / folder
    path.mkdir()
    with sqlite3.connect(path / "History") as db:
        db.execute("CREATE TABLE urls(id INTEGER PRIMARY KEY,url TEXT,title TEXT,visit_count INTEGER,typed_count INTEGER,last_visit_time INTEGER,hidden INTEGER)")
        db.executemany("INSERT INTO urls VALUES(?,?,?,?,?,?,?)", [
            (1, "https://alpine.example/", "Source Alpine", 407, 19, stamp, 0),
            (2, "https://hidden.example/", "Hidden", 1, 0, stamp, 1),
            (3, "file:///never", "Local", 1, 0, stamp, 0),
            (4, "https://user@example.com/", "Credentials", 1, 0, stamp, 0),
            (5, "https://subframe.example/", "Auto subframe", 1, 0, stamp, 0),
            (6, "https://nul.example/\x00tail", "Embedded NUL", 1, 0, stamp, 0),
        ])
        db.execute("CREATE TABLE visits(id INTEGER PRIMARY KEY,url INTEGER,visit_time INTEGER,transition INTEGER)")
        db.executemany("INSERT INTO visits VALUES (?,?,?,?)", [
            (1, 1, stamp, 0x30000001), (2, 1, stamp, 0x30000001), (3, 1, stamp-1000000, 0),
            (4, 2, stamp, 0), (5, 3, stamp, 0), (6, 4, stamp, 0),
            (7, 5, stamp, 3), (8, 6, stamp, 0), (9, 1, -3, 0), (10, 999, stamp, 0),
        ])
        db.executemany("INSERT INTO visits VALUES (?,?,?,?)",
                       ((100+i, 1, stamp - 2000000 - i, 0) for i in range(extra)))

if sys.argv[1] == "setup":
    chromium("Events")
    chromium("Bulk", 503)
    (source / "Delivery").mkdir()
    with sqlite3.connect(source / "Delivery" / "History") as db:
        db.execute("CREATE TABLE urls(url TEXT,title TEXT,visit_count INTEGER,typed_count INTEGER,last_visit_time INTEGER,hidden INTEGER)")
        db.executemany("INSERT INTO urls VALUES(?,?,?,?,?,?)",
                       ((f"https://delivery.example/{i}", "Page", 9, 2, stamp + i, 0) for i in range(1021)))
    (source / "Fox").mkdir()
    (source / "profiles.ini").write_text("[Profile0]\nIsRelative=1\nPath=Fox\nDefault=1\n")
    with sqlite3.connect(source / "Fox" / "places.sqlite") as db:
        db.execute("CREATE TABLE moz_places(id INTEGER PRIMARY KEY,url TEXT,title TEXT,visit_count INTEGER,typed INTEGER,last_visit_date INTEGER,hidden INTEGER)")
        db.execute("CREATE TABLE moz_historyvisits(id INTEGER PRIMARY KEY,place_id INTEGER,visit_date INTEGER,visit_type INTEGER)")
        micro = stamp - 11644473600000000
        db.execute("INSERT INTO moz_places VALUES(1,'https://other.example/','Fox',128,1,?,0)", (micro,))
        db.executemany("INSERT INTO moz_historyvisits VALUES(?,1,?,?)",
                       [(1,micro,2), (2,micro-7,1), (3,micro-11,4), (4,micro-13,8)])
elif sys.argv[1] == "interrupt-delivery":
    marker = target.parent / "delivery-started"
    executable = root / "store-tests"
    assert not marker.exists() and executable.is_file()
    with subprocess.Popen([executable, "delivery-interrupt"]) as child:
        try:
            until = time.monotonic() + 10
            while time.monotonic() < until and child.poll() is None and not marker.exists():
                time.sleep(.01)
            assert child.poll() is None and marker.exists()
            spool = target.parent / "History Import" / marker.read_text()
            assert spool.parent == target.parent / "History Import" and spool.is_file()
            child.kill()
            assert child.wait(timeout=3) < 0 and spool.is_file()
        finally:
            if child.poll() is None:
                child.kill()
    print("PASS interrupted the isolated history worker with a second batch outstanding and its original file intact")
elif sys.argv[1] == "interrupt":
    # A shared reader lets the test writer begin, but holds its COMMIT.
    # Wait for the actual rollback journal before killing our own child.
    journal = target.with_name(target.name + "-journal")
    executable = root / "store-tests"
    assert target.exists() and not journal.exists() and executable.is_file()
    with sqlite3.connect(target) as reader:
        reader.execute("BEGIN")
        before = reader.execute("SELECT COUNT(*) FROM timeline").fetchone()
        assert before == (8,), before
        with subprocess.Popen([executable, "timeline-interrupt"]) as child:
            try:
                until = time.monotonic() + 8
                while time.monotonic() < until and child.poll() is None:
                    if journal.exists() and journal.stat().st_size > 512:
                        break
                    time.sleep(.005)
                assert child.poll() is None and journal.exists() and journal.stat().st_size > 512
                child.kill()
                assert child.wait(timeout=3) < 0
            finally:
                if child.poll() is None:
                    child.kill()
        assert before == reader.execute("SELECT COUNT(*) FROM timeline").fetchone()
    print("PASS interrupted a live local visit transaction after journal creation")
else:
    raise ValueError("Unexpected history test mode")
