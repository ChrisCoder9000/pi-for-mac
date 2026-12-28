import CoreGraphics
import Foundation

/// The face on the second big key of Settings ▸ Shortcuts, which comes alive as the tab opens (#2156, giladgd's
/// recordings of Arc 1.178 measured frame by frame, Dec 2026): after a second it blinks and tilts its head one way, blinks
/// again and tilts it the other way, winks and settles. Arc plays it the first two times the tab shows and then no more
/// until Settings is closed. Sizes are points from the middle of the key's cap, y down.
public enum ShortcutsSmiley {
    // The face at rest: two eyes standing on their feet, and a mouth.
    public static let stroke: CGFloat = 4
    public static let eyeX: CGFloat = 5.25
    public static let eyeFoot: CGFloat = 2
    public static let eyeHeight: CGFloat = 12.5
    public static let mouthX: CGFloat = 10
    public static let mouthY: CGFloat = 8.9
    /// How far down the mouth's curve is pulled.
    public static let mouthPull: CGFloat = 15.5
    /// The point the head turns about.
    public static let neck: CGFloat = 3.4

    /// The head's tilt (degrees, clockwise), where it has moved to, and how open each eye is (1 open, 0 a dot).
    public struct Pose: Equatable, Sendable {
        public var tilt: CGFloat
        public var x: CGFloat
        public var y: CGFloat
        public var left: CGFloat
        public var right: CGFloat
        public init(tilt: CGFloat = 0, x: CGFloat = 0, y: CGFloat = 0, left: CGFloat = 1, right: CGFloat = 1) {
            (self.tilt, self.x, self.y, self.left, self.right) = (tilt, x, y, left, right)
        }
        public static let rest = Pose()
    }

    /// Arc 1.177.0's Preferences smiley runs at 30 fps. Its final motion ends at
    /// frame 119, before the resource's static tail. Keep Pi's own paths.
    public static let duration: TimeInterval = 119.0 / 30
    private typealias Track = LibraryRailIcons.Track

    private static func key(_ frame: Double, _ value: Double, _ x1: Double, _ x2: Double,
                            _ y1: Double = 0, _ y2: Double = 1) -> Track.Key {
        Track.Key(frame, value, out: .init(x: x1, y: y1), into: .init(x: x2, y: y2))
    }

    private static let tilt = Track(keys: [
        key(27, 0, 0.133, 0.932, 1.012, 1.22), key(54, 5, 0.464, 0.504, 0.778),
        key(82, -5, 0.917, 0.666), key(91, 11.094, 0.236, 0.478),
        key(102, -1.646, 0.201, 0.078), .init(119, 0)
    ])
    // Displacements relative to rest in the source's 100-unit coordinate
    // system. Settle on Pi's exact origin instead of a subpixel offset.
    private static let horizontal = Track(keys: [
        key(27, 0, 0.3, 0.321), key(44, -3.905, 0.302, 0.321),
        key(54, -3.905, 0.302, 0.51), key(68, 6.225, 0.389, 0.51),
        key(87, 6.225, 0.229, 0.358), .init(100, 0)
    ])
    private static let vertical = Track(keys: [
        key(27, 0, 0.576, 0.859), key(32, 5, 0.094, 0.609),
        key(39, -4.978, 0.896, 0.931), key(60, -0.44, 0.057, 0.033),
        key(84, -5.067, 0.241, 0.203), .init(95, 0)
    ])
    // Eye height is normalized from the dot to fully open. Only the right eye winks.
    private static let blink = Track(keys: [
        key(28, 1, 1, 0.827), key(30, 0, 0.075, 0.229), .init(36, 1),
        key(56, 1, 1, 0.827), key(58, 0, 0.075, 0.229), .init(64, 1)
    ])
    private static let wink = Track(keys: [
        key(86, 1, 1, 0.827), key(89, 0, 0.075, 0.229), .init(96, 1)
    ])

    public static func pose(at time: TimeInterval) -> Pose {
        guard time > 0, time < duration else { return .rest }
        let frame = time * 30
        let open = blink.value(at: frame)
        return Pose(tilt: tilt.value(at: frame), x: horizontal.value(at: frame) * 0.4,
                    y: vertical.value(at: frame) * 0.4, left: open, right: min(open, wink.value(at: frame)))
    }

    /// The lines to stroke, round-capped and `stroke` wide: each eye from its foot to its top, and the mouth.
    public static func lines(_ pose: Pose, center: CGPoint) -> CGPath {
        let turn = CGAffineTransform(translationX: center.x + pose.x, y: center.y + neck + pose.y)
            .rotated(by: pose.tilt * .pi / 180).translatedBy(x: 0, y: -neck)
        let path = CGMutablePath()
        for (x, open) in [(-eyeX, pose.left), (eyeX, pose.right)] {
            let foot = eyeFoot - stroke / 2
            // A closed eye is a dot: a line with no length draws no cap.
            path.move(to: CGPoint(x: x, y: foot), transform: turn)
            path.addLine(to: CGPoint(x: x, y: foot - max((eyeHeight - stroke) * open, 0.01)), transform: turn)
        }
        path.move(to: CGPoint(x: -mouthX, y: mouthY), transform: turn)
        path.addQuadCurve(to: CGPoint(x: mouthX, y: mouthY), control: CGPoint(x: 0, y: mouthPull), transform: turn)
        return path
    }

    /// How often the tab has shown since Settings opened.
    public struct Visits: Equatable, Sendable {
        private var count = 0
        public init() {}
        /// The tab shows: whether the face plays this time.
        public mutating func plays(reduceMotion: Bool = false) -> Bool {
            guard !reduceMotion else { return false }
            count += 1
            return count <= 2
        }
    }
}
