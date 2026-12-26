import Foundation

/// The part of the brief a story is in. Every story has exactly one, in the order of the page.
public enum NewsSection: String, Codable, Sendable, CaseIterable {
    case crime, weather, politics, money, health, sport, culture
    /// By place, see `NewsRegion`: the neighbours only when the user asked for Nordic news.
    case nordic, world
    /// Nothing tells what it is about.
    case more

    /// What a story can be about. The others are chosen by place, or by nothing.
    static let subjects: [NewsSection] = [.crime, .weather, .politics, .money, .health, .sport, .culture]

    /// First what the publisher says, then the words. A wrong section costs little, because every story stays on the page.
    /// `categories` are the publisher's own words, and `topic` is what `NewsTopic` found in the title.
    static func of(title: String, text: String?, categories: [String] = [], link: URL?, source: URL?, topic: NewsTopic? = nil) -> NewsSection? {
        if let source, let fixed = aboutOneSubject[source] { return fixed }
        let path = link.map { $0.pathComponents.dropFirst().dropLast().prefix(3).map { $0.lowercased() } } ?? []
        let tags = categories.prefix(maxTags).flatMap { $0.limited(to: 200).lowercased().split { ",;/".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) } }
        for name in path + tags { if let section = sections[name] { return section } }

        var points: [NewsSection: Int] = [:]
        // A subject that the publisher chose says more than a word in the text, and the title more than the text below it.
        for (words, weight) in [(tags.prefix(maxTags).joined(separator: " . "), 3), (title, 3), (text ?? "", 1)] {
            let words = words.limited(to: maxText).precomposedStringWithCanonicalMapping
            for (section, rule) in rules { points[section, default: 0] += min(rule.numberOfMatches(in: words, range: NSRange(words.startIndex..., in: words)), 3) * weight }
        }
        // At Christmas nearly everything mentions it, so it only decides when nothing else does.
        if title.contains(#/(?i)\b(jul|christmas)/#) || tags.contains("jul") { points[.culture, default: 0] += 1 }
        if let topic, let section = sectionOf[topic] { points[section, default: 0] += 2 }
        // With the same points, the first one on the page.
        if let best = subjects.max(by: { points[$0, default: 0] < points[$1, default: 0] || (points[$0, default: 0] == points[$1, default: 0] && order($0) > order($1)) }),
           points[best, default: 0] > 0 { return best }
        return path.contains(where: opinion.contains) || tags.contains(where: opinion.contains) ? .politics : nil
    }

    private static func order(_ section: NewsSection) -> Int { subjects.firstIndex(of: section) ?? subjects.count }
    private static let maxText = 600, maxTags = 20

    private static let aboutOneSubject: [URL: NewsSection] = {
        let hosts: [(String, NewsSection)] = [
            ("e24.no", .money), ("frifagbevegelse.no", .money), ("norges-bank.no", .money), ("skatteetaten.no", .money), ("forbrukerradet.no", .money),
            ("forskning.no", .health), ("sciencenorway.no", .health), ("khrono.no", .health), ("fhi.no", .health),
            ("vegvesen.no", .weather), ("dsb.no", .weather),
        ]
        return Dictionary(BriefSource.known.compactMap { source in
            let host = WebLoader.host(source.url) ?? ""
            return hosts.first { host == $0.0 || host.hasSuffix("." + $0.0) }.map { (source.url, $0.1) }
        }) { first, _ in first }
    }()

