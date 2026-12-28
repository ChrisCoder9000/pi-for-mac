import AppKit
import Security
import SecurityInterface
import CraCore

// The optional sheet probe uses a virtual display only. Never edit trust.
@main @MainActor private enum Check {
    static func main() throws {
        let cert = try Data(contentsOf: URL(fileURLWithPath: "certificate.der"))
        precondition(CertificateWindow.sheetCanList([cert]))
        let decoded = SecCertificateCreateWithData(nil, cert as CFData)!
        precondition(SecCertificateCopySubjectSummary(decoded) as String? == "127.0.0.1")
        var reference: SecTrust?
        let policy = SecPolicyCreateSSL(true, "127.0.0.1" as CFString)
        precondition(SecTrustCreateWithCertificates(decoded, policy, &reference) == errSecSuccess)
        let trust = reference!
        precondition(SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess)
        precondition(!SecTrustEvaluateWithError(trust, nil))
        let page = "https://127.0.0.1:" + CommandLine.arguments[1] + "/blocked"
        // CERT_STATUS_AUTHORITY_INVALID on a TLS connection must suppress Secure.
        let failed = ConnectionSecurity.Status(secureConnection: true, certStatus: 1 << 2, contentStatus: 0)
        precondition(!ConnectionSecurity.isSecure(url: page, status: failed))
        precondition(SiteSettingsPage.url(for: page) ==
            "chrome://settings/content/siteDetails?site=https%3A%2F%2F127%2E0%2E0%2E1%3A" + CommandLine.arguments[1])
        print("PASS Local certificate subject, sheet eligibility, offline trust rejection, warning model and port-specific details")
        if CommandLine.arguments.last == "--sheet" { testSheet(cert) }
    }

    static func testSheet(_ cert: Data) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        guard let screen = NSScreen.screens.first(where: { $0.localizedName == "Cra Test Display" }),
              screen !== NSScreen.screens.first else { fatalError("Temporary display required") }
        let rect = NSRect(x: screen.visibleFrame.midX - 500, y: screen.visibleFrame.midY - 420,
                          width: 1000, height: 840)
        let window = NSWindow(contentRect: rect, styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(rect.origin)
        precondition(screen.visibleFrame.contains(window.frame))
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        func wait(_ ready: () -> Bool) {
            let end = Date().addingTimeInterval(6)
            while !ready() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            precondition(ready(), "Timed out waiting for the certificate sheet")
        }
        for iteration in 1...2 {
            CertificateWindow.show([cert], host: "127.0.0.1", over: window)
            wait { window.childWindows?.first?.attachedSheet?.isVisible == true }
            let overlay = window.childWindows!.first!
            let sheet = overlay.attachedSheet!
            precondition(sheet is SFCertificatePanel && sheet.screen === screen)
            precondition(!sheet.frame.isEmpty && overlay.parent === window)
            // Cancel via AppKit. No controls for accepting trust are used.
            overlay.endSheet(sheet, returnCode: .cancel)
            wait { window.childWindows?.isEmpty != false && overlay.attachedSheet == nil }
            print("PASS native certificate sheet \(iteration) appeared, cancelled and removed its overlay")
        }
    }
}
