import Foundation

/// What the news of a brief is about.
public enum NewsArea: String, Codable, Sendable, CaseIterable {
    case everywhere
    /// Norway first, then the other Nordic countries. The rest gets a page of its own.
    case nordic
}

/// Where a story takes place, chosen by plain rules: first the source, then its section, then the names in the story.
public enum NewsRegion: String, Codable, Sendable, CaseIterable {
    case norway, sweden, denmark, finland, iceland, greenland, faroeIslands, world

    /// The Nordic countries other than Norway, in the order in which they are shown.
    static let neighbours: [NewsRegion] = [.sweden, .denmark, .finland, .iceland, .greenland, .faroeIslands]

    public var name: String {
        switch self {
        case .norway: String(localized: "Norway")
        case .sweden: String(localized: "Sweden")
        case .denmark: String(localized: "Denmark")
        case .finland: String(localized: "Finland")
        case .iceland: String(localized: "Iceland")
        case .greenland: String(localized: "Greenland")
        case .faroeIslands: String(localized: "Faroe Islands")
        case .world: String(localized: "World")
        }
    }

    /// `categories` are the publisher's own words for the section or the subject.
    static func of(title: String, text: String?, categories: [String] = [], link: URL?, source: URL?) -> NewsRegion {
        if let fixed = BriefSource.aboutOneCountry[source ?? unknown] { return fixed }
        let home = home(of: source)
        let section = section(categories, link)
        if section == .home, home != .world { return home }
        let words = ([title, text.map { $0.limited(to: maxText) } ?? ""] + categories).joined(separator: " . ")
            .limited(to: 3 * maxText).precomposedStringWithCanonicalMapping
        let isNorwegian = home == .norway && !BriefSource.englishAboutTheNorth.contains { $0.url == source }
        if PlaceNames.norway.isIn(words) { return .norway }
        // The country that is named first.
        var named = neighbours.compactMap { region in PlaceNames.neighbours[region]?.first(in: words).map { (region, $0) } }
        // "Island" is Iceland only in Norwegian.
        if isNorwegian, let place = PlaceNames.islandInNorwegian.first(in: words) { named.append((.iceland, place)) }
        // Grønland is also a part of Oslo, so in Norway the name alone does not say enough.
        if !isNorwegian || section == .abroad, let place = PlaceNames.grønland.first(in: words) { named.append((.greenland, place)) }
        if let first = named.min(by: { $0.1 < $1.1 }) { return first.0 }
        if section == .abroad || PlaceNames.abroad.isIn(words) { return .world }
        // Doubt never hides a story: what names no place stays where its publisher is.
        return home
    }

    /// Enough for what a story is about, and quick for a long hostile text.
    private static let maxText = 600
    private static let unknown = URL(filePath: "/")

    /// Where the publisher is. A feed that the user added is judged by the end of its address.
    private static func home(of source: URL?) -> NewsRegion {
        guard let source else { return .norway }
        if BriefSource.aboutNorway.contains(where: { $0.url == source }) { return .norway }
        let ends: [String: NewsRegion] = ["no": .norway, "se": .sweden, "dk": .denmark, "fi": .finland, "is": .iceland, "gl": .greenland, "fo": .faroeIslands]
        return source.host()?.split(separator: ".").last.flatMap { ends[$0.lowercased()] } ?? .world
    }

    private enum Section { case home, abroad }

    /// From a category such as "innenriks", or from the start of the path, as in "/verden/i/abc/title".
    private static func section(_ categories: [String], _ link: URL?) -> Section? {
        let names = categories.flatMap { $0.lowercased().split { ",;/".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) } }
            + (link?.pathComponents.dropFirst().dropLast().prefix(3).map { $0.lowercased() } ?? [])
        if names.contains(where: ["verden", "urix", "utenriks", "internasjonal-oekonomi", "internasjonal økonomi"].contains) { return .abroad }
        return names.contains(where: ["norge", "oslo", "innenriks", "lokalt"].contains) ? .home : nil
    }
}

/// Names that tell where a story takes place, in Norwegian and English.
///
/// Their limits: a name says what a story mentions, not what it is about. A world story that names no country stays with
/// Norway, and one about Norway that names only another country is taken for a world story. Swedish, Danish, Finnish and
/// Icelandic names are not covered, except where they are spelled the same. Names that are also common words or first names are left out.
struct PlaceNames: Sendable {
    private let expression: NSRegularExpression

