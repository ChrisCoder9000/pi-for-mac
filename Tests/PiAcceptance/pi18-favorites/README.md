# GitHub live folder sign-out and recovery (U18 and B32)

Run `bash Tests/PiAcceptance/pi18-favorites/run.sh` from the repository root on macOS with the same Swift toolchain used by `scripts/test-pi-live-sessions.sh`.

The fixture copies the bundled GitHub plug-in unchanged into a disposable resource directory. It exercises the real plug-in host, session bridge, refresh queue, access tokens and manager. An isolated sidebar records every attempt to apply results. The engine substitute accepts only GitHub-shaped input and constructs a new request to a literal IPv4 loopback address. It discards headers, cookies, credentials, query and profile information. The local server supplies synthetic dashboard, signed-out and rate-limited responses. The substitute declines automatic redirects so that production session code decides whether another request is allowed.

The tests check a successful refresh, a held response across revocation and reapproval, a sign-out followed by an old success, login redirects, rate limits and recovery. They also check that a fallback search cannot publish empty rows after sign-out, that additional filters stop on a definitive sign-out or rate limit, and that a failed SSO check cannot publish a partial dashboard.

Also run `scripts/test-pi-preview-profiles.sh`, `scripts/test-pi-live-sessions.sh`, `scripts/test-pi-live-refresh.sh`, `scripts/test-live-calendar-lifecycle.sh` and `scripts/test-live-folder-plugins.sh` for the preview switches, stalled redirects, retry timing, hidden-page cancellation, provider fixtures and script processes.

The network boundary is a substitute. The held request deliberately finishes after permission is revoked. These checks cover rejection of its result and prevention of further work. They do not prove that Chromium aborts an in-flight network operation, that a real provider ends a cookie session, or that sign-out detection works before a provider returns a recognizable response.
