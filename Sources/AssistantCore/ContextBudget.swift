import Foundation

/// Keeps a conversation inside the model's context window, which input and output share.
public enum ContextBudget {
    /// The window of the smallest supported configuration, macOS 26 on M1.
    static let baselineWindow = 4096
    /// Room kept for the tool definitions and instructions, and for the reply.
    static let fixedTokens = 700
    static let replyTokens = 900

    /// A deliberately high estimate: about 3 ASCII characters per token, 1 token per other character.
    public static func estimatedTokens(_ text: String) -> Int {
        var ascii = 0, other = 0
        for scalar in text.unicodeScalars { if scalar.isASCII { ascii += 1 } else { other += 1 } }
        return (ascii + 2) / 3 + other
    }

    static func estimatedTokens(_ turn: Turn) -> Int {
        estimatedTokens(turn.prompt) + estimatedTokens(turn.reply)
            + turn.toolRuns.reduce(0) { $0 + estimatedTokens($1.arguments) + estimatedTokens($1.output) }
    }

    public static func historyTokens(contextSize: Int, prompt: String) -> Int {
        max(0, contextSize - fixedTokens - replyTokens - estimatedTokens(prompt))
    }

    /// The longest run of most recent turns that fits. Failed turns without a reply are left out.
    public static func recentTurns(_ turns: [Turn], within tokens: Int) -> [Turn] {
        var remaining = tokens
        var kept: [Turn] = []
        for turn in turns.reversed() where !(turn.reply.isEmpty && turn.toolRuns.isEmpty) {
            remaining -= estimatedTokens(turn)
            if remaining < 0 { break }
            kept.append(turn)
        }
        return kept.reversed()
    }

    /// Shortens text to a limit in Unicode scalars and says so, since the model must know the data is partial.
    public static func truncated(_ text: String, limit: Int = 900) -> String {
        let marker = "… [truncated]"
        guard text.unicodeScalars.count > limit else { return text }
        return text.limited(to: max(0, limit - marker.unicodeScalars.count)) + marker
    }
}
