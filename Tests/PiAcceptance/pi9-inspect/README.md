# Developer tools in split panes

From the repository root, choose the app and an output folder. The runner creates a private home, fixtures, and test output for each invocation.

```sh
CRA_APP="$PWD/build/Pi.app" PI_TEST_ROOT="$PWD/build/check-inspect" \
  bash Tests/PiAcceptance/pi9-inspect/browser.sh
```

Pass scenario names to run a subset. Run the keyboard check as a release gate with

```sh
PI_REQUIRE_FOCUS=1 CRA_APP="$PWD/build/Pi.app" PI_TEST_ROOT="$PWD/build/check-inspect" \
  bash Tests/PiAcceptance/pi9-inspect/browser.sh pi9-inspect-left pi9-inspect-right
```

The mirrored fixtures set Inspect to Prefer Pi. They generate a distinct console marker and network request on the other page, drive the selected page’s picker with local protocol events, and read the selected DOM node, document, console model, and network log from the actual DevTools frontend. They check ⌥⌘C, ⌥⌘J, ⌥⌘I and ⌥⌘U. The Network test dispatches the developer bar action. Each run also records the first responder after close and sends Z only to an already focused renderer. A missing key is printed separately as UNVERIFIED and makes the strict invocation fail.

The detached owner fixture checks both the exact tab list and helper cleanup after closing the inspected tab. Existing scenarios cover resize handles, dock placement, the Little Window, and Peek. These run without a screen capture, foreground activation, display changes, or system input.
