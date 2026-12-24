# Extension picker and profile tests

Run from the Pi project root after building the app with `bash build-local.sh`. Each browser invocation creates a separate home and clipboard name. Browser cases use the app’s local event queue or send the press to the synthetic page renderer. Only the fixture extensions and loopback pages in the disposable profile are used. The disposable copy enforces the project’s existing performance thresholds.

```sh
suite=Tests/PiAcceptance/pi10-picker
export CRA_APP="$PWD/build/Pi.app"
export PI_TEST_ROOT="$PWD/build/pi10-picker"
bash "$suite/native.sh"
bash "$suite/menu.sh"
bash "$suite/browser.sh"
```

The native menu probe sends synthetic events to AppKit’s menu matcher in a process with no windows. It checks every default Shift-Command letter separately, including hidden Peek Email. It also checks a remapped shortcut, clearing it and preserving non-letter and three-modifier assignments.

The default browser run keeps the original hidden sidebar and two-extension picker assertions. It also checks the page event route, explicit browser preference, remapping, site preference, a second press after a page handles the first one, early Command release and Escape. The native checks cover saved priorities, remapping, repeat and expiry, selection wrapping, an empty grid and sidebar visibility.

Additional checks cover Chromium and WebKit pages, access, badges, private windows, and two profiles. The queue checks post simulated keyboard events to Pi’s process. Only the test window receives them.

```sh
bash "$suite/browser.sh" extension-site-access extension-shared-popup-profile \
    extension-badge-grid extension-little-window-context extension-split-window-context \
    incognito-extension-list little-window-extensions webkit-extension-popups
bash "$suite/browser.sh" pi10-picker-queue pi10-picker-queue-remap pi10-picker-queue-override
bash "$suite/browser.sh" extension-shortcut-in-page extension-side-panel-active-tab \
    extension-state-kept toolbar-extension-menu site-controls-extension-menu extension-shortcut-popup
bash "$suite/browser.sh" pi10-picker-withheld
bash "$suite/browser.sh" pi10-picker-allowed
bash "$suite/browser.sh" pi10-picker-explicit
bash "$suite/browser.sh" pi10-picker-repeat
bash "$suite/browser.sh" pi10-picker-access
bash "$suite/browser.sh" pi10-picker-grant
```

The last six cases each use a fresh instrumented copy of the popup fixture. Its popup reports the active page, badge before and after, private browsing permission and document focus to the fixture server. The withheld case adds a marker to the test page from the extension’s content script, so the first press can be tested for a permission grant separately from an opened popup. The allowed case keeps host access enabled before switching profiles and checks the first invocation on return. The remaining four cases change access to When You Click the Extension, with two ways of closing the popup. The first pair closes every observed popup by sending ⌘W to its own window. The second pair uses the generic dismiss action. In each pair the first test requires a single invocation after returning to the original profile. The second test exercises a separate invocation before checking the new popup. These variants distinguish a successfully loaded popup from an older popup that is still visible.

The explicit and access checks deliberately require a popup on the first press even after access has been withheld. They are diagnostic checks. If only the content script runs on that first press, they report a failure. Compare the withheld and allowed checks to identify where access took effect.

The test runner prints each output directory under `build/pi10-picker`. See `build/qa` inside that directory for assertion outcomes and `build/scenarios` for browser logs and fixture requests. Background tests cannot verify physical keyboard timing, a real user’s extension setup, or the foreground appearance of a corresponding Arc window.
