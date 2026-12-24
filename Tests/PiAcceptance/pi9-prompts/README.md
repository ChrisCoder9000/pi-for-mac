# Consent dispatch rehearsal

Run `bash Tests/PiAcceptance/pi9-prompts/run.sh --models` from the source root. Without `--models` the script runs only the synthetic dispatch rehearsal. A temporary directory under `build` holds the executable and isolated home. The script reuses the repository's compiled CraCore harness.

## Scope

The assembler copies the production permission queue, page close and unload handlers, the Little Window permission extension, WebKit media decisions, recording state transitions, tab sharing and Site Settings actions into a temporary Swift file. Only Foundation and CraCore are imported. The browser, windows, prompts, device authorization state, playback UI and blocker storage are recorders. The fixture supplies tab visibility and a reduced runtime registry. It runs the normal main-queue callbacks for deferred answers and handoffs.

The rehearsal exercises overlapping requests, active and waiting tab closure, stale replies after switches, repeated requests, reused tab identifiers, late window closes, navigation withdrawal and Private Browsing redaction. It checks all four simulated microphone and camera authorization states independently. The site decision reaches the engine while a restricted or denied requested device keeps the local blocker denied. No real device is probed.

The Site Control Center sends 48 synthetic addresses through both its Peek and new tab actions. The sequence visits a default origin, an explicit default port, two different non-default ports, the first non-default port again and the default origin again. It uses HTTP and HTTPS with DNS, IPv4 and two IPv6 hosts. The test checks the exact decoded settings origin and excludes paths and queries.

The optional model pass runs the repository's permission wording, queue policy, WebKit fallback, Site Settings, call state and Chromium toolbar bubble tests in a disposable Swift package against the same CraCore library.

## Limits

Recording a settings destination does not exercise Chromium's site permission database. The native picker, a rendered indicator, macOS permission dialogs and actual device access are outside the rehearsal. It emits a GAP line for those boundaries even on success. A successful exit confirms the simulated behavior only.
