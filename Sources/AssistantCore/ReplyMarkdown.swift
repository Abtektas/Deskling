import Foundation

/// Renders the model's inline Markdown without damaging paths and file names.
public enum ReplyMarkdown {
    public static func attributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: escaped(text), options: options)) ?? AttributedString(text)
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
