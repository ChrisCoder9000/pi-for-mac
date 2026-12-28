# S21 controlled access and S12 shared document cancellation

Run `bash Tests/PiAcceptance/pi9-presence/run.sh` from the repository root on macOS. Run `bash Tests/PiAcceptance/pi8-presence/run.sh` separately to repeat the interrupted restoration and revision-conflict tests.

The fixture uses the real shared document panel, archive, revision model and separate on-disk libraries in a temporary directory. It reuses the earlier in-memory server, substitutes a clipboard, alert and file panel, and counts attempted service connections. The live cloud service does not link into the executable.

The client panels represent an owner, an editor, and a second device for that same participant. The test pauses a save after the access read and demotes the participant before accepting the write. A server denial must leave the unsent draft local. The test server advances its clock by one day. Activity stays off in this fixture. The panel displays an access snapshot and receives no live activity events. The [activity harness](../pi8-presence/README.md) separately covers opt-in, disconnect and expiry.

The fixture requires expiry and recovery by default. To reproduce the original behavior with an older panel only, set `PI_TEST_ACCESS_BASELINE=1`. That version showed stale names after denial and hid the refresh action. With snapshot expiry available, they require a failed check to clear names immediately and an explicit Check Access Again action to recover the current role. They also verify that expiry hides names without changing permissions or initiating a request. An in-flight response must preserve another document’s unsaved draft and selection. The fixture checks the 60-second default directly and injects a 50 ms lifetime for quick repeated runs. Set `PI_TEST_ACCESS_REALTIME=1` to check the default lifetime after 61 seconds. Set `PI_TEST_DOCUMENTS_SOURCE` to an isolated Swift source copy to check a candidate without editing the application.

The same harness cancels pending publication of a Note and an Easel containing a small captured image, then cancels both snapshot formats for each. It verifies title, query, capture title, filename and thumbnail disclosure for the applicable formats, and blocks local paths and embedded credentials. It checks connection counts, writes, clipboard state and files before exercising separate positive controls. No private account, system clipboard or personal document is used.

A line marked GAP reports an observed limitation. Failed invariants stop the script.
