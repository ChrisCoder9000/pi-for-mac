// Build the two Finder backgrounds in points so the arrow aligns with the live icons.
// The installed app supplies the disk icon. There are no app icons baked into the artwork.
import AppKit

struct Layout: Decodable {
    let width, height, iconY, iconSize, iconInset: Int
}
let args = CommandLine.arguments
precondition(args.count == 4, "Expected layout.json, output directory and preview number")
let layout = try JSONDecoder().decode(Layout.self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
let width = CGFloat(layout.width), height = CGFloat(layout.height)
let out = URL(fileURLWithPath: args[2], isDirectory: true)
let preview = args[3]
typealias RGB = SIMD3<Double>

func blend(_ a: RGB, _ b: RGB, _ u: Double) -> RGB {
    a + (b - a) * min(1, max(0, u))
}
func bell(_ distance: Double) -> Double { exp(-distance * distance) }
func smooth(_ x: Double) -> Double {
    let a = min(1, max(0, x))
    return a * a * (3 - 2 * a)
}

// A family of satin folds with different highlights, transmitted light and soft shadows.
func color(at x: Double, _ y: Double) -> RGB {
    let white = RGB(255, 255, 255)
    var c = RGB(250, 250, 255)
    c = blend(c, RGB(174, 178, 255), 0.82 * bell((x + 0.04) / 0.35) * bell((y - 0.18) / 0.68))
    c = blend(c, RGB(135, 223, 255), 0.77 * bell((x - 1.05) / 0.35) * bell((y - 0.34) / 0.63))
    c = blend(c, RGB(246, 202, 255), 0.62 * bell((x - 0.27) / 0.23) * bell((y + 0.10) / 0.35))
    c = blend(c, RGB(207, 204, 255), 0.84 * bell((x - 0.46) / 0.6) * bell((y - 1.11) / 0.33))
    c = blend(c, white, 0.23 * bell((x - 0.5) / 0.32) * bell((y - 0.35) / 0.35))

    func fold(_ top: Double, _ scale: Double, _ sheen: RGB, _ mid: RGB, _ base: RGB, _ opacity: Double) {
        let v = (y - top) / scale
        if v < -0.22 { return }
        c = blend(c, white, 0.38 * bell(v / 0.072))
        var silk = blend(sheen, mid, smooth(pow(max(0, v), 0.62)))
        silk = blend(silk, base, smooth((v - 0.36) / 1.05))
        silk = blend(silk, white, 0.76 * bell(v / 0.012))
        c = blend(c, silk, opacity * smooth((y - top) * 615 + 0.5))
    }
    let blue = RGB(58, 89, 234), violet = RGB(105, 70, 235)
    let lilac = RGB(178, 152, 255), ice = RGB(139, 232, 255)
    let dy = x - 0.5
    fold(0.82 - 1.46 * dy * dy + 0.072 * sin(7 * x - 0.45), 0.28,
         white, blend(lilac, ice, x), blue, 0.46)
    fold(0.975 - 0.66 * pow(x, 2.8) - 0.086 * sin(5.5 * x + 1.0), 0.36,
         RGB(222, 251, 255), RGB(105, 192, 255), RGB(61, 93, 246), 0.78)
    fold(0.43 + 0.57 * (1 - exp(-4.3 * x)) + 0.055 * sin(6.6 * x + 0.3), 0.42,
         RGB(244, 241, 255), lilac, violet, 0.94)
    fold(0.98 - 0.66 * x * x * x + 0.11 * sin(5.55 * x - 0.8), 0.29,
         RGB(181, 249, 255), RGB(62, 172, 253), RGB(46, 85, 235), 0.86 * smooth((x - 0.19) / 0.78))
    fold(0.724 + 0.27 * sin(4.05 * x - 0.24) + 0.30 * x, 0.30,
         RGB(233, 239, 255), RGB(125, 137, 255), RGB(66, 66, 217), 0.94)
    fold(1.05 - 0.33 * x + 0.095 * sin(6.9 * x - 0.1), 0.22,
         RGB(226, 239, 255), RGB(122, 142, 255), RGB(68, 61, 218), 0.84)
    fold(0.92 + 0.07 * sin(6.7 * x - 1.1) - 0.14 * pow(x, 6), 0.21,
         RGB(194, 198, 255), blue, RGB(50, 42, 166), 0.83)
    return c
}

func render(_ scale: Int) throws {
    let w = layout.width * scale, h = layout.height * scale
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = NSSize(width: width, height: height)
    var seed: UInt64 = 314159
    for j in 0..<h {
        let row = image.bitmapData! + j * image.bytesPerRow
        for i in 0..<w {
            let p = color(at: (Double(i) + 0.5) / Double(w), (Double(j) + 0.5) / Double(h))
            seed = seed &* 6364136223846793005 &+ 1
            let dither = Double(seed >> 56) / 128 - 0.5
            for k in 0..<3 { row[4*i+k] = UInt8(clamping: Int(p[k] + dither)) }
            row[4*i+3] = 255
        }
    }
    let ctx = NSGraphicsContext(bitmapImageRep: image)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let ink = NSColor(srgbRed: 0.085, green: 0.094, blue: 0.23, alpha: 1)
    let blue = NSColor(srgbRed: 0.25, green: 0.30, blue: 0.89, alpha: 1)
    func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, _ kern: CGFloat) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                   .foregroundColor: color, .kern: kern])
    }
    func center(_ value: NSAttributedString, _ y: CGFloat) {
        let size = value.size()
        let x = round((width - size.width) / 2)
        value.draw(at: CGPoint(x: x, y: round(height - y - size.height / 2)))
    }
    let heading = NSMutableAttributedString(attributedString: text("Welcome to ", 40, .bold, ink, -1.32))
    heading.append(text("Pi", 40, .bold, blue, -1.32))
    center(heading, 54)
    center(text("Drag Pi to the Applications folder.", 18, .medium, ink.withAlphaComponent(0.76), -0.28), 97)

    let cx = width / 2, cy = height - CGFloat(layout.iconY)
    for (offset, radius, alpha): (CGFloat, CGFloat, CGFloat) in [(-57, 2.6, 0.19), (-44, 3.1, 0.36), (-30, 3.5, 0.62)] {
        blue.withAlphaComponent(alpha).setFill()
        NSBezierPath(ovalIn: NSRect(x: cx + offset - radius, y: cy - radius, width: radius * 2, height: radius * 2)).fill()
    }
    let line = NSBezierPath()
    line.lineWidth = 7
    line.lineJoinStyle = .round
    line.lineCapStyle = .round
    line.move(to: NSPoint(x: cx - 15, y: cy))
    line.line(to: NSPoint(x: cx + 46, y: cy))
    line.move(to: NSPoint(x: cx + 28, y: cy + 19))
    line.line(to: NSPoint(x: cx + 47, y: cy))
    line.line(to: NSPoint(x: cx + 28, y: cy - 19))
    blue.setStroke()
    line.stroke()

    let note = text("Preview \(preview)   ·   Use a test account and sample data", 13, .medium,
                    ink.withAlphaComponent(0.84), -0.05)
    let noteWidth = ceil(note.size().width) + 34
    let noteY = height - 79
    let plate = NSBezierPath(roundedRect: NSRect(x: cx - noteWidth / 2, y: height - noteY - 17,
                                                 width: noteWidth, height: 34), xRadius: 17, yRadius: 17)
    NSColor.white.withAlphaComponent(0.62).setFill()
    plate.fill()
    NSColor.white.withAlphaComponent(0.92).setStroke()
    plate.lineWidth = 0.85
    plate.stroke()
    center(note, noteY)
    NSGraphicsContext.restoreGraphicsState()
    let filename = scale == 1 ? "pi.png" : "pi@2x.png"
    try image.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(filename))
}
try render(1)
try render(2)
