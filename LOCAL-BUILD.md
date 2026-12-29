# π  Pi for Mac

Pi is a local Apple silicon preview built from [Cra at 6c76d27](https://github.com/crabrowser/cra/tree/6c76d270a79b4d0a13b118da8dc6ccfd3f9de170), with changes in this tree. The original upstream README, [MIT license](LICENSE), notices, tests and engineering notes are included. Cra’s distribution and installation instructions describe a different build.

Preview 21 has two engine choices. The [Chromium source build](engine/chromium/Pi.md) is the path for authenticated Live Folders, Gmail previews and independent controls for downloads with matching IDs in different profiles. The standard wrapper below still uses the upstream binary. On that binary Pi pauses authenticated refresh and retains the previous results. The Chromium version string alone cannot distinguish the two implementations.

The [Preview 17 notes](docs/pi/PREVIEW-17.md) describe the earlier release.

## Build the app

Run this from the extracted Pi directory on Apple silicon with full Xcode selected. The local toolchain was macOS 26.5.1, Xcode 26.5 and Swift 6.3.2.

```sh
./build-local.sh
codesign --verify --deep --strict --verbose=2 build/Pi.app
bash scripts/test-pi-isolation.sh build/Pi.app/Contents/Info.plist
```

The wrapper produces an ad hoc signed **build/Pi.app**, with identifier **local.pi.desktop**. It does not install over another browser or make Pi the default. The release scheme optimizes the executable. Pi has a signed update feed for installed releases. For a separate Developer ID build, follow the [Pi notarization guide](docs/pi/NOTARIZATION.md). Chromium engine releases still require manual work. A build date and local signature may vary.

## Package the Pi installer

After building the app, run the following commands on macOS with Python 3 and the Xcode command line tools.

```sh
scripts/package-pi.sh
(cd build/dist/pi && shasum -a 256 -c Pi-for-Mac-arm64.dmg.sha256)
```

The script accepts an optional path to an existing signed `Pi.app` and an optional output directory. It installs dmgbuild in a local virtual environment on first use. It generates 1× and 2× backgrounds from `scripts/make-pi-installer.swift` and shares the icon coordinates in `resources/dmg/pi/layout.json` with Finder.

The script mounts the finished image read-only to check the app signature and contents, the Applications link, Finder layout, background, disk icon and notices. Open the DMG in Finder to check the appearance. Drag Pi into Applications only in a disposable test account. The readme and licenses are also available beside the image and inside it with hidden files shown (⇧⌘.).

## Bundled dependencies

The wrapper fetches two pinned Apple silicon dependencies from their upstream releases if no local archives are supplied. The fetch scripts check their SHA-256 values before a fresh unpack. A cached vendor folder is reused. For offline rebuilding, put the exact named archives in the ignored LocalDependencies directory.

| Component | Origin | SHA-256 |
| --- | --- | --- |
| Cra Framework 159.0.8154.113 | [Engine build 19](https://github.com/crabrowser/cra/releases/tag/engine-159.0.8154.113-19) | `caae0e61c6e853fb66aa88ec5047e21b204f002b5d4146ca0c90391d53aef77b` |
| Sparkle 2.10.0 | [Release](https://github.com/sparkle-project/Sparkle/releases/tag/2.10.0) | `c2bf58aa8387266ac179357b1415d6f2635f044da8be41042af32425dae6da0c` |

The Chromium engine is a compiled dependency with its own framework and helper names. The kit contains the app, integration layer and upstream patch material. A complete Chromium checkout and toolchain are outside this source kit. Sparkle is retained as a pinned build dependency. Pi uses its own signed update feed and disables upstream reporting. Normal browsing, extension traffic, browser services and any explicitly enabled network features can still contact the network.

## Exercise Pi

```sh
./test-local.sh local-first-run pi-notes pi-notes-split arc-file-menu arc-parity-actions
PI_REPEATS=3 PI_SHEET_SCREENSHOTS="$PWD/build/review" bash scripts/test-local-sidebar.sh
bash scripts/test-pi-bookmarks.sh
bash scripts/test-pi-documents.sh
bash scripts/test-pi-workspace.sh
bash scripts/test-pi-motion.sh
bash scripts/test-pi-shared-documents.sh
bash scripts/test-pi-tab-sharing.sh
bash scripts/test-pi-quote.sh
./test-local.sh pi-import-arc pi-import-dia pi-import-history pi-import-long pi-recovery-panels pi-quote-preview
bash scripts/test-pi-shortcuts.sh
bash scripts/test-pi-notes.sh
bash scripts/test-pi-full-core.sh
bash scripts/test-pi-classic-settings.sh
bash scripts/test-pi-import-review.sh
bash scripts/test-pi-import-memory.sh
bash scripts/test-pi-visual-metrics.sh
bash scripts/test-pi-handoff.sh build/Pi.app
bash scripts/test-pi-ai.sh
bash scripts/test-pi-permissions.sh
node Tests/PiSpaceReaderTests.js
```

Use ./verify-pi.sh for targeted Pi and store checks, and ./test-pi-browser.sh for the selected 336 real-app scenarios. The browser suite writes one summary log per case under build/pi-matrix and accepts an optional list of individual case names.

The Pi overlay scenario expects the disabled release banner to remain absent, the idle check stays in a background window and the Peek gesture scenario enables page swipes through its own launch arguments. The scenario wrapper sets up disposable homes and profiles. The other focused tests use fixtures, temporary folders and controlled services. Use disposable profiles for integration testing. Keep real browser directories out of test environment variables. The archived local build includes additional store, UI, cloud mirror, Ask, and browser behavior tests. A full upstream suite run is beyond the coverage reported here.

## Data boundaries

Pi uses its own application support directory and preferences. The bundled framework retains the upstream **Cra Safe Storage** Keychain service name. A distinct Pi service requires an engine rebuild. The Pi browser’s production path uses macOS Keychain. Disposable browser scenarios use the engine test backend. Real sign-ins, live cloud accounts and provider credentials have not been tested.

The first-run sheet reads candidate sidebar filenames and dates. Preview parses a chosen file. Applying writes to Pi. Pi’s separate, broader browser importer has its own prompts and capabilities. The one-step Pi sidebar undo covers the first-run and Restore Arc Sidebar paths. It refuses to overwrite a changed sidebar. The undo file is a local private-permission JSON snapshot. Exported JSON contains readable titles, profiles and URLs. Keep this data private.

## Implementation map

- ImportFlow.swift owns the source, profile, category and final approval state. Importers.swift builds the filtered copy. ImportFlowViews.swift and PiImportInventory.swift present the review. The optional profile selection before review and the system password manager are independent flows.
- UI/Recovery and PiDocumentArchive.swift cover the document archive and local media. App/PiWindowRecovery.swift provides the portable window-record preview. UI/Settings/PiSharedDocuments.swift uses separate copies for revision history and sharing. No CloudKit entitlement ships here.
- UI/Settings/PiMotionPreferences.swift and UI/ReduceMotion.swift hold the animation controls. App/PiClassicControls.swift handles historical options. UI/Windows/PiQuote.swift handles quote previews, and UI/Sidebar/PiTabSharing.swift holds call indicators.
- The app target retains the upstream Sources/Cra directory and internal routing names for compatibility.
- The sidebar restore, undo receipt, profile picker and portable file live in UI/Onboarding/ArcSidebarRestore.swift. Services/Import/PiBookmarkFile.swift handles HTML and Markdown.
- App/PiShortcut* and App/PiNewWindowChooser.swift add import and the classic chooser. UI/Notes holds the native note editor and document store.
- Services/PiAIProvider.swift and UI/Settings/PiAI.swift handle optional providers and the approval window. The separate sync and Max controls have local consent tests.
- resources/AppIcon.icon contains the layered π mark. resources/Pi-Space-Reader.html is the offline share editor. The original project also includes optional legacy artwork.

## Preview 3 comparison and behavior

- The welcome sheet uses PiWelcome.swift for an adaptive 1280 × 800 pt sample Space. It can pause the demonstration. Start Empty cancels onboarding. The regular Arc sidebar workflow and smaller displays keep the compact layout.
- PiClassicSettings.swift maps eight top-level sections to the existing pages. Use Layout to select the expanded window. Pi Tools groups secondary migration, media, workspace and document actions. AppDelegate.buildMenus is the source of the visible app menu.
- ImportFlowViews.swift and PiImportInventory.swift handle detailed import review. Tests/PiImportReviewTests.swift contains synthetic profile, archive, link and extension cases.
- PiSidebarSlide.swift restores the older 85 ms sidebar timing. The visual test exercises model ticks, Core Animation renders and production motion functions with isolated data. It cannot certify hardware gesture timing or frame pacing.
- The full CraCore suite includes Mac π icon tests, PiSync namespace separation and consent preservation. The original iOS target remains separate. This kit does not deliver a mobile Pi app.
- Current limitations include incomplete device testing, original artwork, no managed update channel, and no verified production cloud account. A diagnostics-only test-zone message can still refer to the older CraSync name. The actual reserved zone is PiSync.

## Preview 4 regression checks

The following checks use separate test data. The sync test exercises the real folder writer and inspects a local fixture image. The profile test uses a simulated preference store for the Chromium bridge. The interaction test uses in-memory mouse events and Core Animation layers.

```sh
bash scripts/test-pi-sync-manifest.sh --strict
bash scripts/test-pi-profile-preferences.sh
bash scripts/test-pi-sidebar-interactions.sh
bash scripts/test-pi-portable.sh
./test-pi-browser.sh pi-workspace-open pi-chooser-fresh pi-chooser-assigned pi-chooser-cleared
./test-pi-browser.sh sidebar-option-drag-copy sidebar-reorder-haptics tab-row-button-hover sidebar-button-press-arc
```

## Preview 5 regression checks

The expanded browser runner uses disposable homes. It includes the earlier split focus and Little Window ordering cases, keyboard overrides across two layouts, sign-out preview fixtures, live page transfer from a Favorite, and first launch after two restarts. A page scenario needs the matching Pi browser. To run just the changed groups use the commands below.

```sh
bash scripts/test-pi-restore-sources.sh
bash scripts/test-pi-personalized-bindings.sh
bash scripts/test-pi-little-window-stack.sh
bash scripts/test-pi-sidebar-geometry.sh
bash scripts/test-pi-sidebar-workflows.sh
bash scripts/test-pi-live-refresh.sh
bash scripts/test-pi-offline-quote.sh
bash scripts/test-pi-preview-profiles.sh
bash scripts/test-pi-selected-sync.sh
./test-pi-browser.sh little-window-over-browser split-focus-in-text-field pi-split-focus-assigned pi-split-focus-cleared pi-split-focus-website
./test-pi-browser.sh pi-menu-coverage pi-binding-personalization pi-favorite-live favorite-command-click favorite-previews theme-editor-ticks
./test-pi-browser.sh pi-welcome-cancel pi-welcome-corrupt pi-welcome-empty pi-welcome-complete
```

The optional folder writer makes dated one-way copies of selected data while Pi runs. It is separate from full sync and full export. Older copies remain after stopping or narrowing the selection. The target folder can be read by its provider. Keep it private.

## Supplemental acceptance fixtures

After building the core module, run the focused creative checks with `bash Tests/PiAcceptance/creative-checks/run.sh`. The following command also exercises the isolated sync, sharing and model fixtures. These tests substitute in-memory services and do not require live accounts.

```sh
for check in Tests/PiAcceptance/tooling-checks/run.sh Tests/PiAcceptance/tooling-checks/check-*.sh; do
    bash "$check" || exit 1
done
```


The desktop fixtures need a completed build for the icon and identity checks. Run them with the following command.

```sh
for check in Tests/PiAcceptance/desktop-checks/*.sh; do
    bash "$check" || exit 1
done
```

## Additional acceptance checks

Run the following commands at the root of the source tree. The first three use disposable data, in-memory substitutes for the pasteboard and browser, and production code for the operations under test. They exercise bidirectional text, reopening Notes, profile selection, link routing, rule order and archive preferences.

```sh
bash Tests/PiAcceptance/notes-roundtrip/run.sh
bash Tests/PiAcceptance/notes-roundtrip/split.sh
bash Tests/PiAcceptance/link-order/controls.sh
```

The optional offline reader check requires Node.js and an existing Playwright Core installation with Chromium and WebKit. It was tested with Playwright Core 1.65.0. Set PI_PLAYWRIGHT_CORE to its absolute module directory if Node cannot resolve it. Set PLAYWRIGHT_BROWSERS_PATH if the browser binaries are outside the standard Playwright cache. The test makes no installations. It compares both exports and passes the redacted copies into the local Pi importer. It uses a simulated approval dialog and the gallery fixtures to check visual Boosts.

```sh
bash Tests/PiAcceptance/offline-reader/boost.sh
```

Use the following real-app scenarios for focused regression checks. They use local pages and isolated data. They log browser state and layout and do not provide evidence of physical input timing.

```sh
./test-pi-browser.sh pi-zoom-isolation pi-developer-persistence pi-finish-find pi-finish-two-windows
```

## Preview 6

The release script builds 0.1.0-pi.6 for Apple silicon. The authenticated Gmail and Outlook cards now require local approval in Settings under General → Pages → Previews. Outlook’s service fetches calendar and mail together. Command Bar web suggestions pause when the Ask ChatGPT row is enabled.

A recovered Boost starts disabled. Open it in the Library and choose Code. Review styles and Zap selectors separately from scripts. Enabling a Boost changes that site and its subdomains across Pi profiles. Use a disposable profile for tests and treat editable JSON exports as private. In Library, open an Easel’s menu to duplicate or export one or all boards. Keep the optional editable files separate from public copies.

The following checks use isolated data. For the browser engines used by the offline export and Zap tests, point PI_PLAYWRIGHT_CORE at a local Playwright Core module as described above. No service account is required.

```sh
bash Tests/PiAcceptance/pi6-import/run.sh
bash Tests/PiAcceptance/pi6-import/panels.sh
bash Tests/PiAcceptance/pi6-boost/run.sh
bash Tests/PiAcceptance/pi6-boost/zap.sh
bash Tests/PiAcceptance/pi6-easel/run.sh
bash Tests/PiAcceptance/pi6-motion/run.sh
bash Tests/PiAcceptance/pi6-card/run.sh
bash Tests/PiAcceptance/tooling-checks/check-chat.sh
bash scripts/test-pi-preview-profiles.sh
bash Tests/PiAcceptance/pi6-upgrade/private.sh
```

For the upgrade rehearsal, supply a Preview 5 app as the first argument to Tests/PiAcceptance/pi6-upgrade/run.sh. The second argument defaults to build/Pi.app. The test creates a two-profile workspace in a temporary directory shared across the two launches, then reopens it once more. It reads the HTTP and HTTPS handlers before and after the rehearsal. Use the wrapper for the upgrade and private-history fixtures. Their individual scenarios require the state left by earlier stages.

### Profile, Peek, Reader and address checks

After building this version, run these checks from the Pi source root. The copy and paste adapters use in-memory receivers. Browser scenarios use temporary named boards to keep the system clipboard separate. Only run the new copy scenarios against this revision or newer. Earlier versions bypassed the test board for some Peek commands.

```sh
bash Tests/PiAcceptance/pi6-peek/run.sh
bash Tests/PiAcceptance/pi6-copy/run.sh
bash Tests/PiAcceptance/pi6-paste/run.sh
bash Tests/PiAcceptance/pi6-profiles/store.sh
bash Tests/PiAcceptance/pi6-profiles/run.sh
bash test-local.sh pi-reader-passage reader-menu
python3 -I -S Tests/PiAcceptance/pi6-reader/verify.py
bash test-local.sh pi-favorite-peek-controls pi-copy-current pi-copy-key pi-copy-peek-sidebar pi-copy-peek-toolbar pi-copy-little
```

The optional --baseline argument to the copy and paste adapters reverses the two local fixes in a disposable copy to demonstrate the original behavior. The profile scenario opens a local loopback server and compares synthetic cookies, download folders and archive intervals after a Space moves between profiles. The browser test homes are inside build. The scripts do not import personal profiles.

The optional renderer recovery test uses a disposable home and a local loopback server. Inside the dedicated test process, Pi ends only the renderer for a randomly named sample page. It verifies an unsaved text field in a different window, reload, two ordinary relaunches and private history exclusion. Run it with bash Tests/PiAcceptance/pi6-recovery/run.sh.

The local browser harness now always provides a per-process named board, and it refuses to start any pi-copy scenario whose own named board is missing. Avoid running ad hoc clipboard scenarios outside the test harness.

## Preview 21 and future Pi releases

Read [Preview 21](docs/pi/PREVIEW-21.md) for the installation and update flow. Update resources/PiChangelog.txt with one plain-text change per line. Set the preview version in build-local.sh and use an increasing numeric build number. The default comes from the build time. Run the updater suites on a Mac with a graphical login.

```sh
bash build-local.sh
python3 scripts/settings-index.py --check
bash Tests/PiAcceptance/pi14-import/read-scope.sh
bash Tests/PiAcceptance/pi14-settings/run.sh
bash Tests/PiAcceptance/pi14-share/run.sh
bash scripts/test-pi-shared-documents.sh
bash Tests/PiAcceptance/pi13-policy/run.sh
python3 Tests/PiAcceptance/pi13-feed/run.py
bash Tests/PiAcceptance/pi13-ui/run.sh
bash scripts/test-idle-timers-prefs.sh
python3 -I -S Tests/PiAcceptance/pi13-update/run.py --case all
```

The [browser rehearsal](Tests/PiAcceptance/pi13-update/README.md) creates isolated app copies, loopback feeds and disposable keys. Use the same build and real version metadata for release packaging. Only the publisher needs the dedicated Sparkle signing key in the macOS Keychain account `local.pi.desktop.updates`. Keep the signing key private and backed up. Regenerating it would break the trust chain for installed copies. Forks must choose their own identity, feed and public key before distributing a build.

For a published release, first follow [Developer ID signing and notarization](docs/pi/NOTARIZATION.md). Keep the same `CRA_BUILD` and `PI_DEVELOPER_ID_SHA1` from that step. Create the signed update in a fresh directory.

```sh
out="build/dist/preview-$CRA_BUILD"
app="build/pi-developer-id/$CRA_BUILD/notary/Pi.app"
bash scripts/package-pi-update.sh --notarized "$CRA_BUILD" "$out"
```

This checks the notarization record, verifies the app and DMG tickets, and copies the original stapled DMG and final ZIP byte for byte. It signs the ZIP and XML and verifies both signatures against the embedded public key. Keep the one-argument packaging mode for local ad hoc builds only.

1. Publish the DMG, ZIP, SHA256SUMS.txt and arm64.xml as a GitHub prerelease at the corresponding source commit, tagged v followed by the version. Verify the public downloads against the local hashes.
2. Serve the signed arm64.xml unchanged at https://pi-browser.chrisss.me/updates/arm64.xml. Publish the feed only after the referenced ZIP is accessible. Keep the ZIP available while its feed is in use.
3. Run `bash Tests/PiAcceptance/pi13-published/run.sh "$out/arm64.xml" "$app"`. This read-only check compares the remote feed byte for byte and uses Sparkle with disposable bundle IDs. The Preview 13, 17 and 20 probes must find Preview 21. The current build must receive no offer.

Preview 21 is an untagged Sparkle item, available to both update channels. For a future Experimental release, supply the existing signed feed to scripts/pi-appcast.py via `--experimental-with-preview path/to/previous/arm64.xml`. Use a separate output directory. The generator verifies the existing signature, requires an older untagged item and includes that item alongside the new tagged build. Publish the new feed only after both URLs have been verified and the new checksums generated. Do not publish an experimental-only feed. Use a larger build number for the next Preview.

The static text viewer in site/view is served at /view/ on the Pi site. It uses the website’s existing fonts and artwork. See [Preview 14](docs/pi/PREVIEW-14.md) for the link format and test limits.

An update is a new complete Pi bundle. Chromium fixes require a new engine and another release. Sparkle signatures do not provide Apple notarization.

## Preview 12

Preview 12 was a local development build. See [Preview 12](docs/pi/PREVIEW-12.md) for merge rules, Arc read permissions and known limits. The Chromium engine still shares the upstream storage identity. Use a disposable macOS test account with synthetic data.

Run the service and view checks from the repository root. They use temporary profiles, simulated providers and offscreen SwiftUI views.

~~~sh
bash Tests/PiAcceptance/pi12-import/read-scope.sh
bash Tests/PiAcceptance/pi9-folder/run.sh
bash Tests/PiAcceptance/pi12-sync/run.sh
bash Tests/PiAcceptance/pi12-ui/run.sh
bash Tests/PiAcceptance/pi12-ui/welcome-keys.sh
bash scripts/test-pi-sync-manifest.sh
bash scripts/test-pi-selected-sync.sh
bash scripts/test-cloud-sync.sh
bash scripts/test-store.sh
python3 scripts/test-pi-storage.py
~~~

After building, run these checks on the actual app. The upgrade fixture takes the path to your previous Preview 11 app as its first argument. Packaging verifies the ad hoc signature and the matching preview storage markers.

~~~sh
./build-local.sh
bash Tests/PiAcceptance/pi12-browser/run.sh
bash Tests/PiAcceptance/pi6-upgrade/run.sh "/path/to/Preview 11/Pi.app" build/Pi.app
bash scripts/package-pi.sh
~~~

## Preview 11

Under Settings > Shortcuts the classic Note keys are optional. With them on, Control Shift N creates a Note and Control Option N opens a Note in Split View. A personal assignment or an explicitly cleared key takes priority. The two commands remain available from the menu. Live Folders start paused on each Mac. Click the paused icon to review the session origins. To stop refreshes, clear Allow Updates in This Profile in the folder menu. This stops local results from being applied. A network request already sent may finish.

To review a deletion that raced a sidebar edit, open Settings > Sync > Show Copies. Select a conflict JSON file in Restore Sidebar. Review which Spaces, profiles and web links to bring back. These local snapshots can include full addresses and labels from the affected sidebar. Remove the files from Finder when no longer needed. They omit local Note and file rows. A preview is limited to the data the portable Spaces reader supports.

Run the additional checks from the project root. They use synthetic inputs, disposable homes, an offline test provider and loopback pages. The Boost check also needs the Playwright package and its installed browser engines. Set PI_PLAYWRIGHT_CORE to the package directory for that test.

```sh
bash Tests/PiAcceptance/pi7-live/run.sh
bash Tests/PiAcceptance/pi7-import/run.sh
bash Tests/PiAcceptance/pi7-easel/run.sh
bash Tests/PiAcceptance/pi7-boost/run.sh
bash scripts/test-pi-shortcuts.sh
bash scripts/test-pi-full-core.sh
export CRA_APP="$PWD/build/Pi.app"
bash Tests/PiAcceptance/pi7-import/browser.sh provider typed visits picks aggregate
bash test-local.sh pi-note-keys pi-swipe-boundaries pi-easel-search
bash test-local.sh pi-boost-peek pi-boost-profiles pi-boost-editor-return pi-boost-canvas-switched-off
```

The upgrade check also accepts a Preview 10 bundle followed by the Preview 11 bundle. The test scripts use distinct application folders. The scenario runner assigns a private pasteboard for copy checks.

The registry export and Picture in Picture measurements are reproducible locally. The first command compares the 185 actions with classic Note keys disabled and enabled. The last command checks the actual widths logged by the resize scenario against the trackpad gain and the restored minimum size.

```sh
bash Tests/PiAcceptance/pi7-keys/run.sh
CRA_APP="$PWD/build/Pi.app" bash test-local.sh pip-pinch-resize
python3 -I -S Tests/PiAcceptance/pi7-pip/verify.py
```

### Additional Preview 8 checks

Pi now waits briefly for images before full-page capture. If necessary it requests a scaled image of the whole page within the output budget. It rejects a crop or an impractically large page. An opaque iframe or pending resource prompts a review notice. The browser test uses a named pasteboard, a loopback host and a 900-row fixture. The portrait test uses offscreen sRGB bitmaps and synthetic wallpaper.

```sh
bash Tests/PiAcceptance/pi8-capture/run.sh --browser
bash Tests/PiAcceptance/pi8-capture/portrait.sh
bash Tests/PiAcceptance/pi8-easel/run.sh
bash Tests/PiAcceptance/pi8-import/read-scope.sh
bash test-local.sh pi-ask-command pi-ask-private pi8-member-card-name pi8-portrait-capture
```

Ask Pi checks use synthetic documents and a substitute transport. The AI selection checks require Playwright with both engines. The two optional Favorite checks use the Mac’s existing Pop alert, with process output disabled. To provide the fixture, run `afconvert -f WAVE -d LEI16 /System/Library/Sounds/Pop.aiff Tests/Fixtures/Pages/pi-alert-local.wav` in the test copy before running `bash test-local.sh pi-favorite-audible pi-favorite-mute-control`. The alert is absent from the source ZIP.

### Transfer, navigation and profile regressions

Use an isolated build checkout. The tests below use temporary homes and loopback fixtures, and some keep their logs in build/. A scenario launch can succeed even when a subsequent byte, metadata or request check fails. Check the script exit code. For downloads, also check each line beginning with PASS B10 or FAIL B10.

```sh
export CRA_APP="$PWD/build/Pi.app"
bash Tests/PiAcceptance/pi8-browser/run.sh
bash Tests/PiAcceptance/pi8-nav/run.sh
bash Tests/PiAcceptance/pi8-import/browser.sh
bash Tests/PiAcceptance/pi8-move/run.sh
bash Tests/PiAcceptance/pi8-move/confirmation.sh
bash Tests/PiAcceptance/pi8-split/run.sh
bash Tests/PiAcceptance/pi8-presence/run.sh
bash Tests/PiAcceptance/pi8-find/native.sh
bash Tests/PiAcceptance/pi8-find/run.sh fields
```

The download tests reuse Chromium transfer IDs across two profiles. They also count network requests after a restart. To avoid refetching a direct attachment on launch, Pi omits its selection from the saved window while preserving the original tab. An explicit navigation or a later document commit allows ordinary session restoration.

The profile menu check uses a recording dialog. The collaboration check uses a simulated service and a controllable clock. It exercises revision conflicts and records the last known membership. Live presence expiry remains open. See Browser runs.csv in the Preview 8 release folder for separate first-build and release replay results.

### Local media, prior-tab feedback and incomplete attachments

```sh
export CRA_APP="$PWD/build/Pi.app"
bash Tests/PiAcceptance/pi8-classic/run.sh
bash Tests/PiAcceptance/pi8-media/run.sh
bash Tests/PiAcceptance/pi8-sync/run.sh
```

The media check injects a scanner access error. It leaves macOS privacy permissions alone. The sync rehearsal compares two local stores and intentionally includes missing files. Inspect lines beginning with GAP. Preview 9 must block a native Pi Note with a missing picture. Legacy text-only sources have a separate recovery path.

### Preview 9 regression checks

The Find regression searches three matches in a local document. With the native Find field focused, both capital and lowercase forms of Shift Command G should take match one back to match three and scroll the page. Extra cases check personalized keys, a cleared key and an embedded panel. The separate native fixture compiles the shortcut registry and extracts the dispatch method from Overlays.swift.

```sh
export CRA_APP="$PWD/build/Pi.app"
bash Tests/PiAcceptance/pi9-find/panel.sh
bash Tests/PiAcceptance/pi8-find/run.sh
bash Tests/PiAcceptance/pi9-find/browser.sh
bash Tests/PiAcceptance/pi9-capture/run.sh
bash Tests/PiAcceptance/pi9-library/native.sh
bash Tests/PiAcceptance/pi9-library/browser.sh
bash Tests/PiAcceptance/pi9-browser/route.sh
bash Tests/PiAcceptance/pi9-browser/run.sh
bash Tests/PiAcceptance/pi8-browser/run.sh
bash Tests/PiAcceptance/pi9-folder/run.sh
bash Tests/PiAcceptance/pi9-recovery/run.sh
bash Tests/PiAcceptance/pi9-privacy/run.sh
bash Tests/PiAcceptance/pi9-prompts/run.sh --models
bash Tests/PiAcceptance/pi9-sharing/run.sh
bash test-local.sh site-controls-settings-peek peek-site-settings-new-tab site-settings-incognito
bash test-local.sh pi9-identity-en pi9-identity-fr pi-menu-coverage
```

All data in the folder tests is synthetic. Preview 12 offers Merge Both, Cancel and explicit replacements. The interrupted-transfer fixture tests replacement. The pi12-sync fixture tests the merge path. Full sync and selected folder copies have separate scopes.

The diagnostics test uses generated logs and an in-memory credential substitute. The consent fixture supplies simulated system responses and exercises IPv6 and per-port site origins. The sharing test uses a local page that asks to share its own tab. It switches tabs, closes the selected tab and verifies that the original page reports an ended track and both window markers clear. It does not record the desktop. Use the packaged test scripts with disposable data directories.

### Editing, inspector and document checks

Run these checks with the local bundle and the same disposable test homes described above. The editor uses a private pasteboard. The inspector must return keyboard input to the selected page after closing the dock.

```sh
export CRA_APP="$PWD/build/Pi.app"
bash Tests/PiAcceptance/pi9-edit/native.sh
bash Tests/PiAcceptance/pi9-edit/run.sh
PI_REQUIRE_FOCUS=1 bash Tests/PiAcceptance/pi9-inspect/browser.sh pi9-inspect-left pi9-inspect-right
bash Tests/PiAcceptance/pi9-inspect/browser.sh devtools-docked devtools-handle devtools-close-tab
bash Tests/PiAcceptance/pi8-presence/run.sh
PI_TEST_ACCESS_REALTIME=1 bash Tests/PiAcceptance/pi9-presence/run.sh
bash scripts/test-pi-shared-documents.sh
bash test-local.sh extension-install-engine-prompt extension-install-dialog-drawn extension-install-engine-prompt-escape-close
bash test-local.sh extension-site-access toolbar-extension-menu
```

The document tests use a simulated service. The real-time test waits 61 seconds for the one-minute access snapshot to expire. A permission change may leave the local draft unsent. Check Access Again requests a fresh read without publishing the draft.

For additional private-session checks, see [the private window test](Tests/PiAcceptance/pi9-private/README.md). It uses generated bookmarks, sidebar data, a local download and a public control page. Its HTML serializer and on-disk checks are separate from the OS save dialog.

### Preview 10 checks

Command-E opens the extension picker by default. A custom shortcut or website priority takes precedence. The Network Panel command adds a configurable Option-Shift-Command-N shortcut. Pi assigns this key in a fresh profile. Its assignment was not found in the Arc menus inspected.

Capture opens a local Save sheet. Use Return to confirm or Escape to cancel. Choose Folder opens the system folder chooser. Test cancellation with a disposable destination. The Messages tests use a local substitute. A share that never reports completion can leave a temporary image.

In Sync settings the one-time archive option produces a folder containing a manifest and portable copies. Choose a local destination to keep it on this Mac. A folder provider can distribute files. No ongoing job starts with this option. Repeating recovery of the same Note revision preserves edits. Another source revision creates a separate copy. Sidebar rollback does not undo a document recovery. Inspect the preview and keep independent backups.

Run these from the source directory in an isolated test account. The Visual audit compares the original project captures, reports differences with those references and separately checks the Pi Preview 9 pixel fingerprints. See [visual audit](Tests/PiAcceptance/pi10-visual/README.md) for how to interpret failures.

```sh
export CRA_APP="$PWD/build/Pi.app"
bash Tests/PiAcceptance/pi10-capture/sheet.sh
bash Tests/PiAcceptance/pi10-capture/destinations.sh
bash Tests/PiAcceptance/pi10-capture/natural.sh
bash Tests/PiAcceptance/pi10-capture/browser.sh
bash Tests/PiAcceptance/pi10-network/run.sh
bash Tests/PiAcceptance/pi10-downloads/run.sh
bash Tests/PiAcceptance/pi10-picker/native.sh
bash Tests/PiAcceptance/pi10-picker/menu.sh
bash Tests/PiAcceptance/pi10-keys/run.sh
bash Tests/PiAcceptance/pi10-picker/browser.sh
bash Tests/PiAcceptance/pi9-recovery/run.sh
bash Tests/PiAcceptance/pi8-find/run.sh
bash Tests/PiAcceptance/pi9-find/browser.sh
bash Tests/PiAcceptance/pi10-visual/run.sh
```

To check private-window isolation, follow the [private session test](Tests/PiAcceptance/pi9-private/README.md) and then run `bash Tests/PiAcceptance/pi10-private/run.sh "$work"` with the same temporary fixture. This checks the production selected-folder and one-time archive writers against the open, closed and restarted sidebar states. It compares all manifest hashes and checks that the public URL survived and the private URL stayed out of every file. The test only uses the synthetic sidebar checkpoints. It never opens a personal library or cloud provider.

### Preview 11 checks

Use a disposable home and local test fixtures. The prebuilt engine still shares its upstream Safe Storage identity. Keep personal sessions, saved sign-ins and real service tokens outside this development profile.

```sh
export CRA_APP="$PWD/build/Pi.app"
bash Tests/PiAcceptance/pi11-edit/run.sh
bash Tests/PiAcceptance/pi11-spaces/run.sh
bash Tests/PiAcceptance/pi11-picker/native.sh
bash Tests/PiAcceptance/pi11-picker/menu.sh
bash Tests/PiAcceptance/pi11-picker/browser.sh pi10-picker-access
bash Tests/PiAcceptance/pi11-capture/overlay.sh
bash Tests/PiAcceptance/pi11-capture/browser.sh
bash Tests/PiAcceptance/pi11-visual/run.sh --controls
bash Tests/PiAcceptance/pi11-visual/run.sh
```

[Extension cases](Tests/PiAcceptance/pi11-picker/README.md) cover the visible and hidden sidebar and an explicit site-access grant. The permission test checks the first button press and counts popup loads. The [capture checks](Tests/PiAcceptance/pi11-capture/README.md) substitute a recording service and keep the image in memory. The Space card test uses the production edit methods, drop decision and reorder model with an in-memory store. It does not open a window or generate physical input.

[Visual checks](Tests/PiAcceptance/pi11-visual/README.md) include a Pi-specific reference set and retain the original upstream images. A passing Pi comparison establishes consistency with those Pi images. Arc’s authenticated toolbar still needs separate measurement.

### Profile ownership and popup lifecycle

When a page sleeps or reopens, Pi restores the engine’s serialized back and forward list only for the profile or tab container that wrote it. Previously saved records without an owner reopen at the saved URL with fresh page state. Their back and forward entries, scroll position and form contents may be absent. A profile change deliberately opens a fresh document.

```sh
bash Tests/test-browser-manager.sh
bash scripts/test-pi-sidebar-workflows.sh
bash Tests/PiAcceptance/pi11-local/run.sh
bash Tests/PiAcceptance/pi11-capture/names.sh
bash Tests/PiAcceptance/pi8-move/run.sh
```

The manager checks write synthetic drafts to a disposable history store. They exercise owner, other profile, default profile, restart and older unscoped records. The browser cases check Cancel and Move, same-profile drafts, different profiles, splits, folders, multiselection and a small window. The [popup lifecycle checks](Tests/PiAcceptance/pi11-popup-lifecycle/README.md) examine profile switching and clean shutdown. The local-label scenarios retain the original upstream assertions and substitute only the display name for four Pi-specific menu and prompt checks.
