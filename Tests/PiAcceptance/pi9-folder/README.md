# Folder sync and interrupted pictures

Run `bash Tests/PiAcceptance/pi9-folder/run.sh` from the extracted source tree. The script creates disposable sender and receiver profiles, a shared directory and two tiny, distinct PNG fixtures. It uses the real sidebar store, folder service, manifest code, picture workers and a manual scheduler. No provider, network or iCloud account is involved.

Two child processes stop deliberately after writing the first picture. Each uses exit status 47, which the driver accepts only at those steps. The driver retries using new processes, validates the manifest and all six payload hashes, and checks that repeated applications do not duplicate the tab, board or pictures. The test also cancels a preview and confirms that a subsequent process still has its local Space.

## Known replacement behavior

In **Settings → Sync**, the **Use the sidebar from your other Mac?** prompt offers two replacements. **Use That Sidebar** replaces this Mac’s sidebar, settings and shortcuts. **Replace It with This Mac’s** writes the local sidebar to the synced folder. If both sides have work to keep, choose **Cancel**. The test confirms that Cancel leaves both sides intact. Keep separate backups before choosing a replacement.

**Selected folder copies** is a separate, one-way export. Its category choices do not constrain full folder sync. Run `bash scripts/test-pi-selected-sync.sh` to test the 255 category combinations. A line beginning with GAP records an unfulfilled merge guarantee even when the interrupted-copy checks pass.
