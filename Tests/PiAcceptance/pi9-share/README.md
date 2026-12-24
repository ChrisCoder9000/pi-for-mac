# S12 offline cancellation

From the repository root run these scripts on macOS with the same Swift toolchain used by the app.

- `bash Tests/PiAcceptance/pi9-share/reader.sh` needs Node and an installed Playwright Core with Chromium and WebKit. Set `PI_PLAYWRIGHT_CORE` to an absolute package path if it is outside normal Node module resolution. The harness never installs dependencies.
- `bash Tests/PiAcceptance/pi9-share/quote.sh` exercises the Pi Quote selection controller and action closures.
- `bash Tests/PiAcceptance/pi9-presence/run.sh` covers shared Note and Easel publication and snapshot panels.

The browser test loads the local reader in disposable offline contexts with service workers blocked. It records page requests, download events, object URLs, share attempts and writes to a simulated clipboard. It checks Back to editing and Escape separately for HTML and JSON previews containing a deliberately included sensitive query. Each cancellation must clear the preview and make a stale save action inert. Explicitly saving a redacted JSON copy and writing to the simulated clipboard check that both recorders work. The probe observes the page. Unrelated browser processes and system traffic are outside its scope.

The Swift quote test assembles the actual controller and button closures with inert windows, explicit action dispatch, simulated clipboard and save-panel responses. The system ShareLink is replaced by a payload recorder. Cancelling leaves the review free of file and clipboard side effects. An approved quote still includes its source query string. Review the full URL before copying or sharing. The test does not invoke native destination apps or the macOS share sheet.

A line marked GAP reports an observed limitation. Failed invariants stop the script.
