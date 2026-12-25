# Pi Preview 11

Version 0.1.0-pi.11 · Build 202612242307 · arm64 · December 24, 2026.

**Installer update · December 25, 2026**

The DMG now opens in a Pi-branded Finder window with larger icons and a clear drag-to-Applications guide. The Pi app and ZIP are unchanged. Use the updated `SHA256SUMS.txt` to verify the new disk image.

The previously built development preview used the upstream Cra framework and a distinct Pi application bundle identifier. It is ad hoc signed, not notarized, not independently auto-updated, and retains the Cra Safe Storage identity. Use a disposable test account. Do not rely on it for confidential data or live credentials.

## Earlier local acceptance evidence

- Core: 6,836 tests across 1,059 suites.
- Main browser scenarios: 237/237 passed after retries (not all on the same final executable).
- Delivery build: 11 extension scenarios with normal shutdown, 5 browser move cases and a repeated single-tab move.
- Native shortcut checks: 740 passed.
- Implementation register: 139 checked, 72 partial; not a percentage of Arc parity.

An additional set had 140/144 original cases passing; the four original name-based assertions passed with Pi-specific fixtures. Online translation, some visual differences, live sign-ins, full cloud services and physical input remain unverified. The four Pi screenshot references matched across six combined runs; Arc's authenticated UI was unavailable. The release packaging checks do not replace the original acceptance matrix.

## Known distribution limits

- Apple silicon only; Intel has not been built or tested for Pi.
- No Developer ID/notarization or independent release updater for this artifact.
- No verification of live Arc services or private credentials. An engine rebuild is needed for an independent Safe Storage identity.
- Do not disable macOS security controls to install the preview.
