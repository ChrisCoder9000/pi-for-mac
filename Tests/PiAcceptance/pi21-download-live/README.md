# B10 direct controls with two Chromium profiles

Use the isolated ad hoc Pi.app from the Chromium rebuild. The browser test requires a logged-in macOS desktop. It runs in the background with temporary storage and a named test pasteboard.

```sh
CRA_APP="$PI_APP" python3 -IBS Tests/PiAcceptance/pi21-download-live/run.py
```

The default run checks two successful transfers, cancellation of the second transfer, cancellation with the profiles in reverse order and two downloads in a shared folder. Add `--case both`, `--case cancel`, `--case cancel-reverse` or `--case shared-folder` to run a single case. The shared folder starts with an existing report. Both downloads must pick distinct numbered filenames without changing that file.

The test quits as soon as the terminal rows appear. Keep that timing so a pending download list write lost at shutdown fails the test. The complete run is also part of `scripts/pi-chromium.py verify`.

Each profile requests a different 256 KiB payload named report.bin. The loopback server holds both responses at 25 percent. Pi's row commands must pause and resume the second item while the first keeps its original state. In the cancellation cases the first item must still finish. After Pi quits, the test reads both Chromium History databases to require equal raw IDs, different GUIDs, and the expected source and outcome for each profile. It also checks the exact files and the owners in Pi's saved download list. The previous pi9-browser suite expects the old bridge to block direct controls on collisions.

To check the loopback server and fixture setup without launching Pi, run the following command. This step does not verify Chromium.

```sh
python3 -IBS Tests/PiAcceptance/pi21-download-live/run.py --fixture-only
```
