import AppKit

// Measure the archived panel at its original resolution. Its content begins
// below the arrow at (19, 415). Do not count the popover blur or shadow as ink.
func read(_ path: String) -> CGImage {
    let url = URL(fileURLWithPath: path) as CFURL
    return CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url, nil)!, 0, nil)!
}

func centers(_ image: CGImage, left: Int, top: Int, scale: Double, labels: Bool) -> [Double] {
    var pixels = [UInt8](repeating: 255, count: image.width * image.height * 4)
    pixels.withUnsafeMutableBytes { p in
        let context = CGContext(data: p.baseAddress, width: image.width, height: image.height,
                                bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    var groups: [ClosedRange<Int>] = []
    // Text has dark strokes. The gray track is a continuous run to the
    // left of each thumb. These tests are independent of text antialiasing.
    let columns = (left + Int(21 * scale))..<(left + Int((labels ? 142 : 92) * scale))
    for row in top..<min(image.height, top + Int(206 * scale)) {
        let matches = columns.filter { pixels[(row * image.width + $0) * 4] < (labels ? 135 : 201) }
        guard labels ? matches.count > 2 : matches.count >= columns.count - 2 else { continue }
        if let last = groups.last, row - last.upperBound <= 3 {
            groups[groups.count - 1] = last.lowerBound...row
        } else {
            groups.append(row...row)
        }
    }
    precondition(groups.count == 3, "Expected three separate rows, got \(groups)")
    return groups.map { Double($0.lowerBound + $0.upperBound + 1 - 2 * top) / (2 * scale) }
}

let arc = read("docs/screenshots/arc-boost-adv.png")
let pi = read(CommandLine.arguments[1])
precondition(arc.height == 900 && [224, 448].contains(pi.width))
let scale = Double(pi.width) / 224
precondition(abs(Double(pi.height) / scale - 315 * 588.0 / 900) < 1)
for labels in [true, false] {
    let reference = centers(arc, left: 19, top: 415, scale: 900.0 / 588, labels: labels)
    let observed = centers(pi, left: 0, top: 0, scale: scale, labels: labels)
    let peak = zip(reference, observed).map { abs($0 - $1) }.max()!
    print("Advanced", labels ? "labels" : "sliders", observed, "largest center difference in points", peak)
    precondition(peak <= 1.0)
}
