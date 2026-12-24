import Foundation

/// Chooses what the first screen shows: one lead story, four more from different topics, and three short ones.
/// Works with positions in `Brief.news`, so that a translation can be filled in later.
public struct BriefOverview: Sendable, Equatable {
    static let gridSize = 4
    static let shortSize = 3

    private(set) var alertsOnLand: [Int] = []
    private(set) var alertsAtSea: [Int] = []
    private(set) var alertsCancelled: [Int] = []
    private(set) var lead: Int?
    private(set) var grid: [Int] = []
    private(set) var inShort: [Int] = []

    /// In the order in which the user sees them.
    public var shown: [Int] { Array(alertsOnLand.prefix(1)) + (lead.map { [$0] } ?? []) + grid + inShort }

    public init(_ brief: Brief) {
        let lines = brief.news
        for index in lines.indices where lines[index].topic == .officialWarnings {
            if OfficialWarning.isCancelled(lines[index].title) { alertsCancelled.append(index) }
            else if OfficialWarning.isAtSea(lines[index].title) { alertsAtSea.append(index) }
            else { alertsOnLand.append(index) }
        }

        func hasText(_ index: Int) -> Bool { lines[index].text?.isEmpty == false }
        func sources(_ index: Int) -> Int { Set([lines[index].source] + (lines[index].alsoIn ?? [])).count }
        let newest = lines.indices.filter { lines[$0].topic != .officialWarnings }
            .sorted { (lines[$1].date ?? .distantPast, $0) < (lines[$0].date ?? .distantPast, $1) }
        let words = Dictionary(uniqueKeysWithValues: newest.map { ($0, SameStory.words(lines[$0].title)) })
        var used: [Int] = []
        /// Two shared words are enough here, because every story is still on the page with all of them.
        func isNew(_ index: Int) -> Bool {
            used.allSatisfy { $0 != index && words[$0, default: []].intersection(words[index, default: []]).count < 2 }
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
    }
}
