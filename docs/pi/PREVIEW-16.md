# Pi for Mac · Preview 16

Preview 16 adds resumable document recovery, selective folder sync, profile-specific history clearing and fixes for window focus. It also includes community fixes for sidebar startup and MCP connections.

## Install or update

If you use Preview 13, 14 or 15, save your work and let downloads finish. Wait for the sidebar notification or choose **Pi → Check for Updates…**. You can review the notes, download the update and choose **Install and Relaunch**. Open **Help → Release Notes** to read the changes again.

For a new installation or an upgrade from Preview 12 or earlier, quit Pi first. Open the [Apple silicon disk image](https://github.com/ChrisCoder9000/pi-for-mac/releases/download/v0.1.0-pi.16/Pi-for-Mac-arm64.dmg) on macOS 14 or later and drag Pi to Applications. Pi and the disk image are signed with Developer ID and notarized by Apple.

**Use a disposable macOS account with synthetic data.** The engine still shares the upstream Cra Safe Storage identity. Avoid personal passwords, real sessions and sensitive imports. Keep Gatekeeper enabled.

## Review import counts across tools

Choose **Review counts…** in browser import or **Counts…** in a recovery tool. You can keep a preview in memory, combine it with other previews and save the counts without importing anything. Review each section separately because the same items can appear in more than one tool. See [Review import counts](IMPORT-COUNTS.md).

## Choose what to sync

In Sync settings choose **Use a Folder…**. Pick the same categories on both Macs. Pi groups Spaces with tabs, Favorites and profile names. Browser settings, shortcuts and Easels with pictures each have their own switch. For individual Spaces, use **Selected folder copies** for a one-way export instead.

Each combination uses a separate folder. Changing your choices leaves previous copies in place. Review the first merge before accepting it. Pi checks the pictures before publishing a new manifest. A provider may receive some files even when a transfer stops. Stopping sync prevents future transfers and leaves earlier files alone.

## Clear one profile’s data

A time-limited history clear now removes matching address suggestions and archived tabs for the selected profile. If two profiles visited the same address, the other profile keeps its own title, typed count and last visit. Agent history searches honor the profiles the user has allowed. Pi records the last visit for each address and profile in its suggestions, so clearing the latest visit does not restore an older suggestion.

In Privacy settings, check which extension controls the current profile’s proxy. Secure DNS settings indicate when the engine can’t support a change, when an organization manages it and when a requested change didn’t take effect. You can retry or restore the default on an unmanaged profile.

## Work across windows

Detaching Developer Tools a second time gives the inspector keyboard focus. Press ⌘W there to dismiss the inspector while keeping the page open. The same shortcut works in Little Pi.

The floating sidebar stays open while you rename or drag a tab. When you return to Pi after an unexpected stop, the last ordinary window you used receives browser commands. With window restoration off, only that window reopens. Private windows stay out of the saved session.

## Recover a group of documents

Open **Document Recovery**, choose a Pi backup or a compatible folder and review the available Spaces, Notes, Easels and Boosts. Select what to recover and choose **Add copies**. Pi uses the active profile for restored Spaces. Check the preview and review any skipped items. Restored Boosts start disabled.

If Pi closes during a restore, reopen Document Recovery in the original profile. Choose **Resume** to finish from the local checkpoint or **Undo** to remove unchanged copies. Pi protects later edits. After checking the result, **Keep copies** removes the checkpoint and ends the option to undo. If cleanup or undo stops, reopen the panel to finish it.

A checkpoint contains unencrypted copies of selected data, including pictures and Boost code. Store backups privately. New sync rounds wait for a pending restore or undo. Completed changes can sync immediately. Undo works locally and cannot withdraw data already transmitted. Browser history, extension installations and shortcuts still use separate import paths.

## Save a snapshot with pictures

In **Shared Documents**, choose **Review Note Snapshot…** for a saved Note. For a saved Easel, create a local copy, then choose **Export → Review Snapshot…**. Select the pictures to include and edit their descriptions. Review the text, links, picture omissions and size before saving the HTML file.

The file is readable offline by anyone who receives it. It contains still PNG previews up to 420 pixels on the longest side. It stays fixed when the original changes. Keep the original backup if you need full-resolution attachments. Pi links remain text-only.

## Share text on this Mac

The optional [local viewer](LOCAL-VIEWER.md) serves published titles and text on this Mac while its Python process runs. Anyone on this Mac with the address can view the text. Review edits before publishing them at the same address. Revoking the link stops future reads. Previously saved copies remain readable.

## Extensions and live content

Pi rechecks the approved profile, source path, identifier and manifest before installing an imported extension. A successful import preserves the selected profile’s toolbar pins in order. Settings shows the registration state. Review the options and site permissions after restarting. Pi skips an existing installation during import. A registration record alone cannot prove that a background worker started.

Live folders and Favorite previews discard stale results and stop follow-up requests when their access ends. A request already sent to a provider may finish.

## Known limits

Double-clicking a floating video while another app is full screen can put the video back in the page without switching to its desktop. Switch to the Pi window to resume viewing. Some Arc shortcut records need manual review. Finder file promises and combined extension import undo still need verification.

## Verify the changes

Use a disposable macOS account and synthetic data. Pi still shares the upstream Cra Safe Storage identity. The ad hoc build is intended for local development. See the [build instructions](../../LOCAL-BUILD.md), [capability audit](CAPABILITIES.md) and [extension fixtures](../../Tests/PiAcceptance/pi16-extensions/README.md).

```sh
bash Tests/PiAcceptance/pi9-recovery/run.sh
bash Tests/PiAcceptance/pi12-sync/run.sh
bash Tests/PiAcceptance/pi9-folder/run.sh
bash Tests/PiAcceptance/pi12-ui/run.sh
bash Tests/PiAcceptance/pi16-viewer/run.sh
bash Tests/PiAcceptance/pi16-clearing/run.sh
bash Tests/PiAcceptance/pi16-agent-history/run.sh
bash Tests/PiAcceptance/pi16-network/run.sh
bash Tests/PiAcceptance/pi16-activation/run.sh
bash Tests/PiAcceptance/pi16-upload/run.sh
python3 -IS Tests/PiAcceptance/pi16-windows/session.py
bash scripts/test-pi-document-transaction.sh
bash Tests/PiAcceptance/pi16-recovery/run.sh
bash Tests/PiAcceptance/pi8-sync/run.sh
bash scripts/test-pi-shared-documents.sh
bash Tests/PiAcceptance/pi14-share/run.sh
bash scripts/test-pi-live-sessions.sh
bash scripts/test-pi-preview-profiles.sh
bash scripts/test-extension-store-migration.sh
./test-local.sh pi-recovery-panels pi-extension-update pi-extension-future-version pi-extension-routed-popup
bash Tests/PiAcceptance/pi11-visual/run.sh
```

For real window ordering, focus, drag and full-screen checks, use the [isolated display instructions](../../Tests/PiAcceptance/pi16-windows/README.md).

With playwright-core and local Chromium and WebKit binaries available, add `--offline-viewers` to the share test. The browser scenarios run against isolated data. Visual regression checks use saved Pi references. A signed-in, side-by-side Arc comparison remains open.
