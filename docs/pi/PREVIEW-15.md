# Pi for Mac · Preview 15

Pi and its disk image now carry Developer ID signatures and Apple notarization tickets. This release keeps Preview 14’s browser features, settings and import options. The change is how Pi is packaged and verified on a Mac.

## Update from Preview 13 or 14

Save unfinished work and let downloads finish. In the copy of Pi in Applications, choose **Pi → Check for Updates…** or wait for the sidebar notification. Review the changelog, choose **Download** if offered and then **Install and Relaunch**. You can also let a downloaded update install on normal quit. Reopen the notes under **Help → Release Notes**.

Pi uses its existing signed update feed and the same public update key as Preview 14. The updater downloads a ZIP containing the stapled app. Apple notarization and the update signature are checked separately.

## Install on a new Mac

On Apple silicon with macOS 14 or later, open the [disk image](https://github.com/ChrisCoder9000/pi-for-mac/releases/download/v0.1.0-pi.15/Pi-for-Mac-arm64.dmg) and drag Pi to Applications. Use this method for Preview 12 or earlier after quitting the old copy. Leave Gatekeeper enabled. If macOS reports a problem, save the message and [report an issue](https://github.com/ChrisCoder9000/pi-for-mac/issues).

## What remains experimental

Pi still shares the upstream Cra Safe Storage identity. Use a disposable macOS test account with synthetic data. Avoid personal passwords, real sessions and sensitive imports. Chromium security updates require a new engine build. For the last browser changes, see [Preview 14](PREVIEW-14.md). For packaging details, see [Pi notarization](NOTARIZATION.md).
