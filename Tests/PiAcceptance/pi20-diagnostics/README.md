# Reporting after an upgrade

Run `bash Tests/PiAcceptance/pi20-diagnostics/run.sh` from the repository root on macOS. This local Swift check uses a disposable home and denies outbound IP connections during execution. It does not launch a browser, contact a provider or inspect a real profile.

The fixture decodes the twelve combinations of the two historical reporting switches and three crash choices. It compiles the startup, check-in, stats and crash guards from SharingService.swift. It runs both ordinary and forced checks at startup and after successive clock advances of 30 seconds, six hours, one day and one week. It changes the stored preferences between checks.

The test fails if the service registers a timer or observer, touches stored reporting state, counts private data or reaches the dialog or posting boundary. A separate direct call to the instrumented post method for each settings combination has to be counted exactly once and has to decline delivery. Manual TextEdit and dialog presentation are excluded. This isolates Pi reporting from other network sources.

| Source | What to inspect |
| --- | --- |
| Browsing | `pi17-network/first_launch.py` requires a matching, successful local HTTP request in the same trace as the startup check. |
| Pi usage and crash reports | This suite exercises the disabled transport. `pi9-privacy` also compiles the production store with synthetic records. |
| User-requested diagnostics | `pi17-diagnostics` compares the review controls and selected ZIP members. `pi19-diagnostics` checks private-page exclusion, renderer timeout and Task Manager routing. |
| Optional cloud services | `pi9-privacy` checks per-request approval against an in-memory AI transport. CloudKit checks opt-in and signing independently in CloudKitSyncTransport.swift. |
| Engine background activity | The startup test lists requests before and after the first navigation separately. Resolver probes and language-list requests are distinct from the Pi reporting path. |
| Native background activity | Sparkle, URLSession, OS helpers and independent extensions require separate observation. Chromium NetLog cannot demonstrate their behavior. |

The archive can contain unrecognized free text. Inspect each selected file before sharing. The clock in this suite drives only Pi reporting. The test makes no claim about unrelated timers, live permissions, real crash contents or traffic on an unrestricted machine.

## Preview 20 local privacy review

Run the [startup audit](../pi17-network/README.md) with a new profile, `--returning`, and `--warm --idle-seconds 30 --after-seconds 10`. Keep both parts of the trace. A trace that contains no loopback control fails, as does a trace containing any earlier HTTP(S) or WebSocket job.

| Category | Observed behavior | Boundary |
| --- | --- | --- |
| Browsing | The fixture page loads from loopback with HTTP 200 after the first command. All three profiles recorded zero earlier jobs. | No restored tabs or extensions. The native empty window starts Chromium on input. |
| Resolver and language services | On this Mac the longer run recorded eight jobs for doh.opendns.com and one for the translation language list after navigation. | External resolution was blocked. Job counts measure attempts. Automatic Secure DNS stayed enabled. |
| Reporting | The legacy settings matrix produced zero automatic calls to the transport. Twelve positive controls reached the stub. | Covers the check-in, stats and crash service. |
| User exports | Both ZIPs matched the previewed contents of all 13 files. Cancellation and selective exclusions left no rejected data in the results. | Synthetic user, URL, query, tab, crash and profile values. |
| Cloud and AI | An approved synthetic provider request reached the capture transport once. Unapproved and repeated requests were blocked. | No credentials, real provider or CloudKit account used. |
| Background features | A local Live Folder fixture exercised login, denial, rate limiting, logout and recovery. The bundled engine followed a redirect before approval. | See [the strict redirect test](../pi20-live/README.md). Keep this failure open until the rebuilt engine passes. |
| Native services | Sparkle, URLSession, Spotlight and other helper traffic are outside Chromium NetLog. | A separate system-wide trace is needed to evaluate these services. |

The companion checks in `pi9-privacy`, `pi17-diagnostics` and `pi19-diagnostics` cover menu wiring, restored-sidebar logging, performance traces, private-page isolation, Copy App Info, preview and local export. Run `pi18-help-en`, `pi18-help-tr`, `task-manager`, `task-manager-shortcut` and `task-manager-cmd-w` in disposable profiles for browser-level coverage. The Task Manager test ends its own fixture renderer.
