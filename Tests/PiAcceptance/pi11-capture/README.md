# C10 capture sharing

Run these checks from the Pi source root on macOS with the Pi compiler and AppKit.

- `bash Tests/PiAcceptance/pi11-capture/names.sh` checks the Pi Capture prefix in the Library and Save commands. It creates two captures at the same time and confirms both survive alongside an existing file with the old prefix.
- `bash Tests/PiAcceptance/pi11-capture/overlay.sh` verifies five selector signatures against the installed AppKit protocols. This first check creates the Pi delegate without opening the real picker. The next check adds the picker to the existing offscreen Peek and Little Window capture cases. The executable runs with activation prohibited. It uses the actual overlay, filter, button, picker implementation and completion handling. Recording types replace the two sharing services. The harness checks the executable for direct system sharing, pasteboard and URL loading references before it runs.
- `CRA_APP="/path/to/Pi.app" bash Tests/PiAcceptance/pi11-capture/browser.sh` exercises the filter, field focus, cancellation of Save and original menu ordering in the packaged browser. It uses a fresh home, a named test clipboard and a local fixture. No Share action or Messages command is sent to the real app.
- `CRA_APP="/path/to/Pi.app" bash Tests/PiAcceptance/pi10-capture/browser.sh` repeats the eight existing strict browser cases, including Escape, Return, Command-S and validation of the saved PNGs.

The capture menu offers a Share button beside the filter. Typing “Sh” or “Share” and pressing Return reaches the same action. Merely typing must leave the capture in control. The original rows stay in the same order when the filter is empty.

The recorded picker checks one in-memory image against the copied pixels. It exercises dismissal without a choice, individual service cancellation, duplicate callbacks, success, failure, stale callbacks, release of independent sessions and closure of the source capture. The existing fixtures also cover copying, Library entries, failed file writes with retry and separate Messages drafts. These tests do not send data to recipients or evaluate any installed sharing extension’s UI.
