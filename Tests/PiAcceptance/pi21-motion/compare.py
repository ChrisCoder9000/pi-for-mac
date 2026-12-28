"""Measure the live Pi transform model against local animation metadata only."""
import json
import math
from pathlib import Path
import plistlib
import sys


def load(directory, name, frames):
    content = json.loads((directory / (name + ".json")).read_text())
    assert content["fr"] == 60 and content["ip"] == 0 and content["op"] == frames
    assert all(layer.get("st", 0) == 0 and layer.get("sr", 1) == 1 for layer in content["layers"])
    return {layer["nm"]: layer["ks"] for layer in content["layers"]}


def sample(keys, frame):
    if frame <= keys[0]["t"]:
        return keys[0]["s"][0]
    for a, b in zip(keys, keys[1:]):
        if frame > b["t"]:
            continue
        fraction = (frame - a["t"]) / (b["t"] - a["t"])

        def component(axis, t):
            p1, p2 = a["o"][axis][0], a["i"][axis][0]
            return 3 * t * (1 - t)**2 * p1 + 3 * t*t * (1 - t) * p2 + t**3

        low, high = 0.0, 1.0
        for _ in range(45):
            t = (low + high) / 2
            if component("x", t) < fraction:
                low = t
            else:
                high = t
        # The inbound Y handle can exceed 1. Preserve the spring's undershoot.
        return a["s"][0] + (b["s"][0] - a["s"][0]) * component("y", (low + high) / 2)
    return keys[-1]["s"][0]


def check():
    app = Path(sys.argv[1]) / "Contents"
    info = plistlib.loads((app / "Info.plist").read_bytes())
    print("Arc", info["CFBundleShortVersionString"], info["CFBundleVersion"])
    source = app / "Resources/ARC_SpaceStyleEditor.bundle/Contents/Resources"
    light = load(source, "sun", 60)
    dark = load(source, "moon", 90)
    auto = load(source, "automatic", 90)
    assert dark["moon"]["s"]["a"] == 0 and light["circle"]["r"]["a"] == 0
    tracks = [auto[name]["s"]["k"] for name in ("star-big 2", "star-big", "star-small")]
    tracks += [dark[name]["s"]["k"] for name in ("star-big", "star-small")]
    for keys in tracks:
        assert all(point["s"][0] == point["s"][1] for point in keys)
        for point in keys[:-1]:
            for tangent in ("o", "i"):
                for axis in ("x", "y"):
                    assert point[tangent][axis][0] == point[tangent][axis][1]

    # Normalize each star to its own initial size. Pi's sun keeps turning
    # after one ray has advanced, so unwrap Arc's repeated 45° source layer.
    rays = light["rays"]["r"]["k"]
    arc_turn = rays[-1]["s"][0]
    assert rays[0]["s"][0] == 0 and arc_turn == 45
    colors = sys.stdin.readline().strip()
    assert colors.startswith("PASS 36 named")
    print(colors)
    rows = [list(map(float, s.split())) for s in sys.stdin]
    assert [r[0] for r in rows] == list(range(2881))
    assert all(len(r) == 7 and all(map(math.isfinite, r)) for r in rows)
    refs = []
    for tick in range(len(rows)):
        frame = tick / 2
        scales = [sample(keys, frame % 90) / keys[0]["s"][0] for keys in tracks]
        angle = sample(rays, frame % 60) + int(frame // 60) * arc_turn
        refs.append(scales + [angle % 360])

    failed = []
    names = ("Auto lower", "Auto right", "Auto top", "Dark right", "Dark top", "Light rays")
    for j, name in enumerate(names):
        actual = [r[j+1] for r in rows]
        desired = [r[j] for r in refs]
        diffs = [abs(a - b) for a, b in zip(actual, desired)]
        if j == 5:
            diffs = [min(d % 360, 360 - d % 360) for d in diffs]
        peak = max(diffs)
        print(f"{name} peak error {peak:.8g} at {diffs.index(peak)/120:.5f}s"
              + (f", minimum scale Pi {min(actual):.6f} Arc {min(desired):.6f}" if j < 5 else " degrees"))
        if peak > 1e-6:
            failed.append(name)
    if failed:
        raise SystemExit("FAIL timing mismatch in " + ", ".join(failed))
    print("PASS 2881 ticks at 120 Hz, 5 star scales and 1 sun angle, 17286 transform samples")


if __name__ == "__main__":
    check()
