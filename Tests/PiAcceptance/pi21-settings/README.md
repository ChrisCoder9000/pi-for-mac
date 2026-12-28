# Account, Max and Links artwork

Run `Tests/PiAcceptance/pi21-settings/run.sh /Applications/Arc.app` on macOS with Xcode and Python 3. The app path is optional. The test reads the Preferences bundle without launching Arc and renders isolated SwiftUI views with no browser session or visible windows. Arc 1.177.0 (92859) was used for the Preview 21 measurements.

The script tests both Aqua and Dark Aqua at 1× and 2×. It checks the default-browser banner, member-card action foreground and Max banner against their named colors in 8-bit sRGB. It substitutes a solid shape for the card action symbols to sample their foreground without antialiasing. It also substitutes the localization lookup and the brand mark, which are outside the measured areas.

For Links, the test checks the point size and pixel dimensions of the 684 × 135 pt resource. It compares the background, the top of the illustrated window and every column along the lower edge. Summed alpha estimates the number of opaque pixels in the final six points. The permitted mean edge error is 0.15 pt with a 0.5 pt peak. The window position must agree within half a point.

These are isolated artwork measurements. The installed files do not establish the size of the full Settings window, keyboard focus behavior, or pixel agreement for the illustrated window’s contents.
