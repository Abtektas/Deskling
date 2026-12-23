import Foundation

/// Renders the model's inline Markdown without damaging paths and file names.
public enum ReplyMarkdown {
    public static func attributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var result = try? AttributedString(markdown: escaped(text), options: options) else {
            return AttributedString(text)
        }
        // A link could open any address or file, behind a harmless title and without the confirmation.
        // Its address is shown as text instead. Reversed, so the earlier ranges stay valid.
        for (link, range) in result.runs[\.link].reversed() {
            guard let link else { continue }
            let title = String(result[range].characters)
            result[range].link = nil
            if title != link.absoluteString {
                result.insert(AttributedString(" (\(link.absoluteString))"), at: range.upperBound)
            }
        }
        result.imageURL = nil
        return result
    }

    /// "~" and "_" are common in paths ("com~apple~CloudDocs", "__init__.py") and the model writes
    /// emphasis with "*", so both are always literal. In code spans they already are.
    static func escaped(_ text: String) -> String {
        let parts = text.components(separatedBy: "`")
        return parts.enumerated().map { index, part in
            let inCode = index % 2 == 1 && index < parts.count - 1
            return inCode ? part : part.replacingOccurrences(of: "~", with: "\\~").replacingOccurrences(of: "_", with: "\\_")
        }.joined(separator: "`")
    }
}
