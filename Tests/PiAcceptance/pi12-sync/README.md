# S04 first-pair folder sync

Run from the Pi source root on macOS with Xcode's Swift compiler.

```sh
bash Tests/PiAcceptance/pi12-sync/run.sh
```

A standalone copy of this folder also accepts `bash run.sh /absolute/path/to/Pi`. The script uses the production store harness's compiler inputs and shared CraCore build cache. It creates two disposable app homes, a local provider folder and a test executable. The script removes these on exit.

Studio publishes two generations of a sidebar with an Easel picture. Laptop brings its own Spaces, web tabs, private Note, shortcut choices and download location. Each launch uses a new process. The fixture checks cancellation, an unanswered preview across relaunch, revised data on either side, malformed shortcuts, an incomplete publication and a failed picture transfer. The service logs a picture error during that deliberate interruption.

After approval, the fixture verifies the saved identity of each Space and tab, the shortcut conflict outcome, the picture bytes and all published hashes. Both devices poll the merged bundle again after restart. A duplicate write fails the test.

This exercises the folder service below the Settings UI. All URLs are synthetic. No browser windows, accounts or network providers are required.

A final pairing starts with identical Spaces and changes one shortcut. The test checks the new manifest’s parent, verifies that preparing the picture leaves the old manifest untouched and checks all published bytes after three additional polls. The other process must receive the new shortcut without duplicating any Space.
