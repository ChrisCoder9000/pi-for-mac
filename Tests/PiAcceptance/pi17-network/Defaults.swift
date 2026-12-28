import Foundation

// Only the defaults planner is exercised. Do not start the browser.
enum ChromiumFilterLists { static let origin = "chrome-extension://fixture/" }
enum UpdatePrewarm { static let environmentKey = "PI_LOCAL_FIXTURE_PREWARM" }

@main struct Defaults {
    static func main() throws {
        let catalog = "/Applications/Pi Testing.app/Contents/Resources/PiModels.json"
        let manifest = "--optimization-guide-manifest-override=" + catalog
        let aim = "--disable-features=AimEnabled"
        let cases: [([String], [String])] = [
            ([], [aim, manifest]),
            (["--enable-features=Other"], [aim, manifest]),
            (["--enable-features=AimEnabled"], [manifest]),
            (["--disable-features=Another, AimEnabled,Second"], [manifest]),
            (["--enable-features=AimEnabled<Trial"], [manifest]),
            (["--disable-features=AimEnabled:flag/1"], [manifest]),
            (["--disable-features=AimEnabledExtra"], [aim, manifest]),
            (["--optimization-guide-manifest-override=/custom/manifest.json"], [aim]),
            (["--host-resolver-rules=MAP * ~NOTFOUND", "--", "https://example.test/"], [aim, manifest]),
            ([aim, manifest], []),
        ]
        for (input, expected) in cases {
            let args = ["Pi"] + input
            let extra = PiEngineDefaults.additions(arguments: args, catalog: catalog)
            precondition(extra == expected)
            precondition(PiEngineDefaults.additions(arguments: args + extra, catalog: catalog).isEmpty)
        }
        let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Contents/Resources/PiModels.json")
        let data = try Data(contentsOf: url)
        let contents = try JSONSerialization.jsonObject(with: data) as? [String: [String: String]]
        precondition(contents == ["components": [:]])
        print("PASS \(cases.count) startup plans, second-pass idempotence and empty packaged model catalog")
    }
}
