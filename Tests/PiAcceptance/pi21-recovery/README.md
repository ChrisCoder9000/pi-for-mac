# Undoing sidebar and archive imports

Run these commands from the repository root on macOS with Xcode tools.

```sh
bash Tests/PiAcceptance/pi21-recovery/run.sh
bash scripts/test-pi-migration-recovery.sh
bash scripts/test-pi-document-transaction.sh
bash Tests/PiAcceptance/pi9-recovery/run.sh
bash scripts/test-pi-selected-sync.sh
bash scripts/test-cloud-sync.sh
```

The first suite uses the production sidebar checkpoint, persistent store and AppKit confirmation in a disposable home. Its window is transparent and offscreen. The harness clicks the sheet’s own buttons without system-wide input. It deliberately stops its own test process after each of three writes and reopens the store in a separate process.

| Interruption | What the next process must do |
| --- | --- |
| The local journal was saved | Use the approved target and verify the imported archive entries before removing them. |
| Archive removal reached disk | Recognize the completed removal, then restore the sidebar. |
| Sidebar replacement reached disk | Verify both documents and finish cleanup without replaying the changes. |

The expected outcome is identical to an uninterrupted undo. The unrelated Space rename, the edited split pane, its intentional duplicate, its folder and its profile survive two more offline launches. Other imports and their archive entries disappear. A prior archive record and the synthetic input survive. Folder and Space edits retain their contents. An edited shared Favorite remains in the original container. An invalid approval, moved pane, edited archive entry or subsequent sidebar edit prevents replacement. The confirmation shows aggregate counts only.

The local folder service must publish no manifest while recovery is pending. Other checks cover the selected-copy service and an in-memory cloud transport. These fixtures never use a real CloudKit account. A completed sync from an earlier session cannot be recalled.

This checkpoint applies to recoverable sidebar and archive imports. Already delivered Chromium history, active extensions, shortcuts and credential transfers have separate lifecycles. Pending recovery requires a deliberate **Undo Last Sidebar Import** action in Pi.
