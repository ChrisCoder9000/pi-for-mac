"""Offline Arc/Pi Library animation comparison. Only frame and layer transform metadata is compared."""
import json
import plistlib
import sys
from pathlib import Path

# Zero-based Arc layers -> corresponding Pi parts. Static layers and paths are excluded.
PARTS = {
    "media": {0: 0, 1: 1, 2: 2},
    "downloads": {0: 1, 1: 0},
    "easels": {0: 1, 1: 0},
    "spaces": {0: 1, 2: 0},
    "boosts": {0: 3, 1: 4, 2: 1, 3: 0},
    "archive": {0: 2, 1: 1, 2: 0, 3: 3},
}


def channels(layer):
    transform = layer["ks"]
    for name in ("r", "o", "s"):
        v = transform.get(name, {})
        if v.get("a"):
            yield name, v["k"], 0, True
    position = transform.get("p", {})
    for index, name in enumerate("xy"):
        if position.get(name, {}).get("a"):
            yield name, position[name]["k"], 0, True
        elif position.get("a") and len({k["s"][index] for k in position["k"]}) > 1:
            # Coupled spatial paths have additional tangents. Compare their keys only.
            yield name, position["k"], index, False


def scalar_value(frame, keys, values):
    """Independently invert the Lottie temporal Bezier to evaluate a scalar transform."""
    if frame <= keys[0]["t"]:
        return values[0]
    for i, key in enumerate(keys[:-1]):
        if frame > keys[i + 1]["t"]:
            continue
        def curve(axis, t):
            a, b = key["o"][axis][0], key["i"][axis][0]
            return 3 * t * (1 - t) * (a * (1 - t) + b * t) + t**3
        target = (frame - key["t"]) / (keys[i + 1]["t"] - key["t"])
        lo, hi = 0, 1
        for _ in range(45):
            t = (lo + hi) / 2
            if curve("x", t) < target:
                lo = t
            else:
                hi = t
        return values[i] + (values[i + 1] - values[i]) * curve("y", t)
    return values[-1]


def compare(name, arc, pi):
    marks = {m["cm"]: m["tm"] for m in arc["markers"]}
    assert pi["marks"] == marks and arc["fr"] == pi["fps"], name
    start, end = marks["hover-start"], marks["selection-end"]
    duration = (end - start) / arc["fr"]
    assert pi["duration"] == duration and arc["w"] == arc["h"] == 128
    assert pi["unit"] == 28 / arc["w"]
    frames = pi["frames"]
    assert len(frames) == len(pi["settled"]) and (len(frames) - 1) / 120 > duration
    for i, frame in enumerate(frames):
        assert abs(frame - min(end, start + i / 120 * arc["fr"])) < 1e-10
        assert pi["settled"][i] == (i / 120 >= duration)
    count = samples = 0
    peak = {}
    seen = set()
    for layer_index, layer in enumerate(arc["layers"]):
        for kind, keys, axis, scalar in channels(layer):
            part = PARTS[name][layer_index]
            channel = pi["parts"][part][kind]
            seen.add((part, kind))
            actual = channel["keys"]
            label = (name, part, kind)
            assert len(actual) == len(keys), label
            source = [k["s"][axis] for k in keys]
            # Relative to each drawing's rest pose. Pi has an independent outline and pivot.
            if kind in "xy":
                values = [(v - source[0]) * pi["unit"] for v in source]
            elif kind == "r":
                # Pi builds the rear Space card upright and includes the drawn tilt in the track.
                tilt = -8 if name == "spaces" and part == 0 else 0
                values = [v + tilt for v in source]
            elif kind == "s":
                assert all(k["s"][0] == k["s"][1] for k in keys)
                values = [v / source[0] for v in source]
            else:
                values = [v / 100 for v in source]
            for (time, value), key, expected in zip(actual, keys, values):
                assert abs(time - key["t"]) <= 1e-10, (label, time, key["t"])
                assert abs(value - expected) <= 1e-10, (label, value, expected)
                count += 1
            assert len(channel["easing"]) == len(keys) - 1
            for key, handles in zip(keys[:-1], channel["easing"]):
                expected = [key[direction][coord] for direction in ("o", "i") for coord in "xy"]
                expected = [v[0] if isinstance(v, list) else v for v in expected]
                assert handles == expected, (label, handles, expected)
            if scalar:
                assert len(frames) == len(channel["values"])
                errors = [abs(v - scalar_value(f, keys, values)) for f, v in zip(frames, channel["values"])]
                assert max(errors) < 1e-6, (label, max(errors))
                peak[kind] = max(peak.get(kind, 0), max(errors))
                samples += len(errors)
    assert seen == {(i, k) for i, part in enumerate(pi["parts"]) for k in part} - (
        {(2, "r")} if name == "boosts" else set())  # Pi's additional bristle bend
    print(f"{name}: {duration * 1000:.3f} ms, {len(frames)} ticks, {len(seen)} channels, {count} keys, "
          f"{samples} scalar samples, peak errors " + ", ".join(f"{k}={e:.3g}" for k, e in sorted(peak.items())))
    return len(frames), len(seen), count, count - len(seen), samples


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("The resource comparison requires Python assertions")
    root = Path(sys.argv[1]) / "Contents"
    info = plistlib.loads((root / "Info.plist").read_bytes())
    print("Arc", info["CFBundleShortVersionString"], info["CFBundleVersion"])
    source = root / "Resources/ARC_HomeButton.bundle/Contents/Resources"
    icons = json.load(sys.stdin)
    assert set(icons) == PARTS.keys()
    counts = []
    for name in PARTS:
        file = source / (("screenshots" if name == "media" else name) + ".json")
        counts.append(compare(name, json.loads(file.read_bytes()), icons[name]))
    print("TOTAL ticks, channels, keys, temporal curves, samples:", *(sum(column) for column in zip(*counts)))
