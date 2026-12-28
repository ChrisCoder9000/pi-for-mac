# Settings layout and focus

Run from the repository root on macOS with a disposable debug build.

```bash
bash Tests/PiAcceptance/pi18-settings/run.sh /tmp/pi-settings-evidence
python3 -IB Tests/PiAcceptance/pi18-settings/browser.py build/Pi.app /tmp/pi-settings-evidence tr
python3 -IB Tests/PiAcceptance/pi18-settings/browser.py build/Pi.app /tmp/pi-settings-evidence en
```

Use a fresh output directory. The native harness adapts the existing Pi 14 keyboard checks. It compiles the
production Settings window, toolbar, focus handler, preference rows and five
real sheet views against a synthetic store. It attaches each body to an
invisible AppKit sheet. Events are constructed and delivered only to that
process, which cannot activate or access the network. The CodeEditor
substitute is not exercised by the Quick Actions URL view. The harness
does not edit accounts, save aliases, install extensions or invoke system
file pickers. Its host snapshots have transparent controls and serve as
layout evidence only. They are unsuitable for visual parity comparisons.
The fixture also checks the generated search entries for the pin and Google
translation rows, plus the CloudKit, iCloud Drive and unavailable states.

The browser probe uses a temporary home, profile, pasteboard and mock cloud.
It navigates all 21 pages through existing debug actions and checks the
production row-fit measurements, 684 × 650 pt Classic window and return
to the account tab after reopening. Every destination must report rows. The minimums include three icon rows,
eleven preview controls and one hundred shortcut rows. A row-fit failure reports the exceeded line or image budget. Text
that wraps over budget may still be readable. The release build needs debug commands
enabled to run this check. The browser smoke test is sequential and does not
exercise keyboard events, the foreground app, or external accounts. No Arc
session is launched.
