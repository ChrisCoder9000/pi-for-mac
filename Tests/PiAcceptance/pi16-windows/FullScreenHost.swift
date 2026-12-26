// An independent test application in a real full-screen Space. Check the
// relative window order and geometry without reading or capturing pixels.
import AppKit

let application = NSApplication.shared
guard CommandLine.arguments.count == 2, let processID = Int32(CommandLine.arguments[1]),
      let testScreen = NSScreen.screens.first(where: { $0.localizedName.contains("Cra Test Display") }) else {
    print("Requires scripts/virtual-display.sh and the test browser PID")
    exit(2)
}
let screen = testScreen
let pid = processID
let player = ProcessInfo.processInfo.environment["PI_TEST_PLAYER"] == "1"
application.setActivationPolicy(.regular)
let rect = NSRect(x: screen.frame.midX - 330, y: screen.frame.midY - 250, width: 660, height: 500)
let host = NSWindow(contentRect: rect, styleMask: [.titled, .resizable, .closable],
                    backing: .buffered, defer: false)
host.title = "Pi test · Full-screen host"
host.collectionBehavior = [.fullScreenPrimary]
@MainActor func aboveHost() -> Bool {
    guard host.isOnActiveSpace, host.styleMask.contains(.fullScreen),
          let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                kCGNullWindowID) as? [[String: Any]],
          let index = rows.firstIndex(where: { $0[kCGWindowNumber as String] as? Int == host.windowNumber })
    else { return false }
    func frame(_ row: [String: Any]) -> CGRect? {
        guard let bounds = row[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }
    guard let full = frame(rows[index]) else { return false }
    return rows.prefix(index).contains { row in
        guard row[kCGWindowOwnerPID as String] as? Int32 == pid,
              let rect = frame(row), full.contains(rect) else { return false }
        return rect.width >= (player ? 175 : 300) && rect.height >= (player ? 95 : 200) && rect.width < full.width
    }
}

enum Stage {
    case start, activate, entering, ready, leaving
}

var stage = Stage.start
var start = Date()
var success = false
@MainActor func advance(to next: Stage) {
    stage = next
    start = Date()
}

// AppKit must pump its own activation and full-screen notifications.
final class Pump: NSObject {
    @MainActor @objc func runStep() { tick() }
}
let pump = Pump()
_ = Timer.scheduledTimer(timeInterval: 0.1, target: pump,
                         selector: #selector(Pump.runStep), userInfo: nil, repeats: true)

@MainActor func tick() {
    let elapsed = Date().timeIntervalSince(start)
    switch stage {
    case .start:
        host.makeKeyAndOrderFront(nil)
        host.setFrame(rect, display: true)
        application.activate(ignoringOtherApps: true)
        advance(to: .activate)
    case .activate:
        if application.isActive && host.screen?.frame == screen.frame {
            host.toggleFullScreen(nil)
            advance(to: .entering)
        } else if elapsed > 4 {
            print("Host activation failed. Active \(application.isActive), on test display \(host.screen?.frame == screen.frame)")
            exit(3)
        }
    case .entering:
        if elapsed > 1.5 && host.styleMask.contains(.fullScreen) && host.frame == screen.frame && host.isOnActiveSpace {
            FileManager.default.createFile(atPath: "ready", contents: nil)
            advance(to: .ready)
        } else if elapsed > 8 {
            print("The host did not enter full screen")
            exit(4)
        }
    case .ready:
        if player && elapsed < 19 && !FileManager.default.fileExists(atPath: "check") {
            if application.isActive && host.isKeyWindow && aboveHost() && !FileManager.default.fileExists(atPath: "visible") {
                FileManager.default.createFile(atPath: "visible", contents: nil)
            }
            return
        }
        success = FileManager.default.fileExists(atPath: "check") && (player || aboveHost())
        if success || elapsed > 19 {
            host.toggleFullScreen(nil)
            advance(to: .leaving)
        }
    case .leaving:
        if elapsed > 6 || (elapsed > 1 && !host.styleMask.contains(.fullScreen) && host.frame != screen.frame) {
            host.orderOut(nil)
            exit(success ? 0 : 5)
        }
    }
}
application.run()
