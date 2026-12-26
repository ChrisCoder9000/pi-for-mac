# Pi for Mac · Preview 16 development build

The local build includes the community fixes for sidebar startup and MCP connections. The published installer and update channel still offer [Preview 15](PREVIEW-15.md).

## Recover a group of documents

Open **Document Recovery**, choose a Pi backup or a compatible folder and review the available Spaces, Notes, Easels and Boosts. Select what to recover and choose **Add copies**. Pi uses the active profile for restored Spaces. Check the preview and review any skipped items. Restored Boosts start disabled.

If Pi closes during a restore, reopen Document Recovery in the original profile. Choose **Resume** to finish from the local checkpoint or **Undo** to remove unchanged copies. Pi protects later edits. After checking the result, **Keep copies** removes the checkpoint and ends the option to undo. If cleanup or undo stops, reopen the panel to finish it.

A checkpoint contains unencrypted copies of selected data, including pictures and Boost code. Store backups privately. New sync rounds wait for a pending restore or undo. Completed changes can sync immediately. Undo works locally and cannot withdraw data already transmitted. Browser history, extension installations and shortcuts still use separate import paths.

## Save a snapshot with pictures

In **Shared Documents**, choose **Review Note Snapshot…** for a saved Note. For a saved Easel, create a local copy, then choose **Export → Review Snapshot…**. Select the pictures to include and edit their descriptions. Review the text, links, picture omissions and size before saving the HTML file.

The file is readable offline by anyone who receives it. It contains still PNG previews up to 420 pixels on the longest side. It stays fixed when the original changes. Keep the original backup if you need full-resolution attachments. Pi links remain text-only.

## Extensions and live content

Pi checks the manifest and saves the approved profile assignment before moving an imported extension into place. Settings shows the registration state. Review the options and site permissions after restarting. Pi skips an existing installation during import. A registration record alone cannot prove that a background worker started.

Live folders and Favorite previews discard stale results and stop follow-up requests when their access ends. A request already sent to a provider may finish.

## Verify the changes

Use a disposable macOS account and synthetic data. Pi still shares the upstream Cra Safe Storage identity. The ad hoc build is intended for local development. See the [build instructions](../../LOCAL-BUILD.md), [capability audit](CAPABILITIES.md) and [extension fixtures](../../Tests/PiAcceptance/pi16-extensions/README.md).

```sh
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

With playwright-core and local Chromium and WebKit binaries available, add `--offline-viewers` to the share test. The browser scenarios run against isolated data. Visual regression checks use saved Pi references. A signed-in, side-by-side Arc comparison remains open.
