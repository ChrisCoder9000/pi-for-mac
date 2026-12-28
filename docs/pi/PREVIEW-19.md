# Pi Preview 19 development checks

This is a local development milestone. The tests below use the ad hoc build and disposable profiles. They do not update a signed installation or publish a feed.

## Startup

The first-run panel can preview a local sidebar before Chromium opens the profile. Return confirms the chosen action. Escape starts empty. The browser rechecks profile ownership when the panel closes and verifies the approved sidebar revision before committing it.

Pi omits Google account-list requests when no Google sign-in cookies are present. The browser starts without the optional Chromium AI omnibox feature and supplies an empty catalog for Chromium model downloads. Sites that require those Chromium models can lose access to them. Pi's separate local providers are unaffected. The pinned bridge reads these options from the process argument list, so Pi re-executes the same binary once before creating AppKit objects. A later framework with a native options API can remove that step.

Use the [network audit](../../Tests/PiAcceptance/pi17-network/README.md) to measure both a fresh profile and a profile with onboarding already acknowledged. The second test still counts automatic encrypted DNS probes as failures. Keep this distinction in release notes. The audit never treats failed DNS resolution as evidence that no request started.

## Local regression checks

Set CRA_APP to the absolute path of the ad hoc Pi.app. The gesture, diagnostics and archive tests use synthetic data. The Arc timeline comparison needs the installed Mac app's resources. The upload test uses a virtual display.

    bash Tests/PiAcceptance/pi17-network/defaults.sh
    bash Tests/PiAcceptance/desktop-checks/launch.sh
    bash Tests/PiAcceptance/pi14-import/read-scope.sh
    bash Tests/PiAcceptance/pi11-spaces/run.sh
    bash Tests/PiAcceptance/pi11-spaces/inactive.sh
    bash Tests/PiAcceptance/pi19-input/run.sh
    bash Tests/PiAcceptance/pi19-arc/run.sh
    bash Tests/PiAcceptance/pi19-diagnostics/run.sh
    bash scripts/virtual-display.sh 1728 1117 2 -- bash Tests/PiAcceptance/pi16-upload/run.sh

Run the [other window focus modes](../../Tests/PiAcceptance/pi16-upload/README.md) separately. An inactive screen or another browser test can prevent the initial window from becoming key. The stricter case requires two consecutive native observations before and after each cancellation.

The [print fixture](../../Tests/PiAcceptance/pi19-pdf/README.md) checks native file-only destinations and repeated saves. A physical Finder drag, Chromium's interactive PDF menu, real trackpad input, live signed-in Arc and independent signed installation still require separate testing.
