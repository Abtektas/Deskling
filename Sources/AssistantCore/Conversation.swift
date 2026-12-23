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

    public init(tool: String, arguments: String, output: String, status: Status) {
        self.tool = tool
        self.arguments = arguments
        self.output = output
        self.status = status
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

    public init() {}

    /// First line of the first prompt, or nil for an empty conversation.
    public var title: String? {
        guard let line = turns.first?.prompt.split(whereSeparator: \.isNewline).first else { return nil }
        return line.count > 40 ? line.prefix(40) + "…" : String(line)
    }
}
