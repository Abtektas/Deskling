import EventKit
import Foundation

/// What another source wrote about the same story.
public struct Report: Codable, Sendable, Equatable {
    public var title: String
    public var text: String?
    public var source: String
    public var address: URL?
    public var link: URL?

    public var name: String { BriefSource.plainLabel(source, at: address) }
}

/// One news item, in the publisher's own words.
public struct NewsLine: Codable, Sendable, Equatable {
    public var title: String
    public var text: String?
    public var source: String
    /// The feed. Names can be the same, addresses cannot. Nil in a brief saved by an earlier version.
    public var address: URL?
    public var link: URL?
    /// Nil when no topic fits. Optional also so that a brief saved by an earlier version can still be read.
    public var topic: NewsTopic?
    /// Other sources with the same story, each with its own text and link. Not read from briefs of earlier versions,
    /// which kept only the names, under `alsoIn`.
    public var others: [Report]?
    public var date: Date?
    /// True when a translation into English makes sense.
    public var isNorwegian: Bool?
    public var english: TranslatedText?
    /// Nil in a brief saved by an earlier version, and for official warnings.
    public var region: NewsRegion?
    /// What it is about, see `NewsSection`. Nil when nothing tells, and in a brief saved by an earlier version.
    public var subject: NewsSection?
    /// The place in `Brief.news` of the first story about the same event, see `NewsGroups`. Nil when this one stands alone or is the first.
    public var under: Int?

    /// Without the publisher's section for a brief of an earlier version, which did not keep it.
    var place: NewsRegion { region ?? .of(title: title, text: text, link: link, source: address) }

    /// Where the story stands in the brief.
    func section(in area: NewsArea) -> NewsSection {
        switch place {
        case .world where area == .nordic: .world
        case .norway: subject ?? .more
        case .world: subject ?? .world
        default: area == .nordic ? .nordic : subject ?? .more
        }
    }

    var sourceID: String { address?.absoluteString ?? source }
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
        /// False when it is due some time that day.
        public var hasTime: Bool
        public init(title: String, due: Date, hasTime: Bool) {
            (self.title, self.due, self.hasTime) = (title, due, hasTime)
        }

        /// How long ago a reminder can have been due and still be listed. Older ones are mostly forgotten, not planned for today.
        static let overdueDays = 7

