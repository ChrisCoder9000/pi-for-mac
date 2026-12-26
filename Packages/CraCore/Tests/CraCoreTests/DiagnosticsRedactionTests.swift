import CraCore
import Testing

/// Help ▸ Export Diagnostics: what a zip attached to a public issue keeps.
struct DiagnosticsRedactionTests {
    let home = "/Users/someone"

    @Test(arguments: [
        ("loaded https://mail.example.com/inbox/123?q=secret", "loaded https://mail.example.com/…"),
        ("ws wss://live.example.com:8443/socket#x", "ws wss://live.example.com:8443/…"),
        ("\"url\":\"chrome-extension://abcdef/options.html\"", "\"url\":\"chrome-extension://abcdef/…\""),
        ("https://example.com", "https://example.com"),
    ])
    func addressesKeepOnlyTheirSite(line: String, kept: String) {
        #expect(DiagnosticsRedaction.redact(line, home: home) == kept)
    }

    @Test(arguments: [
        ("https://user:pass@intranet.example.com/a", "https://intranet.example.com/…"),
        ("ftp://me@files.example.com", "ftp://files.example.com"),
    ])
    func credentialsAreDropped(line: String, kept: String) {
        #expect(DiagnosticsRedaction.redact(line, home: home) == kept)
    }

    @Test(arguments: [
        (#"{"url":"https:\/\/person:pass@work.test\/search?q=private"}"#,
         #"{"url":"https://work.test/…"}"#),
        ("https://work.test?q=private#fragment", "https://work.test/…"),
        ("https://work.test?q=user@other.test", "https://work.test/…"),
        ("https://work.test/a(b)c?key=private", "https://work.test/…"),
        ("HTTPS://[::1]:8080/?secret", "HTTPS://[::1]:8080/…"),
        ("https://work.test#anchor?query=private", "https://work.test/…"),
        ("profile=Test Person status=ok query=two words", "profile=(redacted) status=ok query=(redacted)"),
        ("free_text=secret profile_name=work", "free_text=(redacted) profile_name=(redacted)"),
        (#"{"profile":"A \"quoted\" name","query":"words","ok":true}"#,
         #"{"profile":"(redacted)","query":"(redacted)","ok":true}"#),
        ("Search terms: 'two words' count=4", "Search terms: '(redacted)' count=4"),
        ("profiles: 3, queries: 5", "profiles: 3, queries: 5"),
    ])
    func privateFieldsDoNotSurvive(line: String, kept: String) {
        #expect(DiagnosticsRedaction.redact(line, home: home) == kept)
    }

    @Test(arguments: [
        ("open file:///Volumes/Work/test.html", "open file://(redacted)"),
        ("--profile-directory=\"Private Profile\" --proxy-server=private.test", "--profile-directory=(redacted) --proxy-server=(redacted)"),
        ("Authorization: Bearer private", "Authorization: (redacted)"),
        (#"{"api_key":"private","accessToken":"sensitive","ok":true}"#,
         #"{"api_key":"(redacted)","accessToken":"(redacted)","ok":true}"#),
        ("diagnostics: extension Test [id] background", "diagnostics: extension (redacted)"),
        ("proxy in Profile 3: config", "proxy in (redacted)"),
    ])
    func localDiagnosticsMetadata(line: String, kept: String) {
        #expect(DiagnosticsRedaction.redact(line, home: home) == kept)
    }

    @Test func homeFolderBecomesTilde() {
        let report = #"{"path":"\/Users\/someone\/Applications\/Cra.app"} /Users/someone/Library/Logs"#
        #expect(DiagnosticsRedaction.redact(report, home: home) == #"{"path":"~\/Applications\/Cra.app"} ~/Library/Logs"#)
    }

    @Test func singleSignOnHostsAreHidden() {
        let line = #"--flag --auth-server-allowlist=*.corp.example.com,sso.example.com --other"#
        #expect(DiagnosticsRedaction.redact(line, home: home) == "--flag --auth-server-allowlist=(set by IT) --other")
    }

    @Test(arguments: [
        ("Cra-2026-11-01-120000.ips", true),
        ("Cra Helper (Renderer)-2026-11-01-120000.ips", true),
        ("Pi-2026-11-01-120000.ips", true),
        ("Pi Helper (GPU)-2026-11-01-120000.crash", true),
        ("Pixelmator-2026-11-01-120000.ips", false),
        ("Pi Helper Copy-2026-11-01-120000.ips", false),
        ("Pi-2026-11-01-120000.txt", false),
        ("Craft-2026-11-01-120000.ips", false),
        ("CraClip-2026-11-01-120000.ips", false),
        ("Safari-2026-11-01-120000.ips", false),
    ])
    func onlyCrasOwnCrashReports(name: String, isCra: Bool) {
        #expect(DiagnosticsRedaction.isCraCrashReport(name) == isCra)
    }
}
