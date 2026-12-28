// Probe the production player and its scalar tracks without constructing views or running the browser.
import Foundation
import CraCore

@main
struct Timeline {
    typealias Rail = LibraryRailIcons

    static func main() throws {
        var icons = [String: Any]()
        for icon in LibraryRailIcon.allCases {
            var player = Rail.Player(icon)
            precondition(player.isSettled(at: 0))
            player.selected(at: 0)
            let horizon = Int(ceil(player.duration * 120)) + 2
            let times = (0...horizon).map { Double($0) / 120 }
            let frames = times.map { player.frame(at: $0) }
            let settled = times.map { player.isSettled(at: $0) }
            player.selected(at: 0.2)
            precondition(player.frame(at: 0.2) == Rail.hoverStart && !player.isSettled(at: 0.2))
            player.finish()
            precondition(player.frame(at: 0.3) == icon.selectionEnd && player.isSettled(at: 0.3))
            player.selected(at: 0.4)
            player.settle()
            precondition(player.frame(at: 0.5) == Rail.hoverStart && player.isSettled(at: 0.5))

            let parts = Rail.parts(icon).map { part -> [String: Any] in
                var channels = [String: Any]()
                for (id, track) in [("x", part.dx), ("y", part.dy), ("r", part.rotation),
                                    ("s", part.scale), ("o", part.opacity)] {
                    guard let track else { continue }
                    channels[id] = [
                        "keys": track.keys.map { [$0.frame, $0.value] },
                        "easing": track.keys.dropLast().map { [$0.out.x, $0.out.y, $0.into.x, $0.into.y] },
                        "values": frames.map { track.value(at: $0) }
                    ] as [String: Any]
                }
                return channels
            }
            icons[icon.rawValue] = [
                "marks": ["hover-start": Rail.hoverStart, "hover-end": Rail.hoverEnd, "selection-end": icon.selectionEnd],
                "duration": player.duration, "fps": Rail.frameRate, "unit": Rail.unit, "parts": parts,
                "frames": frames, "settled": settled
            ] as [String: Any]
        }
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: icons))
    }
}
