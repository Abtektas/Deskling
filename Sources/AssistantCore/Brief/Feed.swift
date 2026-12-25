import Foundation
import Synchronization

public struct BriefSource: Codable, Sendable, Equatable, Identifiable {
    public let name: String
    public let url: URL
    public var id: URL { url }

    public init(name: String, url: URL) {
        self.name = name
        self.url = url
    }

    private init(_ name: String, _ address: String) { self.init(name: name, url: URL(string: address)!) }

    /// Feeds that the publishers offer to everyone. None is used until the user ticks it.
    public static let international = [
        BriefSource("Apple Newsroom", "https://www.apple.com/newsroom/rss-feed.rss"),
        BriefSource("BBC News", "https://feeds.bbci.co.uk/news/world/rss.xml"),
        BriefSource("NPR", "https://feeds.npr.org/1001/rss.xml"),
        BriefSource("The Guardian", "https://www.theguardian.com/world/rss"),
    ]
    public static let norwegian = [
        BriefSource("Aftenposten", "https://www.aftenposten.no/rss"),
        BriefSource("Dagsavisen", "https://www.dagsavisen.no/?lab_viewport=rss"),
        BriefSource("E24", "https://e24.no/rss"),
        BriefSource("forskning.no (science)", "https://www.forskning.no/?lab_viewport=rss"),
        BriefSource("FriFagbevegelse (working life)", "https://www.frifagbevegelse.no/?lab_viewport=rss"),
        BriefSource("Khrono (universities)", "https://www.khrono.no/?lab_viewport=rss"),
        BriefSource("NRK", "https://www.nrk.no/toppsaker.rss"),
        nrkOslo, nrkAkershus,
        BriefSource("TV 2", "https://www.tv2.no/rss/nyheter"),
        BriefSource("VG", "https://www.vg.no/rss/feed"),
    ]
    private static let nrkOslo = BriefSource("NRK Oslo", "https://www.nrk.no/oslo.rss")
    private static let nrkAkershus = BriefSource("NRK Akershus", "https://www.nrk.no/akershus.rss")
    /// In English, about Norway and the North.
    public static let englishAboutTheNorth = [
        BriefSource("High North News", "https://en.highnorthnews.com/?lab_viewport=rss"),
        BriefSource("Science Norway", "https://www.sciencenorway.no/?lab_viewport=rss"),
        BriefSource("The Barents Observer", "https://www.thebarentsobserver.com/?lab_viewport=rss"),
    ]
    private static let radioSweden = BriefSource("Radio Sweden", "https://api.sr.se/api/rss/program/2054")
    private static let ruvEnglish = BriefSource("RÚV English (Iceland)", "https://www.ruv.is/rss/english")
    private static let yleNews = BriefSource("Yle News (Finland)", "https://yle.fi/rss/news")
    /// The other Nordic countries, in English. Danish news was tried with a translation, but only 12 of 20 real items of DR were right.
    public static let nordic = [radioSweden, ruvEnglish, yleNews]
    /// Whatever such a source writes is about its own country or region.
    static let aboutOneCountry: [URL: NewsRegion] = Dictionary(uniqueKeysWithValues:
        [(radioSweden, .sweden), (ruvEnglish, .iceland), (yleNews, .finland), (nrkOslo, .norway), (nrkAkershus, .norway)].map { ($0.url, $1) }
            + publicServices.map { ($0.url, .norway) })
    static var aboutNorway: [BriefSource] { inNorwegian + englishAboutTheNorth }

    /// Holds only warnings that are in force or coming, so none of them is too old to show.
    static let metWarnings = BriefSource("MET Norway (weather warnings)", "https://api.met.no/weatherapi/metalerts/2.0/current.rss")
    /// What is asked for. The source itself keeps its address, by which it is known in saved settings and briefs.
    /// For a county only its warnings on land are asked for, never those for ships.
    static func metAddresses(inEnglish: Bool, county: County?) -> [URL] {
        let language = inEnglish ? [URLQueryItem(name: "lang", value: "en")] : []
        guard let county else { return [language.isEmpty ? metWarnings.url : metWarnings.url.appending(queryItems: language)] }
        return county.metNumbers.map {
            metWarnings.url.appending(queryItems: language + [.init(name: "county", value: $0), .init(name: "geographicDomain", value: "land")])
        }
    }
    /// Official warnings that are in force or new. Shown first, whatever they say.
    public static let warnings = [
        metWarnings,
        BriefSource("Varsom (floods, landslides, avalanches, ice)", "https://www.varsom.no/nyheter/rss/"),
    ]
    public static let publicServices = [
        BriefSource("DSB (civil protection)", "https://www.dsb.no/rss/rss-dsb---aktuelt/"),
        BriefSource("FHI (public health)", "https://www.fhi.no/rss/nyheter/"),
        BriefSource("Forbrukerrådet (consumers)", "https://www.forbrukerradet.no/feed/"),
        BriefSource("Norges Bank", "https://www.norges-bank.no/RSS/Pressemeldinger---Norges-Bank/"),
        BriefSource("Skatteetaten (tax)", "https://www.skatteetaten.no/rss/presse/pressemeldinger/"),
        BriefSource("Statens vegvesen (roads)", "https://www.vegvesen.no/om-oss/presse/aktuelt/rss/"),
    ]
    public static let inNorwegian = norwegian + warnings + publicServices
    public static let known = international + norwegian + englishAboutTheNorth + nordic + warnings + publicServices

