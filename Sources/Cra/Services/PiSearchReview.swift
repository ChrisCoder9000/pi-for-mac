import Foundation
import CraCore

/// The values used by the network and clipboard steps come solely from
/// the reviewed fields. This code has no access to the page or history.
enum PiSearchReview {
    struct Chat: Equatable {
        let text: String
        let url = "https://chatgpt.com/"
    }

    static func chat(_ text: String, approved: Bool, enabled: Bool, sameProfile: Bool, isPrivate: Bool) -> Chat? {
        guard approved, enabled, sameProfile, !isPrivate,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Chat(text: text)
    }

    static func destination(for engine: ChromiumSearchEngine) -> String? {
        let url = InstantLinks.readsResults(of: engine) ? InstantLinks.googleURL(for: "preview")
            : URL(string: engine.searchURL("preview"))
        guard let url, url.scheme == "https", url.user == nil, url.password == nil, let host = url.host, !host.isEmpty else { return nil }
        return host + (url.port.map { ":\($0)" } ?? "")
    }

    static func approve(_ plan: InstantLinks.Plan, edits: [String], format: InstantLinks.Format,
                        engine: ChromiumSearchEngine, accepted: Bool) -> InstantLinks.Plan? {
        let searches = InstantLinks.openings(for: plan)
        guard accepted, let destination = destination(for: engine),
              (1...4).contains(searches.count), searches.count == edits.count else { return nil }
        var allowed = [InstantLinks.Search]()
        for (search, raw) in zip(searches, edits) {
            let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if query.isEmpty { continue }
            guard query.utf8.count <= 4096, !query.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
            let url = InstantLinks.readsResults(of: engine) ? InstantLinks.googleURL(for: query)
                : URL(string: engine.searchURL(query))
            guard let url, let host = url.host, url.scheme == "https", url.user == nil, url.password == nil,
                  host + (url.port.map { ":\($0)" } ?? "") == destination else { return nil }
            allowed.append(.init(query: query, count: search.count))
        }
        guard !allowed.isEmpty else { return nil }
        // Never put omitted queries back into a generated folder title.
        let title = edits == searches.map(\.query) ? plan.title : "Search Results"
        let edited = InstantLinks.Plan(title: title, format: format, searches: allowed)
        return .init(title: title, format: format, searches: InstantLinks.openings(for: edited))
    }

    static func uniqueLinks(_ found: [[URL]]) -> [URL] {
        var seen = Set<String>()
        return found.flatMap { $0 }.filter { url in
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return false }
            return seen.insert(url.absoluteString).inserted
        }
    }

    static func fixture(_ environment: [String: String]) -> String? {
        guard environment["CRA_TEST_BACKGROUND"] == "1", environment["CRA_DATA_DIR"]?.isEmpty == false,
              environment["CRA_TIDY_FAKE_MODEL"] == "1", let raw = environment["CRA_INSTANT_LINKS_SEARCH"],
              raw.contains("{searchTerms}"), let url = URL(string: raw.replacingOccurrences(of: "{searchTerms}", with: "x")),
              url.host == "127.0.0.1", url.scheme == "http", url.user == nil, url.password == nil else { return nil }
        return raw
    }
}
