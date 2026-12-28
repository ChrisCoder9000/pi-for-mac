# Library animation comparison

From the repository root, run `bash Tests/PiAcceptance/pi19-arc/run.sh` on macOS with Arc installed in Applications. Pass the app path as the first argument to use another local installation. The tested reference is Arc 1.177.0 build 92859.

The harness compiles Pi’s existing Library rail player and reads timing and transform metadata from Arc’s six bundled Library animations. Neither app opens. The harness requires no profile, account or network access. The only output is a comparison summary. No reference artwork is exported.

The check samples the Pi player at 120 Hz, including each 60 Hz frame. It checks start, hover and selection markers, duration, settlement, restart, forced finish and immediate rest. The last three behaviors are checks of Pi’s own player. For each corresponding transform channel it checks the key times, values and temporal Bézier handles. Scalar channels also have an independent interpolation check at every sampled tick.

Coordinates use Pi’s 28-point content area. Scale is relative to each drawing’s starting size. The rear Spaces card includes a fixed tilt in Pi’s rotation track. Arc’s coupled spatial paths in Spaces and Easels are checked at their keyframes and temporal handles only. The comparison excludes artwork, path morphing, the Pi brush’s separate bristle motion, physical display delivery and app-level animation triggers.
