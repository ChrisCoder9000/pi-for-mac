import Foundation

var checks = 0
func expect(_ condition: Bool, _ label: String) {
    guard condition else {
        FileHandle.standardError.write(Data("FAIL — \(label)\n".utf8))
        exit(1)
    }
    checks += 1
}

let root = CommandLine.arguments[1]
let home = root + "/home"
let fixturePath = root + "/run/Pi.app"
let installed = "/Applications/Pi.app"
let official = "https://pi-browser.chrisss.me/updates/arm64.xml"
let loopback = "http://127.0.0.1:49152/arm64.xml"
let disposable = Data(repeating: 1, count: 32).base64EncodedString()
let release: [String: Any] = [
    "CFBundleIdentifier": "local.pi.desktop", "CFBundleExecutable": "Pi",
    "CFBundleShortVersionString": "0.1.0-pi.13", "CFBundleVersion": "1325",
    "SUPublicEDKey": "yCKraAwxKFfxmen7rdNi0OyI+65OidaAarqnJfWfF6I=", "SUFeedURL": official,
    "SURequireSignedFeed": true, "SUVerifyUpdateBeforeExtraction": true,
    "SUAllowsKeyRotationBeforeExtraction": false, "SUSendProfileInfo": false,
    "SUEnableAutomaticChecks": true, "SUAutomaticallyUpdate": true, "SUScheduledCheckInterval": 28_800
]
let testEnv = [
    "CRA_COMMAND_FILE": root + "/commands", "CRA_DATA_DIR": root + "/data",
    "HOME": home, "CFFIXED_USER_HOME": home, "CRA_TEST_BACKGROUND": "1"
]
let fixture = release.merging([
    "CFBundleIdentifier": "local.pi.desktop.updatetest", "SUPublicEDKey": disposable, "SUFeedURL": loopback
]) { _, new in new }

func endpoint(_ overrides: [String: Any] = [:], path: String = installed,
              env: [String: String] = [:], base: [String: Any] = release) -> String? {
    PiUpdatePolicy.endpoint(info: base.merging(overrides) { _, value in value },
                            bundlePath: path, home: home, environment: env)
}
func local(_ overrides: [String: Any] = [:], env: [String: String] = testEnv) -> String? {
    endpoint(overrides, path: fixturePath, env: env, base: fixture)
}

expect(endpoint() == official && endpoint(path: home + installed) == official, "two install locations")
expect(endpoint(["CFBundleShortVersionString": "1.0.0-pi.14"]) == official, "future Pi release")
for version in ["0.0.0-dev", "0.1.0-pi.12", "0.1.0-pi.", "fork-pi.13", "0.1.0-pi.13-test", "0.1.0-pi.13.5"] {
    expect(endpoint(["CFBundleShortVersionString": version]) == nil, "invalid version \(version)")
}
for path in ["/Volumes/Install Pi/Pi.app", root + "/build/Pi.app", home + "/Downloads/Pi.app",
             "/Applications/Pi Copy.app", "/Applications/Pi.app.bak", fixturePath] {
    expect(endpoint(path: path) == nil, "noninstalled path \(path)")
}
for field in ["CRA_DATA_DIR", "PI_DATA_DIR", "CRA_COMMAND_FILE", "CRA_TEST_BACKGROUND", "CRA_SCENARIO_DATA"] {
    expect(endpoint(env: [field: "1"]) == nil, "scenario \(field)")
}
for override in ["CRA_UPDATE_FEED", "PI_UPDATE_FEED", "SUFeedURL"] {
    expect(endpoint(env: [override: loopback]) == official, "ignored feed override \(override)")
}
expect(endpoint(["CFBundleIdentifier": "other.browser"]) == nil, "other browser")
expect(endpoint(["SUScheduledCheckInterval": 60]) == nil, "unexpected interval")
for url in [loopback, official + "?query", "https://example.com/arm64.xml", "http://pi-browser.chrisss.me/updates/arm64.xml"] {
    expect(endpoint(["SUFeedURL": url]) == nil, "unexpected feed \(url)")
}
for key in ["", "invalid", String(disposable.dropLast(4)), disposable] {
    expect(endpoint(["SUPublicEDKey": key]) == nil, "unpinned key")
}
for (field, value) in release where field.hasPrefix("SU") {
    expect(endpoint(base: release.filter { $0.key != field }) == nil, "missing \(field)")
    if let flag = value as? Bool {
        expect(endpoint([field: !flag]) == nil, "inverted \(field)")
        expect(local([field: !flag]) == nil, "fixture inverted \(field)")
    }
}

