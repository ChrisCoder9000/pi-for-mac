import Foundation

/// Theme editor motion (#1220). Pi draws its own symbols. The timing follows the 60 Hz
/// appearance animations in Arc 1.177.0, checked by Tests/PiAcceptance/pi21-motion.
/// Only the selected glyph moves. Its rest pose is also the Reduce Motion pose.
public enum AppearanceGlyphMotion {
    /// One star of a glyph: where it sits in the symbol (its four tips, as fractions of the symbol's width and height
    /// from the top left) and how it twinkles.
    public struct Star: Equatable, Sendable {
        public let centreX: Double, centreY: Double
        /// From the centre to the side tips and to the top and bottom tips.
        public let halfWidth: Double, halfHeight: Double
        /// Seconds into each cycle when it starts to shrink.
        public let start: Double
        /// Scale units at rest. Each star moves the same number of units, so smaller stars shrink proportionally more.
        fileprivate let rest: Double
    }

    public static let period = 1.5
    public static let sunDegreesPerSecond = 45.0

    /// A shared change in scale, relative to each star's rest size. The first curve goes
    /// below its endpoint before frame 27. The second rebounds past rest before settling.
    private static let twinkle = LibraryRailIcons.Track(keys: [
        .init(0, 0, out: .init(x: 0.441, y: 0), into: .init(x: 0.415, y: 1.835)),
        .init(27, -70, out: .init(x: 0.23, y: 0.258), into: .init(x: 0.667, y: 1)),
        .init(50, 5.866, out: .init(x: 0.333, y: 0), into: .init(x: 0.359, y: 1)),
        .init(68, 0)
    ])

    /// The stars of `appearance`'s glyph, in the order they twinkle. Auto is Arc's sparkles: the big star at the lower
    /// left first, then the one to its upper right, then the small one at the top. macOS 26's "sparkles" symbol is
    /// their mirror image (big star at the lower right), so Cra draws it flipped (`mirrored`) and these are measured on
    /// the flipped symbol. Dark is "moon.stars.fill": the star at the right first, then the small one at the top.
    public static func stars(_ appearance: String) -> [Star] {
        switch appearance {
        case "auto":
            [Star(centreX: 0.434, centreY: 0.639, halfWidth: 0.372, halfHeight: 0.308, start: 0, rest: 176.799),
             Star(centreX: 0.756, centreY: 0.366, halfWidth: 0.182, halfHeight: 0.154, start: 10.0 / 60, rest: 122.501),
             Star(centreX: 0.531, centreY: 0.152, halfWidth: 0.116, halfHeight: 0.096, start: 22.0 / 60, rest: 122.501)]
        case "dark":
            [Star(centreX: 0.830, centreY: 0.385, halfWidth: 0.170, halfHeight: 0.161, start: 0, rest: 100),
             Star(centreX: 0.622, centreY: 0.161, halfWidth: 0.108, halfHeight: 0.102, start: 14.0 / 60, rest: 100)]
        default: []
        }
    }

    /// Whether Cra draws `appearance`'s symbol flipped left to right to look like Arc's (Auto's sparkles).
    public static func mirrored(_ appearance: String) -> Bool { appearance == "auto" }

    /// `star`'s scale `t` seconds after its glyph was chosen.
    public static func scale(_ star: Star, at t: Double) -> Double {
        guard t > 0 else { return 1 }
        let frame = (t.truncatingRemainder(dividingBy: period) - star.start) * 60
        return 1 + twinkle.value(at: frame) / star.rest
    }

    /// The sun advances one ray by frame 59, holds for a frame, then continues clockwise.
    public static func sunAngle(at t: Double) -> Double {
        let seconds = max(0, t).truncatingRemainder(dividingBy: 8)
        let whole = floor(seconds)
        let progress = min(1, (seconds - whole) * 60 / 59)
        return (whole + progress) * sunDegreesPerSecond
    }
}
