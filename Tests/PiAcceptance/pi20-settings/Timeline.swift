import CraCore
import Foundation
@main struct Timeline {
    static func main() {
        for tick in 0...600 {
            let p = ShortcutsSmiley.pose(at: Double(tick) / 120)
            print(tick, p.tilt, p.x, p.y, p.left, p.right)
        }
    }
}
