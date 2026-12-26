import Foundation
import CraCore
import ImageIO
import UniformTypeIdentifiers

/// Only selected document content belongs here. It can contain private text,
/// links, image metadata and code, so exported JSON needs to be kept private.
struct PiDocumentArchive: Codable {
    var piDocumentFormat: Int = 1
    var notes: [PiNote] = []
    var easels: [Board] = []
    var boosts: [Boost] = []

    /// An individual entry from a portable Spaces file. The visible summary
    /// and revision describe the exact selection the user reviewed.
    struct Space: Codable {
        let data: Data
        let title: String
        let links: [String]
        let revision: Data
    }

    enum Failure: LocalizedError {
        case missing, image, unsafe, geometry, host, unreadable, size, save
        var errorDescription: String? {
            switch self {
            case .missing: return "Missing picture. Select the original image files together with the JSON."
            case .image: return "An image could not be decoded or exceeds the supported size."
            case .unsafe: return "An unsafe address or file reference was blocked."
            case .geometry: return "An Easel object has invalid coordinates, dimensions or identity."
            case .host: return "This Boost has an invalid website or unsupported settings."
            case .unreadable: return "Unsupported or incomplete document. Use a Pi backup or a readable export."
            case .size: return "Choose fewer documents. A backup can contain up to 128 MB."
            case .save: return "Could not save this copy. Check available disk space and folder permissions."
            }
        }
    }

    static let maxBytes = 128 * 1024 * 1024