        /// Splits what is not done yet by the day it was due, not by the hour: what was due this morning is still for today.
        static func sorted(_ open: [Reminder], on day: Date, calendar: Calendar = .current) -> (today: [Reminder], overdue: [Reminder], older: Int) {
            var today: [Reminder] = [], overdue: [Reminder] = [], older = 0
            for reminder in open {
                let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: reminder.due), to: calendar.startOfDay(for: day)).day ?? 0
                switch days {
                case ..<0: break
                case 0: today.append(reminder)
                case ...overdueDays: overdue.append(reminder)
                default: older += 1
                }
            }
            return (today.sorted { $0.due < $1.due }, overdue.sorted { $0.due > $1.due }, older)
        }
    }

    public var date: Date
    /// The user's own day is only in memory. macOS guards it with a permission, and a saved copy would go around that.
    public private(set) var events: [Event] = []
    /// Due today, earliest first.
    public private(set) var reminders: [Reminder] = []
    /// Due in the last days and not done, latest first.
    public private(set) var overdue: [Reminder] = []
    /// How many have been overdue for longer. They are only counted.
    public private(set) var olderReminders = 0
    /// What could not be read or shown of the day.
    public private(set) var dayProblems: [String] = []
    public var news: [NewsLine] = []
    /// What could not be read, for the user.
    public var problems: [String] = []
    /// How many official warnings were read but are not in the brief.
    public var warningsLeftOut: Int?
    /// The county whose official warnings were asked for. Nil for the whole country.
    public var county: County?
    /// How many warnings from Varsom were left out because they name other parts of the country.
    public var warningsElsewhere: Int?
    /// The warning sources, when all of them were read and none had a warning for the county.
    public var noWarningsFrom: [String]?
    /// How many stories were left out because a brief of an earlier day had them.
    public var earlierLeftOut: Int?

    /// A shared calendar or list can hold any number, with titles of any length.
    static let maxEvents = 200, maxReminders = 200, maxTitle = 300

    /// Without the day. Older files that hold it can still be read.
    private enum CodingKeys: CodingKey { case date, news, problems, warningsLeftOut, county, warningsElsewhere, noWarningsFrom, earlierLeftOut }

    /// Reads the day of the brief again, also after a restart.
    public mutating func readDay(from day: any BriefDay = SystemBriefDay()) async {
        let events = await day.events(on: date), reminders = await day.reminders(on: date)
        dayProblems = []
        if events == nil { dayProblems.append(String(localized: "No access to Calendar. You can allow it in System Settings > Privacy & Security.")) }
        if reminders == nil { dayProblems.append(String(localized: "No access to Reminders. You can allow it in System Settings > Privacy & Security.")) }
        // All-day ones and then the earliest come first.
        self.events = (events ?? []).prefix(Self.maxEvents).map { .init(title: Self.shortened($0.title), start: $0.start, isAllDay: $0.isAllDay) }
        let eventsLeftOut = (events ?? []).count - self.events.count
        if eventsLeftOut > 0 { dayProblems.append(String(localized: "Later events not shown: \(eventsLeftOut). The Calendar app has all of them.")) }
        let sorted = Reminder.sorted(reminders ?? [], on: date)
        // The ones of today come first.
        self.reminders = sorted.today.prefix(Self.maxReminders).map(Self.shortened)
        overdue = sorted.overdue.prefix(Self.maxReminders - self.reminders.count).map(Self.shortened)
        olderReminders = sorted.older
        let leftOut = sorted.today.count + sorted.overdue.count - self.reminders.count - overdue.count
        if leftOut > 0 { dayProblems.append(String(localized: "Further reminders not shown: \(leftOut). The Reminders app has all of them.")) }
    }

    private static func shortened(_ reminder: Reminder) -> Reminder {
        .init(title: shortened(reminder.title), due: reminder.due, hasTime: reminder.hasTime)
    }

    private static func shortened(_ title: String) -> String {
        title.unicodeScalars.count > maxTitle ? title.limited(to: maxTitle - 1) + "…" : title
    }

    /// For a brief whose news changed while the day was read.
    public mutating func takeDay(from other: Brief) {
        (events, reminders, overdue, olderReminders, dayProblems) = (other.events, other.reminders, other.overdue, other.olderReminders, other.dayProblems)
    }
}

/// Today's events and reminders. Their contents are only listed: neither the model nor the network sees them.
public protocol BriefDay: Sendable {
    /// Nil when the user has not allowed access.
    func events(on day: Date) async -> [Brief.Event]?
    /// All that are not done and were due that day or before.
    func reminders(on day: Date) async -> [Brief.Reminder]?
}

public struct BriefMaker: Sendable {
    public typealias Load = @Sendable (URL, WebLoader.Kind) async throws -> Data

    public static let itemsPerSource = 50
    /// For items without a date, whose age is unknown.
    static let undatedPerSource = 4
    static let maxPages = 10
    static let newsAge: TimeInterval = 24 * 3600
    /// How far a clock or a time zone may be off. A later date is wrong, and would keep a story on top for days.
    static let dateError: TimeInterval = 3600
    /// More than the feeds hold, so that the most severe warnings can be chosen from all of them.
    static let warningsRead = 1_000

    let sources: [BriefSource]
    let load: Load
    let day: any BriefDay
    let itemsPerSource: Int
    let language: NewsLanguage
    let county: County?
    /// More than `WebLoader` allows, because looking up a name has no limit of its own.
    var loadLimit = Duration.seconds(25)

    public init(sources: [BriefSource], load: @escaping Load = WebLoader().load, day: any BriefDay = SystemBriefDay(),
                itemsPerSource: Int = Self.itemsPerSource, language: NewsLanguage = .original, county: County? = nil) {
        (self.sources, self.load, self.day, self.itemsPerSource, self.language, self.county) = (sources, load, day, itemsPerSource, language, county)
    }

    /// A part that fails is reported in the brief, and the rest is still made. With `mustConnect` it throws
    /// `noConnection` instead when no source at all could be reached.
    public func make(now: Date = .now, mustConnect: Bool = false) async throws -> Brief {
        try await make(now: now, mustConnect: mustConnect, without: BriefMemory()).brief
    }

