"""Check the read-only, compressed Pi disk image before releasing it."""
import filecmp
import json
import os
from pathlib import Path
import stat
import sys

from ds_store import DSStore
from mac_alias import Alias


def check(ok, description):
    if not ok:
        raise SystemExit(f"Installer check failed: {description}")


def verify_tree(source, copy):
    """Compare file bytes and symlink destinations without following framework links."""
    check({f.name for f in source.iterdir()} == {f.name for f in copy.iterdir()}, copy)
    for item in source.iterdir():
        target = copy / item.name
        check(item.is_symlink() == target.is_symlink(), target)
        if item.is_symlink():
            check(os.readlink(item) == os.readlink(target), target)
        elif item.is_dir():
            verify_tree(item, target)
        else:
            check(filecmp.cmp(item, target, shallow=False), target)


stage, app = map(Path, sys.argv[1:])
volume = stage / "volume"
layout = json.loads((stage / "layout.json").read_text())
visible = {f.name for f in volume.iterdir()
           if not f.name.startswith(".") and not f.lstat().st_flags & stat.UF_HIDDEN}
check(visible == {"Applications", "Pi.app"}, f"visible Finder items {visible}")
check(os.readlink(volume / "Applications") == "/Applications", "Applications link")
verify_tree(app, volume / "Pi.app")
verify_tree(stage / "Licenses", volume / "Licenses")
for original, packaged in [
    (stage / "Read Me.txt", "Read Me.txt"),
    (app / "Contents/Resources/AppIcon.icns", ".VolumeIcon.icns"),
    (stage / "pi.tiff", ".background.tiff"),
]:
    check(filecmp.cmp(original, volume / packaged, shallow=False), packaged)

with DSStore.open(str(volume / ".DS_Store"), "r") as store:
    window = store["."]["bwsp"]
    view = store["."]["icvp"]
    size = "{%d, %d}" % (layout["width"], layout["height"])
    check(window["WindowBounds"].endswith(size + "}"), "window size")
    for key in ["ShowToolbar", "ShowSidebar", "ShowStatusBar", "ShowTabView", "ShowPathbar"]:
        check(not window[key], key)
    check(store["."]["icvl"] == (b"type", b"icnv") and view["arrangeBy"] == "none", "icon view")
    check(view["labelOnBottom"] and view["textSize"] == layout["labelSize"], "labels")
    check(view["iconSize"] == layout["iconSize"], "icon size")
    alias = Alias.from_bytes(view["backgroundImageAlias"])
    check(view["backgroundType"] == 2 and alias.target.posix_path == "/.background.tiff",
          "background image")
    inset, y = layout["iconInset"], layout["iconY"]
    check(store["Pi.app"]["Iloc"] == (inset, y), "Pi position")
    check(store["Applications"]["Iloc"] == (layout["width"] - inset, y), "Applications position")
