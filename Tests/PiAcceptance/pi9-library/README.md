# Download tray and Library

From an isolated test checkout with a local build, run these checks.

```sh
bash Tests/PiAcceptance/pi9-library/native.sh
CRA_APP="$PWD/build/Pi.app" bash Tests/PiAcceptance/pi9-library/browser.sh
```

The native check compiles the service, row menu, drag code and private pasteboard writer. The test records the Finder URL and simulated recycle cancellation without opening Finder or deleting a real file. A synthetic mouse event produces the native drag item. No operating-system drag-and-drop destination is involved.

The browser check saves a fixture image from a local page in a temporary home. It verifies the actual drag preview, the file and image offered as one pasteboard item, an external rename, the restored file in the picture preview, and hiding it through the preview. It compares the bytes after relaunch. The screenshot check injects a Spotlight result and exercises the Media opt-in. The script prints the location of its temporary files and logs.
