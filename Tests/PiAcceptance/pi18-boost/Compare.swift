import AppKit

// The archived Arc captures are rescaled to a height of 900 pixels. Compare full
// panels in the reference raster, in sRGB over white, with no crop or mask.
func picture(_ url: URL) throws -> CGImage {
    let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(source, 0, nil)!
}
func rendered(_ image: CGImage, width: Int, height: Int) -> [UInt8] {
    var pixels = [UInt8](repeating: 255, count: width * height * 4)
    pixels.withUnsafeMutableBytes { p in
        let ctx = CGContext(data: p.baseAddress, width: width, height: height,
                            bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return pixels
}
let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for (name, points, width) in [("editor", 183, 280), ("code", 480, 734)] {
    let arc = try picture(URL(fileURLWithPath: "docs/screenshots/arc-boost-\(name).png"))
    let pi = try picture(base.appendingPathComponent("\(name).png"))
    precondition(arc.width == width && arc.height == 900)
    let scale = pi.height / 588
    precondition([1, 2].contains(scale) && pi.height == 588 * scale && pi.width == points * scale)
    let a = rendered(arc, width: width, height: 900)
    let b = rendered(pi, width: width, height: 900)
    let pixels = width * 900
    var exact = 0, beyond = 0, total = 0
    var controls = 0, controlsError = 0, controlsBeyond = 0
    for start in stride(from: 0, to: pixels * 4, by: 4) {
        var largest = 0
        let row = start / 4 / width
        // The archived Code body contains an internal-page error. Report
        // its full difference as well as a separate reading for its controls.
        let control = name == "code" && (row < 61 || row >= 795)
        for c in 0..<3 {
            let error = abs(Int(a[start+c]) - Int(b[start+c]))
            largest = max(largest, error)
            total += error
            if control { controlsError += error }
        }
        if largest > 0 { exact += 1 }
        if largest > 12 { beyond += 1 }
        if control {
            controls += 1
            if largest > 12 { controlsBeyond += 1 }
        }
    }
    print("\(name) | Pi \(points) × 588 pt at \(scale)× | Arc \(width) × 900 px | \(exact)/\(pixels) differing pixels | \(beyond) with a channel >12 apart | mean absolute channel error \(String(format: "%.3f", Double(total)/Double(3*pixels)))")
    if controls > 0 {
        print("Code top 61 and bottom 105 rows | \(controlsBeyond)/\(controls) with a channel >12 apart | mean absolute channel error \(String(format: "%.3f", Double(controlsError)/Double(3*controls)))")
    }
}
