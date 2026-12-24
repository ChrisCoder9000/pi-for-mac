import CraCore

/// WindowServer gives the real front-to-back order, including inactive apps.
/// Limit a repair to the browser roots that existed when this Little Window opened.
enum PiLittleWindowStack {
    enum Repair: Equatable {
        case none
        case aboveBrowser(Int)
        case lowerBrowsers([Int])
    }

    /// The frontmost app's key window wins, including a browser clicked during the opening.
    /// An inactive app can still report the last window that held its keyboard.
    static func canRepair(active: Bool, keyRoot: Int?, little: Int) -> Bool {
        !active || keyRoot == nil || keyRoot == little
    }

    static func repair(little: Int, browsers: Set<Int>, pid: Int32,
                       stack: [StackedWindow], active: Bool) -> Repair {
        guard let index = stack.firstIndex(where: { $0.number == little && $0.pid == pid && $0.layer == 0 })
        else { return .none }
        let target = stack[index]
        let ahead = stack[..<index]
        let blocking = ahead.filter {
            $0.pid == pid && $0.layer == 0 && browsers.contains($0.number) && $0.bounds.intersects(target.bounds)
        }
        guard let front = blocking.first else { return .none }
        // While inactive, lower only the browser group. Raising an inactive panel can
        // also raise its app. Use the same approach if another app lies between them.
        let crossed = ahead.drop(while: { $0.number != front.number })
        if !active || crossed.contains(where: { $0.pid != pid && $0.layer == 0 }) {
            // Each insertion is immediately under the panel. Insert backmost first.
            return .lowerBrowsers(blocking.reversed().map(\.number))
        }
        return .aboveBrowser(front.number)
    }
}
