import Foundation
import CraCore

@main @MainActor private enum PiProfileMemoryTests {
    static func main() throws {
        let run = CommandLine.arguments.last!
        let env=ProcessInfo.processInfo.environment
        precondition(env["CRA_DATA_DIR"]?.contains("pi-mapping-test.") == true)
        let file = AppPaths.file("pi-import-profiles.json")
        precondition(file.deletingLastPathComponent().resolvingSymlinksInPath().path ==
                     URL(fileURLWithPath: env["CRA_DATA_DIR"]!).resolvingSymlinksInPath().path)
        let targets = Set(["Work-A","Work-B","Work-C"])
        func read(_ browser: String) -> [String: String] {
            PiImportProfileMemory.destinations(for: browser, available: targets)
        }
        // An existing mapping from an old app defaults domain cannot govern a new data root.
        UserDefaults.standard.register(defaults:["PiImportTargets.Arc":["Profile 2":"Work-C"]])
        switch run {
        case "write":
            precondition(read("Arc").isEmpty)
            precondition(PiImportProfileMemory.remember(["Default":"Default","Profile 2":"Work-A"], for:"Arc"))
            precondition(read("Dia").isEmpty)
            precondition(PiImportProfileMemory.remember(["Profile 2":"Work-B"], for:"Dia"))
            precondition(read("Dia") == ["Profile 2":"Work-B"])
            precondition(FileManager.default.fileExists(atPath:file.path))
        case "isolated":
            precondition(read("Arc").isEmpty && read("Dia").isEmpty)
            precondition(!FileManager.default.fileExists(atPath:file.path))
            precondition(PiImportProfileMemory.remember(["Profile 2":"Work-C"], for:"Arc"))
            precondition(read("Arc") == ["Profile 2":"Work-C"])
        case "resume":
            precondition(read("Arc") == ["Profile 2":"Work-A","Default":"Default"])
            precondition(read("Dia") == ["Profile 2":"Work-B"])
            precondition(PiImportProfileMemory.destinations(for:"Arc",available:[]) == ["Default":"Default"])
            precondition(PiImportProfileMemory.remember(["Profile 2":"Work-C"], for:"Arc"))
            precondition(read("Arc") == ["Profile 2":"Work-C","Default":"Default"])
            precondition(read("Dia") == ["Profile 2":"Work-B"])
        default: fatalError("Unknown test run")
        }
        print("PASS profile memory \(run)")
    }
}
