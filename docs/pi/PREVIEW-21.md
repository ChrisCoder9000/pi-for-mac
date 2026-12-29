# Pi for Mac · Preview 21

Preview 21 brings the changes from development builds 18–20 to everyone on the preview channel. It runs on Apple silicon with macOS 14 or later.

## Changes

- Opening a second copy brings the running Pi forward when it already owns your profile. This prevents a misleading Chromium startup error on a normal repeat launch.
- You can review a sidebar import before the engine starts. Pi also waits for your first action on an eligible empty window. Windows with open tabs still restore at launch.
- Choose individual history visits, stop work in progress, and undo a reviewed sidebar import while keeping later changes to names and Space themes. Visits already delivered to Chromium can remain in history.
- The Library includes in-progress downloads in the current profile. Two profiles can pause and resume downloads independently, even when Chromium gives them the same ID.
- The source-built Chromium engine checks redirects before sending a Live Folder request. Sign-in requires approval. If a compatible engine is unavailable, Pi pauses authenticated refresh and retains your previous results.
- File picker cancellation restores focus to the originating window. Settings, Boosts and the Space theme animations have been refined using measurements from Arc for Mac.

## Install or update

If you use Preview 13–17 in Applications, choose **Pi → Check for Updates…** or wait for the sidebar notice. For a fresh install, open **Pi-for-Mac-arm64.dmg** and drag Pi to Applications. Quit older copies before switching builds. The app and disk image are Developer ID signed and notarized by Apple.

The ZIP is the Sparkle update archive. The signed feed is available at [pi-browser.chrisss.me](https://pi-browser.chrisss.me/updates/arm64.xml). Check downloaded files against the hashes in **SHA256SUMS.txt**.

## Known limitations

This is a developer preview. Use a disposable macOS account and test data. Pi still uses the upstream Cra Safe Storage service name. Some online services, protected credentials, cross-device collaboration, physical gestures and visual details are unverified. A build installed outside Applications does not check for updates automatically.

## Build 202612291218

The distributed app uses the Pi source build of Chromium 159.0.8154.113 for arm64. The framework UUID is `4C4C440B-5555-3144-A15C-CABEA46DEFC8`. The version string alone cannot distinguish the upstream binary. See the [engine build guide](../../engine/chromium/Pi.md) and [signing instructions](NOTARIZATION.md).

For a local regression check, run `python3 -IBS Tests/PiAcceptance/pi21-startup/duplicate.py /path/to/Pi.app`. This opens two copies against the same temporary profile, checks that the first process retains the lock and log, and asks it to quit. The check runs in the background and does not measure foreground activation.
