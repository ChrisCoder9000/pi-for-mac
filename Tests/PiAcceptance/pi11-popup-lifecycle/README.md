# Popup ownership and shutdown

From the project root, run `bash build-local.sh` first. The suite uses copies of synthetic extensions, a local fixture server, a disposable home and a named clipboard. Browser commands target the test process. Each case must pass both the standard scenario runner with strict budgets and the checks on its final logs.

```sh
export CRA_APP="$PWD/build/Pi.app"
export PI_TEST_ROOT="$PWD/build/pi11-popup"
bash Tests/PiAcceptance/pi11-popup-lifecycle/run.sh
```

Pass a case name after `run.sh` to run it separately.

| Case | What it checks |
| --- | --- |
| `pi11-popup-replace` | Switch profiles while a shared extension’s popup is open. Invoke it on a page where site access is withheld. Require one grant completion and one popup load with the original profile’s badge and active tab. |
| `pi11-popup-quit` | Quit while a regular popup is still open. |
| `pi11-popup-private-quit` | Check that the private window excludes the extension, then quit with the original popup open. |
| `pi11-popup-private-closed` | Close the popup first. Teardown must leave it closed. |
| `extension-popup-close-reason` | Opening another window moves focus and closes the previous popup. |
| `extension-popup-press-only-closes` | The first row press dismisses the popup. Only the next one changes tabs. |
| `quit-leave-site` | A page with an unsaved draft cancels quitting twice and remains usable. |

The lifecycle log records successful detachment only in a scripted browser. It contains neither an extension identifier nor a profile or page address. Each case prints its replacement and termination counts. If focus has already closed the previous popup before the next extension command, the test requires zero replacements and reports that the operating system closed it. That run does not demonstrate the replacement branch. A run with a prior popup still showing must record one replacement before the grant completes.

For the original mixed-profile test with generic dismissal, use `bash Tests/PiAcceptance/pi11-picker/browser.sh pi10-picker-access`. Its counterpart `pi10-picker-explicit` closes each popup with its own keyboard target. A visible popup alone cannot establish that the active profile’s popup was loaded. Both cases verify the exact page requests.
