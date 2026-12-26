"""Dock, detach, focus and close browser tools against loopback pages."""

import http.server
import json
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.resolve()))
import order
import session


def run(base, url, scale):
    app = order.Browser(base / "tools", foreground=True)
    send = app.send

    def dock(side):
        send(
            "debug?devtoolsjs=import('./ui/legacy/legacy.js').then(function(m){m.DockController.DockController.instance().setDockSide('"
            + side
            + "')})",
            2,
        )

    def inspect(label, expected, key=None, *, little=False):
        send("debug?devToolsShown=" + label)
        kind = "little" if little else "tab"
        app.wait(f"{kind} devtools {label}: " + expected)
        if key:
            send("debug?keyWindow=" + label)
            print(app.wait(f"key window {label}: .*").group(), flush=True)
            app.wait(f"key window {label}: {key} active=1")
        print("PASS", label, flush=True)

    def geometry(label, amount):
        send("debug?devToolsHandle=" + label)
        app.wait(
            "devtools handle "
            + label
            + ": side=right size=10x[0-9]+ dot=6 .* gap=0 moved="
            + amount
            + "$"
        )

    def assert_docked(label, side, focus):
        inspect(
            label,
            f"windows=0 open=1 drawn=1 docked=1 side={side} hits=1,1,1 focus={focus} key=main shellDock=0 chromeKeyable=0",
            "main",
        )

    def detached(label):
        inspect(label, "windows=0 open=1 drawn=1 docked=0 undocked=1", "CraDevToolsHostWindow")

    try:
        app.wait(f"pid {app.child.pid} reads commands from CRA_COMMAND_FILE")
        time.sleep(2)
        send("debug?mainFrame=100,0,1330,880")
        send("open?url=" + url + "?n=first", 2)
        send("open?url=" + url + "?n=dev", 2)
        send("debug?activate=1", 1)
        send(
            "debug?cdp=Runtime.evaluate&params="
            + json.dumps({"expression": "'scale='+devicePixelRatio"}, separators=(",", ":"))
        )
        app.wait(f'"value":"scale={scale}"')
        print("PASS display scale", scale, flush=True)
        send("action/devTools", 5)
        inspect("initial", "windows=0 open=1 drawn=1 docked=1 side=right hits=1,1,1")
        geometry("initial", "none")
        send("debug?devToolsHandleDrag=-120", 1)
        geometry("drag", "-1(1[5-9]|2[0-5])")
        print("PASS resized with no gap")
        send("debug?fullscreen=1", 3)
        send("debug?windowState=full")
        app.wait("window state full: main0 fullscreen=1 visible=1 onSpace=1")
        send("debug?clickAt=420,400", 1)
        assert_docked("page", "right", "page")
        send("debug?devtoolsClick=1", 1)
        assert_docked("right", "right", "devtools")
        dock("bottom")
        send("debug?devtoolsClick=1", 1)
        assert_docked("bottom", "bottom", "devtools")
        send("debug?fullscreen=0", 3)
        inspect("restored", "windows=0 open=1 drawn=1 docked=1 side=bottom hits=1,1,1")
        dock("undocked")
        detached("detached")
        dock("right")
        send("debug?activate=1", 1)
        send("debug?devtoolsClick=1", 1)
        assert_docked("redocked", "right", "devtools")
        dock("undocked")
        detached("twice")
        close = "debug?key=w,13,1048576&page=1&devtools=1&queue=1&source=keyboard"
        send(close, 2)
        inspect("closed", "windows=0 open=0", "main")
        send("debug?back=afterTools")
        app.wait(r"back afterTools: selected=\S+n=dev")
        send("debug?externalURL=" + url + "?n=little", 2)
        send("debug?target=little&inspectAt=40,40", 4)
        own = "little0 peek=0 parked=0 open=1 docked=0 shown=1 size=[0-9]+x[0-9]+ pageFills=1"
        inspect("little", own, "CraDevToolsHostWindow", little=True)
        send("debug?littleFrame=230,90,900,650", 1)
        inspect("resized", own + " area=898x[0-9]+", "CraDevToolsHostWindow", little=True)
        send(close + "&target=little", 2)
        inspect(
            "littleClosed",
            "little0 peek=0 parked=0 open=0 pageFills=1",
            r"(Cra\.)?LittleWindow",
            little=True,
        )
        send("debug?littleNav=live")
        app.wait(r"little nav live: .*url=\S+n=little")
        send("debug?browserWindows=final")
        app.wait("browser windows final: count=1$")
        app.wait("browser windows final: kind=normal listed=1 tabs=2 open=1")
        assert app.log.read_text().count("close tab: undocked devtools") == 2
        send("action/promoteLittleWindow", 3)
        send("action/devTools", 4)
        detached("promoted")
        send("debug?activate=1", 1)
        send("action/closeTab", 2)
        inspect("ownerClosed", "windows=0 open=0")
        send("debug?back=remaining")
        app.wait(r"back remaining: selected=\S+n=dev")
        assert "fault:" not in app.log.read_text()
        print("PASS close owner, no orphan and intact earlier selection")
    except Exception:
        for line in app.log.read_text().splitlines()[-120:]:
            if any(
                name in line
                for name in (
                    "devtools",
                    "close tab",
                    "little",
                    "key window",
                    "browser windows",
                    "back remaining",
                    "DevTools",
                )
            ):
                print(line.split("Cra: ")[-1][:230])
        raise
    finally:
        app.close()


if __name__ == "__main__":
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), session.Page) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi16-tools.") as temp:
                run(Path(temp), f"http://127.0.0.1:{server.server_port}/page", int(sys.argv[1]))
        finally:
            server.shutdown()
