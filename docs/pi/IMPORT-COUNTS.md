# Review import counts

Open **Review counts…** in browser import or **Counts…** in a recovery preview. Pi can combine counts from browser import, sidebar recovery, document recovery, window workspaces, local files and shortcuts.

1. Make your selections and open the counts. **Cancel** returns to the preview.
2. Choose **Keep this preview** to remember the counts until Pi quits. This replaces any earlier counts from that tool. Change your selections and keep a new preview to update them.
3. Review another tool and choose **Include earlier previews**. Pi labels each earlier section. Check whether those earlier choices are still the ones you want.
4. Choose **Save counts…** to write the displayed text to a file. **Clear kept counts** drops the earlier previews from memory. It leaves files you already saved alone.

Each tool applies its own changes separately. Reviewing, keeping and saving counts do not start an import.

## Reading the report

- Each category has its own unit. A Space can contain multiple links. An extension package can have several profile assignments. A document can have several attachment references. Adding these totals together would double-count related items.
- **Counted elsewhere** marks another reference to a shared item within a preview. Separate previews may cover the same records. Pi keeps those sections independent.
- **Excluded** includes deliberate omissions and private or blank windows. **Over limit**, **Unsupported** and **Unresolved** identify different reasons an item cannot be added as selected.
- An unreadable known item still counts as a record. If the reader cannot tell how many records a failed input contained, the report lists the failure separately and marks the record count unknown.
- **Needs confirmation** describes a pending choice. The report cannot establish that an extension is running, that a password was transferred or that a later import succeeded. Only the records exposed to the preview can be counted. Browser history counts URLs.
- Removing a Space can leave independent profile choices enabled. To drop history, extension and other choices for unused profiles, also narrow the selected profiles.

The report contains fixed category and outcome labels, counts and explanatory text. Pi keeps paths, titles, URLs, credentials, prompts, content and error messages out of this report. Counts can still reveal how much data you have. Choose a private destination if you save them. Original archives and other export formats can contain private content.

## Offline checks

Run `bash Tests/PiAcceptance/pi9-recovery/run.sh` to exercise the two-profile fixture. Set `PI_COUNTS_OUTPUT` to an absolute path for a disposable copy of the synthetic report. The fixture uses placeholder credentials and synthetic extension metadata. It lays out the AppKit alerts offscreen, supplies button choices by title, simulates the save panel and compares the written text with the visible review. Run `bash scripts/test-pi-shortcuts.sh` for the shortcut parser and conflict checks.
