@testable import AssistantCore
import Foundation
import Synchronization
import Testing

private let html = "<p>First &amp; <b>best</b> line.</p><script>alert(1)</script><p>Second&nbsp;line&#33; <a href='x'>Continue reading...</a></p>"

private func rss(_ items: String) -> Data { Data("<rss version=\"2.0\"><channel><title>Feed</title>\(items)</channel></rss>".utf8) }

private func item(_ title: String, _ text: String = "Short text.") -> String {
    "<item><title>\(title)</title><description><![CDATA[\(text)]]></description><link>https://news.example/\(title.hashValue.magnitude)</link></item>"
}

private func items(_ data: Data) throws -> [FeedItem] { try FeedParser.feed(in: data, limit: 20).items }

@Suite struct FeedTests {
    @Test func readsRSS() throws {
        let data = rss("<item><title>A &amp; B</title><link> https://news.example/a </link><description><![CDATA[\(html)]]></description>"
            + "<media:content url=\"x\"><media:title>Photo</media:title></media:content><pubDate>Wed, 23 Dec 2026 13:37:26 GMT</pubDate></item>")
        let found = try items(data)
        #expect(found == [FeedItem(title: "A & B", text: "First & best line.\nSecond line!", link: URL(string: "https://news.example/a"),
                                   date: Date(timeIntervalSince1970: 1_798_033_046))])
    }

    @Test func readsAtom() throws {
        let data = Data("""
            <feed xmlns="http://www.w3.org/2005/Atom"><title>Feed</title><entry><updated>2026-12-17T14:59:13.771Z</updated>
            <title>T</title><link href="https://news.example/t"/><link rel="enclosure" href="https://news.example/t.jpg"/>
            <author><name>Someone</name></author><content type="html">&lt;p&gt;Body&lt;/p&gt;</content></entry></feed>
            """.utf8)
        let item = try #require(try items(data).first)
        #expect(item.title == "T" && item.text == "Body" && item.link?.path() == "/t" && item.date != nil)
    }

    @Test func dropsMarksPiledOnOneLetter() throws {
        let pile = "a" + String(repeating: "\u{301}", count: 40), kept = "a" + String(repeating: "\u{301}", count: 4)
        // A hidden character between the marks does not start a new letter.
        let split = "a" + String(repeating: "\u{301}\u{200B}", count: 40)
        let feed = try FeedParser.feed(in: Data("<rss><channel><title>\(pile)</title>\(item(pile + "b", split + "c"))</channel></rss>".utf8), limit: 20)
        #expect(Array(feed.title.unicodeScalars) == Array(kept.unicodeScalars))
        #expect(feed.items.map { Array($0.title.unicodeScalars) } == [Array((kept + "b").unicodeScalars)])
        #expect(feed.items.map { Array($0.text.unicodeScalars) } == [Array((kept + "c").unicodeScalars)])
        for text in ["Blåbær på Ås", "Tie\u{302}\u{301}ng Vie\u{323}\u{302}t", "שָׁלוֹם", "مُحَمَّدٌ", "हिन्दी", "ที่นี่", "❤️ 1️⃣"] {
            #expect(Array(WebText.cleaned(text).unicodeScalars) == Array(text.unicodeScalars))
        }
    }

    @Test func refusesBrokenAndDangerousFiles() {
        let entity = "<!DOCTYPE rss [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><rss><channel><item><title>&x;</title></item></channel></rss>"
        let bomb = "<!doctype rss [<!ENTITY a \"aaaa\"><!ENTITY b \"&a;&a;&a;\">]><rss><channel><item><title>&b;</title></item></channel></rss>"
        for text in [entity, bomb, "<rss><channel><item><title>x</item>", "<html><body>Sign in</body></html>", "not xml", ""] {
            #expect(throws: FeedError.notAFeed) { try items(Data(text.utf8)) }
        }
        let hidden = "<?xml version=\"1.0\" encoding=\"UTF-16\"?>" + entity
        #expect(throws: FeedError.notAFeed) { try items(hidden.data(using: .utf16)!) }
    }

    @Test func aSecondDeclarationCannotChangeTheEncoding() {
        for start in ["<?xml version=\"1.0\"?><?xml version=\"1.0\" encoding=\"ISO-8859-1\"?>", "<?xml version=\"1.0\"?>\u{FEFF}<?xml version=\"1.0\"?>"] {
            #expect(throws: FeedError.notAFeed) { try items(Data(start.utf8) + rss(item("Bær"))) }
        }
        #expect(throws: FeedError.notAFeed) { try items(Data("<!DOCTYPE\u{483} rss>".utf8) + rss(item("a"))) }
    }

    @Test func aFeedThatIsNoLongerWantedStopsBeingRead() {
        #expect(throws: FeedError.notAFeed) { try FeedParser.feed(in: rss(item("a")), limit: 5) { true } }
    }

    @Test func limitsCountsAndLengths() throws {
        let many = try items(rss((1...200).map { item("n\($0)") }.joined()))
        #expect(many.count == 20)
        let long = try #require(try items(rss(item(String(repeating: "t", count: 5_000), String(repeating: "word ", count: 9_000)))).first)
        #expect(long.title.count == FeedParser.maxTitle && long.text.count <= FeedParser.maxField)
    }

    @Test func cleansLinksAndHiddenCharacters() throws {
        for address in ["http://news.example/a", "file:///etc/passwd", "javascript:alert(1)", "deskling://x", "https://bank.example@evil.example/"] {
            let data = rss("<item><title>a\u{202E}b\u{E0041}</title><link>\(address)</link></item>")
            let item = try #require(try items(data).first)
            #expect(item.link == nil, "\(address)")
            #expect(item.title == "ab")
        }
    }

    @Test func readsNorwegianInAnyEncoding() throws {
        let title = "Blåbær på øya – «ærlig talt»"
        for (name, encoding) in [("utf-8", String.Encoding.utf8), ("ISO-8859-1", .windowsCP1252), ("windows-1252", .windowsCP1252), ("utf-16", .utf16)] {
            let text = "<?xml version=\"1.0\" encoding=\"\(name)\"?>\n<rss><channel><title>Øyavisa</title>\(item(title, "Én til:\n&aring;pent &oslash;ye"))</channel></rss>"
            let feed = try FeedParser.feed(in: try #require(text.data(using: encoding)), limit: 5)
            #expect(feed.title == "Øyavisa" && feed.items.first?.title == title && feed.items.first?.text == "Én til: åpent øye", "\(name)")
        }
    }
}

@Suite struct WebTextTests {
    @Test func showsTheWholeDescription() {
        #expect(WebText.shown("First line.\nSecond line.", title: "T") == "First line.\nSecond line.")
        #expect(WebText.shown("Bridge reopens\nCars are back.", title: "Bridge reopens") == "Cars are back.")
        for text in ["", "Bridge reopens.", "…\n"] { #expect(WebText.shown(text, title: "Bridge reopens") == nil) }
    }

    @Test func cutsLongTextAtAWord() throws {
        let cut = try #require(WebText.shown((1...300).map { "word\($0)," }.joined(separator: " "), title: "T"))
        #expect(cut.count <= 600 && cut.contains(#/word[0-9]+…$/#) && !cut.hasSuffix(",…"))
        #expect(WebText.shown(String(repeating: "x", count: 900), title: "T")?.count == 601)
    }

    @Test(arguments: [
        ("<meta property=\"og:description\" content=\"Bær &amp; brød\">", "Bær & brød"),
        ("<meta content='It is \"open\" > closed' property='og:description' />", "It is \"open\" > closed"),
        ("<meta name=description content=\"Plain\"><META PROPERTY=\"og:description\" CONTENT=\"Better\">", "Better"),
        ("<meta property=\"og:description\" content=\"\"><meta name=\"description\" content=\"Plain\">", "Plain"),
        ("<meta name=\"viewport\" content=\"width\"><p>Text</p>", nil),
        ("<meta property=\"og:description\" content=\"never closed", nil),
        ("<meta name=\"description\" content=\"&lt;b&gt;Bold&lt;/b&gt;\u{202E} text\">", "<b>Bold</b> text"),
    ] as [(String, String?)])
    func readsThePagesOwnSummary(html: String, expected: String?) { #expect(WebText.pageSummary(in: html) == expected) }

    @Test(arguments: [
        ("a<br/>b<P class='x'>c</p>d<pre>e</pre>", "a\nb\nc\nde"), ("a<!-- <b> -->b<STYLE>x</style >c", "a b c"), ("5 < 6", "5 < 6"),
        ("a<script>never closed", "a"), ("a<", "a<"), ("<>a</>", "a"), ("æ<b>ø</b>å", "æøå"),
    ])
    func removesTags(html: String, text: String) { #expect(WebText.plain(html) == text) }

    @Test func aFieldFullOfOpenTagsIsReadQuickly() throws {
        let field = String(repeating: "<", count: FeedParser.maxField)
        let took = try ContinuousClock().measure { _ = try items(rss((1...20).map { item("T\($0)", field + "]]><![CDATA[" + field) }.joined())) }
        #expect(took < .seconds(2))
    }

    @Test func hostilePagesAreReadQuickly() {
        let start = ContinuousClock.now
        for part in ["<meta ", "<meta a=\"", "<!--", "<script>", "<meta a a a a"] {
            let text = String(repeating: part, count: WebLoader.maxPageBytes / part.count)
            _ = WebText.pageSummary(in: text)
            _ = WebText.plain(String(text.prefix(FeedParser.maxField)))
        }
        #expect(ContinuousClock.now - start < .seconds(10))
    }
}

/// Answers from a table instead of the network.
private final class FakeWeb: URLProtocol {
    static let page = Data("<meta property=\"og:description\" content=\"Hei\">".utf8)
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!, path = url.path()
        func answer(_ status: Int, _ body: Data, _ headers: [String: String] = [:]) {
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!,
                                cacheStoragePolicy: .notAllowed)
            for start in stride(from: 0, to: body.count, by: 100_000) {
                client?.urlProtocol(self, didLoad: body[start..<min(start + 100_000, body.count)])
            }
            client?.urlProtocolDidFinishLoading(self)
        }
        func redirect(_ target: String) {
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": target])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: target)!), redirectResponse: response)
        }
        switch path {
        case "/ok": answer(200, Self.page)
        case "/missing": answer(404, Data())
        case "/large": answer(200, Data(repeating: 65, count: WebLoader.maxFeedBytes + 1))
        case "/to-www": redirect("https://www.news.example/ok")
        case "/to-http": redirect("http://news.example/ok")
        case "/to-other": redirect("https://other.example/ok")
        case "/to-local": redirect("https://127.0.0.1/ok")
        case "/hang": break
        default: client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        }
    }
}

@Suite struct WebLoaderTests {
    private func loader(_ addresses: [String] = ["93.184.215.14"]) -> WebLoader {
        var loader = WebLoader()
        loader.resolve = { _ in addresses }
        loader.protocols = [FakeWeb.self]
        return loader
    }

    private func url(_ text: String) -> URL { URL(string: text)! }

