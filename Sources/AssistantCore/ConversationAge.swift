import Foundation

/// The groups of the sidebar.
public enum ConversationAge: Int, CaseIterable, Comparable, Sendable {
    case today, yesterday, lastWeek, older

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public init(of date: Date, now: Date, calendar: Calendar = .current) {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        self = days <= 0 ? .today : days == 1 ? .yesterday : days <= 7 ? .lastWeek : .older
    }

    /// Keeps the order of the conversations and leaves out empty groups.
    public static func grouped(_ conversations: [Conversation], now: Date, calendar: Calendar = .current)
        -> [(age: Self, conversations: [Conversation])] {
        let groups = Dictionary(grouping: conversations) { Self(of: $0.updatedAt, now: now, calendar: calendar) }
        return allCases.compactMap { age in groups[age].map { (age, $0) } }
    }
}
