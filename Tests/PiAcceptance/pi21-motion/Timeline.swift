import AppKit
import CraCore

/// Read the installed named colors through AppKit so the catalogue's color
/// space is respected. No application, window, browser or profile is opened.
@main struct Timeline {
    static func main() throws {
        let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            .appendingPathComponent("Contents/Resources", isDirectory: true)
        let brand = Bundle(url: resources.appendingPathComponent("ARCClients_BaseAssets.bundle"))!
        let editor = Bundle(url: resources.appendingPathComponent("ARC_SpaceStyleEditor.bundle"))!
        let groups = ["Brand", "Brand", "Pastel", "Drab", "Greyscale"]
        let pages = SpaceColorPresets.pages
        precondition(pages.map(\.group) == groups)
        var distinct = Set<String>()
        for (pageNumber, page) in pages.enumerated() {
            let swatches = page.swatches
            precondition(swatches.count == 9)
            for i in swatches.indices {
                let key = "ColorPicker\(groups[pageNumber])\(i + 1)"
                precondition(page.name(i) == key)
                let bundle = pageNumber < 2 ? brand : editor
                for mode in [NSAppearance.Name.aqua, .darkAqua] {
                    guard let appearance = NSAppearance(named: mode) else { fatalError("Missing appearance") }
                    appearance.performAsCurrentDrawingAppearance {
                        guard let color = NSColor(named: NSColor.Name(key), bundle: bundle)?.usingColorSpace(.sRGB) else {
                            fatalError("Missing or invalid named color \(key)")
                        }
                        let rgb = [color.redComponent, color.greenComponent, color.blueComponent].map {
                            Int((max(0, min(1, $0)) * 255).rounded())
                        }
                        let hex = String(format: "#%02X%02X%02X", rgb[0], rgb[1], rgb[2])
                        precondition(color.alphaComponent == 1 && swatches[i].first == hex,
                                     "Different primary color for \(key) in \(mode.rawValue)")
                    }
                }
                distinct.insert(key)
            }
        }
        precondition(distinct.count == 36)
        print("PASS 36 named sRGB colors, 45 primary swatches and names across five pages in Aqua and Dark Aqua")
        typealias Motion = AppearanceGlyphMotion
        let auto = Motion.stars("auto"), dark = Motion.stars("dark")
        precondition(auto.count == 3 && dark.count == 2 && Motion.stars("light").isEmpty)
        let stars = auto + dark
        precondition(stars.allSatisfy { Motion.scale($0, at: 0) == 1 })
        precondition(Motion.sunAngle(at: 0) == 0)
        for tick in 0...2880 {
            let t = Double(tick) / 120
            let values = stars.map { Motion.scale($0, at: t) } + [Motion.sunAngle(at: t)]
            print(tick, values.map { String($0) }.joined(separator: " "))
        }
    }
}
