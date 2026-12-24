// Measure historical Pi and newly captured controls. No pixels are modified.
// Color decoding matches the original scripts/compare-png.swift comparator.
import AppKit
import CryptoKit
import Vision

let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let image = NSBitmapImageRep(data: try Data(contentsOf: url))?.cgImage else {
    throw CocoaError(.fileReadCorruptFile)
}
let width = image.width, height = image.height
var rgba = [UInt8](repeating: 0, count: width * height * 4)
try rgba.withUnsafeMutableBytes { bytes in
    guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileReadCorruptFile) }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
}
let digest = SHA256.hash(data: Data(rgba)).map { String(format: "%02x", $0) }.joined()

// Fully specified control cells from the earlier measurements. These metrics
// are supplementary to the full-frame comparison. They never hide a change.
func ink(center: Int) throws -> [Int] {
    guard center >= 24, center + 24 <= width, height >= 48 else { throw CocoaError(.fileReadCorruptFile) }
    var xs = [Int](), ys = [Int]()
    for y in height / 2 - 24 ..< height / 2 + 24 {
        for x in center - 24 ..< center + 24 {
            let idx = (y * width + x) * 4
            guard rgba[idx + 3] > 140, height == 64 ? rgba[idx] < 200 : rgba[idx] > 160 else { continue }
            xs.append(x)
            ys.append(y)
        }
    }
    guard !xs.isEmpty else { return [] }
    return [xs.min()!, ys.min()!, xs.max()!, ys.max()!, xs.count]
}
let bounds = try CommandLine.arguments.dropFirst(2).map { try ink(center: Int($0)!) }
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
request.recognitionLanguages = ["en-US"]
request.preferBackgroundProcessing = true
try VNImageRequestHandler(url: url, options: [:]).perform([request])
let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
let output: [String: Any] = ["width": width, "height": height, "digest": digest, "bounds": bounds, "text": text]
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys]))
