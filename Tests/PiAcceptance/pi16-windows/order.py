"""Measure two overlapping Pi windows while a different Pi enters full screen."""

import contextlib
import http.server
import json
import re
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.resolve()))
import session


class Browser:
    def __init__(self, base, *, foreground=False):
        base.mkdir()
        store = base / "profile"
        store.mkdir()
        (store / "settings.json").write_text(
            json.dumps(
                {
                    "hasSeenImportPrompt": True,
                    "toolbarDefaultMigrated": True,
                    "showToolbar": False,
                    "defaultLinkDestination": {"littleWindow": {}},
                }
            )
        )
        env = session.environment(base, store, True)
        if foreground:
            env["PI_TEST_FOREGROUND"] = "1"
        self.commands = base / "commands"
        self.commands.touch()
        self.log = base / "launch.log"
        env.update(CRA_COMMAND_FILE=str(self.commands), CRA_HITCH_LOG=str(base / "hitch.log"))
        with self.log.open("wb") as output:
            self.child = subprocess.Popen(
                [session.exe], cwd=base, env=env, stdout=output, stderr=subprocess.STDOUT
            )

    def send(self, action, delay=0.25):
        with self.commands.open("a") as file:
            print("cra://" + action, file=file)
        time.sleep(delay)

    def wait(self, pattern):
        end = time.monotonic() + 10
        while time.monotonic() < end and self.child.poll() is None:
            match = re.search(pattern, self.log.read_text(errors="replace"), re.MULTILINE)
            if match:
                return match
            time.sleep(0.1)
        raise AssertionError("No match for " + pattern)

    def close(self):
        if self.child.poll() is None:
            self.send("debug?quit=1")
            try:
                self.child.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.child.kill()
                self.child.wait()


def run(base, url):
    observer = base / "order"
    subprocess.run(
        ["xcrun", "swiftc", Path(__file__).with_name("WindowOrder.swift"), "-o", observer],
        check=True,
    )
    with contextlib.ExitStack() as stack:
        first = Browser(base / "pair")
        stack.callback(first.close)
        other = Browser(base / "other")
        stack.callback(other.close)
        for app in [first, other]:
            app.wait(f"pid {app.child.pid} reads commands from CRA_COMMAND_FILE")
        time.sleep(2)

        def onscreen():
            text = subprocess.check_output([observer, str(first.child.pid)], text=True)
            return [
                r for l in text.splitlines() if (r := tuple(map(int, l.split())))[3:] == (900, 700)
            ]

        def read(tag, offscreen=False):
            first.send("debug?frontWindow=" + tag)
            first.send("debug?windowState=" + tag)
            front = first.wait("front window " + tag + ": main([01]) of 2").group(1)
            first.wait("window state " + tag + ": main1")
            states = re.findall(
                "window state " + tag + ": main[01] .*?onSpace=([01])", first.log.read_text()
            )
            windows = onscreen()
            print(tag, "AppKit", front, "Space", states, "WindowServer", windows, flush=True)
            if offscreen:
                assert states == ["0", "0"] and not windows
            else:
                assert states == ["1", "1"] and front == "1"
            return windows

        other.send("open?url=" + url + "?n=other")
        first.send("debug?mainFrame=0,0,900,700")
        first.send("open?url=" + url + "?n=behind", 2)
        first.send("action/toggleSidebar", 1)
        one = onscreen()
        first.send("action/newWindow", 1.8)
        first.send("open?url=" + url + "?n=front", 2)
        original = read("before")
        assert len(one) == 1 and len(original) == 2 and original[-1] == one[0], (one, original)
        for index, sidebar in enumerate([True, False, True]):
            label = f"case{index}"
            other.send("debug?activate=1", 1)
            if sidebar:
                first.send("debug?floatingSidebar=1&window=0", 1)
                first.wait("floating sidebar out: a scenario")
            assert read(label + "out") == original
            if index == 2:
                other.send("debug?fullscreen=1", 0.1)
            if sidebar:
                first.send("debug?floatingSidebar=0&window=0", 0.1)
            if index != 2:
                other.send("debug?fullscreen=1", 0.1)
            time.sleep(2)
            other.send("debug?windowState=" + label)
            other.wait("window state " + label + ": main0 fullscreen=1 visible=1 onSpace=1")
            read(label + "full", offscreen=True)
            other.send("debug?fullscreen=0", 3)
            assert read(label + "back") == original
            print("PASS ordered windows restored after full screen, sidebar", sidebar, flush=True)
        for app in [other, first]:
            assert "fault:" not in app.log.read_text()


if __name__ == "__main__":
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), session.Page) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi16-order.") as temp:
                run(Path(temp), f"http://127.0.0.1:{server.server_port}/page")
        finally:
            server.shutdown()
