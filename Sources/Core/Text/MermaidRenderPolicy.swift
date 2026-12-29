import Foundation

/// Gate for already parsed fenced code. No model calls, no Markdown parsing.
/// Do not render a changing streamed block or allow diagram-supplied settings.
enum MermaidRenderPolicy {
    enum Disposition: Equatable { case code, render, rejected }
    static let maxSourceBytes = 16_000
    static let maxLines = 400

    static func disposition(language: String?, source: String, streaming: Bool) -> Disposition {
        guard language?.lowercased() == "mermaid", !streaming else { return .code }
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        guard !trimmed.isEmpty, source.utf8.count <= maxSourceBytes,
              source.split(whereSeparator: \.isNewline).count <= maxLines,
              !trimmed.hasPrefix("---"),
              source.range(of: #"%%\s*\{"#, options: .regularExpression) == nil else { return .rejected }
        return .render
    }

    /// Native scroll height is finite; large diagrams fit within the allowed area.
    static func height(width: Double, aspect: Double) -> Double {
        guard width.isFinite, width > 0, aspect.isFinite, aspect > 0 else { return 180 }
        return min(640, max(80, width * aspect))
    }
}
