"""Two disposable browser windows with local-only synthetic file recipients."""

import json
import os
import re
import runpy
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

suite = Path(__file__).resolve().parent
session = runpy.run_path(str(suite.parent / "pi16-windows/session.py"))


def check(base):
    store = base / "profile"
    shutil.copytree(session["seed"], store)
    (store / "settings.json").write_text(
        json.dumps(
            {
                "hasSeenImportPrompt": True,
                "toolbarDefaultMigrated": True,
                "showToolbar": False,
                "autoArchiveEnabled": False,
                "searchSuggestions": False,
            }
        )
    )
    env = session["environment"](base, store, False)
    commands, log = base / "commands", base / "browser.log"
    commands.touch()
    env.update(
        CRA_TEST_SCREEN=os.environ.get("CRA_TEST_SCREEN", "Built-in Retina Display"),
        CRA_COMMAND_FILE=str(commands),
        CRA_HITCH_LOG=str(base / "hitch.log"),
    )

    recipients = []
    trees = []
    for owner in ("North", "South"):
        page = base / (owner + ".html")
        shutil.copyfile(suite / "recipient.html", page)
        recipients.append(page)
        tree = base / owner / "Drafts"
        trees.append(tree)
        for folder in (tree, tree.with_name("Drafts-old")):
            for name in ("tag.txt", "Notes/same.txt", "Notes/Next/same.txt"):
                path = folder / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(f"{owner}/{folder.name}/{name}")

    def send(command):
        start = log.stat().st_size
        with commands.open("a") as f:
            print("cra://" + command, file=f)
        time.sleep(0.15)
        return start

    def wait(start, pattern, seconds=7):
        end = time.monotonic() + seconds
        while child.poll() is None and time.monotonic() < end:
            lines = log.read_bytes()[start:].decode(errors="replace")
            match = re.search(pattern, lines, re.MULTILINE)
            if match:
                return match
            time.sleep(0.08)
        raise AssertionError("no new log matched " + pattern)

    def cdp(index, method, **payload):
        raw = json.dumps(payload, separators=(",", ":")).replace("&", "%26")
        start = send(f"debug?cdp={method}&window={index}&params={raw}")
        result = wait(start, r"Cra cdp " + re.escape(method) + r" → (.+)$").group(1)
        if result.startswith("error:"):
            raise AssertionError(method + " " + result[:135])
        return json.loads(result)

    def evaluate(index, expression):
        r = cdp(
            index, "Runtime.evaluate", expression=expression, returnByValue=True, userGesture=True
        )
        assert not r.get("exceptionDetails"), r.get("exceptionDetails", {}).get("text")
        return r["result"].get("value")

    def status(index):
        value = evaluate(index, "state()")
        assert value["recipient"] == recipients[index].name
        return value

    def launch(index):
        if index:
            send("action/newWindow")
            time.sleep(1.3)
            send("action/nextSpace")
            time.sleep(0.7)
        send("debug?windowSize=1100x760")
        send("open?url=" + recipients[index].as_uri())
        time.sleep(2)
        page = status(index)
        assert page["visible"] == "visible" and page["receipts"] == []
        print("PASS", page["recipient"], "opened in main" + str(index))

    def sheet(index, control, up):
        label = f"sheet{index}{control}{int(up)}"
        for attempt in range(10):
            start = send(f"debug?windowState={label}")
            line = wait(start, f"window state {label}: main{index} .* sheet=([01])")
            wait(start, f"window state {label}: main{1 - index} .* sheet=0")
            if int(line.group(1)) == int(up):
                return
            time.sleep(0.15)
        raise AssertionError(f"Native panel mismatch {index}, {control}, {up}")

    def expect_receipt(index, previous, kind, control, values):
        for attempt in range(15):
            after = status(index)
            if len(after["receipts"]) > len(previous["receipts"]):
                break
        assert after["receipts"][:-1] == previous["receipts"], "Unexpected event count"
        event = after["receipts"][-1]
        assert event["type"] == kind and event["input"] == control and event["trusted"], event
        assert event["recipient"] == previous["recipient"]
        assert sorted(event["values"]) == sorted(values), event
        if control != "page":
            assert event["focus"] == after["focus"] == control, after["focus"]
            assert after["active"] == previous["active"]
        expected = dict(previous["selected"])
        if kind == "change":
            expected[control] = sorted(path or name for name, path, _ in values)
        assert after["selected"] == expected, "unrelated input changed"
        print(
            "PASS",
            event["recipient"],
            kind,
            control,
            "files",
            len(values),
            "focus",
            after["focus"],
            "names",
            sorted(path or name for name, path, _ in values),
        )

    def select_recipient(index):
        # A real click first brings the window to the front. A CDP userGesture
        # alone does not. Keep the original two-background-window test separate.
        if os.environ.get("PI_TEST_UPLOAD_FOCUS") != "1":
            return
        assert env["CRA_TEST_SCREEN"] == "Cra Test Display"
        send(f"debug?activate=1&window={index}")
        if sibling:
            # Move the AppKit first responder, too. CDP alone sends the
            # mouse event directly to Chromium and skips that transition.
            assert_key(index, "selected")
            send("debug?clickAt=650,340")
        # A blank part of this test document, below both file inputs.
        assert evaluate(index, "document.elementFromPoint(90,160).closest('input,label') === null")
        for action in ("mousePressed", "mouseReleased"):
            cdp(index, "Input.dispatchMouseEvent", type=action, x=90, y=160,
                button="left", buttons=int(action == "mousePressed"), clickCount=1)
        for _ in range(12):
            # Embedded Chromium hosts can both report DOM focus. Check the
            # actual front Pi window independently of each document's focus.
            if status(index)["active"]:
                start = send("debug?frontWindow=upload")
                wait(start, f"front window upload: main{index} of 2")
                return
            time.sleep(0.1)
        raise AssertionError(f"Unable to focus recipient {index}")

    sibling = os.environ.get("PI_TEST_UPLOAD_SIBLING") == "1"
    if sibling:
        # Use HitchMonitor's foreground exception on the disposable display.
        # Keep test storage isolated, including the Chromium key store.
        assert env["CRA_TEST_SCREEN"] == "Cra Test Display"
        assert os.environ.get("PI_TEST_UPLOAD_FOCUS") == "1"
        assert env["PI_DATA_DIR"] == env["CRA_DATA_DIR"] == str(store)
        assert env["CRA_TEST_BACKGROUND"] == "1"
        env["PI_TEST_FOREGROUND"] = "1"

    def assert_key(index, label):
        # A sheet's close and the resulting key-window notifications can
        # arrive on different AppKit turns. Read the actual native state
        # again, without activating or clicking either window.
        until = time.monotonic() + 3
        expected = f"main active=1 in=w{index}"
        consecutive = 0
        while time.monotonic() < until:
            start = send("debug?keyWindow=" + label)
            actual = wait(start, f"key window {label}: (.+)$").group(1)
            consecutive = consecutive + 1 if actual == expected else 0
            if consecutive == 2:
                return
        raise AssertionError(f"{label} expected {expected}, observed {actual}")

    def select_for_cancel(index):
        if not sibling:
            select_recipient(index)
            return
        assert env["CRA_TEST_SCREEN"] == "Cra Test Display"
        assert os.environ.get("PI_TEST_UPLOAD_FOCUS") == "1"
        # Exercise an actual handoff. A just-created renderer can initially
        # report focus even though its window has never held the keyboard.
        select_recipient(index)
        assert_key(index, "ownerBeforeSwitch")
        select_recipient(1 - index)
        assert_key(1 - index, "beforePicker")
        assert not status(index)["active"], "Picker owner must have lost DOM focus before opening"

    def cancel(index, control):
        select_for_cancel(index)
        initial = status(index)
        other = status(1 - index)
        assert (
            evaluate(index, f"({control}.focus(),{control}.click(),document.activeElement.id)")
            == control
        )
        sheet(index, control, True)
        send("debug?endSheets=1")
        sheet(index, control, False)
        if sibling:
            assert_key(1 - index, "afterPicker")
        expect_receipt(index, initial, "cancel", control, [])
        assert other == status(1 - index), "Cancel affected the other recipient"

    def cancel_api(index, control):
        select_for_cancel(index)
        initial = status(index)
        other = status(1 - index)
        operation = (
            "showDirectoryPicker()" if control == "tree" else "showOpenFilePicker({multiple:true})"
        )
        result = evaluate(
            index,
            f"({control}.focus(),window.pick='waiting',{operation}.then(()=>pick='picked',e=>pick=e.name),pick)",
        )
        assert result == "waiting"
        sheet(index, control, True)
        send("debug?endSheets=1")
        sheet(index, control, False)
        assert evaluate(index, "pick") == "AbortError"
        if sibling:
            assert_key(1 - index, "afterPickerAPI")
        after = status(index)
        assert after["focus"] == control and after["receipts"] == initial["receipts"]
        assert after["selected"] == initial["selected"]
        assert after["active"] == initial["active"]
        assert other == status(1 - index)
        print(
            "PASS", after["recipient"], "File System Access", control, "AbortError and no delivery"
        )

    def assign(index, control):
        select_recipient(index)
        tree = trees[index]
        # The same basenames in both trees have different synthetic contents.
        # The sibling Drafts-old folder must never appear in these results.
        files = [tree / "Notes/same.txt", tree / "tag.txt"] if control == "many" else [tree]
        initial = status(index)
        other = status(1 - index)
        assert evaluate(index, f"({control}.focus(),document.activeElement.id)") == control
        obj = cdp(index, "Runtime.evaluate", expression=control)["result"]["objectId"]
        cdp(index, "DOM.setFileInputFiles", objectId=obj, files=list(map(str, files)))
        source = (
            files
            if control == "many"
            else [tree / "tag.txt", tree / "Notes/same.txt", tree / "Notes/Next/same.txt"]
        )
        expected = [
            [p.name, "" if control == "many" else str(p.relative_to(tree.parent)), p.read_text()]
            for p in source
        ]
        expect_receipt(index, initial, "change", control, expected)
        assert other == status(1 - index), "Selection affected the other recipient"
        sheet(index, control, False)

    def drop(index, path):
        if sibling:
            assert_key(1 - index, "beforeDrop")
        initial = status(index)
        other = status(1 - index)
        # Explicit destination. The last cancelled sheet may have returned
        # the keyboard to the sibling, which should not receive these files.
        start = send(f"debug?dropFile={path}&window={index}")
        wait(start, "dropFile: entered=.* performed=true")
        expect_receipt(index, initial, "drop", "page", [[path.name, "", path.read_text()]])
        if sibling:
            assert_key(1 - index, "afterDrop")
        assert other == status(1 - index), "Drop affected the other recipient"

    with log.open("wb") as stdout:
        child = subprocess.Popen(
            [session["exe"]], cwd=base, env=env, stdout=stdout, stderr=subprocess.STDOUT
        )
    try:
        wait(0, f"pid {child.pid} reads commands from CRA_COMMAND_FILE", 15)
        time.sleep(2)
        launch(0)
        launch(1)
        if sibling:
            # Ask macOS to bring only the disposable child forward once.
            # After this, observe every sheet return without help.
            helper = base / "front"
            subprocess.run(["xcrun", "clang", "-fobjc-arc", "-framework", "AppKit",
                            "-framework", "ApplicationServices", str(suite.parents[2] / "scripts/front-app/front.m"),
                            "-o", str(helper)], check=True)
            assert child.poll() is None
            subprocess.run([str(helper), str(child.pid)], check=True)
        for index in (0, 1):
            for control in ("many", "tree"):
                cancel(index, control)
        for control in ("many", "tree"):
            for index in (1, 0):
                assign(index, control)
        for index in (0, 1):
            for control in ("many", "tree"):
                cancel_api(index, control)
        if sibling:
            print("PASS eight cancelled native sheets retained the other window’s keyboard focus")
        drop(1, trees[1] / "Notes/same.txt")
        drop(1, trees[1] / "Notes/Next/same.txt")
        send("debug?quit=1")
        assert child.wait(timeout=15) == 0
        assert "fault:" not in log.read_text(errors="replace")
        print("PASS two-window browser exited cleanly")
    except Exception:
        for line in log.read_text(errors="replace").splitlines():
            if re.search("window state .*: main|Cra cdp |fault:|reads commands|key window |file picker:", line):
                print(line[:200])
        raise
    finally:
        if child.poll() is None:
            child.kill()
            child.wait()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="pi-picker.") as temp:
        check(Path(temp))
