import Foundation
import CraCore

/// ⌘S, measured on Arc 1.172.1. The hover panel uses its own timing.
/// Anchor the curve to the first display tick, even after a delayed layout.
struct PiSidebarSlide {
    static let referenceDuration: TimeInterval = 0.085
    /// Cubic fits to the two 60 Hz traces in docs/arc-parity.md, 8 Nov 2026.
    /// The page covers 30% on the first opening frame and 43% on the first closing frame.
    static func curve(revealing: Bool) -> (Double, Double, Double, Double) {
        revealing ? (0.25, 0.09, 0.21, 1.0) : (0.30, 0.70, 0.50, 1.0)
    }

    private let revealing: Bool
    private(set) var clock: SettleClock
    let duration: TimeInterval

    init(started: TimeInterval, duration: TimeInterval = referenceDuration, revealing: Bool) {
        self.revealing = revealing
        self.clock = SettleClock(started: started)
        self.duration = duration
    }

    mutating func progress(atFrame frame: TimeInterval, interval: TimeInterval) -> Double? {
        guard duration > 0 else { return nil }
        let elapsed = clock.elapsed(atFrame: frame, interval: interval)
        guard elapsed < duration else { return nil }
        return SidebarMotion.progress(at: elapsed, curve: Self.curve(revealing: revealing), duration: duration)
    }
}
