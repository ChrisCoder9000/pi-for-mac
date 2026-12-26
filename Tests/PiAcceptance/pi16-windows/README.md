# Window and session checks

Use a local ad hoc Pi build. Run `./build-local.sh` first or point `CRA_APP` at a local development bundle. The tests use disposable homes, profiles and fixture pages. They do not need a signed-in browser or an import from a real profile.

## Session recovery

```sh
python3 -IS Tests/PiAcceptance/pi16-windows/session.py
```

The test creates ordinary windows on two profiles, navigates twice in the second and opens a private window. It stops only the child it launched, without waiting for quit-time saves. Two relaunches check the Space, selected tab, profile, sidebar state and history. It repeats with window restoration disabled. The private page must stay out of the saved sidebar and restored list.

## Foreground checks

Use an idle, unlocked test Mac. These tests use macOS focus, full-screen Spaces and real pointer events. The virtual display disappears after each invocation. The event driver checks window ownership before clicks. Run these invocations one at a time. Avoid running unrelated window-order tests during a full-screen transition.

```sh
bash scripts/virtual-display.sh -- bash Tests/PiAcceptance/pi16-windows/run.sh
bash scripts/virtual-display.sh -- python3 -IS Tests/PiAcceptance/pi16-windows/session.py --overlay
```

The first command runs eight cases. Pass individual names to `run.sh` to narrow the selection. It renders fixture pages, drives window handoff, checks a leave-page warning, enters and leaves full screen and replays the sidebar menu, rename and drag. The menu and rename cases use a simulated pointer location and sample the viewport, scroll offset and resize events. Drag uses real pointer motion and checks the native content frame and selected row.

The second command starts a separate AppKit test host on the temporary display. It waits for the host to own a full-screen Space before sending a routed link through Pi's test command file. It checks the Little Window's URL and activation flags and uses WindowServer geometry and ordering to confirm the panel is above the host. The helper does not record screen contents.

## Focus across windows and displays

Run these commands separately with the foreground setup above. Each creates its own profile, browser and temporary display. The DevTools checks confirm the rendered page’s actual device pixel ratio.

```sh
bash scripts/virtual-display.sh -- python3 -IBS Tests/PiAcceptance/pi16-windows/order.py
bash scripts/virtual-display.sh -- python3 -IBS Tests/PiAcceptance/pi16-windows/cards.py
bash scripts/virtual-display.sh 1728 1117 1 -- python3 -IBS Tests/PiAcceptance/pi16-windows/tools.py 1
bash scripts/virtual-display.sh 1728 1117 2 -- python3 -IBS Tests/PiAcceptance/pi16-windows/tools.py 2
bash scripts/virtual-display.sh -- python3 -IBS Tests/PiAcceptance/pi16-windows/player.py
```

- `order.py` compares the actual front-to-back window numbers and bounds before and after a second Pi enters full screen. It includes a control without sidebar interaction. AppKit can order off-Space windows differently while neither window is on screen.
- `cards.py` moves the pointer into preview cards and clicks recent pages, compose mail and create event actions. Fixture actions log their destinations locally. It checks that the original browser window remains key.
- `tools.py` resizes the inspector and tests page and inspector focus in full screen, docking on two sides, detaching twice, closing with ⌘W, Little Pi and closing the owning tab. The shortcut is a queued keyboard event routed to the inspector.
- `player.py` uses a silent video and an independent full-screen host. It checks overlay visibility and double-click return, including the key window before and after host exit. It fails if the video returns inline but macOS stays on the other app’s Space.

## Related scenarios

```sh
./test-local.sh floating-sidebar-behind-stays-behind floating-sidebar-reveal-on-time floating-sidebar-plus-menu-keeps
./test-local.sh tear-off-profile new-window-sidebar blank-window-profile blank-window
./test-local.sh empty-window-card sidebar-empty-held-open page-corners-one-radius
./test-local.sh restore-windows-off session-restore-no-duplicates page-history-relaunch
./test-local.sh little-window-activates-on-desktop little-window-history little-window-back-button little-window-find
```
