# First-launch audit

Run `CRA_APP="$PWD/build/Pi.app" python3 -IBS Tests/PiAcceptance/pi17-network/first_launch.py` on macOS with a local ad hoc Pi build. The launcher checks the bundle and signature, uses a disposable home and empty Pi store and removes its raw Chromium NetLog. It prints hostnames and job outcomes only. The test starts no account session.

The run asks Chromium to fail external DNS lookups, waits ten seconds, then navigates to a loopback control page. The control must load and appear in the same trace. The strict check fails if a Chromium HTTP, HTTPS or WebSocket job started before the first navigation. A failing lookup is still an attempted request. This is intentionally a diagnostic run, independent of the release test suite.

The DNS setting applies to Chromium's resolver in this process only. It cannot demonstrate how the app behaves on an unrestricted network. It does not cover native URLSession, Spotlight, Sparkle, other macOS services, a later timer or every helper. The closed test session does not disable browser protection or component updates.

The report groups repeated requests by destination, known endpoint family and result. Unknown paths remain unclassified. The field names describe the observed URL pattern alone. They do not prove which feature initiated the request or whether the service received any data.
