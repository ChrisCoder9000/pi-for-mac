# Theme editor motion and primary colors

On macOS with Xcode and Python 3, run from the Pi checkout.

```sh
Tests/PiAcceptance/pi21-motion/run.sh /Applications/Arc.app
```

The default path is /Applications/Arc.app. The script reads resources in the supplied app bundle without launching Arc, opening a Pi window or reading a browser profile. It reports the version used. Reference measurements for Preview 21 used Arc 1.177.0 (92859).

- Swift samples Pi's appearance model at 120 Hz for 24 seconds, including the final tick. A separate Python evaluator interpolates the installed automatic, moon and sun layer transforms using their temporal Bézier handles. The test compares five normalized scales and one rotation at all 2,881 ticks. The maximum absolute error allowed is 0.000001 in scale or degrees.
- Arc's sun repeats a 45° turn with eight identical rays. The comparison accumulates that turn once per loop and wraps at 360°. Stars can shrink below the value at the first keyframe because their curves overshoot.
- Swift resolves all 36 named colors in Arc's editor and base asset catalogs through AppKit in Aqua and Dark Aqua. It checks opacity, names and rounded 8-bit sRGB values for all 45 primary swatch positions on Pi's five pages. The two Brand pages share their primary colors.

The check covers animation timing and primary colors. Glyph paths, live playback cadence, event handling, the secondary and tertiary Brand colors, compositing and screenshot agreement need separate checks.
