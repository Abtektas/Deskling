import Foundation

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
        BriefSource("E24", "https://e24.no/rss"),
        BriefSource("NRK", "https://www.nrk.no/toppsaker.rss"),
        BriefSource("TV 2", "https://www.tv2.no/rss/nyheter"),
        BriefSource("VG", "https://www.vg.no/rss/feed"),
    ]
    /// Holds only warnings that are in force or coming, so none of them is too old to show.
    static let metWarnings = BriefSource("MET Norway (weather warnings)", "https://api.met.no/weatherapi/metalerts/2.0/current.rss")
    static let metWarningsInEnglish = URL(string: "https://api.met.no/weatherapi/metalerts/2.0/current.rss?lang=en")!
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
    public static let known = international + norwegian + warnings + publicServices

    /// Checks an address that the user typed, by reading the feed once.
    public static func adding(_ address: String, load: BriefMaker.Load) async throws -> BriefSource {
        var address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.contains("://") { address = "https://" + address }
        guard let url = URL(string: address), let host = WebLoader.host(url) else { throw FeedError.notSecure }
        let feed = try FeedParser.feed(in: try await load(url, .feed), limit: 1)
        return BriefSource(name: feed.title.isEmpty ? host : feed.title.limited(to: 60), url: url)
    }
}

public struct FeedItem: Sendable, Equatable {
    public var title: String
    /// Plain text. Paragraphs are separate lines.
    public var text: String
    public var link: URL?
    public var date: Date?

    public init(title: String, text: String, link: URL? = nil, date: Date? = nil) {
        self.title = title
        self.text = text
        self.link = link
        self.date = date
    }
}

/// Reads RSS and Atom. The content comes from strangers, so every part of it is limited and cleaned.
public enum FeedParser {
    static let maxTitle = 200
    /// Far more than is shown, but bounded while markup is still inside.
    static let maxField = 8_000

    public static func feed(in data: Data, limit: Int) throws -> (title: String, items: [FeedItem]) {
        // Feeds need no document type, and one could define entities that expand without end or load files.
        guard let text = WebText.decoded(data),
              text.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil,
              text.range(of: "<!ENTITY", options: .caseInsensitive) == nil else { throw FeedError.notAFeed }
        // The text that was checked is the text that is parsed, whatever encoding the file declares.
        let body = text.replacing(#/^\s*<\?xml[^>]*\?>/#, with: "")
        let reader = Reader(limit: limit), parser = XMLParser(data: Data(body.utf8))
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        guard parser.parse() || reader.isFull, reader.isFeed else { throw FeedError.notAFeed }
        return (WebText.plain(reader.title).replacingOccurrences(of: "\n", with: " "), reader.items)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        let limit: Int
        var items: [FeedItem] = []
        var title = ""
        var isFeed = false
        var isFull = false
        private var path: [String] = []
        /// Depth of the open item, and the text of its direct children.
        private var itemDepth: Int?
        private var fields: [String: String] = [:]

        init(limit: Int) { self.limit = limit }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            path.append(name)
            if path.count == 1 { isFeed = ["rss", "feed", "rdf:RDF"].contains(name) }
            if itemDepth == nil, name == "item" || name == "entry" {
                itemDepth = path.count
                fields = [:]
            } else if name == "link", path.count - 1 == itemDepth, let address = attributes["href"],
                      attributes["rel"] ?? "alternate" == "alternate" {
                fields["link"] = address
            }
        }

        private func add(_ text: String) {
            if path == ["feed", "title"] || path.dropFirst() == ["channel", "title"], title.utf8.count < maxField {
                title += text.limited(to: maxField)
            }
            guard let itemDepth, path.count > itemDepth else { return }
            let field = path[itemDepth]
            if fields[field, default: ""].utf8.count < maxField { fields[field, default: ""] += text.limited(to: maxField) }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { add(string) }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { add(String(decoding: block, as: UTF8.self)) }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            defer { path.removeLast() }
            guard path.count == itemDepth else { return }
            itemDepth = nil
            let title = WebText.plain(fields["title"] ?? "").replacingOccurrences(of: "\n", with: " ")
            guard !title.isEmpty else { return }
            let bodies = ["description", "summary", "content", "content:encoded"].compactMap { fields[$0] }
            let body = bodies.map(WebText.plain).first { !$0.isEmpty } ?? ""
            let link = (fields["link"]?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { URL(string: $0) }
            let date = ["pubDate", "published", "updated", "dc:date"].lazy.compactMap { self.fields[$0] }.compactMap(WebText.date).first
            items.append(FeedItem(title: title.limited(to: maxTitle), text: body,
                                  link: link.flatMap { WebLoader.isPlain($0) ? $0 : nil }, date: date))
            if items.count == limit {
                isFull = true
                parser.abortParsing()
            }
        }
    }
}
