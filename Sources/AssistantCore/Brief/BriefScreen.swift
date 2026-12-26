import Foundation

/// Everything the brief's screen shows, ready to lay out. A view adds no rules of its own, so a new design only replaces the view.
public struct BriefScreen: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public enum Kind: Sendable, Hashable {
            /// An event.
            case allDay, at(Date)
            /// A reminder for today, with its time if it has one.
            case today(Date?)
            /// A reminder that was due on an earlier day.
            case overdue(Date)
        }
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
        public var section: NewsSection
        /// In the language the user chose, when there is a translation.
        public var shown: Words
        public var original: Words
        public var translation: Translation
        /// The full name of the story's own source.
        public var source: String
        /// The short names for one line: the story's own source first, then the others that report it.
        public var sources: [String]
        /// What the others wrote, so that no text is taken for theirs.
        public var others: [Report]
        /// Further reports about the same event, found by their words, so one of them can be about something else.
        public var more: [Story] = []
        /// How old the story was when the brief was made, so that it stays true while the window is open.
        public var age: String?
        public var link: URL?
        /// Only for a story from another Nordic country, when the user asked for Nordic news.
        public var country: NewsRegion?
        public var isWarning: Bool
    }

    /// Stories under one heading.
    public struct Group: Sendable, Equatable, Identifiable {
        public enum Heading: Hashable, Sendable { case onLand, atSea, cancelled, section(NewsSection) }
        public var id: Heading
        public var stories: [Story]
        /// The ones on the front page, without the lead. Empty for warnings, and when the lead is the only story.
        public var card: [Story] = []
    }

    /// When the brief was made.
    public let date: Date
    /// By time.
    public let events: [Entry]
    public let reminders: [Entry]
    public let overdue: [Entry]
    /// Reminders that have been overdue for longer than those listed.
    public let olderReminders: Int
    public let lead: Story?
    /// The most important one on land.
    public let alert: Story?
    public let alerts: [Group]
    public let alertCount: Int
    /// Every story once, by section.
    public let stories: [Group]
    public let storyCount: Int
    public let hasTranslations: Bool
    /// What could not be read, without the warnings.
    public let problems: [String]
    /// Warning sources that could not be read. Shown where the warnings are, because a missing one must not look like no warning.
    public let alertProblems: [String]
    /// Older or further warnings that are not in the brief.
    public let alertsLeftOut: Int
    /// Warnings that name other parts of the country than the chosen one.
    public let alertsElsewhere: Int
    /// Stories that a brief of an earlier day had.
    public let earlierLeftOut: Int
    /// Says that the chosen county had no warnings. Nil when there are some, or when a source could not be read.
    public let noAlerts: String?

    public init(_ brief: Brief, language: NewsLanguage, area: NewsArea = .everywhere, translatesNRK: Bool = false) {
        let overview = BriefOverview(brief, area: area)
        var all = brief.news.enumerated().map { index, line in
            let original = Story.Words(title: line.title, text: line.text)
            let isNeeded = language == .english && line.isToTranslate(withNRK: translatesNRK)
            let place = area == .everywhere || line.topic == .officialWarnings ? .norway : line.place
            let translated = isNeeded ? line.english.flatMap { english in english.title.map { Story.Words(title: $0, text: english.text ?? line.text) } } : nil
            return Story(id: index, section: line.section(in: area), shown: translated ?? original, original: original,
                         translation: translated != nil ? .translated : isNeeded ? .missing : .notNeeded,
                         source: BriefSource.plainLabel(line.source, at: line.address),
                         sources: [BriefSource.shortLabel(line.source, at: line.address)] + (line.others ?? []).map { BriefSource.shortLabel($0.source, at: $0.address) },
                         others: line.others ?? [],
                         age: line.date.flatMap { Self.age(from: $0, to: brief.date) }, link: line.link,
                         country: NewsRegion.neighbours.contains(place) ? place : nil, isWarning: line.topic == .officialWarnings)
        }
        for (index, line) in brief.news.enumerated() {
            guard let first = line.under, all.indices.contains(first), brief.news[first].under == nil else { continue }
            all[first].more.append(all[index])
            // The details of the first story list only one level. The same words in two feeds of one website are shown once.
            all[first].others += all[index].others.filter { $0.title != line.title || $0.text != line.text }
            all[first].sources += all[index].sources
        }
        func group(_ heading: Group.Heading, _ lines: [Int]) -> Group? {
            lines.isEmpty ? nil : Group(id: heading, stories: lines.map { all[$0] })
        }
        date = brief.date
        events = brief.events.map { Entry(kind: $0.isAllDay ? .allDay : .at($0.start), title: $0.title.showingHiddenCharacters) }
        reminders = Self.merged(brief.reminders) { .today($0.hasTime ? $0.due : nil) }
        overdue = Self.merged(brief.overdue) { .overdue(Calendar.current.startOfDay(for: $0.due)) }
        olderReminders = brief.olderReminders
        lead = overview.lead.map { all[$0] }
        alert = overview.alertsOnLand.first.map { all[$0] }
        alerts = [group(.onLand, overview.alertsOnLand), group(.atSea, overview.alertsAtSea), group(.cancelled, overview.alertsCancelled)].compactMap(\.self)
        alertCount = all.count(where: \.isWarning)
        stories = overview.cards.map { card in Group(id: .section(card.section), stories: card.stories.map { all[$0] }, card: card.shown.map { all[$0] }) }
        storyCount = stories.reduce(0) { $0 + $1.stories.count }
        hasTranslations = all.contains { $0.translation == .translated }
        let failures = BriefSource.warnings.map(\.failure)
        alertProblems = brief.problems.filter(failures.contains)
        problems = brief.dayProblems + brief.problems.filter { !failures.contains($0) }
        alertsLeftOut = brief.warningsLeftOut ?? 0
        alertsElsewhere = brief.warningsElsewhere ?? 0
        earlierLeftOut = brief.earlierLeftOut ?? 0
        noAlerts = brief.county.flatMap { county in
            brief.noWarningsFrom.map { String(localized: "No warnings for \(county.name) from \($0.formatted(.list(type: .and))) when this brief was made.") }
        }
    }

    /// What the page holds, in one line. Parts without anything are left out.
    public var glance: String {
        let todo = (reminders + overdue).reduce(0) { $0 + $1.count }
        let warnings = alerts.filter { $0.id != .cancelled }.reduce(0) { $0 + $1.stories.count }
        return [
            (events.count, String(localized: "1 event"), String(localized: "\(events.count) events")),
            (todo, String(localized: "1 reminder"), String(localized: "\(todo) reminders")),
            (warnings, String(localized: "1 warning"), String(localized: "\(warnings) warnings")),
            (storyCount, String(localized: "1 story"), String(localized: "\(storyCount) stories")),
            (earlierLeftOut, String(localized: "1 earlier story left out"), String(localized: "\(earlierLeftOut) earlier stories left out")),
        ].filter { $0.0 > 0 }.map { $0.0 == 1 ? $0.1 : $0.2 }.joined(separator: " · ")
    }

    /// Equal reminders once, with their number.
    private static func merged(_ reminders: [Brief.Reminder], _ kind: (Brief.Reminder) -> Entry.Kind) -> [Entry] {
        var entries: [Entry] = [], places: [[AnyHashable]: Int] = [:]
        for reminder in reminders {
            let entry = Entry(kind: kind(reminder), title: reminder.title.showingHiddenCharacters)
            if let same = places[[entry.kind, entry.title]] { entries[same].count += 1 } else {
                places[[entry.kind, entry.title]] = entries.count
                entries.append(entry)
            }
        }
        return entries
    }

    /// The first event that is still to come on the brief's own day.
    public func nextEvent(after now: Date) -> (title: String, start: Date)? {
        guard Calendar.current.isDate(date, inSameDayAs: now) else { return nil }
        for entry in events { if case .at(let start) = entry.kind, start > now { return (entry.title, start) } }
        return nil
    }

    static func age(from published: Date, to now: Date) -> String? {
        let minutes = Int(now.timeIntervalSince(published) / 60)
        return switch minutes {
        case ..<0: nil
        case ..<60: String(localized: "\(max(minutes, 1)) min ago")
        case ..<(48 * 60): String(localized: "\(minutes / 60) h ago")
        default: String(localized: "\(minutes / 60 / 24) days ago")
        }
    }
}
