# Extension picker and permissions

Run from the Pi project root after `bash build-local.sh`. Each browser invocation creates a separate home and uses a named clipboard. Browser input stays inside the test process. All test pages use the local fixture server. The disposable runner enforces the project’s existing performance thresholds.

```sh
suite=Tests/PiAcceptance/pi11-picker
export CRA_APP="$PWD/build/Pi.app"
export PI_TEST_ROOT="$PWD/build/pi11-picker"
bash "$suite/native.sh"
bash "$suite/menu.sh"
```

The native checks cover priority, remapping, repeat, expiry, grid selection and sidebar visibility. The AppKit menu probe runs without a window. It tests each Shift-Command letter separately, including hidden Peek Email, and checks that remapping and clearing release the previous chord.

## Popup and permission regressions

Each case below runs in a fresh profile. Test copies of the extension report the current and last focused tab, badge, document focus and private access. The content script marks the test document when Chromium permits it to run. The server counts popup loads independently of the visible window.

```sh
bash "$suite/browser.sh" pi10-picker-explicit
bash "$suite/browser.sh" pi10-picker-allowed
bash "$suite/browser.sh" pi11-picker-withheld
bash "$suite/browser.sh" pi11-picker-repeat
bash "$suite/browser.sh" site-controls-extension-menu
```

- The explicit case retains the first-press assertion from Preview 10. After a split, unpinning, a profile switch and a return, one user action must open the correct popup exactly once. The original host choice and badge must survive.
- The allowed control keeps host access enabled. It requires one popup load and no additional action.
- The withheld case checks that the original content script was present, access was absent on return and the first press both released the script and opened the popup. It replaces the earlier diagnostic expectation that the popup stayed closed.
- The repeat case closes the first popup, reopens it on the same document, then closes it with another action. It requires exactly two popup loads and only one completion after a grant.
- The menu case compares both pinned and unpinned rows including separators and the Icon submenu. Its expected label is “Remove from Pi”. The reference in `Tests/Scenarios/site-controls-extension-menu.scenario` remains unchanged. The setup checks that only this product name differs. To reproduce the reference’s old wording, run `bash "$suite/browser.sh" pi10-historical-menu`.

## Picker, profile and window coverage

The default browser run executes ten checks including the unmodified hidden-sidebar and two-extension scenarios. The rest of the 31 cases cover keyboard queues, Chromium and WebKit pages, badges, side panels, a restart, split panes, private browsing and Little windows.

```sh
bash "$suite/browser.sh"
bash "$suite/browser.sh" pi10-picker-queue pi10-picker-queue-override pi10-picker-queue-remap
bash "$suite/browser.sh" extension-site-access extension-shared-popup-profile \
    extension-badge-grid extension-little-window-context extension-split-window-context \
    incognito-extension-list little-window-extensions webkit-extension-popups
bash "$suite/browser.sh" extension-shortcut-in-page extension-side-panel-active-tab \
    extension-state-kept toolbar-extension-menu extension-shortcut-popup
```

Two additional controls isolate the first activation. The second fixture removes the popup, keeps the original permissions and counts action callbacks using extension-local storage. The press granting the script leaves that count at zero. A separate press increments it once.

```sh
bash "$suite/browser.sh" pi11-picker-smoke
bash "$suite/browser.sh" pi11-picker-no-popup
```

Each printed output directory contains `build/qa` for assertions and `build/scenarios` for application logs and fixture requests. A scenario result includes the exit status of the separate count checks. Background trials cannot settle physical keyboard timing, every third-party extension’s behavior or visual parity with a foreground Arc window.
