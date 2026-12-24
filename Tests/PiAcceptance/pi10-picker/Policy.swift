import Foundation
import CraCore

@main
struct PickerChecks {
    static func main() throws {
        let id = "openExtensions"
        let standard = [KeyChord(key: "e", modifiers: 1048576)]
        let alternate = [KeyChord(key: "y", modifiers: 1179648)]
        var stored = KeyBindingOverrides()
        precondition(stored.priority(for: id) == .preferCra && stored.priority(for: id).takesBeforePage())
        precondition(ShortcutPriority.defaultPriority(for: "find") == .preferWebsites)
        precondition(ShortcutPriority.defaultPriority(for: "toggleSidebar") == .useBoth)

        for choice in [ShortcutPriority.preferWebsites, .useBoth, .preferCra] {
            stored.setPriority(choice, for: id, current: standard, defaults: standard)
            let data = try JSONEncoder().encode(stored)
            let decoded = try JSONDecoder().decode(KeyBindingOverrides.self, from: data)
            precondition(decoded.priority(for: id) == choice)
            precondition(decoded.priority(for: id).takesBeforePage() == (choice == .preferCra))
        }
        precondition(stored.shortcuts[id] == nil)
        stored.shortcuts[id] = alternate
        stored.setPriority(.preferWebsites, for: id, current: alternate, defaults: standard)
        stored.setPriority(.preferCra, for: id, current: alternate, defaults: standard)
        precondition(stored.shortcuts[id] == alternate)
        print("PASS default and saved shortcut choices, reset and remapping")

        var presses = UseBothPresses()
        precondition(!presses.beforePage(id, at: 1))
        precondition(presses.pageKept(id, pressedAt: 1, now: 1.4, offerTime: 3))
        precondition(!presses.beforePage(id, at: 1.5, isRepeat: true))
        precondition(presses.beforePage(id, at: 1.6))
        precondition(!presses.beforePage(id, at: 1.7))
        precondition(presses.pageKept(id, pressedAt: 1.7, now: 2, offerTime: 1))
        precondition(!presses.beforePage(id, at: 4))
        print("PASS website conflict, auto-repeat suppression and offer expiry")

        for count in 0...8 {
            var picker = ExtensionPicker()
            for step in 0...22 {
                precondition(picker.picked(among: count) == (count == 0 ? nil : step % count))
                picker.press()
            }
        }
        for command in [false, true] {
            for active in [false, true] {
                let press = ExtensionPicker.press(commandHeld: command, picking: active)
                precondition(press == (active ? .step : command ? .openPicking : .toggle))
                for flags in 0..<16 {
                    let reveal = ExtensionPicker.revealsSidebar(press: press, open: flags & 1 != 0,
                        toolbarSliders: flags & 2 != 0, sidebarShown: flags & 4 != 0, contentFullscreen: flags & 8 != 0)
                    precondition(reveal == (!active && flags == 0))
                }
            }
        }
        print("PASS 207 grid positions and 64 sidebar visibility combinations")
    }
}
