# U53 • Previous-tab indicator and New Split

After placing this folder at `Tests/PiAcceptance/pi8-classic`, run from the Pi source root.

```sh
CRA_APP="$PWD/build/Pi.app" bash Tests/PiAcceptance/pi8-classic/run.sh
```

For a separate copy of the harness, supply absolute `PI_SOURCE_ROOT`, `PI_TEST_ROOT` and `CRA_APP` paths. This test uses Python 3, ImageMagick 7 (`magick`), a 2× Mac display, standard contrast and a window area of at least 1200×800. The harness copies test-local.sh and the scenario tools to a temporary directory. Each case uses a fresh profile and temporary home, an isolated pasteboard, synthetic events sent to Pi and pages served by the loopback fixture server.

The harness exercises three menu configurations. With both classic options enabled, it clicks the right-edge split button or opens the sidebar creation menu and selects New Split with Up and Return. The third case starts from defaults and verifies the edge button and previous-tab mark are absent while the sidebar command remains available.

The verifier reads Pi's own tab-row layer snapshots, including the alpha channel. It measures the stroke on all four sides of the previous favicon and verifies the selected row lacks it. It checks each document's focus during switching, the command editor in the blank second pane and the Chromium responder after opening the right page. Both documents report their own focus state. Pane URLs and selected page must agree across the cases.

This uses Pi's own windows in background mode. Host accessibility settings are left unchanged. Increased contrast is covered separately in `scripts/test-pi-shortcuts.sh`. Rendered dimensions are Pi regression checks and do not establish pixel equivalence to a historical Arc build.
