"""Cross-check five timing channels. Never export reference artwork."""
from pathlib import Path
import json
import plistlib
import sys

app = Path(sys.argv[1]) / "Contents"
info = plistlib.loads((app / "Info.plist").read_bytes())
data = json.loads((app / "Resources/ARC_PreferencesFeature.bundle/Contents/Resources/smiley.json").read_text())
assert data["fr"] == 30 and data["ip"] == 0 and data["op"] == 150
layers = {item["nm"]: item["ks"] for item in data["layers"]}
head = layers["smile"]
channels = [
    (head["r"]["k"], 0),
    (head["p"]["x"]["k"], 0),
    (head["p"]["y"]["k"], 0),
    (layers["left-eye"]["s"]["k"], 1),
    (layers["right-eye"]["s"]["k"], 1),
]


def interpolate(keys, component, frame):
    if frame <= keys[0]["t"]:
        return keys[0]["s"][component]
    for a, b in zip(keys, keys[1:]):
        if frame > b["t"]:
            continue
        def bezier(t, axis):
            start = a["o"][axis][component]
            end = a["i"][axis][component]
            return 3 * t * (1 - t) ** 2 * start + 3 * t ** 2 * (1 - t) * end + t ** 3
        target = (frame - a["t"]) / (b["t"] - a["t"])
        left, right = 0, 1
        for _ in range(50):
            mid = (left + right) / 2
            if bezier(mid, "x") < target:
                left = mid
            else:
                right = mid
        return a["s"][component] + (b["s"][component] - a["s"][component]) * bezier(mid, "y")
    return keys[-1]["s"][component]


rows = [list(map(float, s.split())) for s in sys.stdin]
assert [r[0] for r in rows] == list(range(601))
peaks = [0] * 5
for tick, *pose in rows:
    rotation, x, y, left, right = [interpolate(k, i, tick / 4) for k, i in channels]
    # The source maps dot to open eye on a scale of 25 to 100. Pi's
    # displacement is in points on a 40-point face rather than source pixels.
    expected = [rotation, (x - 50) * .4, (y - 70) * .4, (left - 25) / 75, (right - 25) / 75]
    for i, (found, wanted) in enumerate(zip(pose, expected)):
        peaks[i] = max(peaks[i], abs(found - wanted))
print("Arc", info["CFBundleShortVersionString"], info["CFBundleVersion"], "peak absolute errors", peaks)
# The last 0.054 and 0.0088 points are intentionally settled at Pi's origin.
assert all(p <= limit for p, limit in zip(peaks, [1e-6, .054001, .008801, 1e-6, 1e-6]))
print("PASS", len(rows), "ticks over 5 s at 120 Hz, 5 transform channels,", len(rows) * 5, "samples")
