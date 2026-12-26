# Pi for Mac capability audit

Run the following command at the repository root with a Developer ID build. The optional second bundle is the ad hoc build from `./build-local.sh`. Replace the first path and supply the expected Team ID from the signing configuration.

```sh
python3 -I scripts/audit-pi-capabilities.py /path/to/signed/Pi.app \
  --team "$PI_TEAM_ID" --adhoc build/Pi.app > build/pi-capabilities.json
```

Omit `--adhoc build/Pi.app` to audit only the signed copy. The script reads package files, verifies signatures with macOS tools and writes JSON to standard output. It does not launch Pi, access browser profiles, request permission, retrieve a signing key or sign into a service. Reports contain public signing identities.

The audit checks the outer signature and every Mach-O file, including tools and libraries outside helper bundles. The signed input must use Developer ID Application, one team, arm64, secure timestamps and hardened runtime. The ad hoc input must be ad hoc throughout. Both require the Pi host identity, seven nonempty permission descriptions and no debugging entitlement. The JSON reports the entitlements, App Sandbox flags, nested bundle metadata and changes between inputs. Missing optional capabilities appear in the report without failing the audit. Review the differences and also run the [signing and notarization checks](NOTARIZATION.md) before distribution.

## Preview 15 findings

For version `0.1.0-pi.15`, build `202612251635`, the audit verified 22 Developer ID signatures, all under the same team with secure timestamps and hardened runtime. It found 45 bundle property lists, including icon resources. The host identifier is `local.pi.desktop`. The Dock tile and pinch helper use its namespace. Chromium's framework and helper app identifiers retain the upstream `dk.kildahl.cra` namespace. Sparkle and its updater retain their own identifiers.

| Area | Finding |
| --- | --- |
| Host permissions | Pi claims camera, audio input, location and Apple Events automation. The host lists usage text for camera, microphone, shared audio, Bluetooth, location, local network and browser data import. These declarations do not establish that the user granted access. |
| Apple Events | The host has no `NSAppleEventsUsageDescription`. Review the need for the outgoing automation entitlement and test any cross-app prompts separately. Pi receiving AppleScript commands is a separate path. |
| Runtime exceptions | The two Renderer and two GPU helpers claim JIT. The plain and Aperitif helpers disable library validation. The host has neither exception. |
| Sandbox | None of the 22 signatures claims `com.apple.security.app-sandbox`. Chromium process isolation and the plugin host's runtime sandbox require separate behavioral tests. |
| Passkeys | The host lacks `com.apple.developer.web-browser.public-key-credential`. [PasskeyAccessService](../../Sources/Cra/Services/PasskeyAccessService.swift) therefore reports that Pi needs the browser entitlement for the Mac's saved passkeys. The app also lacks explicit Keychain groups for the engine's WebAuthn and device credentials. This audit cannot establish security key or phone-based sign-in behavior. |
| CloudKit | [CloudSync](../../Packages/CraCore/Sources/CraCore/CloudSync.swift) requires `iCloud.local.pi.desktop` in the signed container list and `CloudKit` or `*` in the services list. Both are missing. Pi's CloudKit gate stays closed. There is also no matching iCloud Documents container or Mac push environment. |
| Storage | No explicit Keychain group appears in the host signature. The [separate storage check](STORAGE-CHECK.md) covers the Chromium Safe Storage service identity. |

The Preview 15 bundle has no embedded provisioning profile. [Pi's wrapper](../../build-local.sh) clears `CRA_PROVISIONING_PROFILE` before invoking the [underlying build script](../../scripts/build.sh). Enabling these account capabilities requires a Pi-specific App ID and matching Developer ID provisioning profile, the managed browser credential grant, matching engine Keychain groups, and a Pi-owned iCloud container with the appropriate services and push entitlement. The signing path must explicitly validate and embed the approved profile. Recheck the resulting signed claims and exercise each feature with disposable accounts before advertising support.
