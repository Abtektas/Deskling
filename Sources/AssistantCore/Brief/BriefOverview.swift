import Foundation

/// A part of the news, on the first screen or on a page of its own.
public enum NewsSection: Hashable, Sendable {
    case warnings, severalSources, topic(NewsTopic), latest, source(String)
}

/// What the first screen shows: little, and always the same way, so that it can be read in half a minute.
/// Works with positions in `Brief.news`, so that a translation can be filled in later.
public struct BriefOverview: Sendable, Equatable {
    public struct Part: Sendable, Equatable {
        public var section: NewsSection
        public var shown: [Int]
        /// All lines of the section, the shown ones first.
        public var all: [Int]
    }

    static let warningsShown = 3
    static let topicsShown = 3
    static let linesShown = 2

    public private(set) var warnings = Part(section: .warnings, shown: [], all: [])
    public private(set) var warningsOnLand = 0
    public private(set) var warningsAtSea = 0
    public private(set) var news: [Part] = []
    /// Every news line is in one of these, whatever the first screen shows.
    public private(set) var sources: [Part] = []
    public private(set) var topics: [Part] = []

    /// In the order in which the user sees them.
    public var shown: [Int] { warnings.shown + news.flatMap(\.shown) }

    public init(_ brief: Brief) {
        let lines = brief.news
        let warningLines = lines.indices.filter { lines[$0].topic == .officialWarnings }
        let inForce = warningLines.filter { !OfficialWarning.isCancelled(lines[$0].title) }
        let onLand = inForce.filter { !OfficialWarning.isAtSea(lines[$0].title) }, atSea = inForce.filter { OfficialWarning.isAtSea(lines[$0].title) }
        (warningsOnLand, warningsAtSea) = (onLand.count, atSea.count)
        warnings.all = onLand + atSea + warningLines.filter { OfficialWarning.isCancelled(lines[$0].title) }
        warnings.shown = Array(onLand.prefix(Self.warningsShown))

        func rank(_ indices: [Int]) -> [Int] {
            func sources(_ index: Int) -> Int { Set([lines[index].source] + (lines[index].alsoIn ?? [])).count }
            return indices.sorted {
                (sources($1), lines[$1].date ?? .distantPast, $0) < (sources($0), lines[$0].date ?? .distantPast, $1)
            }
        }
        /// Several items about one event would fill the first screen. Two shared words in the titles are enough here, because
        /// the others are still on the section's page.
        func different(_ all: [Int], limit: Int) -> [Int] {
            all.reduce(into: []) { shown, index in
                let words = SameStory.words(lines[index].title)
                if shown.count < limit, shown.allSatisfy({ SameStory.words(lines[$0].title).intersection(words).count < 2 }) { shown.append(index) }
            }
        }
        let others = rank(lines.indices.filter { lines[$0].topic != .officialWarnings })
        topics = NewsTopic.allCases.filter { $0 != .officialWarnings }.compactMap { topic in
            let found = others.filter { lines[$0].topic == topic }
            // Two shared words within a topic are mostly the same event. What more sources write about comes first.
            let words = found.map { SameStory.words(lines[$0].title) }
            let sources = found.indices.map { item in
                Set(found.indices.filter { $0 == item || words[$0].intersection(words[item]).count > 1 }.map { lines[found[$0]].source }).count
            }
            let all = found.indices.sorted { (sources[$1], $0) < (sources[$0], $1) }.map { found[$0] }
            return all.isEmpty ? nil : Part(section: .topic(topic), shown: different(all, limit: Self.linesShown), all: all)
        }
        var names: [String] = []
        for index in lines.indices where lines[index].topic != .officialWarnings && !names.contains(lines[index].source) { names.append(lines[index].source) }
        sources = names.map { name in
            Part(section: .source(name), shown: [], all: others.filter { lines[$0].source == name || lines[$0].alsoIn?.contains(name) == true })
        }

        // The topics with the most items, in their fixed order.
        let chosen = topics.enumerated().sorted { ($1.element.all.count, $0.offset) < ($0.element.all.count, $1.offset) }
            .prefix(Self.topicsShown).map(\.offset).sorted().map { topics[$0] }
        var used = Set(chosen.flatMap(\.all))
        func general(_ section: NewsSection, _ all: [Int], limit: Int) -> Part? {
            var from: Set<String> = []
            let shown = different(all.filter { !used.contains($0) && from.insert(lines[$0].source).inserted }, limit: limit)
            used.formUnion(shown)
            return shown.isEmpty ? nil : Part(section: section, shown: shown, all: all)
        }
        let several = general(.severalSources, others.filter { Set([lines[$0].source] + (lines[$0].alsoIn ?? [])).count > 1 }, limit: 3)
        let newest = others.sorted { (lines[$1].date ?? .distantPast, $0) < (lines[$0].date ?? .distantPast, $1) }
        let latest = general(.latest, newest, limit: 3)
        news = [several].compactMap(\.self) + chosen + [latest].compactMap(\.self)
    }

    public func part(_ section: NewsSection) -> Part? {
        ([warnings] + news + topics + sources).first { $0.section == section }
    }
}
