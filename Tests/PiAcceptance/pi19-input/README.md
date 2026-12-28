# Offline scroll ownership checks

Run `bash Tests/PiAcceptance/pi19-input/run.sh` from the repository root on macOS. This compiles the existing sidebar monitor, list routing, Peek shade and Peek swipe handlers against the real CraCore decisions. A Swift test host supplies a synthetic window, sidebar bounds, preference values, close responses and haptic counter. The event monitor is a locally invoked closure. No app, real monitor or real input is needed.

The cases cover swipe cancellation above the dismiss threshold, stale momentum after an interrupted swipe, ownership changes between the sidebar, a Peek and a child window, natural and reversed scrolling, and suppression during close or settle. They exercise the routing code after the simulated event target is chosen. Physical event delivery, Chromium’s behavior and Arc’s runtime still require separate verification.

For the keyboard case, run `bash scripts/test-pi-shortcuts.sh`. Two synthetic Arc v1 records claim the same Shift-Command-N binding found in Arc’s menu. The test checks cancellation, explicit selection, persistence, conflicting reassignment and undo.
