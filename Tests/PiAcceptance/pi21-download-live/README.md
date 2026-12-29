# B10 direct controls with two Chromium profiles

Use the isolated ad hoc Pi.app from the Chromium rebuild. The browser test requires a logged-in macOS desktop. It runs in the background with temporary storage and a named test pasteboard.

```sh
CRA_APP="$PI_APP" python3 -IBS Tests/PiAcceptance/pi21-download-live/run.py
```

Run all cases by default or select one with `--case`.

| Case | Expected result |
| --- | --- |
| `both` | Both transfers finish in their own profile folders. |
| `cancel` | The second transfer is cancelled. |
| `cancel-reverse` | Cancellation follows the targeted row when profile order is reversed. |
| `shared-folder` | Both downloads pick distinct numbered filenames and preserve the original report. |
| `interrupted` | The server truncates B. Only B retries, five times on this Chromium revision. Pi shows failure and A finishes normally. |

The test quits as soon as the terminal rows appear. Keep that timing so a pending download list write lost at shutdown fails the test. The complete run is also part of `scripts/pi-chromium.py verify`.

Each profile requests a different 256 KiB payload named report.bin. The loopback server holds both responses at 25 percent. Pi's row commands must pause and resume the second item while the first keeps its original state. In the four terminal cases the test reads both Chromium History databases to require equal raw IDs, different GUIDs, and the expected source and outcome for each profile. An interrupted, resumable transfer stays out of terminal History. That case checks for an absent final file, the exact content of any retained partial file, and no completion record for B. Every case checks the files and owners in Pi's saved download list. The previous pi9-browser suite expects the old bridge to block direct controls on collisions.

To check the loopback server and fixture setup without launching Pi, run the following command. This step does not verify Chromium.

```sh
python3 -IBS Tests/PiAcceptance/pi21-download-live/run.py --fixture-only
```
