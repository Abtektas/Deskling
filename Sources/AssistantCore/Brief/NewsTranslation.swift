import Foundation
import Translation

public enum NewsLanguage: String, Codable, Sendable, CaseIterable {
    case original
    /// Turkish was measured too. Read against the Norwegian, 56 of 70 real items were right in English, and 43 in Turkish.
    case english
}

/// A machine translation of one item, or the note that none could be trusted.
public struct TranslatedText: Codable, Sendable, Equatable {
    /// Nil when the translation failed the check, so the original is shown.
    public var title: String?
    public var text: String?
}

/// Norwegian terms that stay as they are, because their translation says something else. Only terms that were seen to go wrong.
enum KeptTerm: String, CaseIterable {
    /// The state's fixed electricity price, which became "Norway Prize".
    case norgespris = "Norgespris"
    /// The fee for the power grid, which became "internet rent".
    case nettleie = "nettleie"
    /// 23 December, which became "Christmas Eve".
    case lilleJulaften = "lille julaften"
    /// 26 December, which became "Christmas Eve" too.
    case andreJuledag = "andre juledag"
    /// The payment app, which became "Tip" or was lost.
    case vipps = "Vipps"
    /// The prime minister, who was lost in "Støres jul".
    case støre = "Støre"
    /// The parties, which became "the right", "the left" and "red".
    case høyre = "Høyre", venstre = "Venstre", rødt = "Rødt"
    /// Parts of the country, which became "the Inland", "the East Coast", "the West Coast" and "the southern region".
    case innlandet = "Innlandet", østlandet = "Østlandet", vestlandet = "Vestlandet", sørlandet = "Sørlandet"
    /// The ships along the coast, which became "the Express Line", and Bergen's light rail, which became a "busway".
    case hurtigruten = "Hurtigruten", bybanen = "Bybanen"
    /// The Christmas dish of lamb, which became pork or minced meat.
    case pinnekjøtt = "pinnekjøtt"
    /// The boy of the folk tales, who became "The Little Mermaid".
    case askeladden = "Askeladden"

    /// The translation leaves an unknown name alone. Quotation marks and tags did not help.
    private var name: String {
        switch self {
        case .norgespris: "Zorvex"
        case .nettleie: "Zorvun"
        case .lilleJulaften: "Zorvil"
        case .andreJuledag: "Zorvan"
        case .vipps: "Tavrix"
        case .støre: "Melvox"
        case .høyre: "Kandrix"
        case .venstre: "Pelvor"
        case .rødt: "Dranix"
        case .innlandet: "Fulvex"
        case .østlandet: "Norvix"
        case .vestlandet: "Galvor"
        case .sørlandet: "Bexlor"
        case .hurtigruten: "Quendor"
        case .bybanen: "Rilvex"
        case .pinnekjøtt: "Sandrox"
        case .askeladden: "Wexlin"
        }
    }

    /// Finds the term with the endings it can have, and keeps an "s" that shows possession.
    private var pattern: String {
        switch self {
        case .norgespris: #"(?i)\bnorgespris(en)?(s?)\b"#
        case .nettleie: #"(?i)\bnettleie(n)?(s?)\b"#
        case .pinnekjøtt: #"(?i)\bpinnekjøtt(et)?(s?)\b"#
        case .lilleJulaften, .andreJuledag: "(?i)\\b\(rawValue)(en)?(s?)\\b"
        // A capital letter alone does not tell the party from the colour.
        case .rødt: #"\bRødt()(s?)\b(?! (nivå|lys|kort|kjøtt|farevarsel|kors|flagg)\b)"#
        default: "\\b\(rawValue)()(s?)\\b"
        }
    }

