# B04 native Save as PDF destination

The fixture reads the two synthetic `Page.printToPDF` responses from a prior `pi17-page-export` or `pi17-page-drop` browser scenario. Pass only a disposable scenario log containing the Left and Right fixture documents. Run on macOS with the Xcode command line tools.

```sh
bash Tests/PiAcceptance/pi19-pdf/run.sh "$scenario_root/build/scenarios/pi17-page-export/cra.log"
bash Tests/PiAcceptance/pi19-pdf/run.sh "$scenario_root/build/scenarios/pi17-page-drop/cra.log"
bash Tests/PiAcceptance/pi17-pages/run.sh
```

The `scenario_root` variable refers to the throwaway directory printed by `Tests/PiAcceptance/pi17-pages/browser.sh export drop`. Generating new logs starts a local test browser. Reusing the logs and running the commands above requires no browser instance.

The Objective-C fixture creates a temporary home, prohibits foreground activation and runs no print panel. It configures `NSPDFInfo` with a disposable file URL and asks PDFKit for a native operation. Before each save, the fixture verifies that AppKit selected `NSPrintSaveJob`, PrintCore selected `kPMDestinationFile`, the format is PDF and both frameworks resolve the same exact URL. It stops before running the operation if any of these checks fail.

The left pane must save two A5 sheets. The right pane must replace that file with three A5 sheets. Each page must have the expected label in order. The test verifies one output file and no change in bytes, inode or modification time through a 600 ms run-loop interval. The test folder is removed after completion.

The companion Swift checks exercise the production Save Page As callbacks with a controlled browser and sheet. They count actual download dispatches and require one per explicit save even when probe and completion callbacks are replayed. They cover cancellation, retries, permission denial, stale panes and replacement of a previous export.

These tests exercise the macOS PDF file destination independently of the visible Chromium print sheet. They do not operate its PDF menu, inspect physical printers or verify a printer queue. The stable-file check is bounded and does not count every internal filesystem operation.
