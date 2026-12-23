import EventKit
import Foundation

/// One news item, in the publisher's own words.
public struct NewsLine: Codable, Sendable, Equatable {
    public var title: String
    public var text: String?
    public var source: String
    public var link: URL?
}

public struct Brief: Codable, Sendable, Equatable {
    public struct Event: Codable, Sendable, Equatable {
        public var title: String
        public var start: Date
        public var isAllDay: Bool
        public init(title: String, start: Date, isAllDay: Bool) {
            (self.title, self.start, self.isAllDay) = (title, start, isAllDay)
        }
    }

    public struct Reminder: Codable, Sendable, Equatable {
        public var title: String
        public var due: Date
        public var isOverdue: Bool
        public init(title: String, due: Date, isOverdue: Bool) {
            (self.title, self.due, self.isOverdue) = (title, due, isOverdue)
        }
    }

    public var date: Date
    public var events: [Event] = []
    public var reminders: [Reminder] = []
    public var news: [NewsLine] = []
    /// What could not be read, for the user.
    public var problems: [String] = []
}

/// Today's events and reminders. Their contents are only listed: neither the model nor the network sees them.
public protocol BriefDay: Sendable {
    /// Nil when the user has not allowed access.
    func events(on day: Date) async -> [Brief.Event]?
    func reminders(on day: Date) async -> [Brief.Reminder]?
}

public struct BriefMaker: Sendable {
    public typealias Load = @Sendable (URL, WebLoader.Kind) async throws -> Data

    public static let itemsPerSource = 4
    static let maxPages = 10

    let sources: [BriefSource]
    let load: Load
    let day: any BriefDay
    let itemsPerSource: Int

    public init(sources: [BriefSource], load: @escaping Load = WebLoader().load, day: any BriefDay = SystemBriefDay(),
                itemsPerSource: Int = Self.itemsPerSource) {
        (self.sources, self.load, self.day, self.itemsPerSource) = (sources, load, day, itemsPerSource)
    }

    /// A part that fails is reported in the brief, and the rest is still made.
    public func make(now: Date = .now) async throws -> Brief {
        var brief = Brief(date: now)
        if let events = await day.events(on: now) { brief.events = events } else {
            brief.problems.append(String(localized: "No access to Calendar. You can allow it in System Settings > Privacy & Security."))
        }
        if let reminders = await day.reminders(on: now) { brief.reminders = reminders } else {
            brief.problems.append(String(localized: "No access to Reminders. You can allow it in System Settings > Privacy & Security."))
        }
        let feeds = await inParallel(sources) { try FeedParser.feed(in: try await load($0.url, .feed), limit: itemsPerSource).items }
        try Task.checkCancellation()
        var needPage: [(line: Int, link: URL, feed: URL)] = []
        for (source, items) in zip(sources, feeds) {
            guard let items else {
                brief.problems.append(String(localized: "Couldn't read \(source.name)."))
                continue
            }
            if items.isEmpty { brief.problems.append(String(localized: "\(source.name) has no news right now.")) }
            for item in items {
                let text = WebText.shown(item.text, title: item.title)
                // Some publishers cut their own feed text, and the page has the whole sentence.
                if text == nil || (text == item.text && item.text.hasSuffix("…")), let link = item.link, WebLoader.isSameSite(link, source.url) {
                    needPage.append((brief.news.count, link, source.url))
                }
                brief.news.append(NewsLine(title: item.title, text: text, source: source.name, link: item.link))
            }
        }
        let pages = needPage.prefix(Self.maxPages)
        let summaries = await inParallel(Array(pages)) { page in
            WebText.decoded(try await load(page.link, .page(of: page.feed))).flatMap(WebText.pageSummary)
        }
        try Task.checkCancellation()
        for (page, summary) in zip(pages, summaries) {
            let line = brief.news[page.line]
            guard let summary = summary ?? nil, let text = WebText.shown(summary, title: line.title),
                  line.text.map({ text.hasPrefix($0.dropLast()) }) ?? true else { continue }
            brief.news[page.line].text = text
        }
        return brief
    }

    /// Results in the order of the input, nil for each one that failed.
    private func inParallel<Input: Sendable, Output: Sendable>(
        _ inputs: [Input], _ work: @escaping @Sendable (Input) async throws -> Output
    ) async -> [Output?] {
        await withTaskGroup(of: (Int, Output?).self) { group in
            for (index, input) in inputs.enumerated() { group.addTask { (index, try? await work(input)) } }
            var results = [Output?](repeating: nil, count: inputs.count)
            for await (index, result) in group { results[index] = result }
            return results
        }
    }
}

public struct SystemBriefDay: BriefDay {
    public init() {}

    private func today(_ day: Date) -> (start: Date, end: Date) {
        let start = Calendar.current.startOfDay(for: day)
        return (start, Calendar.current.date(byAdding: .day, value: 1, to: start) ?? day)
    }

    /// Never asks: a brief must not wait behind a permission dialog. `requestAccess` asks.
    public func events(on day: Date) async -> [Brief.Event]? {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        let store = EKEventStore(), (start, end) = today(day)
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .filter { $0.status != .canceled }
            .map { Brief.Event(title: $0.title ?? "", start: $0.startDate, isAllDay: $0.isAllDay) }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
    }

    public func reminders(on day: Date) async -> [Brief.Reminder]? {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return nil }
        let store = EKEventStore(), (start, end) = today(day)
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                let reminders = (found ?? []).compactMap { reminder -> Brief.Reminder? in
                    guard let parts = reminder.dueDateComponents, let due = Calendar.current.date(from: parts), due < end
                    else { return nil }
                    // Without a time, it is due the whole day.
                    return .init(title: reminder.title ?? "", due: due, isOverdue: due < (parts.hour == nil ? start : day))
                }
                continuation.resume(returning: reminders.sorted { $0.due < $1.due })
            }
        }
    }

    public static func requestAccess() async {
        _ = try? await EKEventStore().requestFullAccessToEvents()
        _ = try? await EKEventStore().requestFullAccessToReminders()
    }
}