expect(local() == loopback, "isolated loopback")
expect(local(["SUPublicEDKey": "bad"]) == nil, "fixture malformed key")
expect(endpoint(path: installed, env: testEnv, base: fixture) == nil, "test ID outside staging")
expect(endpoint(path: fixturePath, env: testEnv) == nil, "fixture cannot run production ID")
for field in testEnv.keys {
    expect(local(env: testEnv.filter { $0.key != field }) == nil, "fixture missing \(field)")
    expect(local(env: testEnv.merging([field: root + "/other"]) { _, new in new }) == nil, "fixture wrong \(field)")
}
for url in [official, "http://localhost:49152/arm64.xml", "http://127.0.0.1:80/arm64.xml",
            "http://127.0.0.1:65536/arm64.xml", "http://127.0.0.1:49152/appcast.xml", loopback + "#fragment"] {
    expect(local(["SUFeedURL": url]) == nil, "fixture URL \(url)")
}
let wrongRoot = root + "/other"
let wrongEnv = testEnv.mapValues { $0.replacingOccurrences(of: root, with: wrongRoot) }
expect(endpoint(path: wrongRoot + "/run/Pi.app", env: wrongEnv, base: fixture) == nil,
       "fixture directory name must be explicit even with matching paths")
try FileManager.default.moveItem(atPath: root + "/commands", toPath: root + "/before")
try FileManager.default.createSymbolicLink(atPath: root + "/commands", withDestinationPath: root + "/before")
expect(local() == nil, "fixture symlink redirect")

for (current, pending, seen, expected) in [
    ("1325", "1325", nil, true), ("1325", "1325", "1324", true),
    ("1325", nil, nil, false), ("1325", "1325", "1325", false),
    ("1324", "1325", nil, false), ("1326", "1325", nil, false), ("", "", nil, false)
] as [(String, String?, String?, Bool)] {
    expect(PiUpdatePolicy.shouldCelebrate(current: current, pending: pending, seen: seen) == expected,
           "post-install notice at \(current), pending \(pending ?? "-"), seen \(seen ?? "-")")
}
expect(PiUpdatePolicy.notes(nil) == nil && PiUpdatePolicy.notes(" \n ") == nil, "empty changelog")
expect(PiUpdatePolicy.notes(" \nπ\nsecond\n") == "π\nsecond", "trim only outer whitespace")
let limit = String(repeating: "π", count: 8_192)
expect(PiUpdatePolicy.notes(limit) == limit, "exact UTF-8 limit")
expect(PiUpdatePolicy.notes(limit + "x") == nil, "reject oversized UTF-8 text")
expect(PiUpdatePolicy.notes(limit + " ") == nil, "enforce byte limit before trimming")

// The release checker inspects the actual plist and copied changelog, without launching a bundle.
let notes = try Data(contentsOf: URL(fileURLWithPath: "resources/PiChangelog.txt"))
let catalog = try Data(contentsOf: URL(fileURLWithPath: "resources/PiModels.json"))
func validatePlist(_ overrides: [String: Any] = [:], changelog: Data = notes, models: Data? = catalog) throws -> Bool {
    let dir = URL(fileURLWithPath: fixturePath + "/Contents")
    let plist = dir.appendingPathComponent("Info.plist")
    try PropertyListSerialization.data(fromPropertyList: release.merging(overrides) { _, new in new },
                                       format: .xml, options: 0).write(to: plist)
    try changelog.write(to: dir.appendingPathComponent("Resources/PiChangelog.txt"))
    let modelURL = dir.appendingPathComponent("Resources/PiModels.json")
    if let models { try models.write(to: modelURL) }
    else if FileManager.default.fileExists(atPath: modelURL.path) { try FileManager.default.removeItem(at: modelURL) }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/bash")
    task.arguments = ["scripts/test-pi-isolation.sh", plist.path]
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    try task.run()
    task.waitUntilExit()
    return task.terminationStatus == 0
}
expect(try validatePlist(), "valid release plist")
for (field, value) in [
    "SUFeedURL": loopback, "SUPublicEDKey": disposable, "SURequireSignedFeed": false,
    "SUEnableAutomaticChecks": 1, "SUUnexpected": true, "SUSendProfileInfo": true,
    "SUScheduledCheckInterval": 10, "LSEnvironment": testEnv,
    "CFBundleShortVersionString": "0.1.0-pi.12", "CFBundleVersion": "dev"
] as [String: Any] {
    expect(try !validatePlist([field: value]), "invalid built plist \(field)")
}
expect(try !validatePlist(changelog: Data("changed".utf8)), "mismatched release notes")
expect(try !validatePlist(models: nil), "missing model catalog")
expect(try !validatePlist(models: Data("{}".utf8)), "mismatched model catalog")
print("PASS — \(checks) update policy, fixture isolation, changelog and release checks")
