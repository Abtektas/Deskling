import Foundation

/// Finds stories about one event that are told in different words, so that they take one place on the page.
///
/// Every story becomes a list of short pieces of its words, each weighed by how seldom it is in the news of the day. Pieces
/// instead of whole words, because Norwegian joins words: "bilbrann" and "brann i to biler" have pieces in common. This can
/// be wrong, so nothing is thrown away: the first story names the sources of the others, and shows them with a click.
enum NewsGroups {
    /// Chosen on the news of one day, and measured on two other days.
    private static let alike = 0.25, veryAlike = 0.3, alikeOnAverage = 0.16
    private static let titleWeight = 1.6, piece = 4, maxText = 600
    /// Comparing takes time that grows faster than the number of stories. Many more than a normal day has.
    static let maxStories = 500

    /// For each story that belongs under another one, that other story. Official warnings are never put together.
    static func leaders(in news: [NewsLine]) -> [Int: Int] {
        let lines = news.indices.filter { news[$0].topic != .officialWarnings }
            .sorted { (news[$1].date ?? .distantPast, $0) < (news[$0].date ?? .distantPast, $1) }.prefix(maxStories).sorted()
        guard lines.count > 1 else { return [:] }
        var found = pairs(lines.map { Features(title: news[$0].title, text: news[$0].text) })
        // A Norwegian and an English report have few words in common, but the translation has.
        let isNorwegian = lines.map { news[$0].isNorwegian == true }
        let english = lines.indices.map { index -> Features? in
            let line = news[lines[index]]
            guard isNorwegian[index] else { return Features(title: line.title, text: line.text) }
            return line.english.flatMap { text in text.title.map { Features(title: $0, text: text.text) } }
        }
        if Set(isNorwegian).count == 2 {
            let known = lines.indices.filter { english[$0] != nil }
            for pair in pairs(known.compactMap { english[$0] }) where isNorwegian[known[pair.one]] != isNorwegian[known[pair.other]] {
                found.append(Pair(one: known[pair.one], other: known[pair.other], likeness: pair.likeness, sharedWords: pair.sharedWords))
            }
        }
        found += sameMatch(lines.map { news[$0] })
        var leaders: [Int: Int] = [:]
        for group in groups(found, count: lines.count) {
            let first = group.first { news[lines[$0]].text?.isEmpty == false } ?? group[0]
            for story in group where story != first { leaders[lines[story]] = lines[first] }
        }
        return leaders
    }