    /// Leaves out what a brief of an earlier day had. `leftOut` is for `BriefMemory.add`.
    public func make(now: Date = .now, mustConnect: Bool = false, without memory: BriefMemory) async throws -> (brief: Brief, leftOut: [BriefMemory.Story]) {
        var brief = Brief(date: now)
        await brief.readDay(from: day)
        let results = await inParallel(sources) { source -> Result<[FeedItem], any Error> in
            do {
                let limit = BriefSource.warnings.contains(source) ? Self.warningsRead : itemsPerSource
                let addresses = source == .metWarnings ? BriefSource.metAddresses(inEnglish: isEnglish(source), county: county) : [source.url]
                var items: [FeedItem] = []
                // All of them have to be read, because a missing list must not look like one without warnings.
                for address in addresses {
                    let more = try await FeedParser.loaded(address, limit: limit, within: loadLimit, load).items
                    items += address == addresses.first ? more : more.filter { !items.contains($0) }
                }
                return .success(items)
            } catch { return .failure(error) }
        }
        try Task.checkCancellation()
        // The sign-in page of a public Wi-Fi can give every website a local address.
        let isOffline = !results.isEmpty && results.allSatisfy {
            if case .failure(let error)? = $0 { [.noConnection, .notPublic].contains(error as? FeedError) } else { false }
        }
        if mustConnect && isOffline { throw FeedError.noConnection }
        let feeds = results.map { try? $0?.get() }
        var needPage: [(line: Int, link: URL, feed: URL)] = []
        var leftOut = 0, elsewhere = 0
        var stories: [String: [Int]] = [:], reports: [Int: SameStory.Report] = [:], byWord: [String: [Int]] = [:]
        var articles: [String: Int] = [:], earlier: [BriefMemory.Story] = []
        let search = BriefMemory.Search(memory, before: now)
        for (source, items) in zip(sources, feeds) {
            guard var items else {
                brief.problems.append(source.failure)
                continue
            }
            let isWarning = BriefSource.warnings.contains(source)
            // Varsom has one list for the whole country, so only its words tell where a warning is for.
            if let county, isWarning, source != .metWarnings {
                let before = items.count
                items = items.filter { county.isMeant(in: "\($0.title)\n\($0.text)") }
                elsewhere += before - items.count
            }
            if items.isEmpty && !isWarning { brief.problems.append(String(localized: "\(source.label) has no news right now.")) }
            let recent = isWarning ? items.filter { source == .metWarnings || $0.date.map { now.timeIntervalSince($0) < OfficialWarning.maxAge } ?? true }
                : recent(items, at: now)
            if isWarning { leftOut += items.count - recent.count }
            for item in recent {
                // After the limits for a source, so that no older stories come up instead.
                if !isWarning, var story = search.earlier(item, from: source.url) {
                    story.seen = now
                    earlier.append(story)
                    // Under its own address too, which can differ.
                    earlier.append(.init(title: item.title, text: item.text, source: source.url.absoluteString, link: item.link, day: story.day, seen: now, isRead: true))
                    continue
                }
                let article = isWarning ? nil : ArticleLink.key(item.link)
                let title = SameStory.comparable(item.title), report = SameStory.Report(title: item.title, text: item.text)
                func isFromOthers(_ line: Int) -> Bool {
                    brief.news[line].address != source.url && brief.news[line].others?.contains { $0.address == source.url } != true
                }
                /// The same article, also twice in one source. Or a title of three words or more that is the same, or else the first story with nearly the same words.
                func sameStory() -> Int? {
                    if let article, let same = articles[article] { return same }
                    if report.keys.count >= 3, let same = stories[title]?.first(where: isFromOthers) { return same }
                    return Set(report.keys.flatMap { byWord[$0] ?? [] }).sorted().first { isFromOthers($0) && reports[$0]?.isSame(as: report) == true }
                }
                // Warnings for two places can have nearly the same title, so they are never merged.
                // Two articles of one source are two stories.
                // Short titles such as "Live" are used for anything.
                if !isWarning, let same = sameStory() {
                    brief.news[same].others = (brief.news[same].others ?? []) + [Report(
                        title: item.title, text: WebText.shown(item.text, title: item.title), source: source.name, address: source.url, link: item.link)]
                    if let article { articles[article] = same }
                    continue
                }
                let text = WebText.shown(item.text, title: item.title)
                // Some publishers cut their own feed text, and the page has the whole sentence.
                if text == nil || (text == item.text && item.text.hasSuffix("…")), let link = item.link, WebLoader.isSameSite(link, source.url) {
                    needPage.append((brief.news.count, link, source.url))
                }
                if !isWarning {
                    if let article { articles[article] = brief.news.count }
                    stories[title, default: []].append(brief.news.count)
                    reports[brief.news.count] = report
                    for word in report.keys { byWord[word, default: []].append(brief.news.count) }
                }
                var line = NewsLine(title: item.title, text: text, source: source.name, address: source.url, link: item.link)
                if isWarning { (line.title, line.text) = OfficialWarning.withoutTimes(item.title, text: text.map { OfficialWarning.localTimes(in: $0, now: now) }, now: now) }
                line.topic = isWarning ? .officialWarnings : NewsTopic.of(title: item.title)
                line.date = item.date
                line.isNorwegian = BriefSource.inNorwegian.contains(source) && !isEnglish(source)
                if !isWarning {
                    line.region = .of(title: item.title, text: item.text, categories: item.categories, link: item.link, source: source.url)
                    line.subject = .of(title: item.title, text: item.text, categories: item.categories, link: item.link, source: source.url, topic: line.topic)
                }
                brief.news.append(line)
            }
        }
        // Few pages are read, so the items that are shown open come first.
        needPage = needPage.filter { brief.news[$0.line].topic != nil } + needPage.filter { brief.news[$0.line].topic == nil }
        let pages = needPage.prefix(Self.maxPages)
        let summaries = await inParallel(Array(pages)) { page in
            WebText.decoded(try await withTimeLimit(.seconds(10), error: .noConnection) { try await load(page.link, .page(of: page.feed)) }).flatMap(WebText.pageSummary)
        }
        try Task.checkCancellation()
        for (page, summary) in zip(pages, summaries) {
            let line = brief.news[page.line]
            guard let summary = summary ?? nil, let text = WebText.shown(summary, title: line.title),
                  line.text.map({ text.hasPrefix($0.dropLast()) }) ?? true else { continue }
            brief.news[page.line].text = text
        }
        let warnings = OfficialWarning.sorted(brief.news.filter { $0.topic == .officialWarnings })
        leftOut += max(0, warnings.count - OfficialWarning.maxShown)
        if leftOut > 0 { brief.warningsLeftOut = leftOut }
        if let county {
            brief.county = county
            if elsewhere > 0 { brief.warningsElsewhere = elsewhere }
            let read = zip(sources, feeds).filter { BriefSource.warnings.contains($0.0) }
            if warnings.isEmpty, !read.isEmpty, read.allSatisfy({ $0.1 != nil }) {
                brief.noWarningsFrom = read.map { BriefSource.plainLabel($0.0.name, at: $0.0.url) }
            }
        }
        brief.news = warnings.prefix(OfficialWarning.maxShown)
            + brief.news.filter { $0.topic != .officialWarnings }
        brief.putReportsTogether()
        // Each one was added under two addresses.
        if !earlier.isEmpty { brief.earlierLeftOut = earlier.count / 2 }
        return (brief, earlier)
    }

    /// MET Norway writes its warnings in English too, which is better than a translation.
    private func isEnglish(_ source: BriefSource) -> Bool { language == .english && source == .metWarnings }

    private func recent(_ items: [FeedItem], at now: Date) -> [FeedItem] {
        var undated = 0
        return items.compactMap { item in
            var item = item
            if let date = item.date {
                if date.timeIntervalSince(now) <= Self.dateError { return now.timeIntervalSince(date) < Self.newsAge ? item : nil }
                item.date = nil
            }
            undated += 1
            return undated <= Self.undatedPerSource ? item : nil
        }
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
        let store = EKEventStore(), (_, end) = today(day)
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                let reminders = (found ?? []).compactMap { reminder -> Brief.Reminder? in
                    guard let parts = reminder.dueDateComponents, let due = Calendar.current.date(from: parts), due < end
                    else { return nil }
                    return .init(title: reminder.title ?? "", due: due, hasTime: parts.hour != nil)
                }
                continuation.resume(returning: reminders)
            }
        }
    }

    public static func requestAccess() async {
        _ = try? await EKEventStore().requestFullAccessToEvents()
        _ = try? await EKEventStore().requestFullAccessToReminders()
    }
}
