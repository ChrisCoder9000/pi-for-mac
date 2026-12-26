<div align="center">

# π Pi for Mac

### Arc is gone. The way we browse doesn't have to be.

A native, open-source browser for people who miss the way Arc felt.

[![Download Pi for Mac](https://img.shields.io/badge/Download-Pi%20for%20Mac-4939F4?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/ChrisCoder9000/pi-for-mac/releases/download/v0.1.0-pi.17/Pi-for-Mac-arm64.dmg)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-ffdd00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/christiannonis)

[Releases](https://github.com/ChrisCoder9000/pi-for-mac/releases) · [Roadmap & feedback](https://github.com/ChrisCoder9000/pi-for-mac/issues) · [Build from source](LOCAL-BUILD.md)

![Pi Preview welcome screen with a sample Space](docs/pi/welcome.png)

**Apple silicon** · **macOS 14+** · **MIT licensed** · **Developer preview**

</div>

## Why Pi exists

Arc made the browser feel less like a pile of tabs and more like a place to work. Then [Arc for Mac and Windows went away on December 22, 2026](https://arc.net/farewell).

I didn't want that idea to disappear with it. So I started rebuilding the experience I loved: a sidebar that makes sense, separate Spaces for different parts of life, fast keyboard navigation, and a quieter browser that feels at home on the Mac.

Pi is my attempt to keep that idea alive in the open. It's not an official Arc release or a product of The Browser Company. It builds on the excellent MIT-licensed [Cra](https://github.com/crabrowser/cra) project and Chromium, with Pi's own interface, import workflows and additional features. Thank you to Cra's contributors for making this possible.

Now I'd like to build it with the community. No more depending on a single company to keep this kind of browser alive.

## Make yourself at home

| | |
| --- | --- |
| **Spaces, Favorites & pinned tabs** | Organize your work and keep important tabs in reach. |
| **Command bar & keyboard shortcuts** | Find pages, switch tabs and navigate without reaching for the mouse. |
| **Split View & Little Windows** | Give two pages room to breathe or open a temporary window. |
| **Notes, Easels & captures** | Keep ideas alongside the pages you're working with. |
| **Profiles & extensions** | Separate browsing contexts and use supported Chromium extensions. |
| **Bring your sidebar** | Preview Spaces, tabs and Favorites from Arc before importing, or start empty. |

Pi is still a developer preview. Some shortcuts, gestures and animations differ from Arc.

## What’s new in Preview 17

- Type `pi://password-manager` to open the current profile’s password manager. From Incognito or a private Peek, Pi opens it in a normal window.
- Double-click a Picture in Picture video to return to its tab, even on another desktop. A single click keeps you on the current desktop.
- Move the capture editor between displays without shifting your drawings or text.
- Review quotes, profile cards and documents before sharing. Inspect the contents of a diagnostic report before saving it.

See the [Preview 17 notes](docs/pi/PREVIEW-17.md) for download fixes, API key handling, test results and known limitations.

## Download

[Download Pi for Mac (Apple silicon, DMG)](https://github.com/ChrisCoder9000/pi-for-mac/releases/download/v0.1.0-pi.17/Pi-for-Mac-arm64.dmg) or [download the ZIP](https://github.com/ChrisCoder9000/pi-for-mac/releases/download/v0.1.0-pi.17/Pi-for-Mac-arm64.zip).

**Already running Preview 13, 14, 15 or 16 from Applications?** Choose **Pi → Check for Updates…** to get Preview 17 now, or wait for the sidebar offer. No installer is needed.

For a first installation or an upgrade from Preview 12 or earlier, follow these steps.

1. Quit any earlier copy of Pi.
2. Open the disk image and drag Pi to Applications in a disposable macOS test account.
3. Open Pi and choose **Start Empty**, or review a synthetic sidebar import.

**Future updates arrive in Pi.** By default, Pi checks every eight hours and downloads signed releases in the background. Click the sidebar card to read the changelog and restart, or let Pi install when you quit. Find the controls under **Settings → General → Updates** and the changelog under **Help → Release Notes**.

**Experimental preview.** The Preview 17 app and disk image are signed with Developer ID and notarized by Apple. Keep Gatekeeper enabled. The engine retains the upstream Cra Safe Storage Keychain identity. Chromium patches still depend on new engine releases. Real credential imports, cross-device sync, physical gestures and some online services remain unverified. The browser can attempt network requests before you open a page. Use a disposable test account with synthetic data. Avoid personal passwords and live sessions.

## Build it yourself

The default local build uses an ad hoc signature.

Apple silicon, full Xcode and macOS 14+ are required; the reference build used macOS 26.5.1 and Xcode 26.5.

```bash
git clone https://github.com/ChrisCoder9000/pi-for-mac.git
cd pi-for-mac
./build-local.sh
codesign --verify --deep --strict --verbose=2 build/Pi.app
```

The build pins and verifies the upstream Cra Chromium engine and Sparkle archives. The source of the Pi app, integration layer and engine patches is here; a full Chromium checkout/toolchain is not bundled. See [LOCAL-BUILD.md](LOCAL-BUILD.md) for the architecture, dependencies, tests and isolation details.

Maintainers can build a separate [Developer ID candidate and submit it for Apple notarization](docs/pi/NOTARIZATION.md).

## The next chapter is open

The first milestone is a reliable, independent browser:

- Finish the remaining Arc-inspired interactions and accessibility checks.
- Isolate the browser engine's Keychain identity and verify personal-data migration.
- Keep Chromium security updates current.
- Verify Intel Mac support, physical gestures and real-world compatibility.

If you miss Arc, help shape Pi. Try the preview with test data, [file an issue](https://github.com/ChrisCoder9000/pi-for-mac/issues/new), or open a pull request. Specific repro steps and small fixes are particularly welcome. See [contributing](CONTRIBUTING.md).

## Support Pi

Pi is free and stays that way. If you'd like to say thanks, you can [buy me a coffee](https://buymeacoffee.com/christiannonis). It helps keep the lights on while I work on the next preview.

## Credits & license

Pi is MIT-licensed. It is derived from [Cra at commit 6c76d27](https://github.com/crabrowser/cra/tree/6c76d270a79b4d0a13b118da8dc6ccfd3f9de170), copyright Victor Kildahl and its contributors; the [original MIT notice](LICENSE) is preserved. Chromium, Sparkle, assets and other components have their respective licenses and notices, including [asset notices](resources/licenses) and [engine patch licenses](engine/chromium/patches). Browser names and marks identify their respective products and owners. No Arc application or Arc account services are distributed.

Made by Christian Nonis, with the community.

<div align="center">

**Keep the good ideas alive.**

</div>
