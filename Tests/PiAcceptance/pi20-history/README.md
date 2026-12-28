# Individual visits and interrupted history imports

Pi offers **Individual visits** as a separate choice for each selected source profile. It reads actual timestamps from Chromium visits or Firefox and Zen places. Aggregate counts never stand in for missing events. **Archive → Imported History** opens the current regular profile’s searchable, paginated timeline. It includes a per-batch undo menu. The local timeline stays separate from Chromium’s own URL totals and from Command Bar suggestions.

## Store and menu checks

Run these in the repository on a Mac with Xcode tools. They use generated files and temporary data directories.

```sh
bash Tests/PiAcceptance/pi7-import/run.sh
bash Tests/PiAcceptance/pi9-recovery/run.sh
bash Tests/PiAcceptance/pi10-keys/run.sh
```

The store tests terminate their own temporary Swift processes during a local visit transaction and during the second aggregate batch. They use real SQLite files and a controllable Chromium callback. They verify cold recovery, repeated visits at one timestamp, selective undo, filtering of pending profiles, backup deletion and per-profile isolation. The menu matrix uses a recording target and verifies the new action starts unbound in both layouts.

The import queue’s **Stop** action revokes all remaining batches for that job. Pi sends up to 499 URLs per statement, awaiting each acknowledgement before sending the next one. Chromium may finish a statement it already opened. Pi leaves previously delivered URLs in place because a matching URL alone cannot establish who owns it. A targeted privacy clear removes matching rows from future batches and retry copies, including during an open SQLite read.

## Chromium handoff check

Use an ad hoc development build outside Applications. Set `CRA_APP` to that exact bundle. A signed-in desktop is required. This test opens disposable background browser processes and terminates one deliberately.

```sh
CRA_APP="$PWD/build/Pi.app" python3 -uIS Tests/PiAcceptance/pi20-history/interrupt.py
```

The script verifies the local bundle ID and ad hoc signature and isolates the data root, home, downloads, clipboard and source folders. All visited pages are inline data. External hostname resolution is blocked. No user browser is selected or quit. The script waits until a Chromium history query returns the first marker but not the last while the job remains queued. It stops only the child it started. It then resumes the same profile, repeats the approved data with one new Work URL and relaunches again. It checks Chromium’s databases read-only after each orderly exit.

Passing this check establishes recovery of the aggregate handoff. Chromium still stores a single visit per imported URL. A Chromium handoff already underway cannot be reversed by Pi’s local timeline controls.

The handoff keeps the original positive-acknowledgement queue file with a private `.uncommitted` suffix until the Chromium loop has shut down. The script checks this state during an interrupted delivery and checks that clean shutdown removes it. No user browsing database is opened for writing by the test.
