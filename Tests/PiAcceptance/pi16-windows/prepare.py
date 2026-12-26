"""Generate screen tests with local fixture pages and Pi's isolated storage."""

import sys
from pathlib import Path

suite = Path(__file__).parent
name = sys.argv[1]


def fixture(test):
    path = Path("Tests/Scenarios") / (test + ".scenario")
    return path.read_text().replace("env CRA_TEST_BACKGROUND=0\n", "")


def before(original, marker, extra):
    assert original.count(marker) == 1, marker
    return original.replace(marker, extra + "\n" + marker)


activate = "cra://debug?activate=1\nwait 1\n"
full = """cra://debug?fullscreen=1
wait 3
cra://debug?windowState=pi-entered
expect-log window state pi-entered: main0 fullscreen=1 visible=1 onSpace=1 layout=1 .* card=0,0,0,0 r0 fills=1
"""
back = """cra://debug?fullscreen=0
wait 3
cra://debug?windowState=pi-after
expect-log window state pi-after: main0 fullscreen=0 visible=1 .* card=10,10,10,10 r6 fills=0
cra://debug?sidebarShown=pi-after
expect-log sidebar shown pi-after: visible=0 .* presentation=hidden
reject-log fault:
"""
measure = """cra://debug?cdp=Runtime.evaluate&params={"expression":"(()=>{window.piBox=[innerWidth,innerHeight,scrollX,scrollY].join();window.piResizes=0;addEventListener('resize',()=>window.piResizes++);return 'measured '+window.piBox})()"}
expect-log "value":"measured [0-9]+,[0-9]+,0,0"
"""


def unchanged(key):
    return f"""cra://debug?cdp=Runtime.evaluate&params={{"expression":"'stationary {key} '+(window.piBox===[innerWidth,innerHeight,scrollX,scrollY].join())+' '+window.piResizes"}}
expect-log "value":"stationary {key} true 0"
cra://debug?windowState={key}
expect-log window state {key}: main0 fullscreen=1 .* card=0,0,0,0 r0 fills=1
"""


if name == "pi-frame-return":
    text = (suite / (name + ".in")).read_text().replace("ENTER_FULL", full + measure)
    text = (
        text.replace("CHECK_OPEN", unchanged("menu-open"))
        .replace("CHECK_CLOSED", unchanged("menu-closed"))
        .replace("CHECK_EXIT", back)
    )
elif name == "pi-frame-edit":
    text = fixture("floating-sidebar-rename")
    text = before(text, "cra://debug?floatingSidebar=hold", full + measure)
    text = text.replace(
        "cra://debug?floatingSidebar=hold", "cra://debug?floatingSidebar=restPointerEdge"
    )
    text += (
        """
cra://debug?floatingSidebar=restPointerPage
cra://debug?floatingSidebar=pointerAway
wait 1
cra://debug?floatingSidebar=state:editing
expect-log floating sidebar editing: out$
cra://debug?keys=editing
expect-log keys editing: floating sidebar, to NSTextView
"""
        + unchanged("editing")
        + """cra://debug?key=%1B,53,0&target=floating
wait 1
cra://debug?floatingSidebar=0
wait 1
"""
        + back
    )
elif name == "pi-frame-drag":
    text = fixture("floating-sidebar-drag-highlight")
    text = before(text, "cra://debug?floatingSidebar=hold", full)
    text = text.replace("cra://debug?floatingSidebar=hold", "click sidebar-edge move")
    # A different page becomes active after a drag. Measure the native
    # container, which must keep filling the window as the selection changes.
    text = before(
        text,
        "drag row B",
        """cra://debug?windowState=pi-before-drag
expect-log window state pi-before-drag: main0 fullscreen=1 .* card=0,0,0,0 r0 fills=1 .* edge=floating
""",
    )
    text += (
        """
cra://debug?windowState=pi-after-drag
expect-log window state pi-after-drag: main0 fullscreen=1 .* card=0,0,0,0 r0 fills=1 .* edge=floating
click pane 1 move
wait 1
"""
        + back
    )
else:
    text = fixture(name)
    if name.startswith("fullscreen-") or name == "page-dialog-leave-site":
        text = text.replace("cra://open?", activate + "cra://open?", 1)
assert "requires screen\n" in text and "env CRA_TEST_BACKGROUND" not in text
print(text)
