# Native cancellation for U50 and S12

Run `bash Tests/PiAcceptance/pi17-sharing/run.sh` for the offscreen check.
Run `bash scripts/virtual-display.sh -- bash Tests/PiAcceptance/pi17-sharing/run.sh --picker` in an available macOS desktop session for the native check. It requires the temporary display and briefly activates the fixture.

The harness compiles the member-card renderer and both production review views with their native share control. It renders a synthetic card and a quote with query and fragment markers. The only added picker delegate method filters the proposed services down to a test service that fails if invoked. The harness activates the share button in-process, checks the single item, observes a native window on the temporary display, calls AppKit’s picker cancellation API, waits for the dismissal callback, and retries both flows. It checks the global pasteboard change count without reading its contents. The process uses a disposable home and denies outbound IP. The test makes no claim about separate macOS system processes or the delivery behavior of any service.

`bash Tests/PiAcceptance/pi9-share/quote.sh` checks the preview controls, save cancellation and explicit opt-in to full URL details against disposable file and clipboard recorders.
