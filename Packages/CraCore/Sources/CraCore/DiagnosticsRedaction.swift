import Foundation

/// What Help ▸ Export Diagnostics keeps. The zip goes to a public GitHub issue, so it names
/// sites, not pages, and not the user.
public enum DiagnosticsRedaction {
    /// Addresses keep their scheme and host, without a `user:password@`; the home folder becomes
    /// `~`, also in the `\/`-escaped form JSON (crash reports) writes. The single sign-on hosts IT
    /// allowlisted (Chromium's command line in gpu.json) name the user's employer.
    public static func redact(_ text: String, home: String) -> String {
        var s = text
        if !home.isEmpty {
            s = s.replacingOccurrences(of: home, with: "~")
                .replacingOccurrences(of: home.replacingOccurrences(of: "/", with: #"\/"#), with: "~")
        }
        // A crash report can escape the slashes in both the scheme and path.
        // Normalize the scheme so Hide Site Names can still find unknown hosts.
        // Stop the authority at the *first* delimiter, including a query or
        // fragment on an address with no slash after the hostname.
        let field = #"(?i)\b(?:profile(?:[ _-]?name)?|member[ _-]?name|password|(?:access[ _-]?)?token|api[ _-]?key|authorization|cookie|free[ _-]?text|query|search[ _-]?(?:query|text|terms?))\b"#
        // A debug task lookup can include the titles of every other row, with
        // literal quotes in logs and escaped quotes inside crash report JSON.
        let first = s.first { !$0.isWhitespace }
        let isJSON = (first == "{" || first == "[") && (try? JSONSerialization.jsonObject(with: Data(s.utf8))) != nil
        let detail = isJSON ? #"(?:\\.|[^"\\\r\n])+"# : #"[^\r\n]+"#
        let assignment = isJSON ? #"(?:\\.|[^"\\\r\n])*?(?=[ \t]+[\w.-]+=|["\r\n]|\z)"#
                                : #"[^\r\n]*?(?=[ \t]+[\w.-]+=|[\r\n]|\z)"#
        for (pattern, template) in [
            (#"\b([A-Za-z][A-Za-z0-9+.-]*:)\\/\\/"#, "$1//"),
            (#"\b([A-Za-z][A-Za-z0-9+.-]*://)[^/\\?#\s"'<>)\]]*@"#, "$1"),
            (#"(?i)\b((?:https?|wss?|ftp|chrome-extension|chrome|pi|cra)://(?:\[[0-9a-f:.%]+\](?::\d+)?|[^/\\?#\s"'<>)\]]+))(?:\\?/|[?#])[^\s"'<>]*"#, "$1/…"),
            (#"(?i)\bfile://[^\s"<>]*"#, "file://(redacted)"),
            (#"(?i)(--(?:user-data-dir|profile-directory|proxy-server|proxy-pac-url)=)(?:"[^"\r\n]*"|[^\s"]+)"#, "$1(redacted)"),
            (#"(?i)(diagnostics: extension |proxy in |task manager end )"# + detail, "$1(redacted)"),
            (#"(--auth-server-allowlist=)[^\s"]+"#, "$1(set by IT)"),
            // Preserve JSON quoting and adjacent fields, even if a value
            // contains escaped quotation marks or spans several words.
            ("(" + field + #""?[ \t]*[:=][ \t]*")(?:\\.|[^"\\\r\n])*""#, "$1(redacted)\""),
            ("(" + field + #"'?[ \t]*[:=][ \t]*')(?:\\.|[^'\\\r\n])*'"#, "$1(redacted)'"),
            // Inside a JSON log message, stop before its closing quote while
            // keeping escaped quotes part of the sensitive value.
            ("(" + field + #"[ \t]*[:=][ \t]*)(?![ \t"'])"# + assignment, "$1(redacted)")
        ] {
            guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
            s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
        }
        return s
    }

    /// Match Pi and legacy Cra process names, excluding unrelated apps
    /// with similar names (for example Craft or Pixelmator).
    public static func isCraCrashReport(_ fileName: String) -> Bool {
        guard fileName.hasSuffix(".ips") || fileName.hasSuffix(".crash") else { return false }
        return fileName.range(of: #"^(?:Pi|Cra)(?: Helper(?: \([a-zA-Z ]+\))?)?-"#, options: .regularExpression) != nil
    }
}
