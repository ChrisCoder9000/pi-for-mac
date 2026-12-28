"""Instrument SwiftUI inputs in a disposable copy. No app entry, Dock writes or network clients."""
from pathlib import Path
import sys
import re
src = Path("Sources/Cra")
ui = src / "UI/Settings"


def once(text, key, replacement):
    assert text.count(key) == 1, key
    return text.replace(key, replacement)


print("import SwiftUI\nimport AppKit\nimport CraCore")
pages = (ui / "TabsLinksPages.swift").read_text()
pages = pages[pages.index("struct PreviewsPage:"):pages.index("/// Tabs & Links ▸ Behavior")]
pages, count = re.subn(r'Toggle\((L10n.tr\("[^"]+"\)), isOn: (.+)\).previewOption\("(\w+)"\)',
                       r'Toggle(\1, isOn: Readout.option("\3", \1, \2)).previewOption("\3")', pages)
assert count == 10
print(once(pages, "selection: $selectedProfile", "selection: Readout.profile($selectedProfile)"))
chip = (ui / "ShortcutRecorder.swift").read_text()
chip = chip[chip.index("struct ShortcutChip:"):]
for part in ["Label", "Value", "Hint"]:
    chip = once(chip, f".accessibility{part}(", f".observed{part}(")
# High-contrast appearance alone does not set the OS accessibility flag.
# Inject the environment value, then observe the stroke actually passed to SwiftUI.
chip = once(chip, r"@Environment(\.colorSchemeContrast) private var contrast",
            "private var contrast: ColorSchemeContrast { Readout.contrast }")
print(once(chip, "lineWidth: strong ? 1.5 : 1", "lineWidth: Readout.stroke(strong ? 1.5 : 1)"))
manager = (src / "Services/AppIconManager.swift").read_text()
print("extension AppIconManager {")
print(manager[manager.index("    struct Option:"):manager.index("    // Shared with Sources/CraDockTile")])
print("}")
icons = (ui / "AppIconPicker.swift").read_text()
icons = once(icons, "List(ids, id:", "List(Readout.ids(ids), id:")
icons = once(icons, "selection: Binding<String?>(", "selection: Readout.selection(Binding<String?>(")
icons = once(icons, "})) { id in", "}))) { id in")
icons = once(icons, '.frame(height: 81)', r'''.frame(height: 81)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { Readout.heights[id] = $0 }''')
Path(sys.argv[1]).write_text(icons)
