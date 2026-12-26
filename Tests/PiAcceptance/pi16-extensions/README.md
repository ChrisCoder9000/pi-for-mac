# Extension lifecycle checks

Run these from the project root on a Mac with a local Pi build.

```sh
bash scripts/test-extension-store-migration.sh
./test-local.sh pi-extension-update pi-extension-future-version pi-extension-routed-popup
```

The migration harness compiles the extension store and importer against a simulated Chromium runtime and a temporary directory. It checks staging, a rejected replacement, profile permissions, unreadable assignments, failed publication, removal and the status lines shown in Settings. A live Chromium preference entry establishes registration and enabled state. It cannot prove a particular service worker ran.

The browser cases each use a fresh home and Chromium profile. The update case installs the signed local v1 package through the Settings path and accepts the delayed permission prompt. It opens Options from the pinned toolbar, writes a value to extension storage, updates to v2 and checks the new Options page and the stored value. Chromium must reject a downgrade and preserve v2. Three relaunches cover a second profile, disabled state and removal. The case also checks Pi's unsupported CRX2 message before opening the installer. No Web Store account is required.

The future-version case uses a second pair of signed packages. The first requires Chromium 100, requests storage access and installs after user approval. The update requires Chromium 999 and adds a tabs permission. The engine rejects this version before the permission sheet can appear. The previous build displayed the embedded engine's name, “Cra version 999 or greater.” Pi's info bar now identifies the required Chromium version. The test checks the Chromium name and exact version requirement and confirms that v1, its pin, options page, storage marker and original permission list survive a restart.

The popup case uses the loopback server and SlowPopupExtension fixture. Its worker sets a popup with a fragment and a five-second image load, then switches to a different address. The case closes one popup by running its action again and another with ⌘W after hiding the sidebar. It runs behind other apps, so foreground key ownership and physical animation timing need separate checks.

## Recreating the packages

The checked-in PiVersion1.crx and PiVersion2.crx contain only a manifest and an HTML options page. They request extension-local storage. The signing key was generated for this disposable pair and discarded. To intentionally replace both packages and the scenario's corresponding extension ID, run `python3 Tests/PiAcceptance/pi16-extensions/make-fixtures.py` with Google Chrome installed. The generator uses a fresh temporary user data directory. Review the changed fixtures and rerun the update test together.

Chrome’s own packer refuses to build an extension for a future Chromium version. To regenerate PiCompatibility1.crx and PiCompatibility2.crx, use a temporary Python environment with `crx3==0.0.4`, then run `python3 Tests/PiAcceptance/pi16-extensions/make-future-fixtures.py`. The generator signs both packages using a fresh temporary identity, verifies both signatures and updates the matching scenario. The fixtures have no executable scripts or network dependencies. The regular browser tests need neither Python package installation nor Chrome.
