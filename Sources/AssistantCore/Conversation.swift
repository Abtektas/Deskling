import Foundation

/// One tool execution, stored with the reply it belongs to and shown in the chat.
public struct ToolRun: Codable, Identifiable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable { case succeeded, declined, failed }

    public var id = UUID()
    public var tool: String
    /// The model's arguments as JSON, so the call can be replayed into a new session's transcript.
    public var arguments: String
    public var output: String
    public var status: Status
    /// The real paths of the files it listed, in their order. Nil when it listed none, and in conversations of earlier versions.
    var files: [String]?

    public init(tool: String, arguments: String, output: String, status: Status, files: [String]? = nil) {
        self.tool = tool
        self.arguments = arguments
        self.output = output
        self.status = status
        self.files = files
    }
}

/// A user prompt together with everything the assistant did in response.
public struct Turn: Codable, Identifiable, Sendable, Equatable {
    public var id = UUID()
    public var prompt: String
    public var reply = ""
    public var toolRuns: [ToolRun] = []
    /// A user-facing message when the turn failed.
    public var failure: String?

    public init(prompt: String) { self.prompt = prompt }
}

public struct Conversation: Codable, Identifiable, Sendable, Equatable {
    public var id = UUID()
    public var createdAt = Date()
    public var updatedAt = Date()
    public var turns: [Turn] = []
    /// The name that the user gave it.
    public var customTitle: String?

    public init() {}

    /// The user's name for it, else the first line of the first prompt. Nil for an empty conversation.
    public var title: String? {
        if let customTitle { return customTitle }
        guard let line = turns.first?.prompt.split(whereSeparator: \.isNewline).first else { return nil }
        return line.unicodeScalars.count > 40 ? String(line).limited(to: 40) + "…" : String(line)
    }

    /// An empty name goes back to the first line of the first prompt.
    public mutating func rename(to name: String) {
        let hidden: Set<Unicode.GeneralCategory> = [.control, .format]
        let line = name.split(whereSeparator: \.isNewline).joined(separator: " ")
        // Joiners are part of emoji and of some scripts. Limited in scalars, because one character can hold any number of marks.
        let kept = line.unicodeScalars.filter { !hidden.contains($0.properties.generalCategory) || $0 == "\u{200C}" || $0 == "\u{200D}" }
        let name = String(String.UnicodeScalarView(kept.prefix(100))).trimmingCharacters(in: .whitespaces)
        customTitle = nil
        if !name.isEmpty && name != title { customTitle = name }
    }

    /// Looks in the title, the prompts and the replies.
    public func matches(_ search: String) -> Bool {
        let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return search.isEmpty || ([title ?? ""] + turns.flatMap { [$0.prompt, $0.reply] }).contains { $0.localizedStandardContains(search) }
    }
}
