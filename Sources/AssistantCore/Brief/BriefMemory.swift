import Foundation

/// The stories of the last days, so that a brief does not bring again what the user could already read.
public struct BriefMemory: Codable, Sendable, Equatable {
    /// Longer than a feed shows a story.
    static let maxAge: TimeInterval = 7 * 24 * 3600
    /// Many times what a week of briefs holds.
    static let maxStories = 5_000
    private static let maxText = 600

    public struct Story: Codable, Sendable, Equatable {
        var title: String
        var text: String
        /// The feed.
        var source: String
        /// See `ArticleLink`.
        var link: String?
        /// The start of the day of the brief that had it.
        var day: Date
        /// When a feed had it last. A story that was left out counts too, or it would come back later.
        var seen: Date
        /// A brief that was never on screen was not read, so its stories come again.
        var isRead: Bool

        init(title: String, text: String?, source: String, link: URL?, day: Date, seen: Date, isRead: Bool) {
            (self.title, self.text) = (title.limited(to: maxText), (text ?? "").limited(to: maxText))
            (self.source, self.link, self.day, self.seen, self.isRead) = (source, ArticleLink.key(link), day, seen, isRead)
        }

        /// One source writes one title for one story, or gives several stories the same one.
        fileprivate var key: String { link ?? "\(source)\n\(SameStory.comparable(title))" }
    }

    public private(set) var stories: [Story] = []
    public init() {}

    /// Finds what was in a brief of an earlier day.
    struct Search {
        private var byKey: [String: Story] = [:], byTitle: [String: [Story]] = [:], byWord: [String: [Int]] = [:]
        private var reports: [(story: Story, report: SameStory.Report)] = []

        init(_ memory: BriefMemory, before now: Date) {
            let today = Calendar.current.startOfDay(for: now)
            for story in memory.stories where story.isRead && story.day < today && now.timeIntervalSince(story.seen) < BriefMemory.maxAge {
                byKey[story.key] = story
                let report = SameStory.Report(title: story.title, text: story.text)
                if report.keys.count >= 3 { byTitle[SameStory.comparable(story.title), default: []].append(story) }
                for word in report.keys { byWord[word, default: []].append(reports.count) }
                reports.append((story, report))
            }
        }

        /// The same article, or certainly the same story in another source. One that is only alike is news about an old event.
        func earlier(_ item: FeedItem, from source: URL) -> Story? {
            guard !byKey.isEmpty else { return nil }
            let own = Story(title: item.title, text: nil, source: source.absoluteString, link: item.link, day: .distantPast, seen: .distantPast, isRead: false)
            if let same = byKey[own.key] { return same }
            // A source can use one title every day.
            if let same = byTitle[SameStory.comparable(item.title)]?.first(where: { $0.source != own.source }) { return same }
            let report = SameStory.Report(title: item.title, text: item.text)
            return Set(report.keys.flatMap { byWord[$0] ?? [] }).sorted().lazy.map { reports[$0] }
                .first { $0.story.source != own.source && $0.report.isSame(as: report) }?.story
        }
    }

    /// Adds a brief that is new, and what was left out of it because an earlier one had it.
    public mutating func add(_ brief: Brief, leftOut: [Story] = []) {
        let day = Calendar.current.startOfDay(for: brief.date)
        var known = Dictionary(stories.map { ($0.key, $0) }) { $1 }
        for story in leftOut { known[story.key] = story }
        for line in brief.news where line.topic != .officialWarnings {
            let reports = [Story(title: line.title, text: line.text, source: line.sourceID, link: line.link, day: day, seen: brief.date, isRead: false)]
                + (line.others ?? []).map { Story(title: $0.title, text: $0.text, source: $0.address?.absoluteString ?? $0.source, link: $0.link, day: day, seen: brief.date, isRead: false) }
            for var story in reports {
                // Made again on the same day, the brief is still read.
                if let old = known[story.key], old.day == day { story.isRead = old.isRead }
                known[story.key] = story
            }
        }
        stories = Array(known.values.filter { brief.date.timeIntervalSince($0.seen) < Self.maxAge }.sorted { ($1.seen, $0.key) < ($0.seen, $1.key) }.prefix(Self.maxStories))
    }

    /// The brief is on screen. False when that was known already.
    public mutating func markRead(_ brief: Brief) -> Bool {
        let day = Calendar.current.startOfDay(for: brief.date)
        let new = stories.indices.filter { stories[$0].day == day && !stories[$0].isRead }
        for index in new { stories[index].isRead = true }
        return !new.isEmpty
    }
}
