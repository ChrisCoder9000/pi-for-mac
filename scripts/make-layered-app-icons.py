#!/usr/bin/env python3
"""Writes the icons Settings ▸ Icon composes from a mark and a background as Icon Composer icons, so macOS 26 draws
each in the Dock in the icon style picked in System Settings ▸ Appearance, glass included, as it draws Segments
(GitHub #1399). Each goes to <out>/AppIcon-<id>.icon with only the layers it uses; scripts/compile-layered-app-icons.sh
runs this at build time, and nothing it writes is committed.

A mark is the C, an icon's groups:
  segments  Gilad's Segments (resources/AppIcon.icon)
  original  Gilad's Original (resources/AppIcon-Original.icon)
  mono      Segments' C in one colour and one shape, without the border round it, its shadow falling from the C instead
  violet    Segments' C in Arc's family of violets, the border in the #220a7e of the rim round Arc's mark
A background is the tile, an icon's fill: sand (Segments'), silver (Original's), midnight (#2c2e36 to #16171b), blue
(scripts/make-app-icons.swift's diagonal #5a84f8 to #2f58d8), violet (Arc's #100146), and three warmer ones beside
those cool and pale five: forest (#2f8a5f to #1d5c41), amber (#ffbf4d to #f28c28) and coral (#ff7d6e to #e2483d). A
background is the tile in the light and the dark look alike (same_in_dark), so a pick looks in a Dock of the Dark icon
style as it does on its tile in Settings; the clear and tinted looks are macOS's. The two hand-made icons keep their
designer's dark look, on macOS's black tile: Segments on sand (Cra.app's own icon) and Original on silver.

A mark keeps its colours on every background but where they wouldn't read, picked by looking at macOS's renders:
  - Mono's ribbons are white on a coloured tile and near black (#1b1c20) on sand and silver, where white goes.
  - Violet's #220a7e border is a rim on Arc's tile only; anywhere else it would be a dark line round a dark C, so it is
    Segments' white.
The pair a hand-made icon is, original on silver, is that icon as Gilad made it.

The ids (CraCore's AppIconBundle, the same order): Segments on sand is Cra.app's own icon and isn't written; four pairs
keep the ids they had as icons of their own (original, midnight, mono, violet) and every other is <mark>-<background>.
  python3 scripts/make-layered-app-icons.py <out dir>
  python3 scripts/make-layered-app-icons.py --list   (the ids, one a line, writing nothing)
"""
import copy
import json
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEGMENTS = os.path.join(ROOT, "resources", "AppIcon.icon")
ORIGINAL = os.path.join(ROOT, "resources", "AppIcon-Original.icon")

MARKS = ["segments", "original", "mono", "violet"]
BACKGROUNDS = ["sand", "silver", "midnight", "blue", "violet", "forest", "amber", "coral"]
NAMED = {("segments", "sand"): "segments", ("original", "silver"): "original", ("segments", "midnight"): "midnight",
         ("mono", "blue"): "mono", ("violet", "violet"): "violet"}
LIGHT = {"silver", "amber"}

# Segments' ribbons, front to back as Icon Composer stacks them (its first group is in front): blue, coral, green,
# yellow, the reverse of the order brand/cra-segments-icon.svg paints them in.
BLUE, CORAL, GREEN, YELLOW = "cra-1", "cra-2", "cra-3", "cra-4"


def icon_id(mark, background):
    return NAMED.get((mark, background), f"{mark}-{background}")


def ids():
    return [icon_id(m, b) for m in MARKS for b in BACKGROUNDS if (m, b) != ("segments", "sand")]


