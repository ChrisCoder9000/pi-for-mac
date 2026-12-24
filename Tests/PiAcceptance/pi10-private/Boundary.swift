import Foundation
import CraCore

@main @MainActor enum Boundary {
    static func main() throws {
        let states = URL(fileURLWithPath: CommandLine.arguments[1])
        let root = URL(fileURLWithPath: CommandLine.arguments[2])
        let destination = root.appendingPathComponent("destination")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for stage in ["open", "closed", "restored"] {
            let path = states.appendingPathComponent(stage).appendingPathComponent("sidebar.json")
            let document = try decoder.decode(SidebarDocument.self, from: Data(contentsOf: path))
            let scope = PiSyncScope(deviceID: "test-device", alias: "Private window test",
                                    destination: destination, spaces: Set(document.spaces.map(\.id)),
                                    sidebar: true, today: true, archive: true, appearance: true)
            let input = PiScopePayload.Input(scope: scope, document: document, archive: [], keys: .init(),
                                             boards: [], boosts: [], origin: root, boardFolder: root)
            for offline in [false, true] {
                let payload = try PiScopePayload.make(input, offline: offline)
                let output = try payload.publish(scope)
                let manifest = try decoder.decode(PiScopePayload.Manifest.self, from:
                    Data(contentsOf: output.appendingPathComponent("Selected Manifest.json")))
                var inspected = Set<String>()
                guard let paths = FileManager.default.enumerator(atPath: output.path) else { exit(1) }
                for case let name as String in paths {
                    let file = output.appendingPathComponent(name)
                    if try file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true { continue }
                    let data = try Data(contentsOf: file)
                    precondition(!name.contains("piguard-private-59371"))
                    precondition(data.range(of: Data("piguard-private-59371".utf8)) == nil)
                    if ["Spaces.json","Bookmarks.html"].contains(name) {
                        precondition(data.range(of: Data("piguard-public-62742".utf8)) != nil)
                    }
                    if name != "Selected Manifest.json" {
                        precondition(manifest.hashes[name] == SettingsSyncService.hash(data))
                        inspected.insert(name)
                    }
                }
                precondition(inspected == Set(manifest.hashes.keys))
                precondition(inspected.contains("Spaces.json") && inspected.contains("Bookmarks.html") == offline)
                print("PASS",stage,offline ? "one-time" : "recurring",inspected.count,
                      "records verified with public URL present, private URL absent")
            }
        }
    }
}