    /// A house with several flats, which became a "four-bedroom" one. A similar word is translated well.
    private static let similar = [(#"\bflermannsbolig(en|er|ene)?\b"#, "boligblokk$1"), (#"\bFlermannsbolig(en|er|ene)?\b"#, "Boligblokk$1")]

    static func hide(in text: String) -> String {
        let text = similar.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
        return allCases.reduce(text) { $0.replacingOccurrences(of: $1.pattern, with: "\($1.name)$2", options: .regularExpression) }
    }

    /// Nil when the translation lost a term.
    static func restore(_ translation: String, for original: String) -> String? {
        let hidden = hide(in: original)
        var text = translation
        for term in allCases where hidden.contains(term.name) {
            guard text.contains(term.name) else { return nil }
            let isFirst = text.hasPrefix(term.name)
            // "Zorvexs's" and "Zorvexs" are both possible for a term with an "s" that shows possession.
            text = text.replacingOccurrences(of: "\(term.name)(s['’]s|s|['’]s)\\b", with: "\(term.rawValue)'s", options: .regularExpression)
            text.replace(term.name, with: term.rawValue)
            if isFirst { text = text.prefix(1).uppercased() + text.dropFirst() }
        }
        return text
    }
}

extension NewsLine {
    /// NRK's terms for its feeds ask that titles and texts are not changed, so its news is translated only when the user wants that.
    func isToTranslate(withNRK: Bool) -> Bool {
        guard isNorwegian == true else { return false }
        return withNRK || !(address.flatMap(WebLoader.host).map { $0 == "nrk.no" || $0.hasSuffix(".nrk.no") } ?? source.hasPrefix("NRK"))
    }
}

/// Translates Norwegian news on this Mac. Each text is a request of its own, so a text can only spoil its own translation.
public struct NewsTranslator: Sendable {
    public typealias Translate = @Sendable ([String]) async throws -> [String]
    static let batch = 6
    private static let norwegian = Locale.Language(identifier: "nb"), english = Locale.Language(identifier: "en")

    let translate: Translate
    public init(translate: @escaping Translate = Self.onThisMac) { self.translate = translate }

    /// Never downloads anything. Without the language on this Mac it throws, and the originals stay.
    public static let onThisMac: Translate = { texts in
        // The default, faster method doesn't know Norwegian.
        let session = if #available(macOS 26.4, *) {
            TranslationSession(installedSource: norwegian, target: english, preferredStrategy: .highFidelity)
        } else { TranslationSession(installedSource: norwegian, target: english) }
        let requests = texts.enumerated().map { TranslationSession.Request(sourceText: $1, clientIdentifier: String($0)) }
        var found = [String](repeating: "", count: texts.count)
        for answer in try await session.translations(from: requests) {
            if let index = answer.clientIdentifier.flatMap(Int.init), found.indices.contains(index) { found[index] = answer.targetText }
        }
        return found
    }

    public static func status() async -> LanguageAvailability.Status {
        let availability = if #available(macOS 26.4, *) { LanguageAvailability(preferredStrategy: .highFidelity) } else { LanguageAvailability() }
        return await availability.status(from: norwegian, to: english)
    }

    /// For the view that lets macOS ask the user for the download.
    public static var download: TranslationSession.Configuration {
        if #available(macOS 26.4, *) { .init(source: norwegian, target: english, preferredStrategy: .highFidelity) }
        else { .init(source: norwegian, target: english) }
    }

    /// The lines that still need a translation, in parts that take a few seconds each.
    public static func parts(of brief: Brief, lines: [Int], withNRK: Bool) -> [[Int]] {
        let open = lines.filter { brief.news[$0].isToTranslate(withNRK: withNRK) && brief.news[$0].english == nil }
        return stride(from: 0, to: open.count, by: batch).map { Array(open[$0..<min($0 + batch, open.count)]) }
    }

    public func translate(_ lines: [NewsLine]) async throws -> [TranslatedText] {
        let texts = lines.flatMap { [$0.title, $0.text ?? ""] }
        let sent = texts.filter { !$0.isEmpty }.map(KeptTerm.hide)
        let answers = try await translate(sent)
        try Task.checkCancellation()
        guard answers.count == sent.count else { throw CancellationError() }
        var rest = answers[...]
        // A term that got lost leaves no translation, which fails the check below.
        let results = texts.map { $0.isEmpty ? "" : KeptTerm.restore(WebText.cleaned(rest.removeFirst()), for: $0) ?? "" }
        return lines.indices.map { line in
            let own = line * 2...line * 2 + 1
            guard own.allSatisfy({ Self.isPlausible(results[$0], for: texts[$0]) }) else { return TranslatedText() }
            return TranslatedText(title: results[own.lowerBound], text: results[own.upperBound].isEmpty ? nil : results[own.upperBound])
        }
    }

    private static let numberWords: [(norwegian: String, english: String)] = [
        ("to", "two|twice|both|2"), ("tre", "three|3"), ("fire", "four|4"), ("fem", "five|5"), ("seks", "six|6"), ("sju|syv", "seven|7"),
        ("åtte", "eight|8"), ("ni", "nine|9"), ("ti", "ten|10"), ("elleve", "eleven|11"), ("tolv", "twelve|12"),
    ]

    /// Compares the numbers, which matter most and can be checked. It can't notice other mistakes.
    static func isPlausible(_ translation: String, for original: String) -> Bool {
        if original.isEmpty { return true }
        // A Norwegian mil is 10 km, and "3 mil" became "3 miles".
        if original.contains(#/(?i)\bmil\b/#), translation.contains(#/(?i)\bmiles?\b/#) { return false }
        guard !translation.isEmpty, translation.unicodeScalars.count < 3 * original.unicodeScalars.count + 40 else { return false }
        // 300.000 and 3,8 in Norwegian are 300,000 and 3.8 in English.
        func numbers(_ text: String) -> [String] {
            text.matches(of: #/\d+(?:[.,\u{A0}\u{202F} ]\d{3})*(?:[.,:]\d+)?/#).map { String($0.output.filter(\.isNumber)) }
        }
        let from = numbers(original), to = numbers(translation)
        // "60-tallet" becomes "1960s".
        guard from.allSatisfy({ number in to.contains { $0 == number || ($0.count == 4 && number.count == 2 && $0.hasSuffix(number)) } }) else { return false }
        func has(_ words: String, _ text: String) -> Bool {
            text.range(of: "\\b(\(words))\\b", options: [.regularExpression, .caseInsensitive]) != nil
        }
        return numberWords.allSatisfy { !has($0.norwegian, original) || has($0.english, translation) }
            && to.allSatisfy { number in
                from.contains { $0 == number || (number.count == 4 && $0.count == 2 && number.hasSuffix($0)) }
                    || (number.count <= 2 && original.contains(#/\p{L}/#) && numberWords.contains { $0.english.hasSuffix("|" + number) && has($0.norwegian, original) })
            }
    }
}
