import AppKit
import CraCore

/// The engine supplies the shared page and the pages the user can choose.
/// Rebuild for every engine update and before a requested switch. A tab ID
/// present in two different live pages cannot be a safe handoff target.
struct PiSharingSnapshot {
    private(set) var shared = Set<UUID>()
    private var owners: [UUID: ObjectIdentifier] = [:]
    private var ambiguous = Set<UUID>()
    private var offered = Set<UUID>()

    mutating func record(tab: UUID, page: AnyObject, closed: Bool, sharing: Bool, switchable: Bool) {
        guard !closed else { return }
        let identity = ObjectIdentifier(page)
        if let prior = owners[tab], prior != identity { ambiguous.insert(tab) }
        owners[tab] = identity
        if sharing { shared.insert(tab) }
        if switchable { offered.insert(tab) }
    }

    var targets: Set<UUID> { offered.subtracting(shared).subtracting(ambiguous) }

    func permits(tab: UUID, page: AnyObject) -> Bool {
        offered.contains(tab) && !shared.contains(tab) && !ambiguous.contains(tab) && owners[tab] == ObjectIdentifier(page)
    }
}

/// A separate overlay leaves the existing keyboard, glass and previous-tab
/// indicators intact. No implicit animation may linger after sharing stops.
@MainActor
final class PiSharingRings {
    private var rings: [CALayer] = []

    func update(on host: NSView, frames: [CGRect], radius: CGFloat, resize: Bool = false) {
        while rings.count > frames.count { rings.removeLast().removeFromSuperlayer() }
        guard !frames.isEmpty else { return }
        if !host.wantsLayer { host.wantsLayer = true }
        guard let parent = host.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (index, frame) in frames.enumerated() {
            if index == rings.count {
                let ring = CALayer()
                ring.borderWidth = TabSharing.ringWidth
                ring.cornerCurve = .continuous
                ring.zPosition = 9
                ring.autoresizingMask = resize ? [.layerWidthSizable, .layerHeightSizable] : []
                rings.append(ring)
            }
            let ring = rings[index]
            if ring.superlayer !== parent { parent.addSublayer(ring) }
            ring.borderColor = NSColor.systemYellow.cgColor
            ring.frame = frame
            ring.cornerRadius = max(0, min(radius, frame.width / 2, frame.height / 2))
        }
    }

    func clear() {
        for ring in rings { ring.removeFromSuperlayer() }
        rings.removeAll()
    }
}
