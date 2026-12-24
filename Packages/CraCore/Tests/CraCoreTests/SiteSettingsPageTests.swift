import CraCore
import Testing

/// The Site Control Center's way to Chromium's settings for the site (#1815).
struct SiteSettingsPageTests {
    /// Arc opens them in a Peek, for the page's origin; a page without a host has none.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1815"))
    func theSitesSettingsOpenInAPeekForItsOrigin() {
        #expect(SiteSettingsPage.opensInPeek)
        #expect(SiteSettingsPage.url(for: "https://github.com/VictorKildahl/cra/issues?q=1")
                == "chrome://settings/content/siteDetails?site=https%3A%2F%2Fgithub%2Ecom")
        #expect(SiteSettingsPage.url(for: "http://127.0.0.1:8080/page.html")
                == "chrome://settings/content/siteDetails?site=http%3A%2F%2F127%2E0%2E0%2E1%3A8080")
        #expect(SiteSettingsPage.url(for: "about:blank") == nil)
    }

    @Test
    func settingsKeepThePortOfEachOrigin() throws {
        for host in ["meet.example.test", "127.0.0.1", "[::1]", "[2001:db8::7]"] {
            for (scheme, standardPort) in [("http", 80), ("https", 443)] {
                let base = "\(scheme)://\(host)"
                let root = try #require(SiteSettingsPage.url(for: base))
                #expect(SiteSettingsPage.url(for: "\(base):\(standardPort)/a?q=1") == root)
                let first = try #require(SiteSettingsPage.url(for: "\(base):8443/call?x=1"))
                let second = try #require(SiteSettingsPage.url(for: "\(base):9443/call#fragment"))
                #expect(Set([root, first, second]).count == 3)
                #expect(first.removingPercentEncoding == "chrome://settings/content/siteDetails?site=\(base):8443")
                #expect(second.removingPercentEncoding == "chrome://settings/content/siteDetails?site=\(base):9443")
            }
        }
    }

    /// Opened from a Peek's own Site Control Center, the settings go to a new tab: a Peek in their place would
    /// close the Peek the person was reading (giladgd, 18 Dec 2026). Over a tab they still open in a Peek.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1815"))
    func fromAPeekTheSitesSettingsOpenInANewTabAndLeaveThePeek() {
        #expect(SiteSettingsPage.opensInPeek(fromPeek: false))
        #expect(!SiteSettingsPage.opensInPeek(fromPeek: true))
    }

    /// Chromium has no settings off the record: from an incognito window they open in the normal one, never in a Peek.
    @Test(.bug(id: "crash-site-settings-incognito"))
    func theSitesSettingsNeverOpenInIncognito() throws {
        #expect(!IncognitoPages.allows(try #require(SiteSettingsPage.url(for: "https://github.com/crabrowser/cra"))))
    }
}
