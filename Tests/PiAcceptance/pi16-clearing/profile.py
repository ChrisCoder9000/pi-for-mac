"""Cross-profile interval deletion, persisted site settings and autocomplete on loopback."""

import argparse
import datetime
import http.server
import json
import os
import re
import runpy
import shutil
import sqlite3
import subprocess
import tempfile
import threading
import time
from pathlib import Path

shared = runpy.run_path(str(Path(__file__).resolve().parents[1] / "pi16-windows/session.py"))
names = ["Default", "Work"]
keys = ["default", "B0000000-0000-0000-0000-000000000001"]
prefixes = ["home", "work"]


def seed(store):
    shutil.copytree(shared["seed"], store)
    (store / "settings.json").write_text(
        json.dumps(
            {
                "hasSeenImportPrompt": True,
                "toolbarDefaultMigrated": True,
                "showToolbar": False,
                "restoreWindows": True,
                "autoArchiveEnabled": False,
                "searchSuggestions": False,
            }
        )
    )
    now = datetime.datetime.now(datetime.UTC)

    def stamp(hours):
        return (now - datetime.timedelta(hours=hours)).strftime("%Y-%m-%dT%H:%M:%SZ")

    visits = []
    for i, key in enumerate(keys):
        for token, age in [("visit", 0.15), ("older", 3)]:
            label = f"{prefixes[i]}-{token}"
            visits.append(
                {
                    "url": f"https://{label}.example.com/",
                    "title": f"Sieve {label}",
                    "lastVisit": stamp(age),
                    "visitCount": 4,
                    "profiles": [key],
                    "typedCount": 2,
                }
            )
    (store / "history.json").write_text(json.dumps(visits))
    archive = json.loads((store / "archive.json").read_text())
    for item in archive:
        item["archivedAt"] = stamp(0.15)
    (store / "archive.json").write_text(json.dumps(archive))


class Browser:
    def __init__(self, base, env, stage):
        self.commands = base / f"commands-{stage}"
        self.commands.touch()
        self.log = base / f"stage-{stage}.log"
        env.update(CRA_COMMAND_FILE=str(self.commands), CRA_HITCH_LOG=str(base / f"hitch-{stage}"))
        with self.log.open("wb") as stream:
            self.child = subprocess.Popen(
                [shared["exe"]], stdout=stream, stderr=subprocess.STDOUT, cwd=base, env=env
            )

    def send(self, command, delay=0.2):
        assert self.child.poll() is None
        with self.commands.open("a") as f:
            print("cra://" + command, file=f)
        time.sleep(delay)

    def expect(self, pattern, start=0, seconds=9):
        until = time.monotonic() + seconds
        while self.child.poll() is None and time.monotonic() < until:
            match = re.search(pattern, self.log.read_text(errors="replace")[start:], re.MULTILINE)
            if match:
                return match
            time.sleep(0.1)
        raise AssertionError(f"Missing {pattern}")

    def js(self, expression, expected):
        start = len(self.log.read_text(errors="replace"))
        self.send(
            "debug?cdp=Runtime.evaluate&params="
            + json.dumps(
                {"expression": expression, "awaitPromise": True, "returnByValue": True},
                separators=(",", ":"),
            )
        )
        self.expect('"value":' + re.escape(json.dumps(expected)), start)

    def start(self):
        self.expect(f"pid {self.child.pid} reads commands from CRA_COMMAND_FILE")
        time.sleep(2)

    def stop(self):
        self.send("debug?quit=1")
        assert self.child.wait(timeout=15) == 0

    def close(self):
        if self.child.poll() is None:
            self.child.kill()
            self.child.wait()

    def site(self, i, url, stage):
        address = url + f"/check-{i}-{stage}"
        self.send(f"open?url={address}&space=A0000000-0000-0000-0000-00000000000{i + 1}", 1.1)
        self.js("location.href", address)

    def settings(self, i):
        self.send("debug?clearProfileData=" + names[i], 2.7)
        self.js("location.href", "chrome://settings/clearBrowserData")

    def change_permission(self, origin, mode):
        self.js(
            f"(chrome.send('setOriginPermissions',['{origin}','notifications','{mode}']),'sent')",
            "sent",
        )
        time.sleep(0.4)

    def autocomplete(self, i, cleared, label):
        self.send("commandbar?query=sieve", 1.3)
        self.send("debug?commandBarRows=" + label)
        row = self.expect(f"command bar rows {label}: (.*)$").group(1)
        assert prefixes[1 - i] + "-" not in row, row
        for word in ("older", "visit", "closed"):
            present = not cleared or word == "older"
            assert (f"{prefixes[i]}-{word}.example.com" in row) == present, (word, present, row)
        self.send("dismiss", 0.5)


