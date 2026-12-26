import Foundation

/// Chooses what the front page shows: one lead story, and a card for each section with its first stories.
/// Works with positions in `Brief.news`, so that a translation can be filled in later.
public struct BriefOverview: Sendable, Equatable {
    static let cardSize = 3

    struct Card: Sendable, Equatable {
        let section: NewsSection
        /// All stories of the section: first what most sources report, then the newest.
        let stories: [Int]
        /// The ones on the card, without the lead. Empty when the lead is the only story.
        var shown: [Int] = []
    }

    private(set) var alertsOnLand: [Int] = []
    private(set) var alertsAtSea: [Int] = []
    private(set) var alertsCancelled: [Int] = []
    private(set) var lead: Int?
    private(set) var cards: [Card] = []

    /// What the user sees first: the warning, the lead and the first story of each card.
    public var first: [Int] { Array(alertsOnLand.prefix(1)) + (lead.map { [$0] } ?? []) + cards.compactMap(\.shown.first) }
    /// All of the front page, the most visible first.
    public var shown: [Int] { first + cards.flatMap { $0.shown.dropFirst() } }

    public init(_ brief: Brief, area: NewsArea = .everywhere) {
        let lines = brief.news
        for index in lines.indices where lines[index].topic == .officialWarnings {
            if OfficialWarning.isCancelled(lines[index].title) { alertsCancelled.append(index) }
            else if OfficialWarning.isAtSea(lines[index].title) { alertsAtSea.append(index) }
            else { alertsOnLand.append(index) }
        }

        func hasText(_ index: Int) -> Bool { lines[index].text?.isEmpty == false }
        // Reports of one event that were put together take one place, and count for the first of them.
        let under = Dictionary(grouping: lines.indices.filter { lines[$0].under != nil }) { lines[$0].under ?? $0 }
        let all = lines.indices.filter { lines[$0].topic != .officialWarnings && lines[$0].under == nil }
        let sources = Dictionary(uniqueKeysWithValues: all.map { index in
            // A source can have several reports of one event, and is still one source.
            (index, Set(([index] + under[index, default: []]).flatMap { [lines[$0].sourceID] + (lines[$0].others ?? []).map { $0.address?.absoluteString ?? $0.source } }).count)
        })
        let ordered = all.sorted {
            (sources[$1, default: 1], lines[$1].date ?? .distantPast, $0) < (sources[$0, default: 1], lines[$0].date ?? .distantPast, $1)
        }
        let words = Dictionary(uniqueKeysWithValues: all.map { ($0, SameStory.words(lines[$0].title)) })
        var used: [Int] = []
        func shared(_ one: Int, _ other: Int) -> Int { words[one, default: []].intersection(words[other, default: []]).count }
        /// Two shared words are enough here, because every story is still on the page of its section. Two titles without
        /// a shared word can be about one event too, which shows when a third one is like both.
        func isNew(_ index: Int) -> Bool {
            guard used.allSatisfy({ $0 != index && shared($0, index) < 2 }) else { return false }
            let alike = all.filter { shared($0, index) >= 2 }
            return used.allSatisfy { one in !alike.contains { shared($0, one) >= 2 && max(shared($0, one), shared($0, index)) >= 3 } }
        }

        let sections = Dictionary(grouping: ordered) { lines[$0].section(in: area) }
        // Something from abroad leads only when the user did not put Norway first.
        let atHome = ordered.filter { ![.nordic, .world].contains(lines[$0].section(in: area)) || area == .everywhere }
        lead = atHome.first(where: hasText) ?? atHome.first
        used = lead.map { [$0] } ?? []
        cards = NewsSection.allCases.compactMap { section in
            guard let stories = sections[section] else { return nil }
            var card = Card(section: section, stories: stories)
            // The first one of a card has room for its text.
            func take(_ candidates: [Int], upTo count: Int) {
                for index in candidates where card.shown.count < count && isNew(index) {
                    card.shown.append(index)
                    used.append(index)
                }
            }
            take(stories.filter(hasText), upTo: 1)
            take(stories, upTo: Self.cardSize)
            // A place that would be empty is better filled with a story that is like another one.
            for index in stories where card.shown.count < Self.cardSize && index != lead && !card.shown.contains(index) { card.shown.append(index) }
            return card
        }
    }
}
