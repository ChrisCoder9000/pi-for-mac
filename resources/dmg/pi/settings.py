"""Finder layout for Pi. The app and destination are real Finder items."""
import json
import os.path

source = defines["stage"]  # supplied by dmgbuild
with open(os.path.join(source, "layout.json"), encoding="utf-8") as file:
    layout = json.load(file)

app = defines["app"]
format = "UDZO"
filesystem = "HFS+"
files = [app, os.path.join(source, "Read Me.txt"), os.path.join(source, "Licenses")]
symlinks = {"Applications": "/Applications"}
# The originals remain accessible on the volume via Go to Folder or ⌘⇧.
hide = ["Read Me.txt", "Licenses"]
icon = os.path.join(app, "Contents", "Resources", "AppIcon.icns")
background = os.path.join(source, "pi.tiff")
window_rect = ((160, 124), (layout["width"], layout["height"]))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False
show_item_info = False
arrange_by = None
label_pos = "bottom"
text_size = layout["labelSize"]
icon_size = layout["iconSize"]
icon_locations = {
    "Pi.app": (layout["iconInset"], layout["iconY"]),
    "Applications": (layout["width"] - layout["iconInset"], layout["iconY"]),
}
