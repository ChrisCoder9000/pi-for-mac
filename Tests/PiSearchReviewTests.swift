import Foundation
import CraCore

@main enum PiSearchReviewTests {
    static func main() {
        var count = 0
        func check(_ result: Bool, _ why: String) {
            precondition(result, why)
            count += 1
        }
        let items = ["alfa", "omitted", "charlie", "delta"]
        let original = InstantLinks.Plan(title: "omitted", format: .tab, searches: items.map { .init(query: $0, count: 1) })
        let engine = ChromiumSearchEngine(name: "Search", keyword: "test", url: "https://search.example.org/find?q={searchTerms}")
        func review(_ edits: [String], consent: Bool = true, layout: InstantLinks.Format = .tab, using: ChromiumSearchEngine? = nil) -> InstantLinks.Plan? {
            PiSearchReview.approve(original, edits: edits, format: layout, engine: using ?? engine, accepted: consent)
        }
        check(PiSearchReview.destination(for: engine) == "search.example.org", "engine host")
        check(review(items, consent: false) == nil, "cancel")
        check(review(["", "  ", "", ""]) == nil, "remove all")
        check(review(["wrong number"]) == nil, "field count")
        check(review(["x\nz", "", "", ""]) == nil, "control character")
        check(review([String(repeating: "x", count: 4097), "", "", ""]) == nil, "limit")
        check(review(items) == original, "unchanged request")
        let fields = [" revised ", "", "charlie", "delta"]
        let changed = review(fields, layout: .folder)
        check(changed?.format == .folder && changed?.title == "Search Results", "edited folder title")
        check(changed?.searches.map(\.query) == ["revised", "charlie", "delta"], "only approved fields")
        check(review(fields, layout: .split)?.format == .split, "changed layout")
        let invalid = ChromiumSearchEngine(name: "Test", keyword: "t", url: "https://{searchTerms}.example.org/")
        check(review(items, using: invalid) == nil, "engine changed")
        let google = ChromiumSearchEngine(name: "Google", keyword: "google", url: "https://www.google.com/search?q={searchTerms}")
        check(PiSearchReview.destination(for: google) == "www.google.com" && review(fields, using: google)?.searches.count == 3, "Google review")
        let urls = ["https://example.org/a", "file:///test", "javascript:void(0)", "http://example.org/b", "https://name:secret@example.org/", "https://example.org/a"].compactMap(URL.init(string:))
        check(PiSearchReview.uniqueLinks([urls]) == [urls[0], urls[3]], "web URLs only, ordered, deduplicated")
        check(PiSearchReview.uniqueLinks([[], []]).isEmpty, "no results")
        for consent in [true, false] {
            for enabled in [true, false] {
                for same in [true, false] {
                    for hidden in [true, false] {
                        let chat = PiSearchReview.chat("private marker", approved: consent, enabled: enabled, sameProfile: same, isPrivate: hidden)
                        if consent && enabled && same && !hidden {
                            check(chat?.text == "private marker" && chat?.url == "https://chatgpt.com/", "clipboard and blank website only")
                        } else { check(chat == nil, "no handoff") }
                    }
                }
            }
        }
        check(PiSearchReview.chat(" ", approved: true, enabled: true, sameProfile: true, isPrivate: false) == nil, "empty message")
        var environment = ["CRA_TEST_BACKGROUND":"1", "CRA_TIDY_FAKE_MODEL":"1", "CRA_DATA_DIR":"/tmp/test", "CRA_INSTANT_LINKS_SEARCH":"http://127.0.0.1:8000/query?q={searchTerms}"]
        check(PiSearchReview.fixture(environment) != nil, "test engine")
        for key in Array(environment.keys) {
            var removed = environment
            removed[key] = nil
            check(PiSearchReview.fixture(removed) == nil, "fixture unavailable outside test")
        }
        environment["CRA_INSTANT_LINKS_SEARCH"] = "https://example.org/?q={searchTerms}"
        check(PiSearchReview.fixture(environment) == nil, "never substitute a remote test engine")
        print("PASS — \(count) checks of reviewed Instant Links and ChatGPT handoff. No clipboard or network access.")
    }
}
