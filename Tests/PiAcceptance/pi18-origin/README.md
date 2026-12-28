# Split-pane origin tests

Run with a local test build of Pi on macOS and Xcode.

    CRA_APP=/path/to/Pi.app bash Tests/PiAcceptance/pi18-origin/run.sh

Set PI_TEST_ROOT to keep the private test stores outside build. The runner uses a fresh home, loopback-only browser destinations, background Pi processes, synthetic debug commands and no physical clicks. Choose panes or invalid as an argument to run one case.

The panes case installs a copy of the bundled Commands fixture. Its existing 127.0.0.1 content script gets a DOM marker in the temporary copy. A second pane follows a 302 from 127.0.0.1 to localhost on the same ephemeral port. The test checks both Site Controls addresses, settings Peek URLs and notification refusals. It checks extension execution on the permitted host only, clears the destination cookie, and checks that local storage and the source cookie remain.

After each Site Settings Peek closes, the case asserts the complete split order, selected pane, actual page URL and origin on the subsequent notification request. It sends no manual focus correction. The final Next Split Pane action must switch from the left pane back to the right.

The invalid case runs an untrusted, self-signed HTTPS endpoint on 127.0.0.1. It checks the warning, Not Secure badge, active URL and unaffected sibling. The server must see no HTTP request. No certificate exception, trust change or warning override is used. A separate local check parses the same certificate, checks the production model and verifies that the chain is eligible for the macOS sheet. By default this check stops before presenting the sheet. Use the temporary display command below to open the native sheet twice, cancel it and verify overlay cleanup in an isolated test window.

    CRA_APP=/path/to/Pi.app bash scripts/virtual-display.sh 1728 1117 2 -- bash Tests/PiAcceptance/pi18-origin/run.sh invalid