def run(base, origins, target):
    store = base / "profile"
    seed(store)
    env = shared["environment"](base, store, False)
    env["CRA_WEBKIT_HOSTS"] = "webkit.invalid"
    if display := os.environ.get("CRA_TEST_SCREEN"):
        env["CRA_TEST_SCREEN"] = display
    common = origins[0] + "/shared-page"
    for stage in range(3):
        pi = Browser(base, env, stage)
        try:
            pi.start()
            for i in [0, 1]:
                for n, origin in enumerate(origins):
                    pi.site(i, origin, stage)
                    token = f"profile={i}-{n}"
                    if stage == 0:
                        pi.js(
                            f"(document.cookie='{token}; max-age=3600; path=/',document.cookie)",
                            token,
                        )
                    else:
                        pi.js(
                            "document.cookie", "" if stage == 2 and (i, n) == (target, 0) else token
                        )
                        pi.js(
                            "Notification.permission",
                            "default" if (i, n) == (target, 0) else "denied",
                        )
                pi.autocomplete(i, stage > 0 and i == target, f"scope-{i}-{stage}")
                if stage == 0:
                    pi.settings(i)
                    for origin in origins:
                        pi.change_permission(origin, "block")
                    for n, origin in enumerate(origins):
                        pi.site(i, origin, 2)
                        pi.js("Notification.permission", "denied")
                    pi.send(
                        f"open?url={common}&space=A0000000-0000-0000-0000-00000000000{i + 1}", 1.1
                    )
                    pi.js("location.href", common)
                    pi.js(f"document.title='Shared {names[i]}'", f"Shared {names[i]}")
                    time.sleep(0.6)
                print(
                    f"PASS {names[i]} launch {stage + 1} cookies, permissions and command bar",
                    flush=True,
                )
            if stage == 0:
                pi.settings(target)
                pi.change_permission(origins[0], "default")
                pi.js(
                    "import('chrome://resources/js/cr.js').then(m=>m.sendWithPromise('clearBrowsingData',['browser.clear_data.browsing_history'],0)).then(()=>'deleted')",
                    "deleted",
                )
                pi.expect("history cleared")
                time.sleep(2)
                pi.autocomplete(target, True, "immediate")
            if stage == 1:
                pi.site(target, origins[0], 3)
                pi.send("action/clearSiteData", 2.4)
                pi.expect("clearing siteData for 127.0.0.1")
                pi.js("document.cookie", "")
                print(
                    "PASS site-specific clear removed only the selected sign-in marker", flush=True
                )
            pi.stop()
        except BaseException:
            for line in pi.log.read_text(errors="replace").splitlines()[-25:]:
                if re.search(
                    "command bar rows|cdp Runtime|history cleared|clear profile|fault:|crash|CHECK",
                    line,
                ):
                    print(line[:380])
            raise
        finally:
            pi.close()
        if stage == 0:
            for i, folder in enumerate(["Default", "Profile " + keys[1]]):
                path = store / "Chromium" / folder / "History"
                connection = sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)
                try:
                    visits = {row[0] for row in connection.execute("SELECT url FROM urls")}
                finally:
                    connection.close()
                for origin in origins:
                    assert (f"{origin}/check-{i}-0" in visits) == (target != i), visits
                assert (common in visits) == (target != i), visits
            print("PASS Chromium History databases reflect only the selected deletion", flush=True)
            rows = json.loads((store / "history.json").read_text())
            shared_row = next(r for r in rows if r["url"] == common)
            assert shared_row["profiles"] == [keys[1 - target]], shared_row
            assert shared_row["title"] == "Shared " + names[1 - target], shared_row
            print(
                "PASS Shared URL retained only the other owner's identity and late title",
                flush=True,
            )
            urls = {r["url"] for r in rows}
            for i in [0, 1]:
                assert f"https://{prefixes[i]}-older.example.com/" in urls
                assert (f"https://{prefixes[i]}-visit.example.com/" in urls) == (target != i), urls
            archive = json.loads((store / "archive.json").read_text())
            assert len(archive) == 1 and archive[0]["sourceSpaceID"].endswith(str(2 - target))
            print(
                "PASS one-hour history and archive clear on disk, older and other-profile rows retained",
                flush=True,
            )
    print(
        "PASS",
        names[target],
        "cleared. Permission reset only on the chosen origin and profile",
        flush=True,
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--target", choices=names, default="Default")
    args = parser.parse_args()
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), shared["Page"]) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi-scope.") as temp:
                run(
                    Path(temp),
                    [f"http://{h}:{server.server_port}" for h in ["127.0.0.1", "localhost"]],
                    names.index(args.target),
                )
        finally:
            server.shutdown()
