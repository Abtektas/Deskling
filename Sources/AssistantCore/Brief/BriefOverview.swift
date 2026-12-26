import Foundation

/// Chooses what the first screen shows: one lead story, four more from different topics, and three short ones.
/// Works with positions in `Brief.news`, so that a translation can be filled in later.
public struct BriefOverview: Sendable, Equatable {
    static let gridSize = 4
    static let shortSize = 3
    static let nordicSize = 4

    private(set) var alertsOnLand: [Int] = []
    private(set) var alertsAtSea: [Int] = []
    private(set) var alertsCancelled: [Int] = []
    private(set) var lead: Int?
    private(set) var grid: [Int] = []
    private(set) var inShort: [Int] = []
    /// One story from each of the other Nordic countries where possible. Only with `NewsArea.nordic`, when the rest is from Norway.
    private(set) var nordic: [Int] = []

    /// In the order in which the user sees them.
    public var shown: [Int] { Array(alertsOnLand.prefix(1)) + (lead.map { [$0] } ?? []) + grid + nordic + inShort }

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
        func sources(_ index: Int) -> Int {
            // A source can have several reports of one event, and is still one source.
            Set(([index] + under[index, default: []]).flatMap { [lines[$0].sourceID] + (lines[$0].others ?? []).map { $0.address?.absoluteString ?? $0.source } }).count
        }
        let places = area == .everywhere ? [:] : Dictionary(uniqueKeysWithValues: lines.indices.map { ($0, lines[$0].place) })
        let all = lines.indices.filter { lines[$0].topic != .officialWarnings && lines[$0].under == nil }
            .sorted { (lines[$1].date ?? .distantPast, $0) < (lines[$0].date ?? .distantPast, $1) }
        let newest = area == .everywhere ? all : all.filter { places[$0] == .norway }
        let words = Dictionary(uniqueKeysWithValues: all.map { ($0, SameStory.words(lines[$0].title)) })
        var used: [Int] = []
        func shared(_ one: Int, _ other: Int) -> Int { words[one, default: []].intersection(words[other, default: []]).count }
        /// Two shared words are enough here, because every story is still on the page with all of them. Two titles without
        /// a shared word can be about one event too, which shows when a third one is like both.
        func isNew(_ index: Int) -> Bool {
            guard used.allSatisfy({ $0 != index && shared($0, index) < 2 }) else { return false }
            let alike = all.filter { shared($0, index) >= 2 }
            return used.allSatisfy { one in !alike.contains { shared($0, one) >= 2 && max(shared($0, one), shared($0, index)) >= 3 } }
        }
        func take(_ candidates: [Int]) -> Int? {
            guard let index = candidates.first(where: isNew) else { return nil }
            used.append(index)
            return index
        }

        // The topics are declared with the most useful one first.
        let topics = NewsTopic.allCases.filter { $0 != .officialWarnings }.map { topic in newest.filter { lines[$0].topic == topic } }
        let widelyReported = newest.filter { lines[$0].topic == nil && sources($0) > 1 }.sorted { sources($0) > sources($1) }
        lead = take(topics.compactMap { $0.first(where: hasText) } + widelyReported.filter(hasText) + newest.filter(hasText) + newest)

        // First one of each topic, then a second one, and so on. General news that several sources report counts as a topic.
        let leadTopic = lead.flatMap { lines[$0].topic }
        let columns = ([widelyReported] + topics.filter { $0.first.map { lines[$0].topic != leadTopic } ?? false }
            + topics.filter { $0.first.map { lines[$0].topic == leadTopic } ?? false })
            // Stories with text fill their place in the grid.
            .map { $0.filter(hasText) + $0.filter { !hasText($0) } }
        while grid.count < Self.gridSize {
            let before = grid.count
            for column in columns where grid.count < Self.gridSize { if let index = take(column) { grid.append(index) } }
            if grid.count == before { break }
        }
        while grid.count < Self.gridSize, let index = take(newest) { grid.append(index) }

        // From different sources where possible.
        let general = newest.filter { lines[$0].topic == nil }
        while inShort.count < Self.shortSize {
            let from = Set(inShort.map { lines[$0].sourceID })
            guard let index = take(general.filter { !from.contains(lines[$0].sourceID) } + general + newest) else { break }
            inShort.append(index)
        }

        guard area == .nordic else { return }
        // Last, so that an event that is on the page already is not taken again.
        let countries = NewsRegion.neighbours.map { region in
            let here = all.filter { places[$0] == region }
            // The country's own source writes for readers abroad, and in English.
            let own = here.filter { lines[$0].address.map { BriefSource.aboutOneCountry[$0] != nil } ?? false }
            return (own + here.filter { !own.contains($0) }).filter(hasText) + here.filter { !hasText($0) }
        }
        while nordic.count < Self.nordicSize {
            let before = nordic.count
            for column in countries where nordic.count < Self.nordicSize { if let index = take(column) { nordic.append(index) } }
            if nordic.count == before { break }
        }
    }
}