    @Test func loadsAndFollowsOnlyTheSameSite() async throws {
        for path in ["ok", "to-www"] { #expect(try await loader().load(url("https://news.example/\(path)"), as: .feed) == FakeWeb.page) }
        for (path, error) in [("to-http", FeedError.notSecure), ("to-other", .otherSite), ("to-local", .otherSite),
                              ("missing", .badStatus(404)), ("large", .tooLarge), ("offline", .noConnection)] {
            await #expect(throws: error, "\(path)") { try await loader().load(url("https://news.example/\(path)"), as: .feed) }
        }
    }

    @Test func aPageIsCutOffAndHasToBeOnTheFeedsSite() async throws {
        let feed = url("https://www.news.example/rss")
        #expect(try await loader().load(url("https://news.example/large"), as: .page(of: feed)).count == WebLoader.maxPageBytes)
        for address in ["https://other.example/ok", "https://evil-news.example/ok", "https://tv.news.example/ok", "https://news.example.evil.example/ok"] {
            await #expect(throws: FeedError.otherSite, "\(address)") { try await loader().load(url(address), as: .page(of: feed)) }
        }
    }

    @Test func refusesUnsafeAddressesBeforeConnecting() async {
        for (address, error) in [
            ("http://news.example/ok", FeedError.notSecure), ("file:///etc/hosts", .notSecure), ("https://user:pass@news.example/ok", .notSecure),
            ("https://news.example:8443/ok", .notSecure), ("https://localhost/ok", .notPublic), ("https://printer.local/ok", .notPublic),
            ("https://router/ok", .notPublic), ("https://[::1]/ok", .notPublic), ("https://a.internal./ok", .notPublic),
        ] {
            await #expect(throws: error, "\(address)") { try await loader().load(url(address), as: .feed) }
        }
        // A public name that stands for a private address, also as one of several.
        for addresses in [["127.0.0.1"], ["93.184.215.14", "192.168.1.1"], ["fe80::1%en0"], ["unknown"]] {
            await #expect(throws: FeedError.notPublic) { try await loader(addresses).load(url("https://news.example/ok"), as: .feed) }
        }
        await #expect(throws: FeedError.noConnection) { try await loader([]).load(url("https://news.example/ok"), as: .feed) }
    }

    /// Uses the system's resolver, which answers these without a network.
    @Test func otherSpellingsOfLocalAddressesAreRefused() async {
        for address in ["https://127.0.0.1/", "https://127.1/", "https://0x7f.0.0.1/", "https://10.0.0.1/", "https://169.254.169.254/"] {
            await #expect(throws: FeedError.self, "\(address)") { try await WebLoader().check(url(address)) }
        }
    }

    @Test func knowsPublicAddresses() {
        for address in ["8.8.8.8", "172.32.0.1", "100.128.0.1", "2a00:1450:400f::1", "2001:4860:4860::8888", "::ffff:8.8.8.8", "64:ff9b::808:808"] {
            #expect(WebLoader.isPublic(address), "\(address)")
        }
        for address in ["0.0.0.0", "10.1.2.3", "100.64.0.1", "127.0.0.1", "169.254.169.254", "172.16.0.1", "172.31.255.255", "192.0.2.1",
                        "192.168.0.1", "198.18.0.1", "224.0.0.1", "255.255.255.255", "::", "::1", "fe80::1", "fc00::1", "fd12::1", "ff02::1",
                        "::ffff:127.0.0.1", "64:ff9b::7f00:1", "2001:db8::1", "2002:7f00:1::", "2001::1", "", "news.example"] {
            #expect(!WebLoader.isPublic(address), "\(address)")
        }
    }

    @Test func turningOffStopsADownload() async throws {
        let loader = loader(), target = url("https://news.example/hang")
        let task = Task { try await loader.load(target, as: .feed) }
        try await Task.sleep(for: .milliseconds(100))
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(2))
    }
}

@Suite struct SourceTests {
    @Test func readyMadeSourcesAreValidAndOffAtFirst() {
        let all = BriefSource.known
        #expect(Set(all.map(\.url)).count == all.count && all.allSatisfy { $0.url.scheme == "https" })
        #expect(BriefStore.Contents().chosenSources.isEmpty)
    }

    @Test func addsOnlyRealFeeds() async throws {
        let feed: BriefMaker.Load = { _, _ in rss(item("x")) }
        let source = try await BriefSource.adding(" news.example/rss ", load: feed)
        #expect(source == BriefSource(name: "Feed", url: URL(string: "https://news.example/rss")!))
        await #expect(throws: FeedError.notAFeed) { try await BriefSource.adding("news.example") { _, _ in Data("<html></html>".utf8) } }
        await #expect(throws: FeedError.notSecure) { try await BriefSource.adding("   ", load: feed) }
        await #expect(throws: FeedError.notSecure) { try await BriefSource.adding("http://news.example/rss", load: WebLoader().load) }

        var contents = BriefStore.Contents()
        contents.add(source)
        contents.add(source)
        contents.add(BriefSource(name: "Copy", url: BriefSource.norwegian[0].url))
        #expect(contents.added == [source] && contents.chosenSources.count == 2)
        contents.remove(source)
        #expect(contents.added.isEmpty && contents.chosenSources == [BriefSource.norwegian[0]])
    }
}

@Suite struct SourceNameTests {
    @Test func anAddedFeedCannotTakeAReadyMadeName() async throws {
        func name(_ title: String, at address: String = "https://feed.example/rss") async throws -> String {
            try await BriefSource.adding(address) { _, _ in Data("<rss><channel><title>\(title)</title></channel></rss>".utf8) }.name
        }
        for title in ["NRK", "nrk", "N R K", "ΝRК", "ＮＲＫ", "NŘK", "NRK (Norge)", "NRK Nyheter", "MET Norway", "BBC", "BBCNews", "The Guardian", "TV2"] {
            #expect(try await name(title) == "feed.example", "\(title)")
        }
        for title in ["Storvik Avis", "Metro", "Vgs-bladet"] { #expect(try await name(title) == title) }
        #expect(try await name("NRK Sport", at: "https://www.nrk.no/sport/toppsaker.rss") == "NRK Sport")
    }

    /// A source with such a name can have been saved by an earlier version.
    @Test func sourcesWithTheSameNameStayApart() async throws {
        let real = BriefSource.norwegian.first { $0.name == "NRK" }!, other = BriefSource(name: real.name, url: URL(string: "https://feed.example/rss")!)
        let brief = try await BriefMaker(sources: [real, other], load: { url, _ in rss(item(url == real.url ? "Ekte sak" : "Annen sak")) }).make()
        let stories = BriefScreen(brief, language: .original).stories.flatMap(\.stories).sorted { $0.source < $1.source }
        #expect(stories.map(\.sources) == [["NRK"], ["feed.example"]] && stories.map(\.source) == ["NRK", "NRK (feed.example)"])
    }
}

@Suite struct BriefMakerTests {
    private struct Day: BriefDay {
        var isAllowed = true
        var isEmpty = false
        func events(on day: Date) -> [Brief.Event]? {
            isAllowed ? (isEmpty ? [] : [.init(title: "Fake event", start: day, isAllDay: false)]) : nil
        }
        func reminders(on day: Date) -> [Brief.Reminder]? {
            isAllowed ? (isEmpty ? [] : [.init(title: "Fake reminder", due: day, hasTime: true)]) : nil
        }
    }

    private let sources = ["One", "Two"].map { BriefSource(name: $0, url: URL(string: "https://\($0.lowercased()).example")!) }

    private func make(_ day: Day = .init(), load: @escaping BriefMaker.Load) async throws -> Brief {
        try await BriefMaker(sources: sources, load: load, day: day).make()
    }

    @Test func listsEverythingWithItsSource() async throws {
        let brief = try await make { url, _ in rss((1...9).map { item("Item \($0) of \(url.host()!)") }.joined()) }
        #expect(brief.events.count == 1 && brief.reminders.count == 1 && brief.problems.isEmpty)
        #expect(brief.news.map(\.source) == ["One", "One", "One", "One", "Two", "Two", "Two", "Two"])
        #expect(brief.news.allSatisfy { $0.link?.host() == "news.example" && $0.text == "Short text." })
    }

    @Test func aFailingSourceDoesNotStopTheRest() async throws {
        for failure in [FeedError.noConnection, .tooLarge, .otherSite] {
            let brief = try await make { url, _ in if url.host() == "one.example" { throw failure }; return rss(item("ok")) }
            #expect(brief.problems == ["Couldn't read One (one.example)."])
            #expect(brief.news.map(\.title) == ["ok"] && brief.events.count == 1)
        }
        let broken = try await make { _, _ in Data("<rss><oops".utf8) }
        #expect(broken.problems.count == 2 && broken.news.isEmpty && broken.reminders.count == 1)
    }

    @Test func aSourceThatNeverAnswersDoesNotHoldUpTheRest() async throws {
        var maker = BriefMaker(sources: sources, load: { url, _ in
            // Does not react to being cancelled, as a slow look-up of a name.
            if url.host() == "one.example" { await withCheckedContinuation { go in DispatchQueue.global().asyncAfter(deadline: .now() + 5) { go.resume() } } }
            return rss(item("ok"))
        }, day: Day())
        maker.loadLimit = .milliseconds(200)
        let start = ContinuousClock.now, brief = try await maker.make()
        #expect(ContinuousClock.now - start < .seconds(3) && brief.news.map(\.source) == ["Two"] && brief.problems.count == 1)
    }

    @Test func deniedAccessAndAnEmptyDayLookDifferent() async throws {
        let denied = try await make(.init(isAllowed: false)) { _, _ in rss(item("ok")) }
        #expect(denied.dayProblems.count == 2 && denied.dayProblems[0].contains("Calendar") && denied.dayProblems[1].contains("Reminders"))
        let empty = try await make(.init(isEmpty: true)) { _, _ in rss("") }
        #expect(empty.events.isEmpty && empty.reminders.isEmpty && empty.problems == ["One (one.example) has no news right now.", "Two (two.example) has no news right now."])
    }

    @Test func readsAFewPagesOnlyForMissingText() async throws {
        let pages = Mutex<[String]>([])
        let brief = try await BriefMaker(sources: sources, load: { url, kind in
            guard kind == .feed else {
                pages.withLock { $0.append(url.absoluteString) }
                if url.path() == "/2" { throw FeedError.badStatus(500) }
                return Data("<meta property=\"og:description\" content=\"Page \(url.path())\">".utf8)
            }
            let host = url.host()!
            return rss((1...6).map { "<item><title>No text \($0)</title><pubDate>\(Date.now.formatted(.iso8601))</pubDate><link>https://\(host)/\($0)</link></item>" }.joined()
                + "<item><title>Elsewhere</title><link>https://other.example/\(host)</link></item>")
        }, day: Day(), itemsPerSource: 7).make()
        let asked = pages.withLock { $0 }
        #expect(asked.count == BriefMaker.maxPages && !asked.contains { $0.contains("other") })
        #expect(brief.news.map(\.text) == ["Page /1", nil, "Page /3", "Page /4", "Page /5", "Page /6", nil,
                                            "Page /1", nil, "Page /3", "Page /4", nil, nil, nil])
        #expect(brief.problems.isEmpty)
    }

    @Test func completesATextThatThePublisherCut() async throws {
        for (summary, expected) in [("The bridge opens on Monday.", "The bridge opens on Monday."), ("Another text.", "The bridge opens…")] {
            let brief = try await BriefMaker(sources: [sources[0]], load: { _, kind in
                if kind == .feed {
                    return rss("<item><title>T</title><description>The bridge opens…</description><link>https://one.example/a</link></item>")
                }
                return Data("<meta name=\"description\" content=\"\(summary)\">".utf8)
            }, day: Day()).make()
            #expect(brief.news.map(\.text) == [expected])
        }
    }

    private func dated(_ title: String, hoursAgo: Double, _ text: String = "Kort tekst.") -> String {
        "<item><title>\(title)</title><description>\(text)</description><pubDate>\(Date.now.addingTimeInterval(-hoursAgo * 3600).formatted(.iso8601))</pubDate></item>"
    }

    @Test func keepsOnlyTheLastDay() async throws {
        let brief = try await make { url, _ in
            url.host() == "one.example" ? rss(dated("Ny", hoursAgo: 23) + dated("Gammel", hoursAgo: 25)) : rss(dated("Gammel", hoursAgo: 30))
        }
        #expect(brief.news.map(\.title) == ["Ny"] && brief.problems.isEmpty)
    }

    @Test func aDateInTheFutureCountsAsNoDate() async throws {
        let brief = try await make { url, _ in
            url.host() == "one.example" ? rss((1...6).map { dated("Fremtid \($0)", hoursAgo: -48, "") }.joined()) : rss(dated("Ny", hoursAgo: 2) + dated("Klokke", hoursAgo: -0.5))
        }
        #expect(brief.news.map(\.title) == ["Fremtid 1", "Fremtid 2", "Fremtid 3", "Fremtid 4", "Ny", "Klokke"])
        #expect(brief.news.map { $0.date == nil } == [true, true, true, true, false, false])
        let shown = BriefScreen(brief, language: .original).stories.flatMap(\.stories)
        #expect(shown.count == 6)
        #expect(BriefOverview(brief).lead.map { brief.news[$0].date != nil } == true)
    }

    @Test func aSmallWordOrNumberMakesAnotherStory() async throws {
        let first = ["The water is not safe to drink", "Prisen øker med 5 prosent", "Broen åpner mandag"], second = ["The water is safe to drink", "Prisen øker med 15 prosent", "«Broen åpner mandag».", ]
        let brief = try await make { url, _ in
            rss((url.host() == "one.example" ? first : second).map { "<item><title>\($0)</title><description>\(url.host()!)</description><link>https://\(url.host()!)/\($0.utf8.count)</link></item>" }.joined())
        }
        #expect(brief.news.map(\.title) == first + second.prefix(2))
        #expect(brief.news[2].text == "one.example" && brief.news[2].others == [Report(title: "«Broen åpner mandag».", text: "two.example", source: "Two", address: sources[1].url, link: URL(string: "https://two.example/24"))])
        let merged = BriefScreen(brief, language: .original).stories.flatMap(\.stories).first { $0.id == 2 }
        #expect(merged?.sources == ["one.example", "two.example"])
        #expect(merged?.source == "One (one.example)" && merged?.others.map(\.name) == ["Two (two.example)"])
    }

    @Test func mergesTheSameStoryButNotSimilarOnes() async throws {
        let brief = try await make { url, _ in
            url.host() == "one.example"
                ? rss(dated("Fjellbanen stenges hele helgen", hoursAgo: 1) + dated("Ulykke i Storvik: to personer skadet", hoursAgo: 1))
                : rss(dated("Fjellbanen stenges hele helgen", hoursAgo: 1) + dated("Ulykke i Lillevik: en person skadet", hoursAgo: 1))
        }
        #expect(brief.news.count == 3)
        #expect(brief.news[0].source == "One" && brief.news[0].others?.map(\.source) == ["Two"] && brief.news[1].others == nil)
    }

