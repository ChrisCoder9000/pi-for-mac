# Pi for Mac · Preview 13

Pi can now update in place. Earlier previews had the updater disabled. Quit the old copy and put Preview 13 in Applications once. Use a disposable macOS account and test data. This Apple silicon build requires macOS 14 or later.

## How updates work

- **Keep browsing.** Pi checks for new previews every eight hours while it runs. Background downloads are on by default.
- **Review a release.** Click the sidebar update card or the notification in a window with a hidden sidebar. The popup shows what changed. Select **Install and Relaunch** when ready. Pi checks for downloads in progress before restarting. You can also keep working and let the staged update install when you quit.
- **See what changed.** Pi shows the new version’s notes once after a successful update. Return to **Help → Release Notes** at any time, even offline.
- **Choose when Pi connects.** In **Settings → General → Updates**, turn off **Automatically update Pi** to review offers before downloading. Turn off **Check for updates automatically** to use only **Pi → Check for Updates…**. The same controls are in Advanced → About.

The first public release with the updater is Preview 13. It includes the [Preview 12 changes](PREVIEW-12.md) to Arc import, sync review and shortcuts. No one needs to install Preview 12 first.

## Trust and limits

Pi uses Sparkle 2.10.0. In installed releases, the updater accepts only the Pi feed at [pi-browser.chrisss.me](https://pi-browser.chrisss.me/updates/arm64.xml). The app pins a Pi public key and requires signatures for the feed and archive. It verifies the archive before extraction. It requests no Sparkle system profile. Network requests to the Pi site and the GitHub release host still expose ordinary connection and client metadata. The changelog is plain text in the signed feed and in the installed app.

The updater runs for Pi.app in /Applications or your own Applications folder. Development checkouts, mounted installers and disposable profile runs skip it. The isolated integration tests have a separate bundle identifier, temporary home, loopback server and throwaway signing key.

Pi still uses an ad hoc macOS signature. It has no Developer ID signature or Apple notarization. Gatekeeper may block it. Keep your security settings in place. Update signing authenticates Pi releases. Chromium security patches still depend on a new engine build being packaged and published. The engine retains the upstream Cra Safe Storage identity. Avoid personal passwords, real sessions and sensitive data.
