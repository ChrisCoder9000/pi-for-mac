import CraCore
import Testing

/// Chromium's pages read and type as pi://, as Arc's do as arc:// (GitHub #944).
struct ChromePageAddressTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/944"))
    func chromiumPagesShowAsPi() {
        #expect(ChromePageAddress.display("chrome://settings/searchEngines") == "pi://settings/searchEngines")
        #expect(ChromePageAddress.display("chrome://extensions") == "pi://extensions")
        // Not Chromium's pages: extensions' own, websites, Cra's.
        #expect(ChromePageAddress.display("chrome-extension://abc/popup.html") == "chrome-extension://abc/popup.html")
        #expect(ChromePageAddress.display("https://example.com/chrome://x") == "https://example.com/chrome://x")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/944"))
    func typedCraOpensTheChromiumPage() {
        #expect(TypedURL.looksLikeURL("cra://settings"))
        #expect(TypedURL.fromInput("cra://settings") == "chrome://settings")
        #expect(TypedURL.fromInput("CRA://flags/#smooth-scrolling") == "chrome://flags/#smooth-scrolling")
        #expect(TypedURL.fromInput(" cra://history ") == "chrome://history")
        #expect(TypedURL.fromInput("chrome://version") == "chrome://version")
        // A typed cra:// is never one of Cra's own command URLs.
        #expect(TypedURL.fromInput("cra://open?url=file:///etc/passwd") == "chrome://open?url=file:///etc/passwd")
        #expect(TypedURL.pinnedDestination("cra://downloads") == "chrome://downloads")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/944"))
    func aliasesFindWhatShowsAsPi() {
        #expect(ChromePageAddress.query("chrome://sett") == "pi://sett")
        #expect(ChromePageAddress.query("cra://sett") == "pi://sett")
        #expect(ChromePageAddress.query("arc://sett") == "pi://sett")
        #expect(ChromePageAddress.query("pi://sett") == "pi://sett")
        #expect(ChromePageAddress.query("settings") == "settings")
    }

    /// Arc's own name for these pages opens them too, typed or from a history row Arc's import brought (#1768).
    @Test(.bug("https://github.com/crabrowser/cra/issues/1768"))
    func arcAddressesOpenTheChromiumPage() {
        #expect(TypedURL.fromInput("arc://settings/appearance") == "chrome://settings/appearance")
        #expect(TypedURL.fromInput("ARC://extensions") == "chrome://extensions")
        #expect(TypedURL.navigation(typed: "arc://sett", rowURL: "arc://settings/downloads", rowIsForTyped: true)
            == "chrome://settings/downloads")
        #expect(TypedURL.navigation(typed: "exa", rowURL: "https://example.com/", rowIsForTyped: true) == "https://example.com/")
        // Only the scheme: a page about arc:// stays where it is.
        #expect(TypedURL.fromInput("https://example.com/arc://x") == "https://example.com/arc://x")
    }

    @Test func piPasswordManagerRoundTripsWithoutAnExternalHandler() {
        let address = "pi://password-manager/passwords?q=Local%2BTest#View"
        let internalURL = "chrome://password-manager/passwords?q=Local%2BTest#View"
        #expect(TypedURL.fromInput("  PI://password-manager  ") == "chrome://password-manager")
        #expect(TypedURL.fromInput(address) == internalURL)
        #expect(ChromePageAddress.display(internalURL) == address)
        #expect(TypedURL.pinnedDestination(address) == internalURL)
        #expect(TypedURL.navigation(typed: "pi://pass", rowURL: address, rowIsForTyped: true) == internalURL)
        #expect(TypedURL.navigation(typed: address, rowURL: "https://stale.test", rowIsForTyped: false) == internalURL)
        #expect(!IncognitoPages.allows(TypedURL.fromInput("pi://password-manager")))
        #expect(AppLinks.typed(internalURL, hasApp: false) == .load)
        #expect(AppLinks.kind(of: address) == .refused)
        #expect(TypedURL.fromInput("pi://debug?quit=1") == "chrome://debug?quit=1")
        let nested = "https://example.test/?next=pi://password-manager"
        #expect(TypedURL.fromInput(nested) == nested)
        #expect(ChromePageAddress.query(nested) == nested)
        #expect(ChromePageAddress.typed("piano://password-manager") == "piano://password-manager")
    }
}