    /// Checks an address that the user typed, by reading the feed once.
    public static func adding(_ address: String, load: @escaping BriefMaker.Load) async throws -> BriefSource {
        var address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.contains("://") { address = "https://" + address }
        guard let url = URL(string: address), let host = WebLoader.host(url) else { throw FeedError.notSecure }
        let feed = try await FeedParser.loaded(url, limit: 1, load)
        let name = feed.title.limited(to: 60)
        return BriefSource(name: name.isEmpty || looksReadyMade(name, at: url) ? host : name, url: url)
    }

    /// A feed names itself. One from another website must not pass for a source that this app offers.
    private static func looksReadyMade(_ name: String, at url: URL) -> Bool {
        let words = comparable(name)
        return known.contains { source in
            let own = comparable(withoutNote(source.name))
            return !WebLoader.isSameSite(source.url, url)
                && (own.joined() == words.joined() || " \(words.joined(separator: " ")) ".contains(" \(own.joined(separator: " ")) ")
                    || (!words.isEmpty && " \(own.joined(separator: " ")) ".contains(" \(words.joined(separator: " ")) ")))
        }
    }

    /// Words without case, accents and width, with letters that look like Latin ones replaced.
    private static func comparable(_ name: String) -> [String] {
        let twins = Dictionary(uniqueKeysWithValues: zip("авсдеѕіјкмнорԛгтухԝυαβεικνορτχηζ01i", "abcdesljkmhopqrtyxwuabelknoptxnzoll"))
        return String(name.precomposedStringWithCompatibilityMapping.lowercased().map { twins[$0] ?? $0 })
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func withoutNote(_ name: String) -> String { name.replacing(#/ \(.*\)$/#, with: "") }

    /// The name to show. A source that the user added always comes with its website, because it chose its name itself.
    static func label(_ name: String, at address: URL?) -> String {
        guard let host = addedHost(address), host != name else { return name }
        return "\(name) (\(host))"
    }

    /// The label without the description in brackets, which is only for the settings and the headings.
    static func plainLabel(_ name: String, at address: URL?) -> String {
        addedHost(address) == nil ? withoutNote(name) : label(name, at: address)
    }

    /// For one line under a story. A long name could push the website out of it, so an added source is only its website.
    static func shortLabel(_ name: String, at address: URL?) -> String { addedHost(address) ?? withoutNote(name) }

    /// Nil for a source that this app offers.
    private static func addedHost(_ address: URL?) -> String? {
        guard let address, !known.contains(where: { $0.url == address }) else { return nil }
        return WebLoader.host(address)
    }

    var label: String { Self.label(name, at: url) }
    var failure: String { String(localized: "Couldn't read \(label).") }
}

public struct FeedItem: Sendable, Equatable {
    public var title: String
    /// Plain text. Paragraphs are separate lines.
    public var text: String
    public var link: URL?
    public var date: Date?
    /// The publisher's own sections or subjects.
    public var categories: [String]

    public init(title: String, text: String, link: URL? = nil, date: Date? = nil, categories: [String] = []) {
        self.title = title
        self.text = text
        self.link = link
        self.date = date
        self.categories = categories
    }
}

/// Returns or throws at the limit, or when the caller is cancelled, even if the work reacts to neither.
func withTimeLimit<Output: Sendable>(_ limit: Duration, error: FeedError, _ work: @escaping @Sendable () async throws -> Output) async throws -> Output {
    let (results, result) = AsyncThrowingStream<Output, any Error>.makeStream()
    let running = Task.detached {
        do { result.yield(try await work()) } catch { result.finish(throwing: error) }
    }
    let timer = Task.detached {
        try await Task.sleep(for: limit)
        result.finish(throwing: error)
    }
    defer { running.cancel(); timer.cancel() }
    for try await output in results { return output }
    throw CancellationError()
}

/// Reads RSS and Atom. The content comes from strangers, so every part of it is limited and cleaned.
public enum FeedParser {
    static let maxTitle = 200
    /// Far more than is shown, but bounded while markup is still inside.
    static let maxField = 8_000

    /// One slow website or file cannot hold up the brief: the rest goes on after the time limits.
    static func loaded(_ url: URL, limit: Int, within time: Duration = .seconds(25), _ load: @escaping BriefMaker.Load) async throws
        -> (title: String, items: [FeedItem]) {
        let data = try await withTimeLimit(time, error: FeedError.noConnection) { try await load(url, .feed) }
        return try await withTimeLimit(.seconds(10), error: FeedError.tooSlow) { try await read(data, limit: limit) }
    }

    /// Off Swift's few shared threads. Cancelling does not stop a running XMLParser, so the reader looks for it at every element.
    static func read(_ data: Data, limit: Int) async throws -> (title: String, items: [FeedItem]) {
        let isStopped = Atomic(false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global().async { continuation.resume(with: Result { try feed(in: data, limit: limit) { isStopped.load(ordering: .relaxed) } }) }
            }
        } onCancel: { isStopped.store(true, ordering: .relaxed) }
    }

    static func feed(in data: Data, limit: Int, isStopped: @escaping () -> Bool = { false }) throws -> (title: String, items: [FeedItem]) {
        // Feeds need no document type, and one could define entities that expand without end or load files.
        // The text that is checked is the text that is parsed: a second declaration after this one is an error, not another encoding.
        guard let text = WebText.decoded(data) else { throw FeedError.notAFeed }
        let body = Data(("<?xml version=\"1.0\" encoding=\"UTF-8\"?>" + text.replacing(#/^\s*<\?xml[^>]*\?>/#, with: "")).utf8)
        // Compared as bytes, because a combining mark after the word would hide it from a comparison of characters.
        guard body.range(of: Data("<!DOCTYPE".utf8)) == nil, body.range(of: Data("<!ENTITY".utf8)) == nil else { throw FeedError.notAFeed }
        let reader = Reader(limit: limit, isStopped: isStopped), parser = XMLParser(data: body)
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        guard parser.parse() || reader.isFull, reader.isFeed else { throw FeedError.notAFeed }
        return (WebText.plain(reader.title).replacingOccurrences(of: "\n", with: " "), reader.items)
    }

    /// Counts as it grows, so that many small parts cost no more than one large one.
    private struct Field {
        var text = ""
        private var room = maxField
        mutating func add(_ part: String) {
            guard room > 0 else { return }
            let part = part.limited(to: room)
            room -= part.unicodeScalars.count
            text += part
        }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        let limit: Int
        let isStopped: () -> Bool
        var items: [FeedItem] = []
        var title: String { feedTitle.text }
        private var feedTitle = Field()
        var isFeed = false
        var isFull = false
        private var path: [String] = []
        /// Depth of the open item, and the text of its direct children.
        private var itemDepth: Int?
        private var fields: [String: Field] = [:]

        init(limit: Int, isStopped: @escaping () -> Bool) { (self.limit, self.isStopped) = (limit, isStopped) }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            if isStopped() { return parser.abortParsing() }
            path.append(name)
            if path.count == 1 { isFeed = ["rss", "feed", "rdf:RDF"].contains(name) }
            if itemDepth == nil, name == "item" || name == "entry" {
                itemDepth = path.count
                fields = [:]
            } else if name == "category", path.count - 1 == itemDepth {
                // RSS has the name inside, Atom in an attribute. Each one is a line.
                fields["category", default: Field()].add("\n" + (attributes["term"] ?? ""))
            } else if name == "link", path.count - 1 == itemDepth, let address = attributes["href"],
                      attributes["rel"] ?? "alternate" == "alternate" {
                fields["link"] = Field()
                fields["link"]?.add(address)
            }
        }

        private func add(_ text: String) {
            if path == ["feed", "title"] || path.dropFirst() == ["channel", "title"] { feedTitle.add(text) }
            guard let itemDepth, path.count > itemDepth else { return }
            fields[path[itemDepth], default: Field()].add(text)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { add(string) }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { add(String(decoding: block, as: UTF8.self)) }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            defer { path.removeLast() }
            guard path.count == itemDepth else { return }
            itemDepth = nil
            var title = WebText.plain(fields["title"]?.text ?? "").replacingOccurrences(of: "\n", with: " ")
            let bodies = ["description", "summary", "content", "content:encoded"].compactMap { fields[$0]?.text }
            let body = bodies.lazy.map(WebText.plain).first { !$0.isEmpty } ?? ""
            // RSS allows an item without a title. A warning must not get lost because of that.
            if title.isEmpty { title = String(body.prefix { $0 != "\n" }) }
            guard !title.isEmpty else { return }
            let link = (fields["link"]?.text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { URL(string: $0) }
            let date = ["pubDate", "published", "updated", "dc:date"].lazy.compactMap { self.fields[$0]?.text }.compactMap(WebText.date).first
            let categories = (fields["category"]?.text ?? "").split(whereSeparator: \.isNewline).map { WebText.plain(String($0)) }
            items.append(FeedItem(title: title.limited(to: maxTitle), text: body,
                                  link: link.flatMap { WebLoader.isPlain($0) ? $0 : nil }, date: date, categories: categories.filter { !$0.isEmpty }))
            if items.count == limit {
                isFull = true
                parser.abortParsing()
            }
        }
    }
}
