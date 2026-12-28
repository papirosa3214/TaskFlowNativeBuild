import Foundation

/// Native downloads: existing Markdown reports and owner-approved original files only.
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
        guard segments.count >= 6, segments[0].isEmpty,
              segments[1] == "research", segments[2] == "api" else { return false }
        let id: Substring
        if segments.count == 6, segments[3] == "artifacts", segments[5] == "download" { id = segments[4] }
        else if segments.count == 7, segments[3] == "library", segments[4] == "materials", segments[6] == "original" { id = segments[5] }
        else { return false }
        return !id.isEmpty && id.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }

    static func isOriginal(_ url: URL) -> Bool { url.path.hasSuffix("/original") }

    static func validContentType(_ mime: String?, for url: URL) -> Bool {
        mime?.lowercased() == (isOriginal(url) ? "application/octet-stream" : "text/markdown")
    }

    static func filename(_ suggested: String, for url: URL) -> String {
        guard isOriginal(url) else { return markdownFilename(suggested) }
        let leaf = suggested.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? ""
        let cleaned = leaf.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = (cleaned as NSString).pathExtension.lowercased()
        let allowed = ["pdf", "docx", "txt", "md", "markdown", "text", "html", "htm", "csv", "json"]
        let safeExt = allowed.contains(ext) ? ext : "bin"
        let stem = markdownFilename(cleaned).dropLast(3)
        return String(stem) + "." + safeExt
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
