import Foundation
import CraCore

// Fake the desktop and advancing main queue. The shell harness compiles the actual
// opening, eligibility and ordering methods against these objects and also checks
// their types against AppKit without ever creating an NSApplication.
private let rect = CGRect(x: 0, y: 0, width: 800, height: 600)

private func item(_ n: Int, layer: Int = 0, bounds: CGRect = rect) -> StackedWindow {
    StackedWindow(number: n, pid: n >= 90 ? getpid() + 1 : getpid(), layer: layer, bounds: bounds)
}

enum SampleScreen {
    static var stack: [StackedWindow] = []
    static var calls = 0
    static var numbers: [Int] { stack.map(\.number) }
    static func place(_ n: Int, above: Bool, relativeTo other: Int) {
        precondition(n < 90 && other < 90 && n != other)
        let entry = stack.remove(at: numbers.firstIndex(of: n)!)
        let index = numbers.firstIndex(of: other)!
        stack.insert(entry, at: index + (above ? 0 : 1))
        calls += 1
    }
}
extension StackedWindow {
    static func onScreen() -> [StackedWindow] { SampleScreen.stack }
}
enum NSApp {
    static var isActive = false
    static var keyWindow: NSWindow?
}

final class NSWindow {
    enum Level { case normal, floating }
    enum Attribute { case fullScreen }
    enum Order { case above, below }
    let windowNumber: Int
    var isVisible = true, isMiniaturized = false, isOnActiveSpace = true
    var level = Level.normal
    var parent: NSWindow?, sheetParent: NSWindow?, attachedSheet: NSWindow?
    var styleMask = Set<Attribute>()
    init(_ n: Int) { windowNumber = n }
    func order(_ mode: Order, relativeTo number: Int) {
        SampleScreen.place(windowNumber, above: mode == .above, relativeTo: number)
    }
}

@MainActor
final class DispatchQueue {
    static let main = DispatchQueue()
    struct Moment {
        var offset: Double
        static func now() -> Moment { Moment(offset: 0) }
        static func + (left: Moment, right: Double) -> Moment { Moment(offset: left.offset + right) }
    }
    var checks: [(Moment, () -> Void)] = []
    func asyncAfter(deadline: Moment, execute: @escaping () -> Void) { checks.append((deadline, execute)) }
    func advance(to time: Double = .infinity) {
        while let i = checks.firstIndex(where: { $0.0.offset <= time }) {
            checks.remove(at: i).1()
        }
    }
}
@MainActor final class SampleApp {
    var mainWindows = [SampleController]()
    var littleWindows = [SampleController]()
}
@MainActor class SampleBase {
    unowned let app: SampleApp
    var window: NSWindow?
    var isIncognito = false, isPeek = false, promoted = false
    init(_ n: Int, _ app: SampleApp) {
        self.app = app
        window = NSWindow(n)
    }
}

@main
struct PiLittleWindowStackTests {
    static func permutations(_ ids: [Int]) -> [[Int]] {
        if ids.isEmpty { return [[]] }
        return ids.flatMap { first in permutations(ids.filter { $0 != first }).map { [first] + $0 } }
    }
    static func arrangements() {
        let browsers: Set<Int> = [2,3]
        var total = 0
        for active in [true,false] {
            for before in permutations([1,2,3,90,91]) {
                SampleScreen.stack = before.map { item($0) }
                func plan() -> PiLittleWindowStack.Repair {
                    PiLittleWindowStack.repair(little: 1, browsers: browsers, pid: getpid(),
                                               stack: SampleScreen.stack, active: active)
                }
                let action = plan()
                switch action {
                case .none: break
                case .aboveBrowser(let number):
                    precondition(active && browsers.contains(number))
                    SampleScreen.place(1, above: true, relativeTo: number)
                case .lowerBrowsers(let numbers):
                    for number in numbers {
                        precondition(browsers.contains(number))
                        SampleScreen.place(number, above: false, relativeTo: 1)
                    }
                }
                let after = SampleScreen.numbers
                precondition(after.firstIndex(of: 1)! < after.firstIndex(of: 2)!)
                precondition(after.firstIndex(of: 1)! < after.firstIndex(of: 3)!)
                precondition(before.filter(browsers.contains) == after.filter(browsers.contains))
                precondition(before.filter { !browsers.contains($0) } == after.filter { !browsers.contains($0) })
                for foreign in [90,91] {
                    let behind = before.suffix(from: before.firstIndex(of: foreign)!)
                    let remains = after.suffix(from: after.firstIndex(of: foreign)!)
                    precondition(Set(behind).isSubset(of: Set(remains)))
                }
                precondition(plan() == .none)
                total += 1
            }
        }
        precondition(total == 240)
        print("PASS \(total) active and background orders, two browser roots, two unrelated app windows, stable order and idempotence")
        for stack in [[item(2)], [item(1)], [item(2, layer: 3), item(1)], [item(2), item(1,layer: 3)],
                      [item(2,bounds: rect.offsetBy(dx: 1200,dy: 0)),item(1)], [item(90),item(1)]] {
            let action = PiLittleWindowStack.repair(little: 1,browsers: [2,90],pid: getpid(),stack: stack,active: false)
            precondition(action == .none)
        }
        print("PASS missing windows, elevated levels, disjoint displays and foreign identities")
    }

