# B12 native file-promise checks

Run `Tests/PiAcceptance/pi17-upload/run.sh` on macOS. Pi sends overlapping simulated drops to three hidden AppKit views. Each uses its own private pasteboard with an `NSFilePromiseProvider` offering an on-demand PNG and no file URL. The check verifies the promised type, both accepted recipients’ pixel colors, rejection of the third drop, and cleanup of a stale promise on the test process’s private drag board.

These checks cover AppKit delivery in memory. The two-window browser checks in `pi16-upload` cover URL-backed drops, multiple-file and folder inputs, and picker cancellation. A trusted browser drop event alone does not demonstrate delivery. In the Pi Preview 17 investigation, Chromium requested both JSON and PNG representations but the synthetic web recipient reported an empty file list. Delivery of URL-less promises to web pages and transfers from Finder still need verification.
