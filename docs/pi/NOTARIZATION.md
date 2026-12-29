# Pi for Mac signing and notarization

Use the Pi scripts below for an Apple silicon preview. The default `./build-local.sh` still creates an ad hoc build. This separate workflow keeps the existing app, installed browser, signed update feed and published downloads untouched.

## Set up the Mac

Use a Mac with full Xcode selected, Python 3.9 or later and a **Developer ID Application** certificate with its private key. The certificate and notary profile must belong to the same team. Find the certificate's 40-character fingerprint in the second column.

```sh
security find-identity -v -p codesigning
```

If you need a new profile, substitute your Apple Account email and team ID below. Enter an [app-specific password](https://support.apple.com/en-us/102654) in the secure Terminal prompt. Keep secrets out of the repository, scripts and shell arguments. Skip this step if you already have a working profile.

```sh
xcrun notarytool store-credentials Pi-notary --apple-id 'you@example.com' --team-id YOURTEAMID
xcrun notarytool history --keychain-profile Pi-notary --output-format json >/dev/null
```

## Build and check the candidate

Run these commands at the Pi repository root. Set the public fingerprint from the identity listing. Choose a new numeric build for each new candidate. Keep the same number when resuming.

```sh
export PI_DEVELOPER_ID_SHA1='REPLACE_WITH_40_HEX_DIGITS'
export CRA_BUILD="$(date +%Y%m%d%H%M)"
./build-local.sh --developer-id
python3 scripts/notarize-pi.py "$CRA_BUILD"
```

For the Preview 21 release, use the [verified source build](../../engine/chromium/Pi.md) in place of the vendor binary. The standard wrapper clears `CRA_ENGINE_OUT`. With the same identity and build number, replace the wrapper invocation above with these commands in a clean shell.

```sh
export CRA_ENGINE_OUT="$HOME/pi-chromium.noindex/src/out/Cra_arm64"
export CRA_ARCH=arm64 CRA_BUNDLE_ID=local.pi.desktop CRA_VERSION=0.1.0-pi.21
CRA_SIGN_IDENTITY="$PI_DEVELOPER_ID_SHA1" scripts/build.sh release
scripts/verify-pi-developer-id.sh "build/pi-developer-id/$CRA_BUILD/Pi.app"
```

The build lives under `build/pi-developer-id/<build>/`. Existing builds are protected from accidental replacement. The verifier checks the Pi identifier and update settings, the preview storage marker, and each binary's architecture, Developer ID signature, secure timestamp, hardened runtime and entitlements. The second command prepares the submission ZIP and compares its contents with the signed app. It makes no submission.

## Submit to Apple

```sh
python3 scripts/notarize-pi.py "$CRA_BUILD" --keychain-profile Pi-notary
```

The driver submits the app as a ZIP and records Apple's job ID with the archive's SHA-256 digest. It checks the decision and the digest in Apple's log before stapling a copy of the app. It then builds the Finder installer around that copy, signs the DMG with the same certificate and submits it separately. The packaging script installs dmgbuild in a local virtual environment on first use.

For a timeout, retry the same command with the **original build number**. Receipts under `notary/` let the driver resume an existing job without another upload. If Apple rejects a build, inspect `notary/*.log.json`, correct the reported problem and make a fresh build. Keep the original ZIP, DMG and receipts together. Never edit a submitted archive in place.

## Verify the result

Check for `notary/verified.json` in the candidate directory. It records both accepted submission IDs and final hashes. Only use packages from `dist/` after the command succeeds. The driver validates the stapled tickets and Gatekeeper assessments, compares the mounted installer and ZIP against the stapled app, and checks a fresh extraction of the ZIP. Final checksums cover the stapled DMG and the ZIP made **after** stapling the app.

```sh
(cd "build/pi-developer-id/$CRA_BUILD/dist" && shasum -a 256 -c SHA256SUMS.txt)
```

Publication is separate. A future release needs a fresh preview version, changelog, Sparkle signatures over the final bytes, and a clean-account install and upgrade test. Do not repack the ad hoc build as a substitute. Keep the preview in a disposable account with synthetic data until its [storage identity](STORAGE-CHECK.md) is isolated.

## Offline regression tests

```sh
python3 -B scripts/test-pi-notarization.py
bash scripts/test-pi-dmg-signing.sh
```

These tests simulate Apple's decisions and packaging failures. Only the live commands produce a ticket. See [Apple's notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) and [macOS distribution packaging](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution).
