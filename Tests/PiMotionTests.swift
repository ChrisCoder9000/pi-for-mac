import Foundation

// Standalone test doubles keep the real workspace and settings out of scope.
// An absolute suite path targets Foundation’s file-backed preferences in the
// disposable test home even when the macOS preferences daemon is running.
enum UserDefaults {
    static let standard = Foundation.UserDefaults(suiteName: NSHomeDirectory() + "/PiMotionTests")!
}

final class SimulatedWorkspace {
    var accessibilityDisplayShouldReduceMotion = false
}

enum NSWorkspace {
    static let shared = SimulatedWorkspace()
}

@main
@MainActor
struct PiMotionTests {
    private static let keys = ["PiReducedMotion", "PiStillSidebar", "PiStillLibrary", "PiStillOverlays"]
    private static var checks = 0

    private static func check(_ actual: [Bool], _ expected: [Bool], _ context: String) {
        precondition(actual == expected, "\(context) · got \(actual), expected \(expected)")
        checks += 1
    }

    private static func expect(_ expected: [Bool], _ context: String) {
        check([ReduceMotion.isOn, ReduceMotion.sidebar, ReduceMotion.library, ReduceMotion.overlays],
              expected, context)
    }

    static func main() {
        let home = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
            .resolvingSymlinksInPath().path
        let environment = ProcessInfo.processInfo.environment
        precondition(home == NSHomeDirectory() && home == environment["CFFIXED_USER_HOME"]
                     && home == environment["HOME"] && home.hasSuffix("/" + ProcessInfo.processInfo.processName)
                     && ProcessInfo.processInfo.processName.hasPrefix("pi-motion-tests."),
                     "Use scripts/test-pi-motion.sh to create an isolated test home.")
        let defaults = UserDefaults.standard
        let all = [true, true, true, true]
        let none = [false, false, false, false]
        let saved = [false, true, false, true]
        let workspace = NSWorkspace.shared
        let mode = CommandLine.arguments.last!
        switch mode {
        case "matrix":
            precondition(!ReduceMotion.testOff && ReduceMotion.forced == nil)
            expect(none, "Fresh preferences")
            for mask in 0..<16 {
                let flags = keys.indices.map { (mask & (1 << $0)) != 0 }
                for (key, value) in zip(keys, flags) { defaults.set(value, forKey: key) }
                for system in [false, true] {
                    workspace.accessibilityDisplayShouldReduceMotion = system
                    let context = "System \(system), Pi preferences \(flags)"
                    let normal = system || flags[0] ? all : flags
                    expect(normal, context)
                    ReduceMotion.force(true)
                    expect(all, "Forced on · " + context)
                    ReduceMotion.force(false)
                    expect([false, flags[1], flags[2], flags[3]], "Forced off · " + context)
                    ReduceMotion.force(nil)
                    expect(normal, "Reset · " + context)
                }
                check(keys.map { defaults.bool(forKey: $0) }, flags, "Overrides leave preferences intact")
            }
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            precondition(defaults.synchronize(), "Failed to flush temporary defaults")
        case "override":
            precondition(ReduceMotion.testOff && ReduceMotion.forced == false)
            workspace.accessibilityDisplayShouldReduceMotion = true
            expect(saved, "Environment override retains individual effect choices")
            ReduceMotion.force(true)
            expect(all, "Debug override replaces the environment override")
            ReduceMotion.force(nil)
            expect(all, "Reset follows the system again")
            workspace.accessibilityDisplayShouldReduceMotion = false
            expect(saved, "System change after reset")
            ReduceMotion.force(true)
        case "relaunch":
            precondition(!ReduceMotion.testOff && ReduceMotion.forced == nil)
            expect(saved, "Only personal settings survive a restart")
            for key in keys { defaults.set(false, forKey: key) }
            precondition(defaults.synchronize())
            expect(none, "Turning off the individual preferences restores motion")
            defaults.set(true, forKey: keys[0])
            precondition(defaults.synchronize())
        case "global":
            expect(all, "Pi-wide preference survives restart")
            ReduceMotion.force(false)
            expect(none, "Debug override reveals the saved per-effect settings")
            ReduceMotion.force(nil)
            expect(all, "Saved Pi-wide preference restored")
        default:
            fatalError("Unknown motion test mode")
        }
        print("Pi motion \(mode) · \(checks) checks passed")
    }
}