    @MainActor static func trial(active: Bool = false,
                                 _ check: (SampleController,SampleController,SampleApp) -> Void) {
        let app = SampleApp()
        let child = SampleController(1,app), parent = SampleController(2,app)
        app.mainWindows = [parent]
        app.littleWindows = [child]
        NSApp.isActive = active
        NSApp.keyWindow = active ? child.window : nil
        SampleScreen.stack = [item(90),item(2),item(1)]
        SampleScreen.calls = 0
        precondition(DispatchQueue.main.checks.isEmpty)
        check(child,parent,app)
        DispatchQueue.main.advance()
        precondition(child.openingStackID == nil)
        NSApp.keyWindow = nil
    }

    @MainActor static func opening() {
        let clock = DispatchQueue.main
        for active in [true,false] {
            trial(active: active) { child, parent, _ in
                if !active { NSApp.keyWindow = parent.window }
                let key = NSApp.keyWindow
                SampleScreen.stack = [item(90),item(1),item(2)]
                child.settleOpeningStack()
                clock.advance(to: 0.1)
                precondition(SampleScreen.calls == 0)
                // Regrouping at 150 ms puts one main browser above the panel.
                SampleScreen.stack = [item(90),item(2),item(1)]
                clock.advance(to: 0.25)
                precondition(SampleScreen.numbers == [90,1,2] && SampleScreen.calls == 1)
                SampleScreen.stack = [item(90),item(2),item(1)]
                clock.advance()
                precondition(SampleScreen.numbers == [90,1,2] && SampleScreen.calls == 2)
                precondition(NSApp.isActive == active && NSApp.keyWindow === key)
            }
        }
        trial(active: true) { child,parent,_ in
            let host = NSWindow(4)
            host.parent = child.window
            NSApp.keyWindow = host
            child.settleOpeningStack()
            clock.advance(to: 0.1)
            precondition(SampleScreen.numbers == [90,1,2] && NSApp.keyWindow === host)
            NSApp.keyWindow = parent.window
            SampleScreen.stack = [item(90),item(2),item(1)]
            clock.advance(to: 0.25)
            NSApp.keyWindow = nil
            clock.advance()
            precondition(SampleScreen.numbers == [90,2,1] && SampleScreen.calls == 1)
        }
        trial { first, _, app in
            first.settleOpeningStack()
            let next = SampleController(3,app)
            app.littleWindows.append(next)
            SampleScreen.stack = [item(90),item(2),item(3),item(1)]
            next.settleOpeningStack()
            clock.advance()
            precondition(SampleScreen.numbers == [90,3,2,1] && SampleScreen.calls == 1)
        }
        for state in 0..<14 {
            trial { child,parent,app in
                if state == 0 { child.isPeek = true }
                if state == 1 { child.isIncognito = true }
                if state == 2 { parent.isIncognito = true }
                child.settleOpeningStack()
                switch state {
                case 3: parent.window?.isMiniaturized = true
                case 4: child.window?.isVisible = false
                case 5: parent.window?.isOnActiveSpace = false
                case 6: child.window?.isOnActiveSpace = false
                case 7: parent.window?.attachedSheet = NSWindow(4)
                case 8: child.window?.styleMask.insert(.fullScreen)
                case 9: child.promoted = true
                case 10: child.openingStackID = nil
                case 11: parent.window?.level = .floating
                case 12: app.mainWindows = [SampleController(2,app)]
                case 13: parent.window?.parent = NSWindow(4)
                default: break
                }
                clock.advance()
                precondition(SampleScreen.calls == 0 && SampleScreen.numbers == [90,2,1])
            }
        }
        print("PASS 150 ms regroup, repeated inversion, foreground child focus, browser click, newer panel and 14 cancellation cases")
    }

    @MainActor static func main() {
        arrangements()
        opening()
    }
}