    /// `names` count only as written, also with a genitive "s". `stems` are the start of a word in any case.
    private init(names: String, stems: String) {
        func list(_ text: String) -> String {
            text.split { $0 == "|" || $0.isNewline }.map { NSRegularExpression.escapedPattern(for: $0.trimmingCharacters(in: .whitespaces)) }
                .filter { !$0.isEmpty }.joined(separator: "|")
        }
        // Built only from the lists below, and every one of them is used by the tests.
        expression = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])(?:(?:"# + list(names) + #")(?:['’]?s)?(?![\p{L}\p{N}])|(?i:"# + list(stems) + "))")
    }

    func first(in text: String) -> Int? {
        expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.range.location
    }
    func isIn(_ text: String) -> Bool { first(in: text) != nil }

    static let norway = PlaceNames(names: """
        Norge|Noreg|Norway|Svalbard|Oslo|Bergen|Trondheim|Stavanger|Tromsø|Kristiansand|Drammen|Fredrikstad|Sarpsborg|Skien|Porsgrunn|Sandnes
        Ålesund|Haugesund|Tønsberg|Sandefjord|Larvik|Arendal|Bodø|Hamar|Lillehammer|Gjøvik|Molde|Harstad|Narvik|Alta|Hammerfest|Kirkenes|Vadsø|Vardø
        Mo i Rana|Kongsberg|Gardermoen|Longyearbyen|Lofoten|Barentsburg|Barents Sea|Barentshavet
        Agder|Akershus|Buskerud|Finnmark|Innlandet|Møre og Romsdal|Nordland|Rogaland|Telemark|Troms|Trøndelag|Vestfold|Vestland|Østfold
        Vestlandet|Østlandet|Sørlandet|Støre|Solberg|Listhaug|Vedum|Stoltenberg|Wolden Bache|Kong Harald|kong Harald|King Harald|Kong Haakon|kong Haakon|King Haakon
        Dronning Sonja|dronning Sonja|Queen Sonja|Mette-Marit|Haaland|Ødegaard|Warholm
        Equinor|Telenor|Statkraft|Statnett|Norsk Hydro|DNB|Vipps|Kongsberg Gruppen|Norges Bank|Statoil|Widerøe|Höegh|Høegh|Wallenius Wilhelmsen
        Frp|KrF|Ap|Sp|UiO|NTNU|NHO|LO
        """, stems: "norsk|nordmenn|nordmann|norwegian|storting")

    static let neighbours: [NewsRegion: PlaceNames] = [
        .sweden: PlaceNames(names: "Sverige|Sweden|Swede|Swedes|Stockholm|Göteborg|Gøteborg|Gothenburg|Malmö|Malmø|Uppsala|Umeå|Kiruna", stems: "svensk|swedish"),
        .denmark: PlaceNames(names: "Danmark|Denmark|Danes|København|Copenhagen|Aarhus|Aalborg|Odense", stems: "dansk|danish"),
        .finland: PlaceNames(names: "Finland|Finns|Helsinki|Helsingfors|Tampere|Turku|Oulu|Rovaniemi|Stubb", stems: "finsk|finnish"),
        .iceland: PlaceNames(names: "Iceland|Icelander|Icelanders|Reykjavik|Reykjavík|Grindavik|Grindavík", stems: "islandsk|icelandic"),
        .greenland: PlaceNames(names: "Greenland|Greenlander|Greenlanders|Nuuk", stems: "grønlandsk|grønlender|greenlandic"),
        .faroeIslands: PlaceNames(names: "Færøyene|Færøyane|Faroe Islands|Faroes|Tórshavn|Torshavn", stems: "færøysk|faroese"),
    ]
    static let grønland = PlaceNames(names: "Grønland", stems: "grønlandsk")
    static let islandInNorwegian = PlaceNames(names: "Island", stems: "islending")

    static let abroad = PlaceNames(names: """
        Afghanistan|Albania|Algerie|Algeria|Andorra|Angola|Antarktis|Antarctica|Argentina|Armenia|Aserbajdsjan|Azerbaijan|Australia|Bahamas|Bahrain|Bangladesh
        Barbados|Belarus|Belgia|Belgium|Belize|Benin|Bermuda|Bhutan|Bolivia|Bosnia|Botswana|Brasil|Brazil|Brunei|Bulgaria|Burkina Faso|Burundi|Canada|Chile
        Colombia|Costa Rica|Cuba|Kypros|Cyprus|Den dominikanske republikk|Dominican Republic|Djibouti|Ecuador|Egypt|El Salvador|Eritrea|Estland|Estonia
        Eswatini|Etiopia|Ethiopia|De forente arabiske emirater|Emiratene|United Arab Emirates|UAE|Fiji|Filippinene|Philippines|Frankrike|France|Gabon|Gambia|Georgia
        Ghana|Gibraltar|Grenada|Guatemala|Guinea|Guyana|Haiti|Hellas|Greece|Honduras|Hongkong|Hong Kong|India|Indonesia|Irak|Iraq|Iran|Irland|Ireland|Israel|Italia|Italy
        Elfenbenskysten|Ivory Coast|Jamaica|Japan|Jemen|Yemen|Jordan|Kambodsja|Cambodia|Kamerun|Cameroon|Kanariøyene|Canary Islands|Kapp Verde|Cape Verde
        Kasakhstan|Kazakhstan|Kenya|Kina|China|Kirgisistan|Kyrgyzstan|Kongo|Congo|Kosovo|Kroatia|Croatia|Kuwait|Laos|Latvia|Lesotho|Libanon|Lebanon|Liberia|Libya
        Liechtenstein|Litauen|Lithuania|Luxembourg|Madagaskar|Madagascar|Malawi|Malaysia|Maldivene|Maldives|Mali|Malta|Marokko|Morocco|Mauritania|Mauritius
        Mexico|Moldova|Monaco|Mongolia|Montenegro|Mosambik|Mozambique|Myanmar|Namibia|Nederland|Netherlands|Nepal|New Zealand|Nicaragua|Niger|Nigeria
        Nord-Korea|North Korea|Nord-Makedonia|North Macedonia|Oman|Pakistan|Palestina|Palestine|Panama|Papua Ny-Guinea|Papua New Guinea|Paraguay|Peru|Polen|Poland
        Portugal|Puerto Rico|Qatar|Romania|Russland|Russia|Rwanda|Saudi-Arabia|Saudi Arabia|Senegal|Serbia|Sierra Leone|Singapore|Slovakia|Slovenia|Somalia|Spania|Spain
        Sri Lanka|Storbritannia|Great Britain|Britain|England|Skottland|Scotland|Wales|UK|United Kingdom|Sudan|Surinam|Suriname|Sveits|Switzerland|Syria|Sør-Afrika|South Africa
        Sør-Korea|South Korea|Sør-Sudan|South Sudan|Tadsjikistan|Tajikistan|Taiwan|Tanzania|Thailand|Togo|Trinidad og Tobago|Trinidad and Tobago|Tsjad|Tsjekkia|Czechia
        Tunisia|Turkmenistan|Tyrkia|Turkey|Türkiye|Tyskland|Germany|USA|US|U.S.|United States|Uganda|Ukraina|Ukraine|Ungarn|Hungary|Uruguay|Usbekistan|Uzbekistan
        Vatikanet|Vatikanstaten|Vatican|Venezuela|Vietnam|Zambia|Zimbabwe|Østerrike|Austerrike|Austria
        Gaza|Gazastripen|Gaza Strip|Vestbredden|West Bank|Krim|Crimea|Donbas|Murmansk|Arkhangelsk|Kola Peninsula|Kaliningrad|Sibir|Siberia|Alaska
        London|Paris|Berlin|Madrid|Roma|Moskva|Moscow|Kyiv|Kiev|Beijing|Washington|New York|Tokyo|Kairo|Cairo|Teheran|Tehran|Jerusalem|Bagdad|Baghdad|Kabul|Damaskus|Damascus
        Beirut|Brussel|Brussels|Havanna|Havana|Seoul|Rio de Janeiro|Los Angeles|California|Texas|Florida|St. Petersburg
        Kreml|Kremlin|Pentagon|Wall Street|Det hvite hus|White House|Hamas|Hizbollah|Hezbollah|FSB|FN|UN
        Trump|Vance|Putin|Zelenskyj|Zelensky|Zelenskyy|Netanyahu|Macron|Starmer|Merz|Erdogan|Erdoğan|Pave|Paven|Pope|Polish
        """, stems: """
        amerikansk|russisk|russar|russer|ukrainsk|israelsk|palestinsk|palestinar|iransk|irakisk|kinesisk|britisk|engelsk|skotsk|irsk|tysk|fransk|italiensk|spansk|polsk
        tyrkisk|syrisk|indisk|japansk|koreansk|meksikansk|mexicansk|brasiliansk|kanadisk|afghansk|nederlandsk|belgisk|gresk|ungarsk
        american|russian|ukrainian|israeli|palestinian|iranian|iraqi|chinese|british|german|french|italian|spanish|turkish|syrian|indian|japanese|korean|mexican|brazilian|canadian|afghan|dutch
        """)
}
