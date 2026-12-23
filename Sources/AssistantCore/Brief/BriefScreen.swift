import Foundation

/// Everything the brief's screen shows, ready to lay out. A view adds no rules of its own, so a new design only replaces the view.
public struct BriefScreen: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public enum Kind: Sendable, Equatable { case allDay, at(Date), reminder(isOverdue: Bool) }
        public var kind: Kind
        public var title: String
        /// More than 1 when the same reminder exists several times.
        public var count = 1
    }

    public struct Story: Sendable, Equatable, Identifiable {
        public struct Words: Sendable, Equatable {
            public var title: String
            public var text: String?
        }
        public enum Translation: Sendable, Equatable { case notNeeded, translated, missing }

        /// The position in `Brief.news`.
        public let id: Int
        public var topic: NewsTopic?
        /// In the language the user chose, when there is a translation.
        public var shown: Words
        public var original: Words
        public var translation: Translation
        /// The story's own source first, then the others that report it.
        public var sources: [String]
        /// How old the story was when the brief was made, so that it stays true while the window is open.
        public var age: String?
        public var link: URL?
        public var isWarning: Bool { topic == .officialWarnings }
    }

    public struct Group: Sendable, Equatable {
        public var section: NewsSection
        public var stories: [Story]
        /// How many stories the section has in all.
        public var total: Int
    }

    /// When the brief was made.
    public let date: Date
    public let eventCount: Int
    public let reminderCount: Int
    /// Events by time, then reminders.
    public let entries: [Entry]
    public let alertsOnLand: Int
    public let alertsAtSea: Int
    /// The most important ones on land, the first one first.
    public let topAlerts: [Story]
    /// Land, sea, then cancelled ones.
    public let allAlerts: [Story]
    /// The stories chosen for the first screen.
    public let news: [Group]
    public let byTopic: [Group]
    /// Every story is in here.
    public let bySource: [Group]
    public let storyCount: Int
    /// What could not be read.
    public let problems: [String]
    /// Older or further warnings that are not in the brief.
    public let alertsLeftOut: Int

    public var topAlert: Story? { topAlerts.first }

    public init(_ brief: Brief, language: NewsLanguage) {
        let overview = BriefOverview(brief)
        let ages = RelativeDateTimeFormatter()
        let stories = brief.news.enumerated().map { index, line in
            let original = Story.Words(title: line.title, text: line.text)
            let isNeeded = language == .english && line.isNorwegian == true
            let translated = isNeeded ? line.english.flatMap { english in english.title.map { Story.Words(title: $0, text: english.text) } } : nil
            return Story(id: index, topic: line.topic, shown: translated ?? original, original: original,
                         translation: translated != nil ? .translated : isNeeded ? .missing : .notNeeded,
                         sources: [line.source] + (line.alsoIn ?? []),
                         age: line.date.flatMap { $0 < brief.date ? ages.localizedString(for: $0, relativeTo: brief.date) : nil }, link: line.link)
        }
        func group(_ part: BriefOverview.Part, _ lines: [Int]) -> Group {
            Group(section: part.section, stories: lines.map { stories[$0] }, total: part.all.count)
        }
        date = brief.date
        eventCount = brief.events.count
        reminderCount = brief.reminders.count
        entries = brief.events.map { Entry(kind: $0.isAllDay ? .allDay : .at($0.start), title: $0.title.showingHiddenCharacters) }
            + brief.reminders.reduce(into: [Entry]()) { found, reminder in
                let entry = Entry(kind: .reminder(isOverdue: reminder.isOverdue), title: reminder.title.showingHiddenCharacters)
                if let same = found.firstIndex(where: { $0.kind == entry.kind && $0.title == entry.title }) { found[same].count += 1 } else { found.append(entry) }
            }
        (alertsOnLand, alertsAtSea) = (overview.warningsOnLand, overview.warningsAtSea)
        topAlerts = overview.warnings.shown.map { stories[$0] }
        allAlerts = overview.warnings.all.map { stories[$0] }
        news = overview.news.map { group($0, $0.shown) }
        byTopic = overview.topics.map { group($0, $0.all) }
        bySource = overview.sources.map { group($0, $0.all) }
        storyCount = stories.count { !$0.isWarning }
        problems = brief.problems
        alertsLeftOut = brief.warningsLeftOut ?? 0
    }

    /// All stories of a section, for its own page.
    public func all(_ section: NewsSection) -> [Story] {
        switch section {
        case .warnings: allAlerts
        case .topic, .source: (byTopic + bySource).first { $0.section == section }?.stories ?? []
        case .severalSources: every.filter { Set($0.sources).count > 1 }
        case .latest: every
        }
    }

    /// Each story once.
    private var every: [Story] {
        var seen: Set<Int> = []
        return bySource.flatMap(\.stories).filter { seen.insert($0.id).inserted }
    }
}
