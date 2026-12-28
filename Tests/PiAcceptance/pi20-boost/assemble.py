"""Use Pi's real panel classes, SwiftUI body, font cells, wheel, code editor, and picker."""
from pathlib import Path
import sys

ui = Path("Sources/Cra/UI")
editor = (ui / "Boosts/BoostEditor.swift").read_text()
colors = (ui / "Colors.swift").read_text()
sidebar = (ui / "Sidebar/List/SidebarView.swift").read_text()
space = (ui / "Windows/SpaceStyleEditor.swift").read_text()


def block(text, start, end):
    first = text.index(start)
    return text[first:text.index(end, first + len(start))]


parts = [
    "import CraCore",
    block(colors, "import AppKit", "    /// A color held as Display P3") + "}",
    block(sidebar, "final class FlippedView: NSView", "\n}") + "\n}",
    "enum BoostEditorController {",
    block(editor, "    struct PageActions", "\n    }") + "\n    }",
    "}",
    "enum ColorPillButtonStyle {",
    block(space, "    static let hovered: CGFloat", "\n"),
    "}",
    block(editor, "@MainActor\n@Observable\nfinal class BoostEditorModel", "/// The Code panel's editor:"),
    editor[editor.index("private struct Hovering<"):],
    (ui / "Boosts/BoostCodeEditor.swift").read_text(),
    (ui / "Boosts/BoostCodeColorPicker.swift").read_text(),
    Path(__file__).with_name("Render.in").read_text(),
]
Path(sys.argv[1]).write_text("\n".join(parts))
