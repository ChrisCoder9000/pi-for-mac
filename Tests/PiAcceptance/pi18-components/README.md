# Pi component and notice audit (R01)

Run on macOS with Xcode command line tools, Python 3.9 or newer, Git and Node 18 or newer. No downloads, sign-in or running Pi instance are needed. The script reads a built bundle and writes CSV reports and `summary.json` in a separate directory. It does not execute target binaries or change the bundle.

```sh
python3 Tests/PiAcceptance/pi18-components/audit.py build/Pi.app /tmp/pi-components
python3 Tests/PiAcceptance/pi18-components/audit.py /path/to/Preview17/Pi.app /tmp/pi-components17 --source-ref v0.1.0-pi.17
```

Use a fresh output directory for each build. The first command compares the package with working files, generated icon caches, `vendor/` and `LocalDependencies/`. The second reads tracked inputs from a Git revision and skips current icon caches. The current vendor folders must correspond to the older revision for a meaningful vendor comparison. The archived Preview 17 app is an expected negative control. Its adjacent `Licenses` folder contains the Sparkle, alternate icon and ungoogled Chromium notices missing inside that app. Preview 18 places all three inside the app so ZIP updates carry them as well.

The command returns 1 for discrepancies. A zero status still requires reviewing the `review` entries. The binary and asset reports document the evidence available locally. They cannot establish rights or inspect a vendor’s entire build process.

## Independently built Chromium

For a Pi app built with `CRA_ENGINE_OUT`, pass the same GN output directory.

```sh
python3 Tests/PiAcceptance/pi18-components/audit.py "$PI_APP" /tmp/pi-components-local \
  --engine-out "$HOME/pi-chromium.noindex/src/out/Cra_arm64"
```

This mode checks the pinned Chromium tag and target CPU, records the GN arguments digest, compares Pi’s copied bridge inputs with the patched checkout and verifies that the linker output and the framework in Cra.app are byte-identical. It compares all packaged Chromium native UUIDs and resource digests against that build, accounting for Pi’s helper icons and signing. Missing Chromium references fail the check. Sparkle retains its vendor and archive checks. Without `--engine-out`, both frameworks use the original vendor checks.

The script selects the single isolated `host-*/build` icon cache beside the Chromium checkout when present. For multiple builds, pass `--host-root /path/to/host-xxxxxxxx` to select the Pi source tree that produced the icons. The audit checks the icon scripts, source artwork and generated files. For an in-place host build, use `--host-root "$PWD"`. The recorded hashes describe local inputs and outputs, without claiming a reproducible build.

## What the reports cover

| Package area | Source and attribution evidence |
| --- | --- |
| Pi, CraPluginHost, CraPinchHelper and CraDockTile | Local build products under `Sources/`. `LICENSE` becomes `licenses/Pi-and-Cra.txt`. `Build inputs.csv` fingerprints selected source and resource inputs, including files used only to generate output. `Package files.csv` lists the actual payload. |
| Chromium with the Cra overlay | `scripts/fetch-engine.sh` pins the archive. `engine/chromium/` describes the patch set. Pi replaces helper icons and strips the helper catalog preference. `ungoogled-Chromium.txt` covers upstream patches. `Chromium credits.csv` identifies individual credit entries, project links and text digests extracted offline from `resources.pak`. |
| Sparkle, Autoupdate and Updater | `scripts/fetch-sparkle.sh` pins the package. Pi drops the sandbox XPC services and thins universal binaries. `Sparkle.txt` includes bundled notices. `Native identities.csv` compares the packaged CPU slice UUID with the vendor binary. A matching UUID is an identifier check, independent of the signature. |
| Inconsolata Medium and Ionicons | Two bundled fonts. The Inconsolata notice contains the SIL Open Font License 1.1. The Ionicons notice contains the MIT terms. Pi also carries a Feather notice. |
| Alternate icons | `brand/arc-icons/README.md` traces eight designs to `mat-up/cra-icons` at `3cf4b7d`, with credit in `Upstream-icons-MIT.txt`. Arcade and Landscape are Cra drawings. Icon Composer inputs, rendered marks and settings tiles use `scripts/compile-app-icon.sh` and `scripts/layered-app-icons.sh`. |
| Blocklists | `blocklist/NOTICE.txt` names AdAway and Anudeep, source revisions, licenses and transformations. The two iOS-only combined lists stay outside the macOS package. |
| Import logos and Live Folder plug-ins | `browser-logos.txt` identifies 18 browser and engine marks. Review each mark and the plug-in SVGs independently. Separate artwork provenance is incomplete. |
| Permissions and references | `Privacy declarations.csv` records system permission text, feed and transport declarations when present. `Resource checks.csv` checks localized strings. `Arc references.csv` distinguishes source comments, importer identifiers and shortcut preferences from shipped executables and dependencies. Review `Cra.sdef` separately as an automation dictionary. |

`Bundle identities.csv`, `Native libraries.csv` and `Links.csv` flag recognizable Arc bundle identifiers and executables, external linked libraries, and broken or escaping links. These checks cover named references, direct load commands and selected source URL patterns. Dynamic code loading, runtime traffic, private provider accounts and legal conclusions are outside this audit. Matching a generated catalog to a build cache confirms the packaged bytes only. The reports do not certify every image inside a compiled catalog, all third-party terms, or the absence of undocumented services.
