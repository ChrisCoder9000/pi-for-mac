# Offscreen Boost panel comparison

Run `bash Tests/PiAcceptance/pi20-boost/run.sh` on macOS from the repository root. The script prints the temporary output directory. Set `PI_TEST_ROOT` to an existing directory to choose its parent.

The test builds the production SwiftUI views, editor model, code editor, font cells and color picker. It uses a synthetic site, an empty store and a hidden panel with application activation disabled. No browser, profile or live page is required. The fixture checks the same sub-point font centering tolerance as the integrated scenario. It also checks that the editor keeps its own light palette under Aqua and Dark Aqua hosts.

The existing pi18-boost comparator reports full-panel errors and a separate count for Code’s controls. The archived Code reference shows an internal debugging page error. Pi’s native editor works, so the two editor bodies contain different content. Keep the full-panel count visible. The controls result can help diagnose alignment. Run `bash Tests/PiAcceptance/pi6-boost/run.sh` for the separate restricted-URL and recovery checks.

Use `Tests/PiAcceptance/pi18-boost/run.sh` against a built Pi when a live, isolated browser check is appropriate. AppKit’s offscreen render and the window server can differ slightly.
