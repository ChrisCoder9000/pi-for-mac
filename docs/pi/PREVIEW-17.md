# Pi for Mac · Preview 17

## Install or update

On Preview 13 through 16, open Pi from Applications and choose **Pi → Check for Updates…** or wait for the sidebar notification. Save your work, review the changes and select **Install and Relaunch**. Open **Help → Release Notes** to read the changelog again.

For a new installation or Preview 12 and earlier, quit Pi and open the [Mac installer](https://github.com/ChrisCoder9000/pi-for-mac/releases/download/v0.1.0-pi.17/Pi-for-Mac-arm64.dmg). Drag Pi into Applications. Requires Apple silicon and macOS 14 or later. Apple notarized the app and disk image. Keep Gatekeeper enabled.

Use a disposable macOS account with sample data. The Chromium engine still shares the upstream Cra Safe Storage identity. Avoid personal credentials, sensitive imports and live sessions. The Password Manager tests verify navigation and page rendering with empty profiles. They do not verify real password storage or autofill.

## Changes

- Type `pi://password-manager` to open the active profile’s built-in password manager. From Incognito or a private Peek, Pi opens it in a normal window and keeps the private tab open. Internal addresses now display as `pi://`. The `chrome://`, `cra://` and `arc://` aliases still work.
- Double-clicking a Picture in Picture video can return to the original tab on another macOS desktop while a different app remains full screen. A single click leaves the viewer on the current desktop.
- The capture editor keeps the original drawing coordinates when its card resizes across displays. The native test checks text, the background band, freehand strokes, shapes, undo, retake, Copy and Save.
- Save Page As and Copy as Quote bind delayed results to the originating browser and document. A navigation or focus change invalidates pending work. Repeating Save while the first request is pending does not open a second sheet.
- Resumed transfers start fresh timing estimates. Pi reserves destinations while preparing files and watches a replacement Downloads directory. For overlapping numeric IDs, use the profile’s own Downloads page. The underlying direct API still accepts a number without a profile.
- Profile cards and quotes go through review before the macOS picker. Note and Easel reviews include original content, links and thumbnails. Diagnostic export previews the same files that will be archived.
- The API key panel checks the app signature before showing persistence controls. Developer ID signing alone did not enable the data protection Keychain in the test build. Keys in this build last for the current window.
- About Pi shows the app build, runtime Chromium version, project links and bundled licenses in a 360 × 262 pt window. The AppKit fixture checks both appearances.

## What the tests establish

The Arc 1.177.0 comparison uses the installed English menu, the accessible About panel and the signup closure window. Settings and ordinary browser windows were unavailable. The default keyboard mapping matched 80 of 83 distinct static menu pairs, rising to 82 with Classic Note keys enabled. The last duplicate chord, ⇧⌘N, opens an Incognito window in Pi. The default classic Note preference was preserved.

The Picture in Picture checks run on a temporary display. They confirm that the original browser becomes key before the independent full-screen host exits. A separate player fixture uses a video with silent output and simulated capture devices. It observes profile switching, media session handlers and the recording indicator. No physical media keys or microphones are exercised.

The real Chromium file tests distinguish files backed by URLs from synthetic promises. Isolated AppKit promise delivery passed. A prototype delivering a URL-less PNG or JSON representation yielded an empty browser file list. That check remains open. The standalone print tests cancel real NSPrintPanels without submitting jobs. Canceling the system print modal from inside Pi remains unverified.

## Running focused checks

Build an ad hoc app with `./build-local.sh release` and run the following from the source directory on macOS. The foreground tests require a free virtual display and may briefly change focus. Run them sequentially.

```sh
export CRA_APP="$PWD/build/Pi.app"
bash test-local.sh pi-password-manager pi-password-manager-incognito pi-password-manager-peek open-passwords
bash Tests/PiAcceptance/pi17-about/run.sh
bash Tests/PiAcceptance/pi17-menu/run.sh
bash Tests/PiAcceptance/pi17-upload/run.sh
bash Tests/PiAcceptance/pi17-pages/run.sh
bash Tests/PiAcceptance/pi17-pages/browser.sh export cancel contexts drop
bash Tests/PiAcceptance/pi17-player/run.sh
bash Tests/PiAcceptance/pi9-browser/run.sh manager manager-reverse overlap-cancel
bash Tests/test-browser-manager.sh
bash scripts/virtual-display.sh 1728 1117 1 -- python3 -IBS Tests/PiAcceptance/pi16-windows/player.py
bash scripts/virtual-display.sh 1728 1117 2 -- python3 -IBS Tests/PiAcceptance/pi16-windows/player.py
bash scripts/virtual-display.sh 1728 1117 2 -- bash Tests/PiAcceptance/pi17-focus/run.sh
```

The optional signed Keychain fixture needs a local Developer ID identity in `PI_TEST_IDENTITY`. It generates a unique service namespace. Use `bash Tests/PiAcceptance/pi17-keychain/run.sh --expect-denied` to verify the missing entitlement case. A passing denial test provides no evidence of persistence after relaunch.

## Network audit

The [startup probe](../../Tests/PiAcceptance/pi17-network/README.md) records attempted browser HTTP and WebSocket requests before the user's first navigation. The strict quiet-start check failed. The trace contained accounts.google.com, chrome.cloudflare-dns.com, update.googleapis.com and www.google.com. All four failed DNS resolution under the test rule. A separate local page loaded and appeared in the trace. These observations do not classify a request as telemetry or prove what an unrestricted connection would send.

The diagnostic archive is saved locally only after review. Local fixture checks compare both redacted and visible-site exports with their exact preview files. Native services, unrestricted network activity and signed-in integrations still need their own audit. Never publish a raw NetLog or unreviewed archive.
