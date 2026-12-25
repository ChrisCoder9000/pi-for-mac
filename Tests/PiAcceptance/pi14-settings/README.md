# Settings keyboard and focus checks

Run `bash Tests/PiAcceptance/pi14-settings/run.sh` from the repository root on macOS with a graphical session. The harness compiles Pi’s Settings window and navigation, both toolbars, the sheet button style and the profile label. It uses a temporary home, an in-memory store and transparent offscreen AppKit windows.

- Cycle forward and backward through all eight Classic sections and all ten Expanded sections using Control-Tab and Control-Shift-Tab. Follow each loop with the Left and Right arrows.
- Check that unrelated modifiers, an active shortcut recorder, a Settings search and an attached sheet leave the selected section alone.
- Exercise two timings for closing an AppKit sheet. The binding changes before the first sheet detaches and after the second one detaches. Compare the first responder’s frame to each originating button and press Space once.
- Measure a short and a long profile name at the list’s available width, along with a narrow preference row.

The sheet controls and data are synthetic. This test checks the shared behavior. It does not open the individual account, network or file workflows. Run `bash scripts/test-pi-classic-settings.sh` for the separate window size, destinations and artwork checks.
