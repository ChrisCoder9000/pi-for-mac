"""Focus, order and return from a silent picture-in-picture tab."""

import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.resolve()))
import order
import session


def run(base):
    host = base / "host"
    observer = base / "order"
    click = base / "click"
    for tool, source in [(host, "FullScreenHost.swift"), (observer, "WindowOrder.swift")]:
        subprocess.run(
            ["xcrun", "swiftc", Path(__file__).with_name(source), "-o", tool], check=True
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
    app = order.Browser(base / "video", foreground=True)

    def panels():
        text = subprocess.check_output([observer, str(app.child.pid)], text=True)
        return [tuple(map(int, l.split())) for l in text.splitlines()]

    def pointer(x, y, count):
        subprocess.run([click, str(app.child.pid), str(x), str(y), str(count)], check=True)

    def js(expression):
        app.send(
            "debug?cdp=Runtime.evaluate&params="
            + json.dumps(
                {"expression": expression, "awaitPromise": True, "userGesture": True},
                separators=(",", ":"),
            )
        )

    def state(label):
        app.send("debug?keyMismatch=" + label)
        app.send("debug?windowState=" + label)
        app.send("debug?pipPoint=1")
        time.sleep(0.5)
        print(label, panels(), flush=True)
        for line in app.log.read_text().splitlines():
            if "key window " + label in line or "window state " + label + ": main" in line:
                print(line.split("Cra: ")[-1][:108], flush=True)

    helper = None
    try:
        app.wait(f"pid {app.child.pid} reads commands from CRA_COMMAND_FILE")
        time.sleep(2)
        app.send("debug?mainFrame=100,0,1100,720")
        video = (session.root / "Tests/Fixtures/Pages/video.html").as_uri()
        app.send("open?url=" + video, 2)
        app.send("debug?activate=1", 1)
        origin = panels()[0]
        pointer(origin[1] + 900, origin[2] + 570, 1)
        time.sleep(0.5)
        js("document.getElementById('v').requestPictureInPicture().then(()=>'pip:open')")
        app.wait('"value":"pip:open"')
        time.sleep(1.5)
        app.send("debug?pipSize=0.28", 1)
        state("before")
        home = str(base / "video/home")
        helper = subprocess.Popen(
            [host, str(app.child.pid)],
            cwd=base,
            env=dict(os.environ, HOME=home, CFFIXED_USER_HOME=home, PI_TEST_PLAYER="1"),
        )
        end = time.monotonic() + 14
        while not (base / "ready").exists():
            if time.monotonic() > end or helper.poll() is not None:
                raise RuntimeError("No full-screen host")
            time.sleep(0.1)
        state("behind")
        assert (base / "visible").exists()
        app.wait("key window behind: app says none, window says not key")
        app.wait("window state behind: main0 fullscreen=0 visible=1 onSpace=0")
        x, y = map(int, re.findall(r"pip point: ([-0-9]+) ([-0-9]+)", app.log.read_text())[-1])
        pointer(x, y, 1)
        time.sleep(1)
        state("single")
        app.wait("window state single: main0 fullscreen=0 visible=1 onSpace=0")
        assert helper.poll() is None
        pointer(x, y, 2)
        time.sleep(3)
        state("returned")
        returned = app.log.read_text()
        direct = (
            "key window returned: app says main, window says key" in returned
            and "window state returned: main0 fullscreen=0 visible=1 onSpace=1" in returned
        )
        js("'inline:'+String(document.pictureInPictureElement===null)")
        app.wait('"value":"inline:true"')
        if not direct:
            print("GAP Pi did not switch back while the host remained full-screen", flush=True)
        (base / "check").touch()
        assert helper.wait(timeout=10) == 0
        state("desktop")
        app.wait("pip: double click, back to tab")
        app.wait("key window desktop: app says main, window says key")
        app.wait("window state desktop: main0 fullscreen=0 visible=1 onSpace=1")
        assert panels() == [origin], "Unexpected floating player or changed desktop window"
        assert direct, (
            "Video returned inline but Pi did not switch to the tab’s Space before host exit"
        )
        print("PASS single click stayed on the host desktop, double click returned inline and focused the original tab before host exit", flush=True)
    finally:
        if helper and helper.poll() is None:
            (base / "check").touch()
            try:
                helper.wait(timeout=5)
            except subprocess.TimeoutExpired:
                helper.terminate()
                helper.wait()
        print(
            [
                l.split("Cra: ")[-1][:130]
                for l in app.log.read_text().splitlines()
                if "pip point:" in l or "pip: double" in l
            ]
        )
        app.close()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi16-player.") as temp:
        run(Path(temp))