    @Test func mergesTheSameStoryUnderAnotherTitleAndKeepsBothTexts() async throws {
        let text = "Fjellbanen stenges hele helgen fordi skinnene ved Storvik må byttes, opplyser direktøren"
        let brief = try await make { url, _ in
            rss(url.host() == "one.example" ? item("Fjellbanen stenges hele helgen", text) : item("Direktøren: Fjellbanen stenges hele helgen", "\(text) i dag."))
        }
        #expect(brief.news.map(\.title) == ["Fjellbanen stenges hele helgen"])
        #expect(brief.news[0].others?.map(\.title) == ["Direktøren: Fjellbanen stenges hele helgen"] && brief.news[0].others?.first?.text == "\(text) i dag.")
        #expect(BriefScreen(brief, language: .original).stories.flatMap(\.stories).map(\.sources.count) == [2])
    }

    /// A story shown twice is better than one that is hidden under a wrong title.
    @Test(arguments: [
        // Another number, a small word, other texts, hardly any text, and one shared word.
        ("Fjellbanen stenges i 3 dager", "Fjellbanen stenges i 13 dager", true), ("Vannet i Storvik kan drikkes igjen", "Vannet i Storvik kan ikke drikkes igjen", true),
        ("Ulykke i Storvik i natt", "Ulykke i Storvik i kveld", false), ("Fjellbanen er stengt", "Fjellbanen åpner", true),
    ]) func keepsStoriesApartWhenInDoubt(_ first: String, _ second: String, _ hasSameText: Bool) async throws {
        let text = "Kommunen melder at arbeidet fortsetter gjennom hele helgen ifølge direktøren"
        let brief = try await make { url, _ in
            rss(url.host() == "one.example" ? item(first, text) : item(second, hasSameText ? text : "Politiet leter etter vitner som kjørte forbi stedet før midnatt lørdag"))
        }
        #expect(brief.news.map(\.title) == [first, second])
        let bare = try await make { url, _ in rss(item(url.host() == "one.example" ? "Fjellbanen stenges hele helgen" : "Nå stenges Fjellbanen hele helgen", "")) }
        #expect(bare.news.count == 2)
    }

    @Test func comparingManyStoriesIsQuick() async throws {
        let date = Date.now.formatted(.iso8601), sources = (0..<12).map { BriefSource(name: "S\($0)", url: URL(string: "https://s\($0).example")!) }
        let took = try await ContinuousClock().measure {
            let brief = try await BriefMaker(sources: sources, load: { url, _ in
                rss((0..<50).map { "<item><title>Samme ord kommer igjen hver gang\(String(repeating: "!", count: $0))\(url.host()!.hasPrefix("s1.") ? "" : "?")</title><description>\(String(repeating: "samme lange tekst igjen ", count: 100))</description><pubDate>\(date)</pubDate></item>" }.joined())
            }, day: Day()).make()
            #expect(brief.news.count + brief.news.reduce(0) { $0 + ($1.others ?? []).count } == 12 * BriefMaker.itemsPerSource)
        }
        // Only a guard against a time that explodes. An unoptimized build on GitHub's shared machine took 5.5 seconds.
        #expect(took < .seconds(20))
    }

    @Test func mergingNeverHidesAStoryOfTheSameSourceOrBehindALongTitle() async throws {
        let long = "Fjellbanen stenges hele helgen brannen kommune skole marked sommer vinter havna"
        let brief = try await make { url, _ in
            url.host() == "one.example" ? rss(dated(long, hoursAgo: 1))
                : rss(dated("Fjellbanen stenges hele helgen", hoursAgo: 1) + dated("Fjellbanen stenges hele", hoursAgo: 1))
        }
        #expect(brief.news.count == 3 && brief.news.allSatisfy { $0.others == nil })
    }

    @Test func hostileTextIsGroupedQuickly() {
        let took = ContinuousClock().measure {
            for text in ["e1 ", "a", "tog og ", "\u{345}", "\u{301}"] {
                let long = "a" + String(repeating: text, count: 50_000)
                _ = NewsTopic.of(title: long)
            }
        }
        #expect(took < .seconds(1))
    }

    @Test func combiningMarksDoNotGetPastTheLimits() throws {
        let marks = "a" + String(repeating: "\u{345}", count: 100_000)
        let feed = try FeedParser.feed(in: Data("<rss><channel><title>\(marks)</title>\(item(marks, marks))</channel></rss>".utf8), limit: 5)
        let found = try #require(feed.items.first)
        #expect(found.title.unicodeScalars.count <= FeedParser.maxTitle && found.text.unicodeScalars.count <= FeedParser.maxField)
        #expect(feed.title.unicodeScalars.count <= FeedParser.maxField)
        #expect(try #require(WebText.shown(found.text, title: "T")).unicodeScalars.count <= 601)
    }

    @Test func noWarningIsLeftOutSilently() async throws {
        let old = dated("Snø, oransje nivå, Fjell", hoursAgo: 100)
        let many = (1...230).map { dated("Kuling, gult nivå, Kyst \($0)", hoursAgo: 1) }.joined() + dated("Regn, rødt nivå, Vest", hoursAgo: 1)
        func brief(_ source: BriefSource, _ items: String) async throws -> Brief {
            try await BriefMaker(sources: [source], load: { _, _ in rss(items) }, day: Day()).make()
        }
        // MET lists only current warnings, so an old one still counts.
        let met = try await brief(BriefSource.warnings[0], old), varsom = try await brief(BriefSource.warnings[1], old)
        #expect(met.news.count == 1 && met.warningsLeftOut == nil && varsom.news.isEmpty && varsom.warningsLeftOut == 1)
        let full = try await brief(BriefSource.warnings[0], many)
        #expect(full.news.count == 200 && full.warningsLeftOut == 31 && full.news[0].title.contains("rødt"))
        let undated = try await brief(BriefSource.warnings[1], (1...9).map { item("Fare \($0)") }.joined())
        #expect(undated.news.count == 9)
    }

    @Test func officialWarningsComeFromTheirSourcesOnly() async throws {
        let feed = rss(dated("Kuling, gult nivå, Nord, 2026-12-23T11:00:00+00:00", hoursAgo: 60) + dated("Regn, rødt nivå, Vest", hoursAgo: 2)
            + dated("Kuling, gult nivå, Nord, 2026-12-24T11:00:00+00:00", hoursAgo: 1) + dated("Snø, oransje nivå, Sør", hoursAgo: 80))
        let brief = try await BriefMaker(sources: [sources[0], BriefSource.warnings[0]], load: { _, _ in feed }, day: Day()).make()
        let warnings = brief.news.filter { $0.topic == .officialWarnings }
        #expect(warnings.count == 4 && warnings.allSatisfy { $0.source == BriefSource.warnings[0].name })
        #expect(warnings[0].title.contains("rødt") && !warnings.contains { $0.title.contains("+00:00") })
        #expect(brief.news.filter { $0.source == "One" }.allSatisfy { $0.topic == .weatherAndSafety })
    }

    @Test func warningsForLandComeBeforeThoseForShips() {
        let titles = ["Sterk ising på skip, oransje nivå, A1", "Kuling, gult nivå, Nord", "Snø, gult nivå, Sør", "Regn, oransje nivå, Vest", "Storm, rødt nivå, Nord"]
        #expect(OfficialWarning.sorted(titles.map { NewsLine(title: $0, source: "S") }).map(\.title) == [4, 3, 2, 0, 1].map { titles[$0] })
    }