    /// Sections of the publishers that say it all, from the start of the path or a category.
    private static let sections: [String: NewsSection] = {
        let names: [NewsSection: String] = [
            .crime: "krim|crime",
            .weather: "vaer|vær|weather|samferdsel",
            .politics: "politikk|politics|us-politics",
            .money: "okonomi|oekonomi|økonomi|naeringsliv|næringsliv|privatoekonomi|privatøkonomi|boers-og-finans|børs og finans|norsk-oekonomi|norsk økonomi|karriere-og-ledelse|karriere og ledelse|arbeidsliv|business|economy|money|markets",
            .health: "helse|health|science|vitenskap|teknologi|technology|environment",
            .sport: "sport|fotball|football|sports|sjakk|ishockey|langrenn|skiskyting|håndball",
            .culture: "rampelys|kultur|culture|kjendis|underholdning|entertainment|film|musikk|music|books|bøker|tv-serier|kongefamilien|lifestyle|arts",
        ]
        return Dictionary(names.flatMap { section, names in names.split(separator: "|").map { (String($0), section) } }) { first, _ in first }
    }()

    private static let opinion: Set<String> = ["debatt", "meninger", "kommentar", "leder", "kronikk", "norsk-debatt", "opinion", "opinions", "commentisfree"]

    private static let sectionOf: [NewsTopic: NewsSection] = [
        .weatherAndSafety: .weather, .transport: .weather, .pricesAndInterest: .money, .taxAndBenefits: .money, .powerAndEnergy: .money,
        .health: .health, .lawAndServices: .politics, .workAndSchool: .politics,
    ]

