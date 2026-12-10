import Foundation

/// Only user-requested Markdown artifacts use the native export path.
enum NotebookDownloadPolicy {
    static func sameOrigin(_ candidate: URL, as origin: URL) -> Bool {
        guard let scheme = candidate.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              scheme == origin.scheme?.lowercased(),
              let host = candidate.host?.lowercased(),
              host == origin.host?.lowercased(),
              candidate.user == nil, candidate.password == nil else { return false }
        let defaultPort = scheme == "https" ? 443 : 80
        return (candidate.port ?? defaultPort) == (origin.port ?? defaultPort)
    }

    static func allows(_ candidate: URL, method: String, origin: URL) -> Bool {
        guard method == "GET", sameOrigin(candidate, as: origin),
              let parts = URLComponents(url: candidate, resolvingAgainstBaseURL: true),
              parts.percentEncodedQuery == nil, parts.percentEncodedFragment == nil else { return false }
        let segments = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count == 6, segments[0].isEmpty,
              segments[1] == "research", segments[2] == "api",
              segments[3] == "artifacts", segments[5] == "download" else { return false }
        let id = segments[4]
        return !id.isEmpty && id.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }

    static func markdownFilename(_ suggested: String) -> String {
        let leaf = suggested.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/").last.map(String.init) ?? ""
        let cleaned = leaf.components(separatedBy: .controlCharacters).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = (cleaned as NSString).deletingPathExtension
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        guard !stem.isEmpty, stem != "download" else { return "Исследование.md" }
        // The filesystem caps bytes, not Swift characters; keep Unicode whole.
        var bounded = ""
        var byteCount = 0
        for character in stem {
            let width = String(character).utf8.count
            guard byteCount + width <= 224 else { break }
            bounded.append(character)
            byteCount += width
        }
        return bounded.isEmpty ? "Исследование.md" : bounded + ".md"
    }
}