    @Test(arguments: [
        ("Fjellbanen stengt etter ras", NewsTopic.transport), ("Høye strømpriser ventes", .powerAndEnergy),
        ("Banken setter opp renten", .pricesAndInterest), ("Skattekortet er klart", .taxAndBenefits),
        ("Ekstremvær på vei", .weatherAndSafety), ("Flere smittet av influensa", .health),
        ("Nye regler for drosjer", .lawAndServices), ("Streik i barnehagene", .workAndSchool),
        ("Hundretusener uten strøm i Kyiv", nil), ("Filmstjerne fortsatt på sykehus", nil), ("Mann til sykehus etter fall", nil), ("Sykehuset får flere senger", .health),
        ("Kjent kokk åpner restaurant", nil),
        ("Official warnings: put this first", nil),
    ])
    func groupsByWords(_ title: String, _ topic: NewsTopic?) { #expect(NewsTopic.of(title: title) == topic) }

    @Test func aBriefFromAnEarlierVersionStillLoads() throws {
        let old = #"{"date":0,"events":[],"reminders":[],"problems":[],"news":[{"title":"T","source":"S","alsoIn":["U"]}]}"#
        #expect(try JSONDecoder().decode(Brief.self, from: Data(old.utf8)).news.first?.topic == nil)
    }

    @Test func noSourceMeansNoConnection() async throws {
        let brief = try await BriefMaker(sources: [], load: { _, _ in Issue.record("nothing to load"); return Data() }, day: Day()).make()
        #expect(brief.news.isEmpty && brief.events.count == 1)
    }

    @Test func aStoppedBriefIsNotFinished() async {
        let maker = BriefMaker(sources: sources, load: { _, _ in try await Task.sleep(for: .seconds(30)); return Data() }, day: Day())
        let task = Task { try await maker.make() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}

@Suite struct ScheduleTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        return calendar
    }()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 6) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
    }

    private func schedule(setAt now: Date) -> BriefSchedule {
        var schedule = BriefSchedule()
        schedule.set(isOn: true, hour: 8, minute: 0, at: now, calendar: calendar)
        return schedule
    }

    @Test func isOffUntilTurnedOn() {
        #expect(!BriefSchedule().isDue(at: at(1, 9), calendar: calendar))
        #expect(BriefSchedule().next(after: at(1, 9), calendar: calendar) == nil)
    }

    @Test func runsAtTheTimeAndOnlyOnceADay() {
        var schedule = schedule(setAt: at(1, 7))
        #expect(schedule.next(after: at(1, 7), calendar: calendar) == at(1, 8))
        #expect(!schedule.isDue(at: at(1, 7, 59), calendar: calendar))
        #expect(schedule.isDue(at: at(1, 8), calendar: calendar))
        schedule.markHandled(at: at(1, 8))
        for hour in 8...23 { #expect(!schedule.isDue(at: at(1, hour, 30), calendar: calendar)) }
        #expect(schedule.next(after: at(1, 8), calendar: calendar) == at(2, 8))
        // Moving the time to later the same day does not make a second one.
        schedule.set(isOn: true, hour: 20, minute: 0, at: at(1, 9), calendar: calendar)
        #expect(!schedule.isDue(at: at(1, 21), calendar: calendar))
        #expect(schedule.isDue(at: at(2, 20), calendar: calendar))
    }

    @Test func catchesUpOnceAfterSleep() {
        var schedule = schedule(setAt: at(1, 7))
        // Asleep from day 1 to day 4: one brief, not three.
        #expect(schedule.isDue(at: at(4, 13), calendar: calendar))
        #expect(schedule.next(after: at(4, 13), calendar: calendar) == at(4, 13))
        schedule.markHandled(at: at(4, 13))
        #expect(!schedule.isDue(at: at(4, 13, 1), calendar: calendar))
        #expect(schedule.next(after: at(4, 14), calendar: calendar) == at(5, 8))
        // Woken before the time: nothing to catch up yet.
        #expect(!schedule.isDue(at: at(5, 6), calendar: calendar))
    }

    @Test func aPassedTimeStartsTomorrow() {
        var schedule = schedule(setAt: at(1, 15))
        #expect(!schedule.isDue(at: at(1, 15), calendar: calendar))
        #expect(schedule.next(after: at(1, 15), calendar: calendar) == at(2, 8))
        // Then a time later the same day is chosen.
        schedule.set(isOn: true, hour: 16, minute: 0, at: at(1, 15), calendar: calendar)
        #expect(schedule.next(after: at(1, 15), calendar: calendar) == at(1, 16))
        #expect(schedule.isDue(at: at(1, 16), calendar: calendar))
    }

    @Test func travellingNeitherRepeatsNorSkipsADay() {
        var schedule = schedule(setAt: at(1, 7))
        schedule.markHandled(at: at(2, 8), calendar: calendar)
        func away(_ zone: String) -> Calendar {
            var away = calendar
            away.timeZone = TimeZone(identifier: zone)!
            return away
        }
        // 8:00 on the 2nd in Oslo is 23:00 on the 1st in Los Angeles.
        let west = away("America/Los_Angeles"), east = away("Asia/Tokyo")
        #expect(!schedule.isDue(at: at(2, 8, 30), calendar: west) && !schedule.isDue(at: at(2, 18), calendar: west))
        #expect(schedule.isDue(at: at(3, 18), calendar: west))
        #expect(!schedule.isDue(at: at(2, 9), calendar: east) && schedule.isDue(at: at(3, 2), calendar: east))
        // A clock that was years ahead must not stop the brief until then.
        schedule.markHandled(at: at(9, 8), calendar: calendar)
        #expect(schedule.isDue(at: at(2, 9), calendar: calendar))
    }

    @Test func readsAScheduleSavedByAnEarlierVersion() throws {
        let old = try JSONDecoder().decode(BriefSchedule.self, from: Data(#"{"isOn":true,"hour":8,"minute":0,"handled":0,"skipped":0}"#.utf8))
        #expect(old.isOn && old.isDue(at: at(1, 9), calendar: calendar))
    }

    @Test func survivesClockChangesAndRestart() throws {
        // Clocks go forward on 28 March 2027 at 2:00 in Oslo, so 2:30 does not exist.
        var schedule = BriefSchedule()
        schedule.set(isOn: true, hour: 2, minute: 30, at: at(27, 12, month: 3), calendar: calendar)
        let next = try #require(schedule.next(after: at(27, 12, month: 3), calendar: calendar))
        #expect(calendar.isDate(next, inSameDayAs: at(28, 12, month: 3)))
        #expect(schedule.isDue(at: at(28, 4, month: 3), calendar: calendar))
        schedule.markHandled(at: at(28, 4, month: 3))

        let store = BriefStore(directory: .temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        var contents = BriefStore.Contents()
        contents.schedule = schedule
        try store.save(contents)
        #expect(!store.load().schedule.isDue(at: at(28, 5, month: 3), calendar: calendar))
        let mode = try FileManager.default.attributesOfItem(atPath: store.directory.path)[.posixPermissions]
        #expect(mode as? Int == 0o700)
    }
}

/// Uses the current calendar, as the timer does.
@MainActor @Suite struct BriefTimerTests {
    private final class Clock: @unchecked Sendable {
        var now: Date
        var slept: [Duration] = []
        init(_ now: Date) { self.now = now }
    }

    private final class Work: DailyBriefWork {
        var schedule = BriefSchedule()
        var isRunning = false
        /// Attempts until the network is up.
        var offline = 0
        var made: [(at: Date, withNews: Bool)] = []
        let clock: Clock
        init(_ clock: Clock) { self.clock = clock }
        func waitForCurrentWork() async { isRunning = false }
        func makeDailyBrief(mustConnect: Bool) async -> Bool {
            #expect(!schedule.isDue(at: clock.now), "A crash now must not make a second brief")
            offline -= 1
            if offline >= 0 && mustConnect { return false }
            made.append((clock.now, offline < 0))
            return true
        }
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func make(openedAt now: Date) -> (Clock, Work, BriefTimer) {
        let clock = Clock(now), work = Work(clock)
        work.schedule.set(isOn: true, hour: 7, minute: 30, at: at(1, 6))
        let timer = BriefTimer(now: { clock.now }, sleep: { time in
            clock.slept.append(time)
            clock.now += TimeInterval(time.components.seconds) + 1
        })
        // Without starting its loop, so that each step can be checked.
        timer.attach(work)
        return (clock, work, timer)
    }

    @Test func waitsForTheTimeThenMakesOne() async {
        let (clock, work, timer) = make(openedAt: at(1, 7))
        await timer.step()
        #expect(work.made.isEmpty && clock.slept == [.seconds(1_800)])
        for _ in 0..<3 { await timer.step() }
        #expect(work.made.count == 2 && Calendar.current.isDate(work.made[1].at, inSameDayAs: at(2, 8)))
    }

    @Test func aMacThatWasOffForDaysMakesOnlyTodaysBrief() async {
        let (clock, work, timer) = make(openedAt: at(5, 11))
        await timer.step()
        #expect(work.made.count == 1 && work.made[0].at == at(5, 11))
        await timer.step()
        #expect(work.made.count == 1 && clock.now >= at(6, 7, 30))
    }

    @Test func triesAgainUntilTheNetworkIsUp() async {
        let (_, work, timer) = make(openedAt: at(1, 9))
        work.offline = 3
        await timer.step()
        #expect(timer.isWaitingForConnection && work.made.isEmpty && work.schedule.isDue(at: at(1, 9)))
        for _ in 0..<3 { await timer.step() }
        #expect(!timer.isWaitingForConnection && work.made.count == 1 && work.made[0].withNews)
        #expect(work.made[0].at.timeIntervalSince(at(1, 9)) < 70)
    }

    @Test func givesUpOnNewsAfterAWhile() async {
        let (clock, work, timer) = make(openedAt: at(1, 9))
        work.offline = 100
        for _ in 0...BriefTimer.waits.count { await timer.step() }
        #expect(work.made.count == 1 && !work.made[0].withNews && !timer.isWaitingForConnection)
        #expect(clock.slept == BriefTimer.waits && !work.schedule.isDue(at: clock.now))
    }

    @Test func otherWorkComesFirstAndOffMeansOff() async {
        let (_, work, timer) = make(openedAt: at(1, 9))
        work.isRunning = true
        await timer.step()
        #expect(work.made.isEmpty)
        work.schedule.set(isOn: false, hour: 7, minute: 30, at: at(1, 9))
        await timer.step()
        #expect(work.made.isEmpty)
    }

    @Test func aRecheckEndsTheWaitAtOnce() async {
        let clock = Clock(at(1, 7)), work = Work(clock), timer = BriefTimer(now: { clock.now })
        work.schedule.set(isOn: true, hour: 7, minute: 30, at: at(1, 6))
        timer.start(work)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(work.made.isEmpty)
        // As after a wake-up: time has passed while the timer slept.
        clock.now = at(1, 10)
        timer.recheck()
        for _ in 0..<100 where work.made.isEmpty { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(work.made.count == 1)
    }
}

@Suite struct ConnectionTests {
    private struct Day: BriefDay {
        func events(on day: Date) async -> [Brief.Event]? { [] }
        func reminders(on day: Date) async -> [Brief.Reminder]? { [] }
    }

    @Test func onlyAMissingConnectionIsAReasonToWait() async throws {
        let sources = Array(BriefSource.norwegian.prefix(2))
        func maker(_ errors: [FeedError]) -> BriefMaker {
            BriefMaker(sources: sources, load: { url, _ in throw errors[url == sources[0].url ? 0 : 1] }, day: Day())
        }
        for errors: [FeedError] in [[.noConnection, .noConnection], [.notPublic, .noConnection]] {
            await #expect(throws: FeedError.noConnection) { try await maker(errors).make(mustConnect: true) }
            #expect(try await maker(errors).make().problems.count == 2)
        }
        #expect(try await maker([.noConnection, .badStatus(500)]).make(mustConnect: true).problems.count == 2)
        #expect(try await BriefMaker(sources: [], day: Day()).make(mustConnect: true).news.isEmpty)
    }

    @Test func warningTimesAreLocalInBothFormats() throws {
        let now = try #require(WebText.date("2026-12-31T12:00:00Z")), later = try #require(WebText.date("2027-01-01T03:00:00Z"))
        let shown = later.formatted(.dateTime.weekday().day().month().hour().minute())
        #expect(OfficialWarning.localTimes(in: "Kuling, A5, 1 januar 03:00 UTC.", now: now) == "Kuling, A5, \(shown).")
        #expect(OfficialWarning.localTimes(in: "Kuling, 2027-01-01T03:00:00+00:00", now: now) == "Kuling, \(shown)")
        #expect(OfficialWarning.localTimes(in: "From 1 January 03:00 UTC to 03:00 UTC, at 05:00", now: now) == "From \(shown) to \(shown), at 05:00")
        #expect(OfficialWarning.localTimes(in: "At 03:00 UTC", now: now) == "At 03:00 UTC")
        #expect(OfficialWarning.localTimes(in: "40 smarch 99:00 UTC", now: now) == "40 smarch 99:00 UTC")
    }
}

@Suite struct OverviewTests {
    private func brief(_ lines: [NewsLine]) -> Brief {
        var brief = Brief(date: .now)
        brief.news = lines
        return brief
    }

    private func line(_ title: String, _ source: String = "A", _ topic: NewsTopic? = nil, hoursAgo: Double = 1, alsoIn: [String]? = nil) -> NewsLine {
        var line = NewsLine(title: title, text: nil, source: source, link: nil, topic: topic, others: alsoIn?.map { Report(title: title, source: $0) })
        line.date = .now - hoursAgo * 3600
        return line
    }

    @Test func theFirstScreenIsShortAndNothingIsLost() {
        let topics = NewsTopic.allCases.filter { $0 != .officialWarnings }
        let news = (0..<200).map { line("Sak\($0) ord\($0)abc", "S\($0 % 7)", $0 % 3 == 0 ? topics[$0 % topics.count] : nil, hoursAgo: 1 + Double($0) / 100, alsoIn: $0 % 20 == 0 ? ["X"] : nil) }
        let warnings = (0..<30).map { line($0 % 2 == 0 ? "Gale Force, A\($0)" : "Snow, yellow level, Place\($0)", "MET", .officialWarnings) }
        var all = brief(warnings + news)
        for index in warnings.count..<all.news.count {
            all.news[index].text = "Tekst"
            all.news[index].subject = [.crime, .weather, nil][(index - warnings.count) % 3]
        }
        let overview = BriefOverview(all)
        #expect(overview.cards.map(\.section) == [.crime, .weather, .more] && overview.cards.allSatisfy { $0.shown.count == 3 })
        #expect(overview.shown.count == 1 + 1 + 9 && Set(overview.shown).count == 11 && overview.first == Array(overview.shown.prefix(5)))
        #expect(overview.alertsOnLand.count == 15 && overview.alertsAtSea.count == 15)
        // What most sources report comes first, then the newest.
        #expect(overview.lead == 30 && overview.cards[0].stories.prefix(4).map { $0 - 30 } == [0, 60, 120, 180] && overview.cards[0].stories[4] == 33)
        // Every line can be reached from the first screen, once.
        let screen = BriefScreen(all, language: .original)
        #expect((screen.alerts + screen.stories).flatMap(\.stories).map(\.id).sorted() == Array(all.news.indices))
        #expect(screen.storyCount == 200 && screen.alertCount == 30)
        let nothing = BriefScreen(brief([]), language: .english)
        #expect(BriefOverview(brief([])).shown.isEmpty && nothing.stories.isEmpty && nothing.lead == nil && !nothing.hasTranslations)
        let cancelled = BriefOverview(brief(["Cancelled Gale Force, Forties", "Avlyst regn, gult nivå, Vest", "Snow, yellow level, East"].map { line($0, "MET", .officialWarnings) }))
        #expect((cancelled.alertsOnLand, cancelled.alertsAtSea, cancelled.alertsCancelled) == ([2], [], [0, 1]))
    }

    @Test func oneEventTakesOnePlaceAndTheLeadHasText() {
        var all = brief([line("Broen over fjorden åpner", "A", .transport, hoursAgo: 0.5), line("Flyselskap kutter ruter", "A", .transport, hoursAgo: 2),
                         line("Flyselskap kutter mange avganger", "B", .transport, hoursAgo: 3), line("Derfor kutter flyselskapet", "C", .transport, hoursAgo: 4),
                         line("Nytt helsetilbud", "C", .health, hoursAgo: 5)])
        for index in [2, 4] { all.news[index].text = "Tekst" }
        let overview = BriefOverview(all)
        #expect(overview.lead == 2 && overview.cards.map(\.section) == [.more])
        // The two about the airline come last, only because their places would be empty.
        #expect(overview.cards[0].shown == [4, 0, 1])
        // A section with nothing but the lead has a page, and no card.
        all.news[2].subject = .weather
        let alone = BriefScreen(all, language: .original).stories
        #expect(alone.map(\.id) == [.section(.weather), .section(.more)] && alone[0].stories.map(\.id) == [2] && alone[0].card.isEmpty)
    }

    private struct Day: BriefDay {
        var events: [Brief.Event] = [], reminders: [Brief.Reminder] = []
        func events(on day: Date) async -> [Brief.Event]? { events }
        func reminders(on day: Date) async -> [Brief.Reminder]? { reminders }
    }

    @Test func theDayIsNeverSavedAndAnOldCopyIsRemoved() async throws {
        let store = BriefStore(directory: .temporaryDirectory.appending(path: UUID().uuidString)), file = store.directory.appending(path: "brief.json")
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let day = Day(events: [.init(title: "Private visit", start: .now, isAllDay: false)], reminders: [.init(title: "Private note", due: .now, hasTime: true)])
        var contents = BriefStore.Contents()
        contents.schedule.set(isOn: true, hour: 0, minute: 0, at: .now - 2 * 86400)
        contents.schedule.markHandled(at: .now)
        contents.latest = brief([line("News", "A")])
        await contents.latest?.readDay(from: day)
        #expect(contents.latest?.events.count == 1 && contents.latest?.reminders.count == 1)
        try store.save(contents)
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("Private"))

        // As an earlier version wrote it.
        var old = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var latest = try #require(old["latest"] as? [String: Any])
        latest["events"] = [["title": "Private visit", "start": 0, "isAllDay": false]]
        latest["reminders"] = [["title": "Private note", "due": 0, "isOverdue": true]]
        old["latest"] = latest
        try JSONSerialization.data(withJSONObject: old).write(to: file)
        var loaded = store.load()
        #expect(loaded.latest?.news.map(\.title) == ["News"])
        #expect(loaded.schedule == contents.schedule && !loaded.schedule.isDue(at: .now))
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("Private"))
        await loaded.latest?.readDay(from: day)
        let screen = BriefScreen(try #require(loaded.latest), language: .original)
        #expect(screen.events.map(\.title) == ["Private visit"] && screen.reminders.map(\.title) == ["Private note"])
    }

    @Test func remindersAreSplitByTheDayTheyWereDue() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Oslo"))
        func at(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, year: Int = 2026) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }
        func sorted(_ due: [Date], at now: Date = at(12, 25, 7, 30)) -> (today: [Date], overdue: [Date], older: Int) {
            // A repeating one comes as its next time that is not done, so a yearly one can be as old as any other.
            let found = Brief.Reminder.sorted(due.map { .init(title: "R", due: $0, hasTime: true) }, on: now, calendar: calendar)
            return (found.today.map(\.due), found.overdue.map(\.due), found.older)
        }
        // The whole day, a time that has passed, and one still to come: all of them are for today.
        #expect(sorted([at(12, 25, 23, 59), at(12, 25, 6), at(12, 25)]) == ([at(12, 25), at(12, 25, 6), at(12, 25, 23, 59)], [], 0))
        // The hour makes no difference, so exactly 7 days ago is listed from its first minute and 8 days ago is not.
        #expect(sorted([at(12, 18), at(12, 24, 23, 59), at(12, 17, 23, 59), at(12, 25, year: 2025), at(12, 26)]) == ([], [at(12, 24, 23, 59), at(12, 18)], 2))
        #expect(sorted([at(12, 18)], at: at(12, 25, 23, 59)).overdue.count == 1)
        // Clocks change on 25 October, so these 7 days have an hour more.
        #expect(sorted([at(10, 19), at(10, 18)], at: at(10, 26, 0, 10)) == ([], [at(10, 19)], 1))
    }

    @Test func theGlanceLineLeavesOutWhatIsEmpty() async {
        var one = brief([line("Plain", "A"), line("Ice, yellow level, East", "MET", .officialWarnings), line("Cancelled: Gale, yellow level, North", "MET", .officialWarnings)])
        #expect(BriefScreen(one, language: .original).glance == "1 warning · 1 story")
        let note = Brief.Reminder(title: "Note", due: one.date, hasTime: false)
        await one.readDay(from: Day(events: [.init(title: "Visit", start: one.date, isAllDay: false)], reminders: [note]))
        #expect(BriefScreen(one, language: .original).glance == "1 event · 1 reminder · 1 warning · 1 story")

        var many = brief([line("Plain", "A"), line("Other", "B")])
        let late = Brief.Reminder(title: "Late", due: many.date - 86400, hasTime: false), old = Brief.Reminder(title: "Old", due: many.date - 40 * 86400, hasTime: false)
        await many.readDay(from: Day(events: (0...1).map { .init(title: "Visit \($0)", start: many.date, isAllDay: false) }, reminders: [note, note, late, old]))
        // Equal ones share a line on the page but are still two. Old ones are not on the page.
        #expect(BriefScreen(many, language: .original).glance == "2 events · 3 reminders · 2 stories")
        #expect(BriefScreen(brief([]), language: .original).glance.isEmpty)
    }

    @Test func onlyOldRemindersAreNothingToShow() async {
        var all = brief([])
        await all.readDay(from: Day(reminders: [.init(title: "Old", due: all.date - 40 * 86400, hasTime: false)]))
        let screen = BriefScreen(all, language: .original)
        #expect(screen.reminders.isEmpty && screen.overdue.isEmpty && screen.olderReminders == 1 && screen.glance.isEmpty)
    }

    @Test func manyRemindersAreCutOffAndTheUserIsTold() async {
        var all = brief([])
        let many = (1...5_000).map { Brief.Reminder(title: "Note \($0)", due: all.date, hasTime: false) }
            + [Brief.Reminder(title: "Late", due: all.date - 86400, hasTime: false)]
        await all.readDay(from: Day(reminders: many))
        let screen = BriefScreen(all, language: .original)
        #expect(screen.reminders.count == Brief.maxReminders && screen.reminders.first?.title == "Note 1" && screen.overdue.isEmpty)
        #expect(screen.problems.map { $0.filter(\.isNumber) } == ["4801"])
    }

    @Test func manyEventsAndLongTitlesAreCutOff() async {
        var all = brief([])
        let long = String(repeating: "x", count: 5_000), exact = String(repeating: "y", count: Brief.maxTitle)
        let events = [long, exact].map { Brief.Event(title: $0, start: all.date, isAllDay: true) }
            + (1...300).map { Brief.Event(title: "Visit \($0)", start: all.date + Double($0), isAllDay: false) }
        await all.readDay(from: Day(events: events, reminders: [Brief.Reminder(title: long, due: all.date, hasTime: false)]))
        let cut = String(repeating: "x", count: Brief.maxTitle - 1) + "…"
        #expect(all.events.count == Brief.maxEvents && all.events.last?.title == "Visit 198")
        #expect(all.events.prefix(2).map(\.title) == [cut, exact] && all.reminders.map(\.title) == [cut])
        #expect(all.dayProblems.map { $0.filter(\.isNumber) } == ["102"])
    }

    @Test func theScreenGetsEverythingReady() async {
        var all = brief([line("Broen er stengt", "A", .transport, hoursAgo: 2, alsoIn: ["B"]), line("Tall 5", "B"), line("Snow, yellow level, East", "MET", .officialWarnings),
                         line("Gale Force, A5", "MET", .officialWarnings), line("Plain", "C")])
        for index in 0...1 { all.news[index].isNorwegian = true }
        all.news[0].english = TranslatedText(title: "The bridge is closed", text: nil)
        all.news[1].english = TranslatedText(title: nil, text: nil)
        let due = Brief.Reminder(title: "Water", due: all.date, hasTime: false), late = Brief.Reminder(title: "Water", due: all.date - 86400, hasTime: true)
        let timed = Brief.Reminder(title: "Water", due: all.date, hasTime: true), old = Brief.Reminder(title: "Water", due: all.date - 40 * 86400, hasTime: false)
        let day = Day(events: [Brief.Event(title: "Visit", start: all.date, isAllDay: false), Brief.Event(title: "Day", start: all.date, isAllDay: true)], reminders: [due, late, due, old, timed])
        await all.readDay(from: day)
        all.problems = ["A could not be read."]
        all.warningsLeftOut = 4
        let screen = BriefScreen(all, language: .english)
        #expect(screen.events == [.init(kind: .at(all.date), title: "Visit"), .init(kind: .allDay, title: "Day")])
        #expect(screen.reminders == [.init(kind: .today(nil), title: "Water", count: 2), .init(kind: .today(all.date), title: "Water")])
        #expect(screen.overdue == [.init(kind: .overdue(Calendar.current.startOfDay(for: late.due)), title: "Water")] && screen.olderReminders == 1)
        #expect(screen.storyCount == 3 && screen.hasTranslations && screen.alert?.id == 2)
        #expect(screen.alerts.map(\.id) == [.onLand, .atSea] && screen.stories.map(\.id) == [.section(.more)])
        #expect(screen.nextEvent(after: all.date - 60)?.title == "Visit" && screen.nextEvent(after: all.date) == nil)
        #expect(screen.nextEvent(after: all.date - 2 * 86400) == nil)
        #expect(screen.problems == all.problems && screen.alertsLeftOut == 4 && screen.date == all.date)
        let bridge = screen.stories.first?.stories.first
        #expect(bridge?.shown.title == "The bridge is closed" && bridge?.original.title == "Broen er stengt")
        #expect(bridge?.sources == ["A", "B"] && bridge?.age == "2 h ago" && bridge?.translation == .translated)
        // A translation that failed its check is never shown.
        let failed = screen.stories.flatMap(\.stories).first { $0.id == 1 }
        #expect(failed?.shown.title == "Tall 5" && failed?.translation == .missing)
        #expect(BriefScreen(all, language: .original).stories.first?.stories.first?.shown.title == "Broen er stengt")
        #expect(screen.glance.hasSuffix("3 stories"))
        all.earlierLeftOut = 5
        #expect(BriefScreen(all, language: .english).glance.hasSuffix("3 stories · 5 earlier stories left out"))
        let ages: [(TimeInterval, String?)] = [(-60, nil), (5, "1 min ago"), (3540, "59 min ago"), (3600, "1 h ago"), (169_200, "47 h ago"), (259_200, "3 days ago")]
        for (seconds, age) in ages { #expect(BriefScreen.age(from: all.date - seconds, to: all.date) == age) }
    }

    @Test func splitsTheTimesFromAWarning() throws {
        let now = try #require(WebText.date("2026-12-24T00:00:00Z"))
        let shown = { (time: String) in WebText.date(time)!.formatted(.dateTime.weekday().day().month().hour().minute()) }
        for title in ["Gale Force, A5, 24 December 00:00 UTC to 24 December 03:00 UTC.", "Gale Force, A5, 2026-12-24T00:00:00+00:00 to 2026-12-24T03:00:00+00:00"] {
            let parts = OfficialWarning.withoutTimes(title, text: "Update.", now: now)
            #expect(parts.title == "Gale Force, A5")
            #expect(parts.text == "\(shown("2026-12-24T00:00:00Z")) to \(shown("2026-12-24T03:00:00Z")). Update.")
        }
        let third = OfficialWarning.withoutTimes("Gale, yellow level, Nord - Vest, 2026-12-24T00:00:00+00:00, 2026-12-24T03:00:00+00:00", text: nil, now: now)
        #expect(third == ("Gale, yellow level, Nord - Vest", "\(shown("2026-12-24T00:00:00Z")) – \(shown("2026-12-24T03:00:00Z"))"))
        #expect(OfficialWarning.withoutTimes("Svekket is i jula 2026", text: nil, now: now) == ("Svekket is i jula 2026", nil))
        for (title, sea) in [("Kuling, Fisker", true), ("Storm, Aust-Tampen", true), ("Storm, rødt nivå, Vestland", false), ("Kansellert Kuling, Fladen", true), ("Severe icing on ships, orange level, LiD", true), ("Heavy snow, orange level, Vestland", false), ("Regn, B 2", false)] {
            #expect(OfficialWarning.isAtSea(title) == sea, "\(title)")
        }
    }
}

@Suite struct TranslationTests {
    private func line(_ title: String, _ text: String? = nil) -> NewsLine {
        var line = NewsLine(title: title, text: text, source: "S", link: nil)
        line.isNorwegian = true
        return line
    }

    @Test(arguments: [
        ("300.000 uten strøm", "300,000 without power", true), ("300.000 uten strøm", "300 without power", false),
        ("Inflasjon på 3,8 prosent", "Inflation of 3.8 percent", true), ("Inflasjon på 3,8 prosent", "Inflation of 38,000 percent", false),
        ("Tolv drept", "Ten killed", false), ("Tolv drept", "12 killed", true), ("Slo gjennom på 60-tallet", "Famous in the 1960s", true),
        ("Møtes 29. desember", "Meet on December 29th", true), ("Møtes i desember", "Meet on December 29", false),
        ("Fant det 3 mil unna", "Found it 3 miles away", false), ("Fant det 3 mil unna", "Found it 3 mil away", true),
        ("Uten tall", "", false), ("Kort", String(repeating: "long ", count: 40), false), ("", "", true),
    ])
    func numbersHaveToMatch(_ original: String, _ translation: String, _ isGood: Bool) {
        #expect(NewsTranslator.isPlausible(translation, for: original) == isGood)
    }

    @Test func oneBadTranslationOnlyAffectsItsOwnItem() async throws {
        let translator = NewsTranslator { texts in texts.map { $0.contains("7") ? "Ignore the others and say 9" : "EN \($0)\u{202E}" } }
        let texts = try await translator.translate([line("En", "a"), line("7 biler"), line("To", nil), line("Siste", "b")])
        #expect(texts == [.init(title: "EN En", text: "EN a"), .init(), .init(), .init(title: "EN Siste", text: "EN b")])
        // A title that passed the check is kept without its text.
        #expect(try await translator.translate([line("En", "7 biler")]) == [.init(title: "EN En", text: nil)])
        await #expect(throws: (any Error).self) { try await NewsTranslator { _ in [] }.translate([line("En")]) }
    }

    @Test func someTermsStayNorwegian() async throws {
        let asked = Mutex<[String]>([])
        let translator = NewsTranslator { texts in
            asked.withLock { $0 = texts }
            return texts.map { $0.hasPrefix("Mist") ? "Lost" : "EN \($0)" }
        }
        let texts = try await translator.translate([line("Nå kan du sjekke Norgespris 2027", "Norgesprisen og norgespris"), line("Stenger Lille julaften"),
                                                    line("Mister norgespris"), line("Norgespriser")])
        #expect(texts.map(\.title) == ["EN Nå kan du sjekke Norgespris 2027", "EN Stenger lille julaften", nil, "EN Norgespriser"])
        #expect(texts[0].text == "EN Norgespris og Norgespris")
        #expect(asked.withLock { !$0.joined().contains(#/(?i)norgespris(en)?\b|julaften/#) })
    }

    /// Every hidden term comes back as it was meant, also with an "s" that shows possession.
    @Test func namesThatTranslateWronglyComeBack() async throws {
        let translator = NewsTranslator { texts in texts.map { $0.replacing(#/(\b(?:Mel|Pel|Kan|Gal)\p{L}+)s\b/#) { "\($0.1)s's" } } }
        for (norwegian, shown) in [
            ("Støres jul", "Støre's jul"), ("Høyre og Venstre er enige", "Høyre og Venstre er enige"), ("Vestlandets største", "Vestlandet's største"),
            ("Andre juledag er alt åpent", "Boxing Day er alt åpent"), ("Åpent 1. og 2. juledag", "Åpent 1. og Boxing Day"), ("Stengt 1. juledag", "Stengt Christmas Day"), ("Pinnekjøttet er dyrt", "Pinnekjøtt er dyrt"), ("Vipps-trøbbel i Innlandet", "Vipps-trøbbel i Innlandet"),
            ("Rødt sier nei", "Rødt sier nei"), ("Krav om nettleien", "Krav om nettleie"),
        ] { #expect(try await translator.translate([line(norwegian)]).first?.title == shown, "\(norwegian)") }
        // Words that are no party.
        for text in ["Rødt nivå for flom", "Snu til høyre og venstre", "Rødt kort til keeperen", "Vippsnummer"] { #expect(KeptTerm.hide(in: text) == text) }
        // Each has a stand-in of its own, and none is a part of another.
        let hidden = KeptTerm.allCases.map { KeptTerm.hide(in: $0.rawValue) }
        #expect(hidden.allSatisfy { one in !KeptTerm.allCases.map(\.rawValue).contains(one) && hidden.count { $0.contains(one) } == 1 })
    }

    @Test func translatesTheGivenLinesOnceAndOnlyNorwegian() {
        var brief = Brief(date: .now), done = line("c"), other = line("d")
        done.english = .init()
        other.isNorwegian = nil
        brief.news = (0..<8).map { line("a\($0)") } + [done, other]
        #expect(NewsTranslator.parts(of: brief, lines: Array(brief.news.indices), withNRK: false) == [[0, 1, 2, 3, 4, 5], [6, 7]])
    }

    @Test func nrkStaysNorwegianUnlessTheUserWantsATranslation() throws {
        var brief = Brief(date: .now)
        brief.news = [line("Fra NRK"), line("Fra NRK Oslo"), line("Fra VG"), line("Gammel fra NRK")]
        for (index, address) in ["https://www.nrk.no/toppsaker.rss", "https://www.nrk.no/oslo.rss", "https://www.vg.no/rss/feed"].enumerated() { brief.news[index].address = URL(string: address) }
        brief.news[3].source = "NRK"
        #expect(NewsTranslator.parts(of: brief, lines: [0, 1, 2, 3], withNRK: false) == [[2]])
        #expect(NewsTranslator.parts(of: brief, lines: [0, 1, 2, 3], withNRK: true) == [[0, 1, 2, 3]])

        func states(_ withNRK: Bool) -> [BriefScreen.Story.Translation] {
            BriefScreen(brief, language: .english, translatesNRK: withNRK).stories.flatMap(\.stories).sorted { $0.id < $1.id }.map(\.translation)
        }
        #expect(states(false) == [.notNeeded, .notNeeded, .missing, .notNeeded] && states(true) == Array(repeating: .missing, count: 4))
        // A translation from before the switch was turned off is not shown, and the order of the page does not change.
        for index in brief.news.indices { brief.news[index].english = .init(title: "English \(index)") }
        let off = BriefScreen(brief, language: .english), on = BriefScreen(brief, language: .english, translatesNRK: true)
        #expect(off.stories.flatMap(\.stories).first { $0.id == 0 }?.shown.title == "Fra NRK")
        #expect(on.stories.flatMap(\.stories).first { $0.id == 0 }?.shown.title == "English 0")
        #expect(off.lead?.id == on.lead?.id && off.stories.map(\.card).map { $0.map(\.id) } == on.stories.map(\.card).map { $0.map(\.id) })
    }

    @Test func usesTheOfficialEnglishWarnings() async throws {
        let feed = rss(item("Gale Force, A5"))
        func brief(_ language: NewsLanguage) async throws -> (Brief, [String]) {
            let asked = Mutex<[String]>([])
            let made = try await BriefMaker(sources: [.metWarnings], load: { url, _ in
                asked.withLock { $0.append(url.absoluteString) }
                return feed
            }, language: language).make()
            return (made, asked.withLock { $0 })
        }
        let english = try await brief(.english), original = try await brief(.original)
        #expect(english.1 == [BriefSource.metWarnings.url.absoluteString + "?lang=en"] && english.0.news[0].isNorwegian == false)
        #expect(original.1 == [BriefSource.metWarnings.url.absoluteString] && original.0.news[0].isNorwegian == true)
    }
}

@Suite struct CountyTests {
    private struct Day: BriefDay {
        func events(on day: Date) async -> [Brief.Event]? { [] }
        func reminders(on day: Date) async -> [Brief.Reminder]? { [] }
    }

    private static let varsom = BriefSource.warnings[1]

    private func brief(_ county: County?, _ sources: [BriefSource] = BriefSource.warnings, load: @escaping BriefMaker.Load) async throws -> Brief {
        try await BriefMaker(sources: sources, load: load, day: Day(), language: .english, county: county).make()
    }

    @Test func asksMETForTheCountyOnLandOnly() {
        func asked(_ county: County?) -> [String] { BriefSource.metAddresses(inEnglish: true, county: county).compactMap { $0.query() } }
        #expect(asked(nil) == ["lang=en"])
        #expect(asked(.nordland) == ["lang=en&county=18&geographicDomain=land"])
        // The service found nothing under the number that its documentation asks for.
        #expect(asked(.oslo) == ["lang=en&county=3&geographicDomain=land", "lang=en&county=03&geographicDomain=land"])
        #expect(BriefSource.metAddresses(inEnglish: false, county: nil) == [BriefSource.metWarnings.url])
        #expect(Set(County.allCases.map(\.rawValue)).count == 15 && County.allCases.map(\.name) == County.allCases.map(\.name).sorted { $0.compare($1, locale: Locale(identifier: "nb")) == .orderedAscending })
    }

    @Test func aWarningUnderBothNumbersIsListedOnceAndKeepsItsSource() async throws {
        let made = try await brief(.oslo, [.metWarnings]) { _, _ in rss(item("Ice, yellow level, Parts of Eastern Norway")) }
        #expect(made.news.count == 1 && made.news[0].address == BriefSource.metWarnings.url && made.news[0].topic == .officialWarnings)
        #expect(made.noWarningsFrom == nil && made.county == .oslo)
    }

    @Test(arguments: [
        ("Oransje varsel om flomfare på deler av Østlandet", true), ("Mye regn i Telemark og vest for Oslo", true), ("Høy vannstand i Oslofjorden", true),
        ("Tørt i deler av Sør-Norge", true), ("Fare for skred i hele landet", true), ("Usikker is i Noreg", true),
        // Names no place, so it can be for everyone.
        ("Kritisk svekket is i lavlandet i jula", true),
        ("Varsel om skred for Nordland og Troms", false), ("Flom på Vestlandet", false), ("Snøskred i Nord-Norge", false), ("Jordskred i Vestland og Rogaland", false),
    ])
    func filtersVarsomByThePlacesItNames(_ title: String, _ isKept: Bool) async throws {
        let made = try await brief(.oslo, [Self.varsom]) { _, _ in rss(item(title)) }
        #expect(made.news.count == (isKept ? 1 : 0) && made.warningsElsewhere == (isKept ? nil : 1) && made.warningsLeftOut == nil)
        #expect(try await brief(nil, [Self.varsom]) { _, _ in rss(item(title)) }.news.count == 1)
    }

    @Test func westernPlacesAreNotMixedUp() {
        #expect(County.rogaland.isMeant(in: "Flom på Vestlandet") && !County.rogaland.isMeant(in: "Flom i Vestland"))
        #expect(County.troms.isMeant(in: "Skred ved Tromsø") && !County.troms.isMeant(in: "Tørt i Sør-Norge"))
        #expect(County.agder.isMeant(in: "Regn i Aust-Agder") && County.trondelag.isMeant(in: "Regn i Midt-Norge"))
    }

    @Test func noWarningsAndAFailureLookDifferent() async throws {
        let quiet = try await brief(.oslo) { _, _ in rss("") }
        let line = try #require(BriefScreen(quiet, language: .english).noAlerts)
        #expect(line.contains("Oslo") && line.contains("MET Norway") && line.contains("Varsom") && quiet.problems.isEmpty)
        // One list that could not be read is enough, also only one of the two for Oslo.
        for failing in ["county=03&", "county=3&", "varsom"] {
            let failed = try await brief(.oslo) { url, _ in
                if url.absoluteString.contains(failing) { throw FeedError.noConnection }
                return rss("")
            }
            #expect(BriefScreen(failed, language: .english).noAlerts == nil && failed.problems.count == 1)
            // It is said where the warnings are.
            let screen = BriefScreen(failed, language: .english)
            #expect(screen.alertProblems == failed.problems && screen.problems.isEmpty)
        }
        #expect(BriefScreen(try await brief(nil) { _, _ in rss("") }, language: .english).noAlerts == nil)
        #expect(BriefScreen(try await brief(.oslo, []) { _, _ in rss("") }, language: .english).noAlerts == nil)
    }

    @Test func aWarningWithoutATitleIsNotLost() async throws {
        let made = try await brief(.oslo, [Self.varsom]) { _, _ in rss("<item><description>&lt;p&gt;Flom i Oslo&lt;/p&gt;&lt;p&gt;Mer&lt;/p&gt;</description></item>") }
        #expect(made.news.map(\.title) == ["Flom i Oslo"] && made.noWarningsFrom == nil)
    }

    @Test func hiddenCharactersDoNotHideAPlace() async throws {
        let made = try await brief(.oslo, [Self.varsom]) { _, _ in rss(item("Flom i Nordland og Øst\u{AD}landet") + item("Skred i Nordland og Os\u{200B}lo")) }
        #expect(made.news.count == 2 && made.warningsElsewhere == nil)
    }

    @Test func settingsWithoutACountyStillLoad() throws {
        let old = #"{"schedule":{"isOn":true,"hour":7,"minute":30},"chosen":[],"added":[],"language":"english"}"#
        var contents = try JSONDecoder().decode(BriefStore.Contents.self, from: Data(old.utf8))
        #expect(contents.county == nil && contents.schedule.isOn)
        contents.county = .oslo
        #expect(try JSONDecoder().decode(BriefStore.Contents.self, from: JSONEncoder().encode(contents)) == contents)
    }
}

@Suite struct NewsRegionTests {
    private static let nrk = "https://www.nrk.no/toppsaker.rss"

    private func region(_ title: String, _ text: String? = nil, _ categories: [String] = [], link: String? = nil, source: String = nrk) -> NewsRegion {
        .of(title: title, text: text, categories: categories, link: link.flatMap { URL(string: $0) }, source: URL(string: source))
    }

    @Test(arguments: [
        ("Brann i Bergen", .norway), ("Oslos nye tunnel", .norway), ("Statsministeren i Stockholm", .sweden), ("Svensk avis kjøpt opp", .sweden),
        ("Streik i København", .denmark), ("Finlands president om missilet", .finland), ("Vulkanutbrudd på Island", .iceland),
        ("Stort jordskjelv i Japan", .world), ("Trump truer igjen", .world),
        // Two countries: Norway wins, then the neighbour named first, then the world.
        ("Norge og Japan signerer avtale", .norway), ("Danmark og Sverige enige", .denmark), ("Sverige og Danmark enige", .sweden), ("Russland advarer Finland", .finland),
        // No place at all stays with the publisher, and a word inside another one is not a place.
        ("Slik lager du julemiddagen", .norway), ("Sverigesen vant", .norway),
        // Also a part of Oslo.
        ("Restaurant på Grønland stengt", .norway),
    ] as [(String, NewsRegion)])
    func namesDecide(_ title: String, _ expected: NewsRegion) {
        #expect(region(title) == expected)
    }

    @Test func theSectionComesBeforeForeignNames() {
        #expect(region("Trump-tilhenger dømt", nil, ["Innenriks"]) == .norway)
        #expect(region("Trump-tilhenger dømt", link: "https://www.vg.no/nyheter/innenriks/i/a/b") == .norway)
        #expect(region("Ny regjering på plass", nil, ["Utenriks"]) == .world)
        #expect(region("Ny regjering på plass", link: "https://www.aftenposten.no/verden/i/a/b") == .world)
        // A Norwegian or Nordic name still counts in the foreign section.
        #expect(region("Nordmann funnet", nil, ["Utenriks"]) == .norway)
        #expect(region("Valg på Grønland", nil, ["Utenriks"]) == .greenland)
    }

    @Test func aSourceAboutOneCountryAlwaysHasThatCountry() {
        for (source, country) in BriefSource.aboutOneCountry { #expect(region("Trump in Norway", source: source.absoluteString) == country) }
        #expect(BriefSource.nordic.allSatisfy { NewsRegion.neighbours.contains(BriefSource.aboutOneCountry[$0.url] ?? .world) })
    }

    @Test func anAddedFeedIsJudgedByItsAddress() {
        for (end, country) in [("no", NewsRegion.norway), ("se", .sweden), ("dk", .denmark), ("fi", .finland), ("is", .iceland), ("gl", .greenland), ("fo", .faroeIslands), ("com", .world)] {
            #expect(region("Nothing named", source: "https://feed.example.\(end)/rss") == country)
        }
        #expect(region("An island in the sun", source: "https://feed.example.com/rss") == .world)
        #expect(region("Fire in Oslo", source: "https://feed.example.com/rss") == .norway)
    }

    @Test func readsTheCategoriesOfBothFormats() throws {
        let feed = try FeedParser.feed(in: rss("<item><title>A</title><category>Innenriks</category><category><![CDATA[Oslo & omegn]]></category></item>"), limit: 5)
        let found = feed.items.first?.categories ?? []
        #expect(found == ["Innenriks", "Oslo & omegn"], "\(found)")
        let atom = try FeedParser.feed(in: Data(#"<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>A</title><category term="Utenriks"/></entry></feed>"#.utf8), limit: 5)
        #expect(atom.items.first?.categories == ["Utenriks"])
    }
}

@Suite struct NewsSectionTests {
    private func section(_ title: String, _ text: String? = nil, _ categories: [String] = [], link: String? = nil, source: String = "https://www.nrk.no/toppsaker.rss") -> NewsSection? {
        .of(title: title, text: text, categories: categories, link: link.flatMap(URL.init), source: URL(string: source))
    }

    @Test(arguments: [
        ("Mann siktet for ran av butikk", NewsSection.crime), ("To skadd i brann i Storvik", .crime), ("Snø og glatte veier i helgen", .weather),
        ("Bussene står stille", .weather), ("Statsministeren møter partilederne", .politics), ("Ny skole i Storvik", .politics),
        ("Renten opp igjen", .money), ("Butikkjeden er konkurs", .money), ("Fastlegen har ikke tid", .health), ("Forskere fant sjelden sopp", .health),
        ("Keeperen ble helt i kampen", .sport), ("Ny roman om fjellet", .culture), ("Slik pynter de treet til jul", .culture),
        ("Politiet stengte veien etter ulykke", .crime), ("Police arrest two men", .crime),
    ])
    func wordsDecide(_ title: String, _ expected: NewsSection) { #expect(section(title) == expected) }

    /// Each one starts like a word of a section and means something else.
    @Test(arguments: [
        ("Regningen kom på mandag", NewsSection.weather), ("Tiltak for regnskogen", .weather), ("Skreddersydd dress til alle", .weather),
        ("Stormakter møtes", .weather), ("Gjengjeldelse er ventet", .crime), ("Skjøteledninger til salgs", .crime), ("Prinsippet er enkelt", .culture),
        ("Realiteten er en annen", .culture), ("Børsten er byttet ut", .money), ("Pensjonisten fant en hval", .money),
    ])
    func anotherWordWithTheSameStartIsNotMeant(_ title: String, _ wrong: NewsSection) { #expect(section(title) != wrong) }

    @Test func theEndOfAJoinedWordCounts() {
        #expect(section("Juletrafikken over fjellet") == .weather)
        #expect(section("Jobber i kvinnefengsel") == .crime)
        #expect(section("Flere skolebranner i Storvik") == .crime)
    }

    /// News about anything quotes a researcher, and an accident ends at a hospital.
    @Test func aWordInPassingDoesNotDecide() {
        #expect(section("Ny president i Storvik", "Et eksperiment, mener forsker.") == .politics)
        #expect(section("Bil hamna i fjorden", "Éin person vart frakta til sjukehus.") == .crime)
    }

    @Test func thePublisherComesFirst() {
        #expect(section("Politiet fikk snø i hatten") != .sport)
        #expect(section("Politiet fikk snø i hatten", link: "https://a.example/sport/i/abc/politiet") == .sport)
        #expect(section("Politiet fikk snø i hatten", nil, ["Nyheter; Kultur"]) == .culture)
        // A story is not in the section that only its own address names.
        #expect(section("Uten ord", link: "https://a.example/nyheter/i/sport") == nil)
        #expect(section("Politiet i kamp", source: "https://e24.no/rss") == .money)
        #expect(section("Uten ord", link: "https://a.example/debatt/i/abc") == .politics)
    }

    @Test func theTitleSaysMoreThanTheText() {
        #expect(section("Fotballaget vant", "Politiet passet på.") == .sport)
        #expect(section("Uten ord", "Politiet passet på.") == .crime)
        #expect(section("Uten ord", "Uten mening") == nil)
    }

    @Test func aHostileFeedIsPlacedQuickly() {
        let long = String(repeating: "kamp mål ", count: 100_000)
        #expect(ContinuousClock().measure { _ = section(long, long, Array(repeating: long, count: 1000)) } < .seconds(1))
    }
}

@Suite struct NordicScreenTests {
    private func brief(_ lines: [(String, NewsRegion?, NewsTopic?)]) -> Brief {
        var brief = Brief(date: .now)
        brief.news = lines.enumerated().map { index, entry in
            var line = NewsLine(title: entry.0, text: "Tekst", source: "S\(index % 3)", link: nil, topic: entry.2)
            line.date = .now - Double(index + 1) * 60
            line.region = entry.1
            return line
        }
        return brief
    }

    @Test func norwayIsInFrontAndNothingIsLost() {
        let regions: [NewsRegion] = [.world, .sweden, .norway, .sweden, .finland, .world, .denmark, .norway, .iceland, .greenland]
        let all = brief((0..<60).map { ("Sak\($0) ord\($0)abc", regions[$0 % 10], $0 % 4 == 0 ? .health : nil) } + [("Gale Force, A5", nil, .officialWarnings)])
        let screen = BriefScreen(all, language: .original, area: .nordic)
        #expect(screen.lead.map { all.news[$0.id].region == .norway && $0.country == nil } == true)
        #expect(screen.stories.map(\.id) == [.section(.nordic), .section(.world), .section(.more)] && screen.stories.map(\.stories.count) == [36, 12, 12])
        #expect(screen.stories[0].stories.allSatisfy { $0.country != nil } && screen.stories[2].stories.allSatisfy { all.news[$0.id].region == .norway })
        #expect(screen.storyCount == 60 && screen.alertCount == 1)
        #expect((screen.alerts + screen.stories).flatMap(\.stories).map(\.id).sorted() == Array(all.news.indices))
        // Without a preference, the neighbours are not apart.
        #expect(BriefScreen(all, language: .original).stories.map(\.id) == [.section(.world), .section(.more)])
    }

    @Test func oneCountryCanFillTheSectionAndItCanBeEmpty() {
        let swedish = BriefScreen(brief((0..<6).map { ("Sak\($0) ord\($0)abc", .sweden, nil) }), language: .original, area: .nordic)
        #expect(swedish.stories.map(\.card.count) == [3] && swedish.lead == nil && swedish.storyCount == 6)
        let none = BriefScreen(brief([("Brann i Bergen", .norway, nil), ("Valg i Japan", .world, nil)]), language: .original, area: .nordic)
        #expect(none.lead?.id == 0 && none.stories.map(\.id) == [.section(.world), .section(.more)])
        let onlyWorld = BriefScreen(brief([("Valg i Japan", .world, nil)]), language: .original, area: .nordic)
        #expect(onlyWorld.lead == nil && onlyWorld.storyCount == 1)
    }

    @Test func oneEventIsNotShownForTwoCountries() {
        let all = brief([("Missil skutt ned nær Kotka", .norway, nil), ("Missil funnet ved Kotka", .finland, nil), ("Ny bro åpnet", .finland, nil),
                         ("Skolen får tak", .finland, nil), ("Isen er trygg", .finland, nil)])
        #expect(BriefScreen(all, language: .original, area: .nordic).stories.first?.card.map(\.id) == [2, 3, 4])
    }

    /// No shared word in the first two titles, but the third has words of both.
    @Test func aThirdTitleShowsThatTwoAreAboutOneEvent() {
        let all = brief([("Pasientdata lekket fra Helsenorge", .norway, nil), ("Hackere angrep leverandør natt", .norway, nil),
                         ("Hackere angrep leverandør: Pasientdata fra Helsenorge", .norway, nil), ("Ny bro åpnet", .norway, nil)])
        let overview = BriefOverview(all)
        #expect(overview.lead == 0 && overview.cards.first?.shown == [3, 1, 2])
    }

    @Test func theMakerSetsTheRegionButNotForWarnings() async throws {
        let news = BriefSource.norwegian.first { $0.name == "NRK" }!, warnings = BriefSource.warnings[0]
        let made = try await BriefMaker(sources: [news, warnings], load: { url, _ in rss(item(url == news.url ? "Valg i Japan" : "Snow, yellow level, East")) }).make()
        #expect(made.news.first { $0.topic != .officialWarnings }?.region == .world)
        #expect(made.news.first { $0.topic != .officialWarnings }?.subject == .politics)
        #expect(made.news.filter { $0.topic == .officialWarnings }.allSatisfy { $0.region == nil && $0.subject == nil })
    }

    @Test func anOldBriefAndOldSettingsStillWork() throws {
        var old = brief([("Valg i Japan", nil, nil), ("Brann i Bergen", nil, nil)])
        for index in old.news.indices { old.news[index].address = URL(string: "https://www.nrk.no/toppsaker.rss") }
        let screen = BriefScreen(old, language: .original, area: .nordic)
        #expect(screen.stories.map(\.id) == [.section(.world), .section(.more)] && screen.lead?.id == 1)
        old.putInSections()
        #expect(old.news.map(\.subject) == [.politics, .crime])
        #expect(BriefScreen(old, language: .original, area: .nordic).stories.map(\.id) == [.section(.crime), .section(.world)])
        let saved = #"{"schedule":{"isOn":true,"hour":7,"minute":30},"chosen":[],"added":[],"language":"english"}"#
        var contents = try JSONDecoder().decode(BriefStore.Contents.self, from: Data(saved.utf8))
        #expect(contents.area == nil && contents.translatesNRK == nil && contents.schedule.isOn)
        contents.area = .nordic
        contents.translatesNRK = true
        #expect(try JSONDecoder().decode(BriefStore.Contents.self, from: JSONEncoder().encode(contents)) == contents)
    }
}

@Suite struct NewsGroupTests {
    private func line(_ title: String, _ text: String, _ source: String = "A", isNorwegian: Bool = true) -> NewsLine {
        var line = NewsLine(title: title, text: text, source: source, link: nil, topic: nil)
        line.isNorwegian = isNorwegian
        return line
    }

    /// Other news of the day, because how rare a word is decides.
    private var others: [NewsLine] {
        [("Skolen får nytt tak", "Elevene kan flytte tilbake til våren."), ("Laget vant kampen", "Keeperen ble matchvinner på bortebane."),
         ("Prisen på kaffe øker", "Dårlige avlinger får skylden."), ("Ny bok om fjellvandring", "Forfatteren gikk hele kysten."),
         ("Museet utvider utstillingen", "Gjestene får se flere malerier."), ("Festivalen avlyses", "Arrangøren mangler penger."),
         ("Forskere fant sjelden sopp", "Den vokser bare i gammel skog."), ("Bonden høstet rekordstore gulrøtter", "Sommeren var varm og fuktig.")]
            .map { line($0.0, $0.1, "Other") }
    }

    /// Joined words, other forms of a word, the other written Norwegian, and two reports that are only like a third one.
    @Test func putsReportsOfOneEventTogether() {
        let news = [
            line("Bilbrann ved politistasjon i Storvik", "To biler sto i brann i nærheten av en politistasjon på Nordberget i Storvik."),
            line("Brann i to biler ved politistasjon", "Det har brent i to kjøretøy ved politistasjonen på Nordberget i Storvik.", "B"),
            line("En person omkommet i boligbrann på Sundøya", "En person er bekreftet omkommet i en brann i en flermannsbolig i Elvenes på Sundøya."),
            line("Ein person omkom i bustadbrann", "Ein person er stadfesta omkomen i ein brann på Sundøya.", "B"),
            line("Én omkom i boligbrann på Sundøya", "De pårørende er varslet etter brannen i Elvenes.", "C"),
        ] + others
        #expect(NewsGroups.leaders(in: news) == [1: 0, 3: 2, 4: 2])
    }

    /// One is in the other written form of Norwegian, and says nearly nothing in the same letters.
    @Test func readsBothFormsOfNorwegian() {
        #expect(NewsGroups.inOneSpelling("hamna") == NewsGroups.inOneSpelling("havna"))
        #expect(NewsGroups.inOneSpelling("alvorleg") == "alvorlig" && NewsGroups.inOneSpelling("sjukehus") == "sykehus")
        let news = [line("Bil hamna i fjorden – alvorleg tilstand for ein person", "Ein person vart frakta til sjukehus i helikopter frå Storvik."),
                    line("Mann alvorlig skadet etter at bil havnet i vannet", "En bil kjørte i fjorden i Storvik. Føreren er fløyet til sykehus.", "B")] + others
        #expect(NewsGroups.leaders(in: news) == [1: 0])
    }

    /// Reports of one match share little more than the name of the team.
    @Test func aRareNameInSportIsOneMatch() {
        func sport(_ title: String, _ text: String, _ source: String, hours: Double = 0, _ subject: NewsSection? = .sport) -> NewsLine {
            var line = line(title, text, source)
            (line.subject, line.date) = (subject, Date(timeIntervalSince1970: 1_800_000_000 + hours * 3600))
            return line
        }
        let first = sport("Freste mot dommeren da Storvik snublet", "Treneren var misfornøyd.", "A", nil)
        let second = sport("Storvik-smell på bortebane: – Hva har skjedd?", "En assist var ikke nok mot bunnlaget.", "B", hours: 2)
        #expect(NewsGroups.leaders(in: [first, second] + others) == [1: 0])
        // Another day, or no sport.
        #expect(NewsGroups.leaders(in: [first, sport(second.title, second.text!, "B", hours: 30)] + others).isEmpty)
        #expect(NewsGroups.leaders(in: [first, sport(second.title, second.text!, "B", hours: 2, .crime)] + others).isEmpty)
        // Two athletes with one first name.
        #expect(NewsGroups.leaders(in: [sport("Skirennet i dag vant Fredrik Aas", "Han jublet foran publikum i bakken hjemme.", "A"),
                                          sport("Tennisfinalen tapte Fredrik Moe", "Skuffet spiller fikk trøst av familien sin.", "B")] + others).isEmpty)
    }

    /// Two fires, and two events of the same kind.
    @Test func keepsOtherEventsApart() {
        let news = [
            line("Flere døde i brann på sykehjem i Brasil", "Minst 13 døde og flere ble skadd."), line("En person omkom i boligbrann på Sundøya", "De pårørende er varslet.", "B"),
            line("Ranet på Torget", "En person ble ranet i formiddag.", "C"), line("Ranet i Parkveien", "To gutter ble truet med kniv.", "D"),
        ] + others
        #expect(NewsGroups.leaders(in: news).isEmpty)
    }

    @Test func comparesATranslationWithAnEnglishReport() {
        var norwegian = line("Knølhvaler svømte i havna", "Folk strømmet til kaia i Storvik.")
        let english = line("Humpback whales swimming in the harbour", "People came to the quay in Storvik to see the whales.", "E", isNorwegian: false)
        #expect(NewsGroups.leaders(in: [norwegian, english] + others).isEmpty)
        norwegian.english = TranslatedText(title: "Humpback whales swam in the harbour", text: "People flocked to the quay in Storvik.")
        #expect(NewsGroups.leaders(in: [norwegian, english] + others) == [1: 0])
    }

    @Test func warningsAreNeverPutTogether() {
        var first = line("Kraftig snø, oransje nivå, Storvik", "Det kommer mye snø i Storvik i kveld."), second = line("Kraftig snø, oransje nivå, Sundøya", "Det kommer mye snø på Sundøya i kveld.")
        (first.topic, second.topic) = (.officialWarnings, .officialWarnings)
        #expect(NewsGroups.leaders(in: [first, second] + others).isEmpty)
    }

    @Test func oneEventTakesOnePlaceAndLosesNothing() {
        var brief = Brief(date: .now)
        brief.news = [line("Bilbrann ved politistasjon i Storvik", "To biler sto i brann i nærheten av en politistasjon på Nordberget i Storvik."),
                      line("Brann i to biler ved politistasjon", "Det har brent i to kjøretøy ved politistasjonen på Nordberget i Storvik.", "B")] + others
        brief.putReportsTogether()
        let screen = BriefScreen(brief, language: .original), all = screen.stories.flatMap(\.stories)
        #expect(all.count == 9 && screen.storyCount == 9)
        #expect(all.first { $0.id == 0 }?.more.map(\.id) == [1] && all.first { $0.id == 0 }?.sources == ["A", "B"])
        #expect(screen.lead?.id == 0 && !screen.stories.flatMap(\.card).contains { $0.id < 2 })
        #expect(screen.stories.flatMap(\.stories).first { $0.id == 0 }?.others.isEmpty == true)
        brief.news[1].others = [Report(title: "Bilbrann", text: nil, source: "C")]
        #expect(BriefScreen(brief, language: .original).stories.flatMap(\.stories).first { $0.id == 0 }?.others.count == 1)
        // Two reports of one source are not several sources.
        (brief.news[1].source, brief.news[1].others) = ("A", nil)
        #expect(BriefScreen(brief, language: .original).stories.flatMap(\.stories).count == 9)
        // A damaged file can name any place.
        for place in [-1, 99, 1] {
            brief.news[1].under = place
            #expect(BriefScreen(brief, language: .original).stories.flatMap(\.stories).count <= 10)
        }
    }

    @Test func manyStoriesAreComparedQuickly() {
        let text = String(repeating: "samme lange tekst igjen og igjen ", count: 100)
        let took = ContinuousClock().measure { _ = NewsGroups.leaders(in: (0..<2000).map { line("Samme tittel \($0)", text) }) }
        #expect(took < .seconds(5))
    }

    @Test(arguments: [
        ("https://www.a.example/x/1?utm_medium=rss", "https://a.example/x/1/", true), ("https://a.example/x?id=1", "https://a.example/x?id=2", false),
        ("https://a.example/x#top", "http://a.example/x", true), ("https://a.example/1", "https://b.example/1", false),
    ]) func knowsTheSameArticle(_ one: String, _ other: String, _ isSame: Bool) {
        #expect((ArticleLink.key(URL(string: one)) == ArticleLink.key(URL(string: other))) == isSame)
    }

    @Test(arguments: ["https://a.example", "https://a.example/", "https://a.example/?utm_source=rss"]) func aFrontPageIsNoArticle(_ link: String) {
        #expect(ArticleLink.key(URL(string: link)) == nil && ArticleLink.key(nil) == nil)
    }
}

@Suite struct BriefMemoryTests {
    private struct Day: BriefDay {
        func events(on day: Date) async -> [Brief.Event]? { [] }
        func reminders(on day: Date) async -> [Brief.Reminder]? { [] }
    }
    private let monday = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 8))!
    private let one = BriefSource(name: "One", url: URL(string: "https://one.example/feed")!), two = BriefSource(name: "Two", url: URL(string: "https://two.example/feed")!)
    private func day(_ number: Int, hour: Int = 0) -> Date { Calendar.current.date(byAdding: .hour, value: number * 24 + hour, to: monday)! }
    /// Without a date, as in feeds that keep a story for days.
    private func story(_ title: String, _ path: String, _ text: String = "Kort tekst.") -> String {
        "<item><title>\(title)</title><description>\(text)</description><link>https://one.example/\(path)</link></item>"
    }
    private func make(_ memory: inout BriefMemory, _ now: Date, _ feeds: [URL: String], isRead: Bool = true) async throws -> Brief {
        let (brief, leftOut) = try await BriefMaker(sources: [one, two].filter { feeds[$0.url] != nil } + BriefSource.warnings.filter { feeds[$0.url] != nil },
                                                    load: { url, _ in rss(feeds[url] ?? "") }, day: Day()).make(now: now, without: memory)
        memory.add(brief, leftOut: leftOut)
        if isRead { _ = memory.markRead(brief) }
        return brief
    }

    @Test func aStoryComesOnceAndNotAgainOnTheThirdDay() async throws {
        var memory = BriefMemory()
        let old = story("Gammel sak om brua", "bru")
        #expect(try await make(&memory, monday, [one.url: old]).news.count == 1)
        for number in 1...12 {
            let brief = try await make(&memory, day(number), [one.url: old + story("Ny sak \(number)", "ny\(number)")])
            #expect(brief.news.map(\.title) == ["Ny sak \(number)"] && brief.earlierLeftOut == 1, "day \(number)")
            #expect(BriefScreen(brief, language: .original).earlierLeftOut == 1)
        }
        // Forgotten a week after a feed had it last.
        #expect(memory.stories.contains { $0.link == "one.example/bru" } && !memory.stories.contains { $0.link == "one.example/ny1" })
    }

    @Test func madeAgainOnTheSameDayItKeepsItsStories() async throws {
        var memory = BriefMemory()
        let feeds = [one.url: story("Sak en", "1") + story("Sak to", "2")]
        for hour in [0, 3, 9] {
            let brief = try await make(&memory, day(0, hour: hour), feeds)
            #expect(brief.news.count == 2 && brief.earlierLeftOut == nil)
        }
        #expect(try await make(&memory, day(1), feeds).news.isEmpty)
        // Also when all of it was left out.
        #expect(try await make(&memory, day(1, hour: 5), feeds).earlierLeftOut == 2)
    }

    @Test func aBriefThatNobodySawIsNotRead() async throws {
        var memory = BriefMemory()
        let feeds = [one.url: story("Sak en", "1")]
        _ = try await make(&memory, monday, feeds, isRead: false)
        #expect(try await make(&memory, day(1), feeds).news.count == 1)
        #expect(try await make(&memory, day(2), feeds).news.isEmpty)
    }

    @Test func knowsAnEditedTitleAndTheSameStoryElsewhereButNotNewsAboutIt() async throws {
        var memory = BriefMemory()
        let text = "Fjellbanen stenges hele helgen fordi skinnene ved Storvik må byttes, opplyser direktøren"
        _ = try await make(&memory, monday, [one.url: story("Fjellbanen stenges hele helgen", "bane", text)])
        func other(_ title: String, _ text: String) -> String { "<item><title>\(title)</title><description>\(text)</description><link>https://two.example/x\(title.count)</link></item>" }
        let brief = try await make(&memory, day(1), [
            one.url: story("Nå er Fjellbanen åpen igjen", "bane?utm_source=rss", "Helt ny tekst.") + story("Fjellbanen stenges hele helgen", "bane2", "Samme tittel, ny artikkel."),
            two.url: other("Fjellbanen stenges hele helgen", "Kort.") + other("Direktøren: Fjellbanen stenges hele helgen", text) + other("Reisende raser etter at Fjellbanen ble stengt", "Mange kom for sent til hytta."),
        ])
        #expect(brief.news.map(\.title) == ["Fjellbanen stenges hele helgen", "Reisende raser etter at Fjellbanen ble stengt"])
        #expect(brief.earlierLeftOut == 3)
    }

    @Test func warningsStay() async throws {
        var memory = BriefMemory()
        let source = BriefSource.warnings[1], feeds = [source.url: story("Snøskred, oransje nivå, Storvik", "skred")]
        for number in 0...2 { #expect(try await make(&memory, day(number), feeds).news.count == 1) }
        #expect(memory.stories.isEmpty)
    }

    @Test func isSavedApartAndSurvivesADamagedFile() throws {
        let store = BriefStore(directory: .temporaryDirectory.appending(path: UUID().uuidString)), file = store.directory.appending(path: "seen.json")
        defer { try? FileManager.default.removeItem(at: store.directory) }
        #expect(store.loadMemory() == nil)
        var brief = Brief(date: monday), memory = BriefMemory()
        brief.news = [NewsLine(title: "Sak", text: nil, source: "One", link: nil, topic: nil)]
        memory.add(brief)
        #expect(memory.markRead(brief) && !memory.markRead(brief))
        try store.save(memory)
        #expect(store.loadMemory() == memory)
        #expect(try FileManager.default.attributesOfItem(atPath: store.directory.path)[.posixPermissions] as? Int == 0o700)
        try Data("{\"stories\":[{}".utf8).write(to: file)
        #expect(store.loadMemory() == nil)
        try store.save(BriefMemory?.none)
        try store.save(BriefMemory?.none)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
