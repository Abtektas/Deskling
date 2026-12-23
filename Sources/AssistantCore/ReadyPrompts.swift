import Foundation

/// A ready-made prompt that the user can pick, edit and then send. Picking one never sends it.
public struct ReadyPrompt: Identifiable, Sendable, Equatable {
    public enum Group: CaseIterable, Sendable {
        case mac, text, details

        public var title: String {
            switch self {
            case .mac: String(localized: "On your Mac")
            case .text: String(localized: "Work with text")
            case .details: String(localized: "Pull out details")
            }
        }

        public var explanation: String {
            switch self {
            case .mac: String(localized: "Ready to send, or change the details first.")
            case .text: String(localized: "Paste your text below the instruction.")
            case .details: String(localized: "Paste a message or notes below the instruction.")
            }
        }
    }

    public let id: String
    public let group: Group
    public let title: String
    /// An SF Symbol.
    public let symbol: String
    public let prompt: String

    /// Prompts in the other groups are instructions, and the user's own text goes below them.
    public var needsText: Bool { group != .mac }

    /// To add a prompt: add it here, add its strings to Localizable.strings, and add samples for it in
    /// Sources/Probe/ReadyCases.swift. Only suggest what the model does reliably there.
    public static let all: [ReadyPrompt] = [
        .init(id: "find-pdfs", group: .mac, title: String(localized: "Find PDF files"), symbol: "doc.richtext",
              prompt: String(localized: "Find my PDF files.")),
        .init(id: "find-by-name", group: .mac, title: String(localized: "Find a file by name"), symbol: "magnifyingglass",
              prompt: String(localized: "Find files with \"budget\" in the name.")),
        .init(id: "open-app", group: .mac, title: String(localized: "Open an app"), symbol: "macwindow",
              prompt: String(localized: "Open the Calendar app.")),
        .init(id: "battery-disk", group: .mac, title: String(localized: "Check battery and disk"), symbol: "battery.100percent",
              prompt: String(localized: "How are my battery and disk space?")),
        .init(id: "reminder", group: .mac, title: String(localized: "Create a reminder"), symbol: "bell",
              prompt: String(localized: "Remind me to call the dentist tomorrow at 3 PM.")),

        .init(id: "summarize", group: .text, title: String(localized: "Summarize"), symbol: "text.append",
              prompt: String(localized: "Summarize this text in three short bullet points:")),
        .init(id: "polite", group: .text, title: String(localized: "Rewrite politely"), symbol: "hand.wave",
              prompt: String(localized: "Rewrite this message politely. Reply with only the new message:")),
        .init(id: "shorten", group: .text, title: String(localized: "Make it shorter"), symbol: "scissors",
              prompt: String(localized: "Make this text shorter and keep the important facts. Reply with only the new text:")),
        .init(id: "fix-grammar", group: .text, title: String(localized: "Fix spelling and grammar"), symbol: "text.badge.checkmark",
              prompt: String(localized: "Fix the spelling and grammar. Reply with only the corrected text:")),

        .init(id: "dates-tasks", group: .details, title: String(localized: "Dates and tasks"), symbol: "calendar",
              prompt: String(localized: "List the dates and the tasks mentioned in this message:")),
        .init(id: "contacts", group: .details, title: String(localized: "Contact details"), symbol: "person.text.rectangle",
              prompt: String(localized: "Pull out the names, phone numbers and email addresses written in this text:")),
        .init(id: "action-items", group: .details, title: String(localized: "Action items"), symbol: "checklist",
              prompt: String(localized: "List the action items in these meeting notes, and who does each one:")),
    ]

    /// The message field after picking this prompt. Nothing the user typed is lost: a text prompt goes above
    /// it, any other prompt below it. A ready prompt picked before is replaced.
    public func draft(replacing draft: String) -> String {
        let typed = Self.withoutInstruction(draft)
        if needsText { return prompt + "\n" + typed }
        return typed.isEmpty ? prompt : draft + "\n" + prompt
    }

    /// True for an instruction without the text it is about. Sent alone, the model would make something up.
    public static func isMissingText(_ draft: String) -> Bool {
        let draft = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return all.contains { $0.needsText && $0.prompt == draft }
    }

    /// What the user typed or pasted, without a ready prompt at the start.
    private static func withoutInstruction(_ draft: String) -> String {
        if draft.allSatisfy(\.isWhitespace) { return "" }
        let start = draft.drop(while: \.isWhitespace)
        for ready in all where start.hasPrefix(ready.prompt) {
            let rest = start.dropFirst(ready.prompt.count)
            if rest.allSatisfy(\.isWhitespace) { return "" }
            if ready.needsText { return String(rest.drop(while: \.isWhitespace)) }
        }
        return draft
    }
}