    static func bytes(_ file: URL, limit: Int = maxBytes) throws -> Data {
        guard file.isFileURL else { throw Failure.unsafe }
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Failure.unsafe }
        guard let size = info.fileSize, size <= limit else { throw Failure.size }
        let data = try Data(contentsOf: file)
        guard data.count <= limit else { throw Failure.size }
        return data
    }

    static func web(_ value: String) -> Bool {
        guard value.utf8.count <= 65535, !value.contains("\\"), !value.contains(where: \.isWhitespace),
              let u = URLComponents(string: value), let scheme = u.scheme?.lowercased(),
              ["https", "http"].contains(scheme), u.host?.isEmpty == false,
              u.user == nil, u.password == nil, u.url != nil else { return false }
        return true
    }

    /// Recovery uses only local leaf names. The same rules run on the frozen
    /// preview and immediately before creating a copy. No file or URL is opened.
    struct NotePictures {
        let required: Set<String>
        let unsupported: Set<String>
        let invalidImage: Bool

        init(_ note: PiNote) {
            var required = Set(note.pictures?.keys.map { $0 } ?? [])
            var unsupported = Set<String>()
            var invalidImage = false
            let text = note.body as NSString
            Self.reference.enumerateMatches(in: note.body, range: NSRange(location: 0, length: text.length)) { match, _, _ in
                guard let match else { return }
                let span = match.range(at: 1).location == NSNotFound ? match.range(at: 2) : match.range(at: 1)
                let value = text.substring(with: span)
                if value.hasPrefix("#") || PiDocumentArchive.web(value) || value.hasPrefix("mailto:") { return }
                let target = value.removingPercentEncoding ?? value
                let name = target.hasPrefix("./") ? String(target.dropFirst(2)) : target
                if PiNote.imageName(name) {
                    required.insert(name)
                } else {
                    unsupported.insert(String(name.prefix(180)))
                    if text.character(at: match.range.location) == 0x21 { invalidImage = true } // ![image]
                }
            }
            self.required = required
            self.unsupported = unsupported
            self.invalidImage = invalidImage
        }

        private static let reference = try! NSRegularExpression(
            pattern: #"!?(?:\[[^\]\n]*\])\((?:<([^>\n]+)>|([^\s\)]+))"#)
    }

    static func validateNote(_ note: PiNote) throws {
        let images = NotePictures(note)
        guard !images.invalidImage else { throw Failure.unsafe }
        var remaining = maxBytes
        for name in images.required {
            guard PiNote.imageName(name) else { throw Failure.unsafe }
            guard let data = note.pictures?[name] else { throw Failure.missing }
            guard data.count <= remaining else { throw Failure.size }
            _ = try Board.image(data)
            remaining -= data.count
        }
    }

    struct Board: Codable {
        var easel: Easel
        var pictures: [String: Data]

        var recoverySummary: String {
            var photos = 0, live = 0, captures = 0, stills = 0
            for item in easel.items {
                switch item.kind {
                case .image: photos += 1
                case .capture(let capture):
                    captures += 1
                    if capture.live == true { live += 1 }
                    if !capture.canGoLive { stills += 1 }
                default: break
                }
            }
            return "\(photos) flat pictures · \(captures) web captures · \(live) live at export · \(stills) without live geometry. Captures reopen as still images."
        }

        /// The root contains <easel-id>.json and <easel-id>/<picture>.
        /// This is used only for the app's local library, never for a picked JSON.
        static func read(_ easel: Easel, folder: URL) throws -> Board {
            let names = Set(easel.items.flatMap(Easel.files))
            let directory = folder.appendingPathComponent(easel.id.uuidString, isDirectory: true)
            if !names.isEmpty {
                for url in [folder, directory] {
                    let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    guard info.isDirectory == true, info.isSymbolicLink != true else { throw Failure.unsafe }
                }
            }
            var pictures: [String: Data] = [:]
            var left = maxBytes
            for name in names {
                guard Easel.isPlainFileName(name) else { throw Failure.unsafe }
                let data = try bytes(directory.appendingPathComponent(name), limit: left)
                left -= data.count
                pictures[name] = data
            }
            return Board(easel: easel, pictures: pictures)
        }

        static func image(_ data: Data) throws -> (suffix: String, preview: CGImage) {
            guard data.count <= maxBytes,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let kind = CGImageSourceGetType(source) as String?,
                  let suffix = ["public.png":"png", "public.jpeg":"jpg", "public.heic":"heic",
                                "public.tiff":"tiff", "com.compuserve.gif":"gif", "org.webmproject.webp":"webp"][kind],
                  let attrs = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = attrs[kCGImagePropertyPixelWidth] as? Int, let h = attrs[kCGImagePropertyPixelHeight] as? Int,
                  (1...32768).contains(w), (1...32768).contains(h), w*h <= 80_000_000,
                  let preview = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 420,
                    kCGImageSourceCreateThumbnailWithTransform: true
                  ] as CFDictionary) else { throw Failure.image }
            return (suffix, preview)
        }

        /// Preserve object identities inside the new board. Store only referenced
        /// raster images, under fresh names. A capture always opens as a still.
        func prepared() throws -> Board {
            var result = easel
            result.id = UUID()
            var output: [String: Data] = [:], names: [String: String] = [:]
            var remaining = maxBytes
            func mapped(_ name: String) throws -> String {
                if let new = names[name] { return new }
                guard Easel.isPlainFileName(name) else { throw Failure.unsafe }
                guard let data = pictures[name] else { throw Failure.missing }
                remaining -= data.count
                guard remaining >= 0 else { throw Failure.size }
                let new = UUID().uuidString + "." + (try Board.image(data).suffix)
                output[new] = data
                names[name] = new
                return new
            }
            func point(_ p: Easel.Point) -> Bool { abs(p.x) < 1_000_000 && abs(p.y) < 1_000_000 }
            func box(_ r: Easel.Rect) -> Bool {
                point(.init(r.x, r.y)) && (0...100_000).contains(r.width) && (0...100_000).contains(r.height)
            }
            guard (4...400).contains(result.titleSize ?? 34), result.items.count <= 20_000,
                  Set(result.items.map(\.id)).count == result.items.count else { throw Failure.geometry }
            for i in result.items.indices {
                var item = result.items[i]
                guard box(item.frame) else { throw Failure.geometry }
                switch item.kind {
                case .image(let name): item.kind = .image(file: try mapped(name))
                case .capture(var capture):
                    guard PiDocumentArchive.web(capture.url) else { throw Failure.unsafe }
                    if let area = capture.area, !box(area) || area.width < 1 || area.height < 1 { throw Failure.geometry }
                    if let size = capture.viewport, !(1...100_000).contains(size.width) || !(1...100_000).contains(size.height) { throw Failure.geometry }
                    if let scroll = capture.scroll, !point(scroll) { throw Failure.geometry }
                    capture.image = try mapped(capture.image)
                    capture.live = false
                    item.kind = .capture(capture)
                case .link(var link):
                    guard PiDocumentArchive.web(link.url) else { throw Failure.unsafe }
                    link.image = try link.image.map(mapped)
                    link.icon = try link.icon.map(mapped)
                    item.kind = .link(link)
                case .text(_, let size): guard (4...400).contains(size) else { throw Failure.geometry }
                case .arrow(let a, let b): guard point(a), point(b) else { throw Failure.geometry }
                case .freehand(let points):
                    guard !points.isEmpty, points.count <= 500_000, points.allSatisfy(point) else { throw Failure.geometry }
                case .ellipse, .rectangle: break
                }
                result.items[i] = item
            }
            return Board(easel: result, pictures: output)
        }
    }

    /// The archive keeps source text for an owner to recover separately. Only
    /// visual controls enter BoostStore, with a new ID and the switch off.
    static func disabledAppearance(_ source: Boost) throws -> Boost {
        guard source.host.utf8.count <= 253,
              source.host.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9.-]*$"#, options: .regularExpression) != nil,
              source.host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ (1...63).contains($0.utf8.count) }),
              [source.hue, source.strength, source.darkHue].allSatisfy({ (0...1).contains($0) }),
              [source.brightness, source.contrast, source.saturation].allSatisfy({ (0...100).contains($0) }),
              (0.25...4).contains(source.textScale),
              source.font.map(Boost.fonts.indices.contains) ?? true else { throw Failure.host }
        var copy = source
        copy.id = UUID()
        copy.host = Boost.siteHost(source.host)
        copy.enabled = false
        copy.css = ""
        copy.js = ""
        copy.zapped = []
        copy.pendingSource = nil
        return copy
    }

    func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try e.encode(self)
        guard bytes.count <= Self.maxBytes else { throw Failure.size }
        return bytes
    }
}
