# Visual audit for the media welcome and pinned extensions

Run `bash Tests/PiAcceptance/pi10-visual/run.sh` from the source directory on macOS with a 2× display. Set `CRA_APP` to an absolute path to the Pi test build and `PI_TEST_ROOT` to a scratch directory. The toolbar fixture uses port 47125. The script runs the original scenarios with their original PNGs in a new directory, with disposable profiles and snapshot recording disabled. Do not run both copies of the toolbar fixture at once.

## Two independent comparisons

The strict upstream comparison still controls the exit status. A mismatch returns failure even if the Pi checks pass. The original log is in `scenario.log` and the exit code is in `strict.status` inside the printed directory. The runner compares all four source PNGs byte-for-byte before finishing to catch any modification.

The supplemental comparison writes `supplemental.log`. To repeat only that comparison, run `bash Tests/PiAcceptance/pi10-visual/audit.sh /path/to/printed-directory`. It reads the unmodified screenshots, checks dimensions, compares every decoded sRGB RGBA byte with independent Preview 9 signatures, and reports original differences where any channel differs by more than 12. No pixel masks are applied. Local Vision text recognition checks the media labels, privacy notice, product name and toolbar addresses. Twenty toolbar glyph checks measure the ink bounds and pixel counts within 48-pixel-wide cells. Their role is diagnostic. They do not relax the complete-image comparison.

## Reference provenance

`Preview9.json` contains SHA-256 digests of the decoded, premultiplied RGBA pixels of the original source PNGs and a separate Pi Preview 9 capture. The Pi fingerprints were calculated before the Preview 10 build. They came from the archived Preview 9 media comparison and the independent extension replay. The media PNG was also checked byte-for-byte against the Preview 9 scenario output. No Preview 10 render was used to set an expectation. The original source PNGs remain under `Tests/Snapshots`.

| Component | Source differences in Preview 9 | Interpretation |
| --- | ---: | --- |
| First Media visit | 1,775 | The opt-in text says Pi Library. The prior source reference says Cra Library. The search field also has small rendering differences. |
| Normal toolbar | 0 | All four right-hand controls and the localhost address are present. |
| Developer toolbar | 10,989 | Full URL in Inconsolata Medium, the portrait-capture symbol, the developer puzzle glyph, rule heights and tool spacing differ from the earlier fixture. |
| Focused split pane | 633 | All differences are inside the two trailing glyphs. The current split option uses the same symbol as the normal toolbar. The pin and site-control region is unchanged. |

Current developer styling is described by `DeveloperBarAddress.swift`, `DeveloperExtensionsList.swift`, `SidebarRowViews.swift` and `PaneToolbarView.swift`. The two split-pane controls remain 32 points apart, with the close control centered 21 points from the trailing edge. The independent Pi comparison detects regressions between releases. It cannot certify equivalence to a live Arc window.
