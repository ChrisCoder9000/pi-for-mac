"""Compile the production artwork views in isolation, without browser services."""
from pathlib import Path

ui = Path("Sources/Cra/UI/Settings")


def part(name, start, end=None):
    text = (ui / (name + ".swift")).read_text()
    assert text.count(start) == 1
    text = text[text.index(start):]
    return text if end is None else text[:text.index(end)]


print("import AppKit\nimport SwiftUI")
print(part("SettingsKit", "struct SettingsScallopedBand:", "/// A row of"))
print(part("MemberCardView", "private struct DefaultBrowserBanner:", "// MARK:"))
print(part("MaxPane", "private struct MaxBanner:", "/// Where the open Max"))
print(part("LinksPane", "private struct LinksHero:"))

# Isolate the card's action modifiers. An opaque rectangle displays the
# foreground in place of a glyph, without antialiasing or a live account.
column = part("MemberCardView", "private struct MemberCardColumn:", "@MainActor static func render")
start = column.rindex("            .buttonStyle(.plain)")
modifiers = column[start:column.index("\n        }", start)]
print("private struct ActionSample: View {")
for line in column.splitlines():
    if "colorSchemeContrast" in line:
        print(line)
print("    var body: some View {")
print("        Rectangle().frame(width: 24, height: 24)")
print(modifiers)
print("    }\n}")
