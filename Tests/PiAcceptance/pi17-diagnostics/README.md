# R06 diagnostic archive review

Run `bash Tests/PiAcceptance/pi17-diagnostics/run.sh` on macOS. The harness compiles the production summary, ZIP writer and AppKit preview, plus the Copy App Info, Task Manager and performance export command bodies. The automation compares every file in each ZIP to the text shown when selecting that file in the preview.

The fixture uses synthetic hardware and browser inputs, extensions, proxies, site names, settings, profile names, logs, performance history and crash reports. The test drives AppKit controls offscreen and substitutes the responses to modal prompts and the Finder reveal operation. It verifies cancellation both before and after the save prompt. The executable runs in an isolated home with outbound IP denied. It never uses the system clipboard, a running Chromium process or installed extensions. Native Chromium Task Manager rendering and first-launch traffic need separate checks.

`bash Tests/PiAcceptance/pi9-privacy/run.sh` covers the reporting gate, recorded request attempts and independent archive checks with a real synthetic sidebar store. Redaction recognizes specific patterns. Always inspect the preview before sharing an archive since log sources can contain unlabeled private text.
