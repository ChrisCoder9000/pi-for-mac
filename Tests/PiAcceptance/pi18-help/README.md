# Pi identity, Help, diagnostics and icons

Run these checks at the repository root on macOS with a disposable build in
`build/Pi.app`, or point `CRA_APP` at another disposable build. Keep the
test app outside Applications. The scenarios need a build with debug actions.

```bash
bash Tests/PiAcceptance/pi18-help/run.sh
bash Tests/PiAcceptance/pi17-about/run.sh
bash Tests/PiAcceptance/pi17-diagnostics/run.sh
bash Tests/PiAcceptance/pi18-help/browser.sh
bash Tests/PiAcceptance/pi18-help/icons.sh
scripts/scenario.sh services-menu
```

- **Help** compiles the production About panel and offline Help topics in a temporary app.
  It checks English and Turkish system prompts, labels, layouts and link destinations.
  The panel stays offscreen. A delegate intercepts the links, and the process cannot
  connect to external sites. The About check also renders both appearances using the
  browser build’s actual icon and version metadata.
- **Diagnostics** uses synthetic logs, crash reports and settings. It compares the
  ZIP contents with the review panel, excludes individual files, and checks cancellation.
- **Browser** runs two launches per language with an isolated home, test pasteboard,
  disposable profile and a loopback page. It checks the Pi, Pi Tools, Help and
  Troubleshooting menus, native Services registration, Copy Pi Info, and a fresh
  diagnostic ZIP on every launch. The separate Services scenario opens Settings
  and checks that the registered submenu survives.
- **Icons** seeds a temporary profile with an image, supplies the selection as a
  launch argument, and uses temporary picker choices. It reads AppKit’s Dock tile,
  picker layout and the native workspace icon before and after the test. The browser
  receives simulated light and dark callbacks. The test leaves the macOS appearance
  alone. It does not exercise Finder launch, the app switcher, the custom file picker,
  preference migration, or a physical screen inspection of the Dock.