def srgb(hex_colour, opacity=1):
    r, g, b = (int(hex_colour[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return f"srgb:{r:.5f},{g:.5f},{b:.5f},{opacity:.5f}"


def layers(icon):
    return [layer for group in icon["groups"] for layer in group["layers"]]


def set_default_fill(layer, value):
    """The fill for the light look; the dark and tinted looks keep the mark's."""
    for spec in layer["fill-specializations"]:
        if "appearance" not in spec:
            spec["value"] = value


def gradient(top, bottom, diagonal=False):
    start, stop = ({"x": 0, "y": 1}, {"x": 1, "y": 0}) if diagonal else ({"x": 0.5, "y": 1}, {"x": 0.5, "y": 0})
    return {"linear-gradient": [srgb(top), srgb(bottom)], "orientation": {"start": start, "stop": stop}}


def same_in_dark(icon):
    """The dark look is the light one: the tile keeps the picked background and every layer its colour. Left to macOS,
    the Dark icon style puts every icon on its own black tile, so all eight backgrounds gave the same icon in a Dark
    Dock, Gilad's dark look greyed the white border, and Mono's C took the tile's colour or went near black on black."""
    fill = icon.pop("fill")
    icon["fill-specializations"] = [{"value": fill}, {"appearance": "dark", "value": copy.deepcopy(fill)}]
    for layer in layers(icon):
        specs = layer["fill-specializations"]
        default = next(spec["value"] for spec in specs if "appearance" not in spec)
        specs[:] = [spec for spec in specs if spec.get("appearance") != "dark"]
        specs.insert(1, {"appearance": "dark", "value": copy.deepcopy(default)})


def recolour(icon, colours):
    for layer in layers(icon):
        set_default_fill(layer, {"solid": srgb(colours[int(layer["name"][-1])-1])})

def segments(icon, background):
    if background in LIGHT:
        recolour(icon, ["#223bd7", "#542aa3", "#112474"])

def original(icon, background):
    recolour(icon, ["#0435b8", "#0c85ac", "#0a367e"] if background in LIGHT else ["#60fcff", "#83efff", "#e7ffff"])

def mono(icon, background):
    recolour(icon, ["#17172e" if background in LIGHT else "#ffffff"] * 3)

def violet(icon, background):
    recolour(icon, ["#aa27ae", "#7d2ca4", "#57127f"] if background in LIGHT else ["#ff88e5", "#ffae6c", "#ffe4fa"])

GENERATED = {}
MARK_SOURCES = {"segments": (SEGMENTS, segments), "original": (SEGMENTS, original), "mono": (SEGMENTS, mono),
                "violet": (SEGMENTS, violet)}


def backgrounds():
    return {
        "sand": json.load(open(os.path.join(SEGMENTS, "icon.json")))["fill"],
        "silver": json.load(open(os.path.join(ORIGINAL, "icon.json")))["fill"],
        "midnight": gradient("#2c2e36", "#16171b"),
        "blue": gradient("#5a84f8", "#2f58d8", diagonal=True),
        "violet": {"solid": srgb("#100146")},
        "forest": gradient("#2f8a5f", "#1d5c41"),
        "amber": gradient("#ffbf4d", "#f28c28"),
        "coral": gradient("#ff7d6e", "#e2483d"),
    }


def write(out_root, mark, background, fills):
    out = os.path.join(out_root, f"AppIcon-{icon_id(mark, background)}.icon")
    shutil.rmtree(out, ignore_errors=True)
    source, adapt = MARK_SOURCES[mark]
    icon = json.load(open(os.path.join(source, "icon.json")))
    icon["fill"] = copy.deepcopy(fills[background])
    adapt(icon, background)
    same_in_dark(icon)
    os.makedirs(os.path.join(out, "Assets"))
    for image in sorted({layer["image-name"] for layer in layers(icon)}):
        if image in GENERATED:
            with open(os.path.join(out, "Assets", image), "w") as f:
                f.write(GENERATED[image]())
        else:
            shutil.copy(os.path.join(source, "Assets", image), os.path.join(out, "Assets", image))
    with open(os.path.join(out, "icon.json"), "w") as f:
        json.dump(icon, f, indent=2)
        f.write("\n")
    return out


def main():
    if sys.argv[1:] == ["--list"]:
        print("\n".join(ids()))
        return
    if len(sys.argv) != 2 or sys.argv[1].startswith("-"):
        sys.exit("usage: make-layered-app-icons.py <out dir> | --list")
    os.makedirs(sys.argv[1], exist_ok=True)
    fills = backgrounds()
    for mark in MARKS:
        for background in BACKGROUNDS:
            if (mark, background) != ("segments", "sand"):
                print(write(sys.argv[1], mark, background, fills))


if __name__ == "__main__":
    main()
