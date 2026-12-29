import Foundation

public enum SemanticVersionComparator {
    /// Parses version strings like "v1.2.0" or "1.2.3" into integer components and checks if `remote` is newer than `current`.
    public static func isNewer(remote: String, than current: String) -> Bool {
        let r = parse(remote)
        let c = parse(current)
        let maxLen = max(r.count, c.count)
        for i in 0..<maxLen {
            let rv = i < r.count ? r[i] : 0
            let cv = i < c.count ? c[i] : 0
            if rv != cv {
                return rv > cv
            }
        }
        return false
    }

    public static func parse(_ raw: String) -> [Int] {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "^v", with: "", options: .regularExpression)
            .split(separator: "-").first.map(String.init) ?? ""
        return cleaned.split(separator: ".").compactMap { Int($0) }
    }

    /// Validates that an update download/release URL uses HTTPS and points to a trusted GitHub host.
    public static func isTrustedReleaseURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host == "objects.githubusercontent.com"
            || host == "release-assets.githubusercontent.com"
            || host.hasSuffix(".githubusercontent.com")
    }
}