    /// Starts of words, in Norwegian (both written forms) and English.
    private static let rules: [(NewsSection, NSRegularExpression)] = [
        (.crime, """
            politi(et|mann|aksjon|jakt|patrulje)?\\b|police|siktet|sikta|tiltal|pågrep|varetekt|fengsl|fengsel|dømt|dømd|straffesak|tingrett|lagmannsrett|påtale|etterforsk
            drap|drept|drepen|myrd|voldt|vold\\b|valds|knivst|kniv\\b|skutt|skyting|skjøt|ran\\b|ranet|rana|raner|tyv|stjål|stjal|innbrudd|innbrot|bedrag|svindl|hærverk|knust
            narkotika|hasj|kokain|smugl|overgrep|terror|kriminal|gjeng|brann|brent|branner|ulykke|ulukke|kollisjon|frontkollisjon|massekollisjon|omkom|død i|døde i|døde etter|skadd|skadet|savnet|sakna|leteaksjon
            redningsaksjon|redningsarbeid|personskad|dataangrep|dataangrip|datainnbr|hacke|crash|killed|murder|arrest|stabb|fire at|jailed|forvaring|eksplosjon|evakuer|drukn
            """),
        (.weather, """
            vær(et|varsel|melding|fenomen)?\\b|været|snø|regn(?!skap|e)|storm|uvær|flom|skred|kuling|kulde|mildvær|minusgrad|plussgrad|temperatur|vinterføre|glatt|farevarsel|meteorolog
            trafikk(?!ulykk)|veiene|vegane|\\bE\\d+\\b|tog(et|ene|trafikk)?\\b|buss(en|er|ene)?\\b|trikk|fly(plass|avgang|trafikk|passasjer|reise|selskap)|ferge|ferje|tunnel|kolonnekjør|luftfart|strømbrudd|straumbrot|uten strøm|utan straum
            kjøreforhold|brøyte|skiføre|weather|storm|snow|flight|nordlys\\b|turisme|reiseliv
            """),
        (.politics, """
            regjering|statsminister|statsråd|minister|storting|partilede|partiet|ap\\b|høyre\\b|frp\\b|sv\\b|krf\\b|venstre\\b|senterparti|støre|listhaug|vedum|solberg|budsjettfor|statsbudsjett|valg(et|kamp|år)?\\b|kommune|ordfører|politisk|politikk
            asyl|innvandr|flyktning|udi\\b|beskyttelse i|forsvaret\\b|forsvars|nato|ambassad|diplomat|utenriks|krig(en)?\\b|våpenhvil|missil|partimåling|lederkamp|lov(forslag|endring)|høyesterett|skole|skule|barnehage|elever|barnevern|nav\\b|velferd|eldreomsorg|kirken?\\b
            government|parliament|election|minister|asylum|defence|defense|samfunn|demonstr|beredskap|datatilsyn|personvern|familie\\b|aleneforeldre
            """),
        (.money, """
            økonomi|kroner|milliard|million|prisen|priser|priskrig|dyrere|billig|rente|inflasjon|aksje|børs|fond\\b|sparer|sparing|lønn|løn\\b|arbeidsliv|arbeidsledig|jobb(en|er)?\\b|sjef(en)?\\b|ansatt|tilsett|permitter|konkurs|bedrift|selskapet|gründer|butikk|handel|salg|kjøpesenter|matvare
            bolig(marked|pris|lån)|skatt(?!ejakt)|avgift|strømpris|norgespris|nettleie|vipps|bank(en)?\\b|gull(et|pris)?\\b|forbruker|posten\\b|økonomisk|streik|fagforening|næring|investor|krypto|oljefond|equinor|business|econom|wage
            """),
        (.health, """
            helse|sykehus|sjukehus|lege(r|n|ne|vakt|middel|midler)?\\b|fastlege|pasient|medisin|sykdom|sjukdom|kreft|vaksin|smitte|influensa|virus|epidemi|diagnose|psykisk|demens|alzheimer|hjerte(infarkt)?\\b|apotek|ernæring|kosthold|trening\\b
            forsk(er|ere|ning|ing|ar|arar)|studie|universitet|vitenskap|klima|el niño|art(en|er)\\b|biologi|arkeolog|romfart|nasa\\b|planet|kunstig intelligens|\\bki\\b|\\bki-|openai|chatgpt|teknologi|health|hospital|research|scien|climate|natur(en)?\\b
            """),
        (.sport, """
            fotball|landslag|eliteserie|premier league|champions league|kamp(en|er)?\\b|seier|mål(et|scorer)?\\b(?=.*kamp)|trener(en)?\\b|spiller(en|e|ne)?\\b|vm\\b|em\\b|ol\\b|nm\\b|verdenscup|langrenn|skiskyt|hopprenn|skihopp|alpin|håndball|handball|ishockey|hockey|sjakk|tennis|golf|sykkelritt|friidrett|medalje|mester(skap|en)?\\b
            haaland|ødegaard|klæbo|warholm|ingebrigtsen|magnus carlsen|hovland|brann-|rosenborg|vålerenga|tour de ski|football|world cup|olympic|league|idrett|løpet\\b|cup(en)?\\b
            """),
        (.culture, """
            film(en|er)?\\b|tv-serie|serien?\\b|skuespill|artist|musikk|konsert|låt(a|en)?\\b|album|bok(a|en)?\\b|bøker|forfatter|roman(en)?\\b(?! \\()|teater|kunst(en|ner|nar|verk)?\\b|museum|museet|festival|kjendis|programleder|tv-profil|realit|podkast|humor|komedie|anmeldelse|terningkast
            kong(en|efamilien|ehuset)?\\b|kong har|kong haa|kong cha|dronning|prins|slott|tradisjon|hyggelige historier|gudstjeneste|influenser|influencer|gjenbruk|oppskrift|friluftsliv
            culture|movie|music|royal|king|queen|kåret til årets|sex-og-samliv|parforhold|kjæreste|bryllup
            """),
    ].map { section, words in
        let list = words.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "|")
        // Built only from the lists above.
        return (section, try! NSRegularExpression(pattern: "(?i)(?<![\\p{L}\\p{N}])(?:\(list))"))
    }
}

extension Brief {
    /// For a brief saved by a version without sections. The publisher's categories were not kept, so more is decided by words.
    public mutating func putInSections() {
        guard news.allSatisfy({ $0.subject == nil }) else { return }
        for index in news.indices where news[index].topic != .officialWarnings {
            let line = news[index]
            news[index].subject = .of(title: line.title, text: line.text, link: line.link, source: line.address, topic: line.topic)
        }
    }
}
