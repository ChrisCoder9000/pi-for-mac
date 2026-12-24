import CoreGraphics
import CraCore
import Foundation
import ImageIO
import Testing

/// Pi for Mac uses the adaptive π icon and renderings produced by the package
/// scripts. The source checkout also holds the upstream flat artwork.
struct AppIconGridTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/739")) func theBundledIconSitsOnApplesGrid() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("cra-app-icon-grid-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        let process = Process()
        process.executableURL = root.appendingPathComponent("scripts/compile-app-icon.sh")
        process.arguments = [out.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let icns = out.appendingPathComponent("AppIcon.icns")
        let source = try #require(CGImageSourceCreateWithURL(icns as CFURL, nil))
        let largest = (0..<CGImageSourceGetCount(source)).compactMap { CGImageSourceCreateImageAtIndex(source, $0, nil) }
            .max { $0.width < $1.width }
        let image = try #require(largest)
        #expect(image.width == 1024)
        let box = try #require(Self.opaqueBox(image))
        // Apple's grid: the tile from 100 to 924 px. Its shadow may reach a little further down.
        #expect(box.minX >= 90 && box.minY >= 90, "the tile starts at \(box.minX), \(box.minY)")
        #expect(box.maxX <= 934 && box.maxY <= 950, "the tile ends at \(box.maxX), \(box.maxY)")
        #expect(box.width >= 800, "the tile is \(box.width) px wide")
    }

    /// Keep the grid contract for the inherited flat sources as well.
    @Test(.bug("https://github.com/crabrowser/cra/issues/865")) func theGlassSegmentsTileSitsOnTheGrid() throws {
        let png = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("resources/app-icons/segments-glass.png")
        let source = try #require(CGImageSourceCreateWithURL(png as CFURL, nil), "segments-glass.png is missing")
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 512 && image.height == 512)
        let box = try #require(Self.opaqueBox(image))
        #expect(box.minX >= 45 && box.minY >= 45 && box.maxX <= 467 && box.maxY <= 475, "the tile is at \(box)")
        #expect(box.width >= 400, "the tile is \(box.width) px wide")
    }

    /// The original C remains available as a legacy source asset.
    @Test(.bug("https://github.com/crabrowser/cra/issues/935")) func theOriginalTileIsGiladsOnTheGrid() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("resources/AppIcon-Original.icon/icon.json").path))
        let png = root.appendingPathComponent("resources/app-icons/original.png")
        let source = try #require(CGImageSourceCreateWithURL(png as CFURL, nil), "original.png is missing")
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 512 && image.height == 512)
        let box = try #require(Self.opaqueBox(image))
        #expect(box.minX >= 45 && box.minY >= 45 && box.maxX <= 467 && box.maxY <= 475, "the tile is at \(box)")
        #expect(box.width >= 400, "the tile is \(box.width) px wide")
    }

    /// scripts/build.sh replaces the five legacy C tiles with Pi's generated
    /// glass images. Compare those actual products with fresh macOS renders.
    @Test func piTilesMatchTheirDockRenders() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("pi-icon-grid-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        func run(_ tool: URL, _ args: [String]) throws -> String {
            let process = Process()
            process.executableURL = tool
            process.currentDirectoryURL = Self.root
            process.arguments = args
            let pipe = Pipe()
            process.standardOutput = pipe
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0, "\(tool.lastPathComponent) failed")
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let scripts = Self.root.appendingPathComponent("scripts")
        _ = try run(scripts.appendingPathComponent("compile-app-icon.sh"), [work.path])
        _ = try run(URL(fileURLWithPath: "/usr/bin/python3"), [scripts.appendingPathComponent("make-layered-app-icons.py").path, work.path])
        let library = try run(scripts.appendingPathComponent("layered-app-icons.sh"), [])
        let layered = Self.root.appendingPathComponent(library)
        for id in ["segments", "original", "midnight", "mono", "violet"] {
            let tile = (id == "segments" ? work : layered).appendingPathComponent("\(id)-glass.png")
            let source = try #require(CGImageSourceCreateWithURL(tile as CFURL, nil), "Missing \(id) tile")
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 512 && image.height == 512)
            let pixels = try #require(Self.rgba(tile))
            try Self.verifyPi(pixels, id: id)
            if id == "segments" || id == "original" {
                let icon = id == "segments" ? Self.root.appendingPathComponent("resources/AppIcon.icon")
                    : work.appendingPathComponent("AppIcon-\(id).icon")
                let fresh = work.appendingPathComponent("\(id)-fresh.png")
                // The primary preview is reduced from the 1024 px Finder rendition.
                // Alternates are requested directly at 512 px. Rasterizing a glass
                // edge at a different scale can move it by a fraction of a pixel.
                let renderer = scripts.appendingPathComponent("render-icon-as-macos.sh")
                if id == "segments" {
                    let grid = work.appendingPathComponent("grid-1024.png")
                    _ = try run(renderer, [icon.path, grid.path, "1024"])
                    _ = try run(URL(fileURLWithPath: "/usr/bin/sips"), ["-z", "512", "512", grid.path, "--out", fresh.path])
                } else {
                    _ = try run(renderer, [icon.path, fresh.path, "512"])
                }
                let drawn = try #require(Self.rgba(fresh), "No macOS render of \(id)")
                #expect(drawn.count == pixels.count)
                let off = zip(drawn, pixels).filter { abs(Int($0) - Int($1)) > 40 }.count
                #expect(off < 2000, "\(id) differs from its macOS render in \(off) channels")
            }
        }
    }

    /// The π is centred by its outline. Look for its broad crossbar, two legs
    /// and open negative space on the 512-point preview for each colour scheme.
    private static func verifyPi(_ pixels: [UInt8], id: String) throws {
        let (left, right) = try #require(opaqueColumns(pixels))
        #expect(abs(left - 50) <= 2 && abs(right - 461) <= 2, "\(id) tile \(left)…\(right)")
        func ink(_ x: Int, _ y: Int) -> Bool {
            let i = (y * 512 + x) * 4
            let background = (y * 512 + 90) * 4
            var difference = 0
            for channel in 0..<3 {
                difference += abs(Int(pixels[i + channel]) - Int(pixels[background + channel]))
            }
            return difference > 190
        }
        var minX = 512, maxX = -1, minY = 512, maxY = -1
        for y in 90..<420 {
            for x in 90..<420 where ink(x, y) {
                minX = min(x, minX); maxX = max(x, maxX)
                minY = min(y, minY); maxY = max(y, maxY)
            }
        }
        #expect(abs(minX + maxX - left - right) <= 6, "\(id) horizontal alignment")
        #expect(abs(minY + maxY - 511) <= 12, "\(id) vertical alignment")
        #expect(abs(maxX - minX - 278) <= 7 && abs(maxY - minY - 227) <= 9, "\(id) π size")
        #expect([155, 210, 255, 310, 350].allSatisfy { ink($0, 180) }, "\(id) crossbar")
        #expect(ink(210, 280) && ink(310, 280) && !ink(255, 280), "\(id) legs")
    }

    /// Keep the optical offset of the upstream C in its legacy source files.
    @Test func everyLegacyCSitsWhereItLooksCentred() throws {
        let flat: [String: Double] = ["segments": -7, "midnight": -7, "violet": -7, "mono": -7, "colorful": -6.5,
                                      "canary": -6.5, "candy": -6, "schoolbook": -6, "early-birds": -6]
        for (id, expected) in flat.sorted(by: { $0.key < $1.key }) {
            let pixels = try #require(Self.rgba(Self.root.appendingPathComponent("resources/app-icons/\(id).png")), "\(id).png is missing")
            let (tileFrom, tileTo) = try #require(Self.opaqueColumns(pixels))
            let inset = 28, left = tileFrom + inset, right = tileTo - inset
            var from = 512, to = -1
            for y in (tileFrom + inset)..<(tileTo - inset) {
                let a = (y * 512 + left) * 4, b = (y * 512 + right) * 4
                for x in left...right {
                    let i = (y * 512 + x) * 4, k = Double(x - left) / Double(right - left)
                    let off = (0..<3).map { c in abs(Double(pixels[i + c]) - (Double(pixels[a + c]) * (1 - k) + Double(pixels[b + c]) * k)) }
                    if off.reduce(0, +) > 75 { from = min(from, x); to = max(to, x) }
                }
            }
            #expect(to > from, "no C in \(id).png")
            let off = Double(from + to) / 2 - Double(tileFrom + tileTo) / 2
            #expect(abs(off - expected) <= 2, "\(id).png's C is \(off) px from the tile's middle, not \(expected) (\(from)…\(to) of \(tileFrom)…\(tileTo))")
        }
    }

    /// Arcade and Landscape are Cra's own scenes with the C as a white line drawing (#2511): the C's line is the only pure
    /// white in them, sits where the rest of the set's does, and its outer edge is as large (271 x 310 px of 512).
    @Test(.bug("https://github.com/crabrowser/cra/issues/2511"))
    func theScenesCarryTheSetsC() throws {
        for id in ["arcade", "landscape"] {
            // Pictures, like the rest of the ready-made ones: macOS has no Icon Composer icon of them to draw.
            #expect(!AppIconBundle.drawsLayered(id, macOSMajor: 27))
            #expect(AppIconBundle.dockImage(picked: id, defaultID: "segments", bundleIconStale: false) == id)
            let pixels = try #require(Self.rgba(Self.root.appendingPathComponent("resources/app-icons/\(id).png")), "\(id).png is missing")
            let (tileFrom, tileTo) = try #require(Self.opaqueColumns(pixels))
            #expect(tileFrom == 50 && tileTo == 461, "\(id)'s tile is off the icon grid: \(tileFrom)…\(tileTo)")
            var x = (from: 512, to: -1), y = (from: 512, to: -1)
            for row in 0..<512 { for column in 0..<512 {
                let i = (row * 512 + column) * 4
                guard (0..<4).allSatisfy({ pixels[i + $0] >= 253 }) else { continue }
                x = (min(x.from, column), max(x.to, column))
                y = (min(y.from, row), max(y.to, row))
            } }
            let off = Double(x.from + x.to) / 2 - Double(tileFrom + tileTo) / 2
            #expect(abs(off + 6.5) <= 1.5, "\(id)'s C is \(off) px from the tile's middle")
            #expect(abs(x.to - x.from + 1 - 271) <= 4 && abs(y.to - y.from + 1 - 310) <= 4, "\(id)'s C is \(x.to - x.from + 1) x \(y.to - y.from + 1) px")
        }
    }

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    /// The first and last column of a 512 px picture's opaque tile.
    private static func opaqueColumns(_ pixels: [UInt8]) -> (Int, Int)? {
        let columns = (0..<512).filter { x in (0..<512).contains { y in pixels[(y * 512 + x) * 4 + 3] > 250 } }
        guard let first = columns.first, let last = columns.last else { return nil }
        return (first, last)
    }

    /// A 512 px picture's RGBA bytes.
    private static func rgba(_ url: URL) -> [UInt8]? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        var pixels = [UInt8](repeating: 0, count: 512 * 512 * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 512 * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 512, height: 512))
            return true
        }
        return drawn ? pixels : nil
    }

    /// The smallest rectangle holding every pixel more than 6 % opaque, in pixels from the top left.
    private static func opaqueBox(_ image: CGImage) -> CGRect? {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where pixels[(y * w + x) * 4 + 3] > 16 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        return maxX < 0 ? nil : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
}
