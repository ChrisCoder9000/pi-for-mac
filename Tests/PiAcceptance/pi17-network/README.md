# First-launch audit

Run `CRA_APP="$PWD/build/Pi.app" python3 -IBS Tests/PiAcceptance/pi17-network/first_launch.py` on macOS with a local ad hoc Pi build. The launcher checks the bundle and signature, uses a disposable home and empty Pi store and removes its raw Chromium NetLog. It prints hostnames and job outcomes only. The test starts no account session.

The run asks Chromium to fail external DNS lookups, waits ten seconds, then navigates to a loopback control page. The control must load and appear in the same trace. The strict check fails if a Chromium HTTP, HTTPS or WebSocket job started before the first navigation. A failing lookup is still an attempted request. This is intentionally a diagnostic run, independent of the release test suite.

On a new profile the native welcome must be present throughout the idle period without an engine log or Chromium Local State. The test then queues a real navigation. It counts every request from engine startup through the beginning of that navigation, including jobs issued after the command but before the control. It reports subsequent destinations separately.

Run the same command with **--returning** to seed a profile with onboarding already acknowledged. This requires an engine trace during the idle window. It retains the strict failure for *any* job, including automatic secure DNS upgrade probes. The result depends on the system resolver.

The DNS setting applies to Chromium's resolver in this process only. It cannot demonstrate how the app behaves on an unrestricted network. It does not cover native URLSession, Spotlight, Sparkle, other macOS services, a later timer or every helper. The closed test session does not disable browser protection or component updates.

Pi uses an empty [local model catalog](https://chromium.googlesource.com/chromium/src.git/+/main/chrome/browser/optimization_guide/model_execution/optimization_guide_global_state.cc) for Chromium's optional model service. The [manifest delegate](https://github.com/chromium/chromium/blob/main/components/optimization_guide/core/model_execution/manifest_broker/override_manifest_asset_manager_delegate.cc) gets no manifest path and no assets. This keeps Chromium from automatically fetching its own AI models. Pi's separate local providers stay available. Chromium features requiring that catalog may be unavailable. Recheck these defaults, the sign-in cookie gate and the omnibox AI setting on each framework update.

The report groups repeated requests by destination, known endpoint family and result. Unknown paths remain unclassified. The field names describe the observed URL pattern alone. They do not prove which feature initiated the request or whether the service received any data.