    /// Reports on one match have few words in common: one tells the result, another what the coach said. But a team or an
    /// athlete seldom has two on one day, so a rare name in both titles is enough there.
    private static func sameMatch(_ news: [NewsLine]) -> [Pair] {
        let texts = news.map { "\($0.title). \(($0.text ?? "").limited(to: maxText))" }
        // A name is never written small, and at least once it is written large inside a sentence.
        var small: Set<String> = [], inside: Set<String> = [], stories: [String: Int] = [:]
        for text in texts {
            var all: Set<String> = []
            for match in text.matches(of: #/\p{L}+/#) {
                let name = Self.name(String(match.output)), before = text[..<match.range.lowerBound].suffix(2)
                if match.output.first?.isUppercase != true { small.insert(name) } else if before.contains(#/^[\p{L}\p{N},] $/#) { inside.insert(name) }
                all.insert(name)
            }
            for name in all { stories[name, default: 0] += 1 }
        }
        let names = news.map { line in
            // Without a first name: two athletes can share it.
            Set(line.title.matches(of: #/\p{Lu}\p{L}{3,}\b(?! \p{Lu}\p{Ll})/#).map { Self.name(String($0.output)) }
                .filter { !small.contains($0) && inside.contains($0) && stories[$0, default: 0] <= maxStoriesOfName })
        }
        return news.indices.flatMap { one in
            news.indices.dropFirst(one + 1).compactMap { other in
                let subjects = [news[one].subject, news[other].subject]
                guard subjects.contains(.sport), subjects.allSatisfy({ $0 == .sport || $0 == nil }), !names[one].isDisjoint(with: names[other]),
                      let first = news[one].date, let second = news[other].date, abs(first.timeIntervalSince(second)) < matchReports else { return nil }
                return Pair(one: one, other: other, likeness: veryAlike, sharedWords: 1)
            }
        }
    }

    private static let maxStoriesOfName = 4, matchReports: TimeInterval = 12 * 3600

    private static func name(_ word: String) -> String {
        let word = word.lowercased()
        return word.hasSuffix("s") ? String(word.dropLast()) : word
    }

    private struct Pair { let one: Int, other: Int, likeness: Double, sharedWords: Int }

    private struct Features {
        let title: Set<String>, all: Set<String>, words: Set<String>

        init(title: String, text: String?) {
            let inTitle = Self.words(title), inAll = inTitle + Self.words((text ?? "").limited(to: maxText))
            self.title = Self.pieces(inTitle)
            all = Self.pieces(inAll)
            words = Set(inAll.filter { $0.count > 3 && !$0.allSatisfy(\.isNumber) && !NewsGroups.common.contains($0) }.map { String($0.prefix(5)) })
        }

        private static func words(_ text: String) -> [String] {
            // Some publishers hide hyphens in long words.
            text.limited(to: maxText).precomposedStringWithCanonicalMapping.lowercased().replacing("\u{AD}", with: "")
                .split { !$0.isLetter && !$0.isNumber }.map { NewsGroups.inOneSpelling(String($0)) }
        }

        private static func pieces(_ words: [String]) -> Set<String> {
            var pieces: Set<String> = []
            for word in words {
                if word.allSatisfy(\.isNumber) {
                    if word.count > 1 { pieces.insert("#" + word) }
                } else if word.count > 3, !NewsGroups.common.contains(word) {
                    // The start counts as a letter, so that a word that starts another one is not the same as one in its middle.
                    let letters = Array("^" + word)
                    for start in 0...(letters.count - piece) { pieces.insert(String(letters[start..<start + piece])) }
                }
            }
            return pieces
        }
    }

    /// NRK writes many stories in the other written form of Norwegian. Both forms of the most common differences become one here:
    /// "hamna" and "havnet", "alvorleg" and "alvorlig", "sjukehus" and "sykehus". The result is only compared, never shown.
    static func inOneSpelling(_ word: String) -> String {
        if let same = otherForm[word] { return same }
        var word = word
        for (start, same) in otherStarts where word.hasPrefix(start) {
            word = same + word.dropFirst(start.count)
            break
        }
        for (end, same) in otherEnds where word.count > end.count + 2 && word.hasSuffix(end) { return word.dropLast(end.count) + same }
        return word
    }

    private static let otherForm = [
        "ikkje": "ikke", "frå": "fra", "meir": "mer", "berre": "bare", "gjekk": "gikk", "kjem": "kommer", "fekk": "fikk", "vart": "ble", "saka": "saken",
    ]
    private static let otherStarts = [("sjuk", "syk"), ("hamn", "havn"), ("kv", "hv"), ("åtvar", "advar"), ("løys", "løs"), ("auk", "øk")]
    private static let otherEnds = [("leg", "lig"), ("lege", "lige"), ("legare", "ligere"), ("ane", "ene"), ("ar", "er")]

    /// Say nothing about what a story is about.
    private static let common: Set<String> = [
        "ikke", "ikkje", "skal", "ville", "være", "blir", "etter", "over", "under", "denne", "dette", "disse", "eller", "også", "andre", "mange", "flere",
        "noen", "siden", "sier", "sagt", "mener", "kunne", "skulle", "hadde", "mellom", "mens", "hvor", "hvordan", "hvorfor", "that", "with", "from",
        "have", "this", "been", "were", "will", "would", "their", "there", "about", "which", "when",
    ]

    private static func pairs(_ stories: [Features]) -> [Pair] {
        let count = stories.count
        var places: [String: [Int]] = [:], wordPlaces: [String: [Int]] = [:]
        for (index, story) in stories.enumerated() {
            for piece in story.all { places[piece, default: []].append(index) }
            for word in story.words { wordPlaces[word, default: []].append(index) }
        }
        var lengths = [Double](repeating: 0, count: count), products = [Double](repeating: 0, count: count * count)
        var shared = [Int](repeating: 0, count: count * count)
        for (piece, found) in places {
            let rarity = log(Double(count + 1) / Double(found.count))
            let weights = found.map { stories[$0].title.contains(piece) ? rarity * titleWeight : rarity }
            for (n, one) in found.enumerated() {
                lengths[one] += weights[n] * weights[n]
                for m in found.indices.dropFirst(n + 1) { products[one * count + found[m]] += weights[n] * weights[m] }
            }
        }
        // One or two words are too few to tell an event by, such as in "Quiz 1" and "Quiz 2".
        for (piece, found) in wordPlaces { wordPlaces[piece] = found.filter { stories[$0].words.count >= 3 } }
        for found in wordPlaces.values where found.count <= max(4, count / 20) {
            for (n, one) in found.enumerated() { for other in found.dropFirst(n + 1) { shared[one * count + other] += 1 } }
        }
        return (0..<count).flatMap { one in
            ((one + 1)..<max(count, one + 1)).compactMap { other in
                let place = one * count + other, size = (lengths[one] * lengths[other]).squareRoot()
                return products[place] > 0 && size > 0
                    ? Pair(one: one, other: other, likeness: products[place] / size, sharedWords: shared[place]) : nil
            }
        }
    }

    /// The most alike come together first. Two groups are joined only when they are alike on the whole too, so that a chain
    /// of small likenesses does not put two events together.
    private static func groups(_ pairs: [Pair], count: Int) -> [[Int]] {
        var likeness: [Int: Double] = [:]
        for pair in pairs { likeness[pair.one * count + pair.other] = max(likeness[pair.one * count + pair.other] ?? 0, pair.likeness) }
        var groups = Dictionary(uniqueKeysWithValues: (0..<count).map { ($0, [$0]) }), place = Array(0..<count)
        let close = pairs.filter { ($0.likeness >= alike && $0.sharedWords >= 2) || ($0.likeness >= veryAlike && $0.sharedWords >= 1) }
        for pair in close.sorted(by: { ($1.likeness, $0.one, $0.other) < ($0.likeness, $1.one, $1.other) }) {
            let (first, second) = (min(place[pair.one], place[pair.other]), max(place[pair.one], place[pair.other]))
            guard first != second, let ones = groups[first], let others = groups[second] else { continue }
            let sum = ones.reduce(0.0) { sum, one in sum + others.reduce(0.0) { $0 + (likeness[min(one, $1) * count + max(one, $1)] ?? 0) } }
            guard sum / Double(ones.count * others.count) >= alikeOnAverage else { continue }
            groups[first] = ones + others
            groups[second] = nil
            for story in others { place[story] = first }
        }
        return groups.values.filter { $0.count > 1 }.map { $0.sorted() }
    }
}

extension Brief {
    /// Done again after a translation, because an English report can only be compared with a translated one.
    public mutating func putReportsTogether() {
        let leaders = NewsGroups.leaders(in: news)
        for line in news.indices { news[line].under = leaders[line] }
    }
}

/// An address that is the same for the same article.
enum ArticleLink {
    /// Without the parts that only say where the reader came from. Nil for a page that is no article.
    static func key(_ link: URL?) -> String? {
        guard let link, var parts = URLComponents(url: link, resolvingAgainstBaseURL: true), let host = parts.host?.lowercased(),
              parts.path.count > 1 || parts.queryItems?.isEmpty == false else { return nil }
        parts.queryItems?.removeAll { $0.name.lowercased().contains(#/^(utm_.*|at_.*|fbclid|gclid|cmpid|xtor|lab_viewport)$/#) }
        let query = (parts.queryItems ?? []).map { "\($0.name)=\($0.value ?? "")" }.sorted().joined(separator: "&")
        guard parts.path.count > 1 || !query.isEmpty else { return nil }
        let path = parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path
        return host.replacing(#/^(www|m|amp)\./#, with: "") + path + (query.isEmpty ? "" : "?" + query)
    }
}
