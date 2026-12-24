// Decode in the same color space as scripts/compare-png.swift. No images are created.
import AppKit
import CryptoKit
import Vision

struct Ink: Decodable {
    let center: Int
    let bounds: [Int]
}
struct Expectation: Decodable {
    let width: Int, height: Int, changed: Int
    let sourceDigest: String, pi9Digest: String
    let ink: [Ink]
}

var failures = 0
func check(_ condition: Bool, _ message: String) {
    print(condition ? "PASS" : "FAIL", message)
    if !condition { failures += 1 }
}

struct Pixels {
    let width: Int, height: Int
    let data: [UInt8]
    init(_ url: URL) throws {
        guard let cg = NSBitmapImageRep(data: try Data(contentsOf: url))?.cgImage else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let w = cg.width, h = cg.height
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        guard let context = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileReadCorruptFile) }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        self.width = w
        self.height = h
        self.data = rgba
    }
    var digest: String {
        SHA256.hash(data: Data(data)).map { String(format: "%02x", $0) }.joined()
    }

    // White foreground in Developer Mode and dark foreground on a normal toolbar.
    // These measurements supplement the full RGBA signature and never mask pixels.
    func ink(center: Int) -> [Int] {
        let c = height / 2
        var xs = [Int](), ys = [Int]()
        for y in c - 24 ..< c + 24 {
            for x in center - 24 ..< center + 24 {
                let idx = (y * width + x) * 4
                guard data[idx + 3] > 140, height == 64 ? data[idx] < 200 : data[idx] > 160 else { continue }
                xs.append(x)
                ys.append(y)
            }
        }
        guard !xs.isEmpty else { return [] }
        return [xs.min()!, ys.min()!, xs.max()!, ys.max()!, xs.count]
    }
    func changed(from reference: Pixels) -> (Int, [Int]) {
        var count = 0, x0 = width, y0 = height, x1 = -1, y1 = -1
        for offset in stride(from: 0, to: data.count, by: 4) {
            guard (0..<4).contains(where: { abs(Int(data[offset + $0]) - Int(reference.data[offset + $0])) > 12 }) else { continue }
            let x = offset / 4 % width, y = offset / 4 / width
            count += 1
            x0 = min(x0, x); x1 = max(x1, x)
            y0 = min(y0, y); y1 = max(y1, y)
        }
        return (count, count == 0 ? [] : [x0, y0, x1, y1])
    }
}

func readText(_ url: URL) throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    request.preferBackgroundProcessing = true
    try VNImageRequestHandler(url: url, options: [:]).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
}

let expected = try JSONDecoder().decode([String: Expectation].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let work = URL(fileURLWithPath: CommandLine.arguments[2])
check(expected.count == 4, "Four independent Preview 9 signatures")
for name in expected.keys.sorted() {
    let spec = expected[name]!
    let media = name == "library-media-welcome"
    let scenario = media ? name : "toolbar-pinned-extensions"
    let ref = URL(fileURLWithPath: "Tests/Snapshots/" + name + ".png")
    let screen = work.appendingPathComponent("build/scenarios/" + scenario + "/snapshots/" + name + ".png")
    let reference = try Pixels(ref), actual = try Pixels(screen)
    print("IMAGE", name)
    check(reference.digest == spec.sourceDigest, "Unchanged source reference")
    guard reference.width == spec.width, reference.height == spec.height,
          actual.width == spec.width, actual.height == spec.height else {
        check(false, "Geometry \(actual.width) x \(actual.height)"); continue
    }
    let (changes, box) = actual.changed(from: reference)
    print("SOURCE", changes, "pixels differ within", box)
    check(changes == spec.changed, "Same upstream difference count as Preview 9")
    check(actual.digest == spec.pi9Digest, "All \(actual.width * actual.height) RGBA pixels identical to Preview 9")
    if actual.digest != spec.pi9Digest { print("OBSERVED", actual.digest) }
    let label = try readText(screen)
    if media {
        let old = try readText(ref)
        check(label.contains("Search Media") && label.contains("Your Media in the Library")
              && label.contains("the Pi Library!") && label.contains("Show Media")
              && label.contains("Media never leaves your computer"), "Welcome, action and privacy labels")
        check(old.replacingOccurrences(of: "the Cra Library!", with: "the Pi Library!") == label,
              "OCR text agrees after the single product name change")
    } else {
        let site = name == "toolbar-pinned-developer" ? "http://127.0.0.1:47125/page.html?n=pins" : "127.0.0.1"
        check(label.contains(site), "Address " + site)
        let measured = spec.ink.map { actual.ink(center: $0.center) }
        check(measured == spec.ink.map(\.bounds), "\(spec.ink.count) glyph bounding boxes and ink counts")
        if name == "toolbar-pinned-split-pane" {
            check(actual.ink(center: 826) == [812,19,839,46,357], "Options uses the normal toolbar split symbol")
        }
    }
}
exit(failures == 0 ? 0 : 1)
