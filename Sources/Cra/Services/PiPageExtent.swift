import Foundation

/// A full document is one surface. Do not truncate its CSS bounds or stitch viewport-sized
/// snapshots: scrolling repeats sticky headers and changes what the reader is looking at.
struct PiPageExtent {
    static let maxEdge = 16_000.0
    static let maxPixels = 20_000_000.0
    let width: Double
    let height: Double
    let scale: Double

    init?(width: Double, height: Double, density: Double) {
        guard width.isFinite, height.isFinite, density.isFinite,
              (1...128_000).contains(width), (1...128_000).contains(height),
              (0.25...12).contains(density) else { return nil }
        self.width = width
        self.height = height
        let ratio = Self.outputRatio(width: width, height: height, density: density)
        // Reject unreadable or effectively empty output, leaving the clipboard untouched.
        guard ratio >= 0.125, width * ratio >= 1, height * ratio >= 1 else { return nil }
        scale = min(1, ratio / density)
    }

    static func outputRatio(width: Double, height: Double, density: Double) -> Double {
        min(density, maxEdge / max(width, height), sqrt(maxPixels / (width * height)))
    }

    var parameters: String {
        #"{"format":"png","captureBeyondViewport":true,"clip":{"x":0,"y":0,"width":\#(width),"height":\#(height),"scale":\#(scale)}}"#
    }

    func coversDocument(pixelWidth: Int, pixelHeight: Int) -> Bool {
        guard pixelWidth > 0, pixelHeight > 0,
              pixelWidth <= Int(Self.maxEdge) + 2, pixelHeight <= Int(Self.maxEdge) + 2,
              pixelWidth * pixelHeight <= Int(Self.maxPixels) + 64_004 else { return false }
        let x = Double(pixelWidth) / width, y = Double(pixelHeight) / height
        return abs(x - y) <= 2 / min(width, height)
    }

    struct PageState: Decodable {
        let density: Double
        let pending: Bool
        let frames: Bool
        let missing: Bool
        // Page content stays in the renderer. Only four scalar values leave the page.
        static let expression = """
        (() => {
          let pending = document.readyState === 'loading', missing = false, frames = false;
          const images = document.images;
          for (let i=0; i<Math.min(images.length,4096); i++) {
            const image=images[i];
            if (!image.complete) pending=true;
            else if (!image.naturalWidth && image.currentSrc) missing=true;
          }
          if (images.length>4096) missing=true;
          for (const f of document.querySelectorAll('iframe,frame')) {
            try {
              if (!f.contentDocument || (f.src && f.contentDocument.URL === 'about:blank')) frames=true;
              else if (f.contentDocument.readyState !== 'complete') pending=true;
            } catch (_) {frames=true;}
          }
          return {density:window.devicePixelRatio || 1, pending, frames, missing};
        })()
        """
        static func parse(_ json: String?) -> PageState? {
            struct Reply: Decodable {
                struct Result: Decodable { let value: PageState }
                let result: Result
            }
            guard let json else { return nil }
            return try? JSONDecoder().decode(Reply.self, from: Data(json.utf8)).result.value
        }
    }
}
