import Foundation

/// Where a news item is shown. Chosen by plain word rules, so it says what an item mentions, not whether it matters.
/// On 421 real items neither word rules nor the on-device model could reliably pick what affects daily life.
public enum NewsTopic: String, Codable, Sendable, CaseIterable {
    /// Only for the sources in `BriefSource.warnings`. No text can put an item here.
    case officialWarnings
    case weatherAndSafety, transport, pricesAndInterest, taxAndBenefits, powerAndEnergy, health, lawAndServices, workAndSchool

    /// In the order they are tried: the narrow topics come before the broad ones.
    private static let rules: [(NewsTopic, String)] = [
        (.taxAndBenefits, #"\bskatt(?!e?jakt)|restskatt|barnetrygd|barnetillegg|kontantstøtte|dagpenge|foreldrepenge|\btrygd|\bpensjon(?!at|salder)|\bmoms|\bavgiftsøk|\bnav\b"#),
        (.powerAndEnergy, #"strøm(pris|regning|støtte|brudd|vinter|nett|kunde|avtale)|norgespris|nettleie|uten strøm|kraft(pris|ledning|verk\b)|vannkraft|vindkraft"#),
        (.weatherAndSafety, #"farevars|uværet?\b|ekstremvær|\bstorm(en)?\b|\borkan|\bflom(?! av)|\b(jord|snø|stein|leir|sørpe)?skred(?!der)|\bkuling|(gult|oransje|rødt) nivå|svekket is\b|usikker is\b|svært glatt|\b(jule|påske|helge)været\b|\bvær(varsel|melding)|skogbrann|egenberedskap|røykvarsle"#),
        (.transport, #"\btog(et|trafikk\w*|reisende\w*|passasjer\w*)?\b|\w+banen (er )?(stengt|åpne\w*)|buss for tog|\bbuss(er|en|ene)?\b|\bbussjåfør|\bferge|\bferje|\bfly(avgang|gning|plass|billett|selskap|trafikk)\w*|\bryanair|\bnorwegian air|\bwiderøe|lufthavn|gardermoen|kolonnekjør|omkjøring|\b[er](v\. ?)?\d{1,3}\b(?=.*(steng|veg|vei|bru|tunnel|velt|åpn|opn|arbeid|trafikk|kjør))|\bbompeng|\bbomsjokk|\bbom(pris|prosjekt)|\bveiarbeid|\bvegarbeid|tunnel\w* (er |blir )?steng|nattestengt"#),
        (.pricesAndInterest, #"styringsrent|boliglån|\brente(n|r|ne|heving|kutt|møte)?\b|prisvekst|prisøk|prisauke|\bmatpris|boligpris|\binflasjon|dyrtid|forbrukerråd|\bdyrere\b"#),
        (.health, #"\bsmitt|\bvaksin|\binfluensa|\bresisten|antibiotika|\bfastlege|\blegevakt|\blegemid|\bhelsedirektorat|\bfolkehelse|\bkreft|\bepidemi|\bebola|\bmattilsyn"#),
        (.workAndSchool, #"\bstreik|\bbarnehage|\bskole(n|r|ne|elev\w*)?\b|\bskule|\blærer(e|ne)?\b|videregående|\barbeidsledig|\bpermitter|\barbeidstilsyn|\boverenskomst|\blønnsoppgjør|\bfagforbund"#),
        (.lawAndServices, #"\bny(e)? (lov|regel|regler|forskrift)|\blovforslag|\blovendring|\bsvind(el|le)|falske meldinger|\bdatainnbrudd|\bdataangrep|\bpersonopplysning|tilbakekall|\bpolitiet advarer|\bnødnett"#),
    ]

    /// Hospitals are named in many stories about accidents and famous people, so they count in a title only.
    private static let titleRules: [(NewsTopic, String)] = [(.health, #"\bsykehus|\bsjukehus"#)]
    /// News from abroad stays with its source.
    private static let abroad = #"\b(kyiv|ukrain|russisk|russland|gaza|israel|iran|kina\b|usa\b|wall street|trump)"#

    /// Enough to tell the topic. The rules look ahead, so a long hostile text would take them seconds.
    private static let maxText = 600

    /// Nil when no rule fits. The words are Norwegian, so other languages are not grouped.
    public static func of(title: String, text: String) -> NewsTopic? {
        let title = title.limited(to: maxText).precomposedStringWithCanonicalMapping.lowercased()
        let text = text.limited(to: maxText).precomposedStringWithCanonicalMapping.lowercased()
        func first(_ rules: [(NewsTopic, String)], in part: String) -> NewsTopic? {
            rules.first { part.range(of: $0.1, options: .regularExpression) != nil }?.0
        }
        guard (title + " " + text).range(of: abroad, options: .regularExpression) == nil else { return nil }
        // A title says what the item is about. The text may only mention a word.
        return first(rules + titleRules, in: title) ?? first(rules, in: text)
    }
}

/// Finds the same story from two publishers.
enum SameStory {
    static func words(_ title: String) -> Set<String> {
        Set(title.precomposedStringWithCanonicalMapping.lowercased()
            .split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 3 }.map { String($0.prefix(6)) })
    }

    /// Every word of one title has to be in the other. Two accidents in two towns share most words, and showing
    /// a story twice is better than hiding another one. For the same reason a long title cannot absorb short ones.
    static func matches(_ a: Set<String>, _ b: Set<String>) -> Bool {
        min(a.count, b.count) >= 3 && max(a.count, b.count) <= 2 * min(a.count, b.count) && (a.isSubset(of: b) || b.isSubset(of: a))
    }
}

enum OfficialWarning {
    /// A warning can be for the days after it was published, but older ones in a news feed are over.
    static let maxAge: TimeInterval = 3 * 24 * 3600
    static let maxShown = 200

    /// Red, then warnings for land with orange first, then those for ships and boats. Otherwise in the publisher's order.
    static func sorted(_ lines: [NewsLine]) -> [NewsLine] {
        func rank(_ line: NewsLine) -> Int {
            let title = line.title.lowercased()
            if title.contains(#/\brødt|\braudt/#) { return 0 }
            if title.contains(#/^kuling|på skip/#) { return 3 }
            return title.contains("oransje") ? 1 : 2
        }
        return lines.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    private static let months = ["januar", "februar", "mars", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "desember"]

    /// MET writes times such as 2026-01-31T11:00:00+00:00 or "31 januar 11:00 UTC", which are not in the user's time zone.
    static func localTimes(in title: String, now: Date) -> String {
        func shown(_ date: Date) -> String { date.formatted(.dateTime.weekday().day().month().hour().minute()) }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        return title.replacing(#/\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:Z|[+-]\d\d:\d\d)/#) { match in
            WebText.date(String(match.output)).map(shown) ?? String(match.output)
        }
        .replacing(#/\b(\d{1,2})\.? (\p{L}+) (\d\d):(\d\d) UTC\b/#) { match in
            guard let month = months.firstIndex(of: match.2.lowercased()) else { return String(match.0) }
            // The year is not given. The nearest one is right, also around New Year.
            let year = utc.component(.year, from: now)
            let dates = (year - 1...year + 1).compactMap {
                utc.date(from: DateComponents(year: $0, month: month + 1, day: Int(match.1), hour: Int(match.3), minute: Int(match.4)))
            }
            return dates.min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }.map(shown) ?? String(match.0)
        }
    }
}
