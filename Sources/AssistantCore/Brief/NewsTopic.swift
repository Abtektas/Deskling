import Foundation

/// Where a news item is shown. Chosen by plain word rules, so it says what an item mentions, not whether it matters.
/// On 421 real items neither word rules nor the on-device model could reliably pick what affects daily life.
public enum NewsTopic: String, Codable, Sendable, CaseIterable {
    /// Only for the sources in `BriefSource.warnings`. No text can put an item here.
    case officialWarnings
    case weatherAndSafety, transport, pricesAndInterest, taxAndBenefits, powerAndEnergy, health, lawAndServices, workAndSchool

    /// In the order they are tried: the narrow topics come before the broad ones.
    private static let rules: [(NewsTopic, String)] = [
        (.taxAndBenefits, #"\bskatte(?!jakt)|(økt|høyere|lavere|kutter?|mindre|mer) skatt\b|restskatt|formuesskatt|barnetrygd|barnetillegg|kontantstøtte|dagpenge|foreldrepenge|\btrygd|\bpensjon(?!at|salder)|\bmoms|\bavgiftsøk|\bnav\b"#),
        (.powerAndEnergy, #"strøm(pris|regning|støtte|brudd|vinter|nett|kunde|avtale)|norgespris|nettleie|uten strøm|kraft(pris|ledning|verk\b)|vannkraft|vindkraft"#),
        (.weatherAndSafety, #"farevars|uværet?\b|ekstremvær|(?<!med )\bstorm(en)?\b|\borkan|\bflom(?! av)|\b(jord|snø|stein|leir|sørpe)?skred(?!der)|\bkuling|(gult|oransje|rødt) nivå|svekket is\b|usikker is\b|svært glatt|\b(jule|påske|helge)været\b|\bvær(varsel|melding)|skogbrann|egenberedskap|røykvarsle"#),
        (.transport, #"\btog(et|trafikk\w*|reisende\w*|passasjer\w*)?\b|\w+banen (er )?(stengt|åpne\w*)|buss for tog|(?<!under )\bbuss(er|en|ene)?\b|\bbussjåfør|\bferge|\bferje|\bfly(avgang|gning|plass|billett|selskap|trafikk)\w*|\bryanair|\bnorwegian air|\bwiderøe|kolonnekjør|omkjøring|\b[er](v\. ?)?\d{1,3}\b(?=.*(steng|veg|vei|bru|tunnel|velt|åpn|opn|arbeid|trafikk|kjør))|\bbompeng|\bbomsjokk|\bbom(pris|prosjekt)|\bveiarbeid|\bvegarbeid|tunnel\w* (er |blir )?steng|nattestengt"#),
        (.pricesAndInterest, #"styringsrent|boliglån|\brente(n|r|ne|heving|kutt|møte)?\b|prisvekst|prisøk|prisauke|\bmatpris|boligpris|\binflasjon|dyrtid|forbrukerråd|\bdyrere\b"#),
        (.health, #"(?<!på |til )\bs(y|ju)kehus|\bsmitt|\bvaksin|\binfluensa|\bresisten|antibiotika|\bfastlege|\blegevakt|\blegemid|\bhelsedirektorat|\bfolkehelse|\bkreft(?!(er|ene)\b)|\bepidemi|\bebola|\bmattilsyn"#),
        (.workAndSchool, #"\bstreik|\bbarnehage|\bskole(n|r|ne|elev\w*)?\b|\bskule|\blærer(e|ne)?\b(?! (opp|av|seg|deg|oss|å)\b)|videregående|\barbeidsledig|\bpermitter|\barbeidstilsyn|\boverenskomst|\blønnsoppgjør|\bfagforbund"#),
        (.lawAndServices, #"\bny(e)? (lov|regel|regler|forskrift)|\blovforslag|\blovendring|\bsvind(el|le)|falske meldinger|\bdatainnbrudd|\bdataangrep|\bpersonopplysning|tilbakekall|\bpolitiet advarer|\bnødnett"#),
    ]

    /// News from abroad stays with its source.
    private static let abroad = #"\b(kyiv|ukrain|russisk|russland|gaza|israel|iran|kina\b|usa\b|wall street|trump|svensk|sverige|dansk|danmark|finsk|finland|fransk|frankrike|tysk|britisk|storbritannia|spania|eu\b)"#

    /// Enough to tell the topic. The rules look ahead, so a long hostile text would take them seconds.
    private static let maxText = 600

    /// Nil when no rule fits. The words are Norwegian, so other languages are not grouped. Only the title counts: the text
    /// often mentions a word in passing, and an item under the wrong topic is worse than one without a topic.
    public static func of(title: String) -> NewsTopic? {
        let original = title.limited(to: maxText).precomposedStringWithCanonicalMapping, title = original.lowercased()
        func has(_ rule: String) -> Bool { title.range(of: rule, options: .regularExpression) != nil }
        return has(abroad) || PlaceNames.abroad.isIn(original) ? nil : rules.first { has($0.1) }?.0
    }
}

/// Finds the same story from two publishers.
enum SameStory {
    /// What two items have in common, to tell whether they are one story.
    struct Report {
        fileprivate let title: Set<String>, all: Set<String>, numbers: Set<String>, isNegative: Bool

        init(title: String, text: String) {
            self.title = words(title)
            all = self.title.union(words(text.limited(to: maxText)))
            numbers = Set(title.limited(to: maxText).split { !$0.isNumber }.map(String.init))
            isNegative = title.limited(to: maxText).contains(#/(?i)\b(ikke|ikkje|ingen|aldri|not|no|never)\b/#)
        }

        /// Most words of the shorter title and of the shorter item are in the other one too. One small word or number can turn
        /// a title around, so these must not differ. Strict on purpose: a story shown twice is better than one under a wrong title.
        func isSame(as other: Report) -> Bool {
            guard isNegative == other.isNegative, numbers.isEmpty || other.numbers.isEmpty || numbers == other.numbers else { return false }
            let inTitle = title.intersection(other.title).count
            guard inTitle >= 2, 4 * inTitle >= 3 * min(title.count, other.title.count) else { return false }
            // Titles alone are not enough, so three more shared words have to come from the texts.
            let inAll = all.intersection(other.all).count
            return inAll >= max(6, inTitle + 3) && 10 * inAll >= 7 * min(all.count, other.all.count)
        }

        /// The words that lead to possible matches.
        var keys: Set<String> { title }
    }

    private static let maxText = 600

    /// The same title. Quotation marks, kinds of dashes, spaces and a full stop at the end make no difference.
    static func comparable(_ title: String) -> String {
        title.precomposedStringWithCompatibilityMapping.lowercased()
            .replacing(#/["'«»“”„‘’]/#, with: "").replacing(#/[‐‑‒–—−]/#, with: "-")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ").replacing(#/\.$/#, with: "")
    }

    /// Loosely the same event. Only for the choice of the first screen, which hides nothing for good.
    static func words(_ title: String) -> Set<String> {
        Set(title.precomposedStringWithCanonicalMapping.lowercased()
            .split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 3 }.map { String($0.prefix(6)) })
    }
}

enum OfficialWarning {
    /// A warning can be for the days after it was published, but older ones in a news feed are over.
    static let maxAge: TimeInterval = 3 * 24 * 3600
    static let maxShown = 200

    /// Red, then warnings for land, then those for ships and boats, each with orange first. Otherwise in the publisher's order.
    static func sorted(_ lines: [NewsLine]) -> [NewsLine] {
        func rank(_ line: NewsLine) -> Int {
            if isCancelled(line.title) { return 5 }
            let title = line.title.lowercased()
            if title.contains(#/\brødt|\braudt|\bred level/#) { return 0 }
            return (isAtSea(line.title) ? 3 : 1) + (title.contains(#/oransje|orange/#) ? 0 : 1)
        }
        return lines.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// From the kind of warning, or from the code of a sea area, such as "A5".
    static func isAtSea(_ title: String) -> Bool {
        title.contains(#/(?i)\b(kuling|gale|storm force|hurricane force)\b|^storm, (?!.*(nivå|level))|på skip|on ships|, [A-Z]\d{1,2}(,|\.|$)/#)
    }

    /// MET keeps a cancelled warning in its feed for a while. It is still listed, but is no warning any more.
    static func isCancelled(_ title: String) -> Bool { title.contains(#/(?i)^(cancelled|canceled|avlyst|avblåst|kansellert|opphevet)\b/#) }

    /// The title without its times, and the times before the text, all in the publisher's words.
    static func withoutTimes(_ title: String, text: String?, now: Date) -> (title: String, text: String?) {
        let local = localTimes(in: title, now: now)
        guard let match = title.firstMatch(of: #/,\s*(\d{1,2}\.? \p{L}+ \d\d:\d\d UTC (?:til|to) \d{1,2}\.? \p{L}+ \d\d:\d\d UTC|\d{4}-\d\d-\d\dT\S+?(?: til | to |, )\d{4}-\d\d-\d\dT\S+?)\.?\s*$/#)
        else { return (local, text) }
        let times = localTimes(in: String(match.1).replacing(#/(\dT\S+?), (?=\d{4})/#) { "\($0.1) – " }, now: now)
        return (String(title[..<match.range.lowerBound]), [times, text].compactMap(\.self).joined(separator: ". "))
    }

    private static let months = ["januar", "februar", "mars", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "desember"]
    private static let englishMonths = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]

    /// MET writes times such as 2026-01-31T11:00:00+00:00 or "31 januar 11:00 UTC", which are not in the user's time zone.
    static func localTimes(in title: String, now: Date) -> String {
        func shown(_ date: Date) -> String { date.formatted(.dateTime.weekday().day().month().hour().minute()) }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        var day: (month: Int, day: Int)?
        return title.replacing(#/\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:Z|[+-]\d\d:\d\d)/#) { match in
            WebText.date(String(match.output)).map(shown) ?? String(match.output)
        }
        .replacing(#/\b(?:(\d{1,2})\.? (\p{L}+) )?(\d\d):(\d\d) UTC\b/#) { match in
            // "24 December 01:00 UTC to 18:00 UTC" gives the day once.
            if let dayText = match.1, let name = match.2?.lowercased() {
                day = (months.firstIndex(of: name) ?? englishMonths.firstIndex(of: name)).flatMap { month in Int(dayText).map { (month + 1, $0) } }
            }
            guard let day else { return String(match.0) }
            // The year is not given. The nearest one is right, also around New Year.
            let year = utc.component(.year, from: now)
            let dates = (year - 1...year + 1).compactMap {
                utc.date(from: DateComponents(year: $0, month: day.month, day: day.day, hour: Int(match.3), minute: Int(match.4)))
            }
            return dates.min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }.map(shown) ?? String(match.0)
        }
    }
}
