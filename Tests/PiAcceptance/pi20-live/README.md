# Live Folder replay

Run the following checks on macOS from the repository root. Set `CRA_APP` to an ad hoc local Pi build outside Applications. Browser checks use disposable profiles. The server binds to 127.0.0.1 and never sends traffic to GitHub.

```sh
bash scripts/test-pi-live-sessions.sh
bash scripts/test-live-folder-plugins.sh
bash Tests/PiAcceptance/pi18-favorites/run.sh
bash test-local.sh live-folder-pr-card live-folder-fetch-status live-folder-closed-request-pages
python3 -uIBS Tests/PiAcceptance/pi20-live/transport.py
```

The live-session test runs the real plug-in host and manager with a loopback transport. It checks that an offline hover sends no request before local approval, rejects unreviewed final addresses even on the approved origin and verifies that the six intercepted bodies never reach the plug-in. It also checks the three matching responses with their original statuses and bodies. An explicitly approved redirect in a normal refresh remains covered.

The last test uses Pi’s Chromium `fetchPluginURL` entry point directly. It checks the HTTP status, returned URL, body length and exact sequence of requests when the same dashboard address is loaded before sign-in, after sign-in, after sign-out and after recovery. A cacheable synthetic dashboard and an HTTP-only cookie exercise the real session. No account or personal browser data is involved.

A restricted fetch must return the 302 and resolved destination to the caller. Any automatic request to `/login` fails the full test. A Swift response filter alone cannot prevent an earlier request inside Chromium. Rebuild and recheck the engine before treating this test as passed.

Use `--fixture-only` for a server self-test. Use `--lifecycle-only` to check the cookie and HTTP error sequence separately. Neither command establishes that the engine enforces manual redirects.

The full test also sends a 301 for a GET and 303, 307 and 308 for JSON POST requests. A second listener on a different port must receive zero requests, including GETs converted from POSTs. Pi must report the original status and resolved destination with no redirect body.
