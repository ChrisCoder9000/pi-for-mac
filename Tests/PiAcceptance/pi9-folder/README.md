# Folder sync and interrupted pictures

Run `bash Tests/PiAcceptance/pi9-folder/run.sh` from the extracted source tree. The script creates disposable sender and receiver profiles, a shared directory and two tiny, distinct PNG fixtures. It uses the real sidebar store, folder service, manifest code, picture workers and a manual scheduler. No provider, network or iCloud account is involved.

The harness interrupts each direction twice. It stops the complete picture batch after the first local staging write and requires zero visible destination files. It also simulates interruption during publication by completing just the first picture and stopping before the manifest. Each intentional interruption must exit with status 47. Fresh processes verify cancellation, retry, the six payload hashes and replay without duplicate tabs, boards or pictures.

This test explicitly chooses replacement. The separate pi12-sync test exercises Merge Both, including independent local Spaces, settings, private Notes and shortcuts. Selective two-way sync uses a category set chosen on both devices. A fresh process verifies local pictures against the manifest before reusing them. Replay must preserve each picture’s inode and modification date and must never stage a transfer. The independent one-way copy tool retains its own category settings.
