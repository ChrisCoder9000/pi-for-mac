"""Use real pointer events to follow a synthetic Favorite preview card."""

import http.server
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.resolve()))
import order
import session


def run(base, url):
    observer = base / "order"
    click = base / "click"
    subprocess.run(
        ["xcrun", "swiftc", Path(__file__).with_name("WindowOrder.swift"), "-o", observer],
        check=True,
    )
    subprocess.run(
        [
            "xcrun",
            "clang",
            "-fobjc-arc",
            "-framework",
            "AppKit",
            session.root / "scripts/hid-click/click.m",
            "-o",
            click,
        ],
        check=True,
    )
    app = order.Browser(base / "cards", foreground=True)

    def panels():
        text = subprocess.check_output([observer, str(app.child.pid)], text=True)
        return [tuple(map(int, l.split())) for l in text.splitlines()]

    def pointer(x, y, count):
        subprocess.run([click, str(app.child.pid), str(x), str(y), str(count)], check=True)

    try:
        app.wait(f"pid {app.child.pid} reads commands from CRA_COMMAND_FILE")
        time.sleep(2)
        app.send("debug?mainFrame=700,0,1000,700")
        app.send("open?url=" + url, 2)
        app.send("debug?activate=1", 1)
        origin = panels()[0]
        pointer(origin[1] + 450, origin[2] + 350, 1)
        time.sleep(0.6)
        # The sample cards log destinations locally, without opening a site.
        actions = [
            ("recentPages=linear&pages=2", "https://linear.app/cra/demo-2"),
            ("gmailPreview=3", "https://mail.google.com/mail/u/0/#inbox?compose=new"),
            ("calendarPreview=1", "https://calendar.google.com/calendar/u/0/r/eventedit"),
        ]
        for index, (action, destination) in enumerate(actions):
            app.send("debug?keyMismatch=before" + str(index))
            main = panels()
            assert len(main) == 1
            pointer(main[0][1] + 50, main[0][2] + 140, 0)
            app.send("debug?" + action, 0.7)
            stack = panels()
            assert len(stack) == 2 and stack[-1] == main[0]
            card = stack[0]
            _, x, y, w, h = card
            if index:
                x += w - 48
                y += h - 48
            else:
                x += w // 2
                y += (w - 238) // 2 + 52
            pointer(x, y, 0)
            time.sleep(0.65)
            assert panels() == stack
            pointer(x, y, 1)
            time.sleep(0.75)
            assert panels() == main
            app.send("debug?keyMismatch=after" + str(index))
            for stage in ["before", "after"]:
                app.wait(f"key window {stage}{index}: app says main, window says key")
            picks = [
                l.split("preview opens ")[1]
                for l in app.log.read_text().splitlines()
                if "preview opens " in l
            ]
            assert picks == [x[1] for x in actions[: index + 1]], picks
            print("PASS", action, "real click, one destination, card closed, main key kept")
    finally:
        app.close()


if __name__ == "__main__":
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), session.Page) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi16-card.") as temp:
                run(Path(temp), f"http://127.0.0.1:{server.server_port}/page")
        finally:
            server.shutdown()
