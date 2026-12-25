import Foundation

/// The Norwegian counties, by their official numbers. Official warnings can be limited to one of them.
public enum County: String, Codable, Sendable, CaseIterable, Identifiable {
    case agder = "42", akershus = "32", buskerud = "33", finnmark = "56", innlandet = "34", moreOgRomsdal = "15", nordland = "18", oslo = "03"
    case rogaland = "11", telemark = "40", troms = "55", trondelag = "50", vestfold = "39", vestland = "46", ostfold = "31"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .agder: "Agder"
        case .akershus: "Akershus"
        case .buskerud: "Buskerud"
        case .finnmark: "Finnmark"
        case .innlandet: "Innlandet"
        case .moreOgRomsdal: "Møre og Romsdal"
        case .nordland: "Nordland"
        case .oslo: "Oslo"
        case .rogaland: "Rogaland"
        case .telemark: "Telemark"
        case .troms: "Troms"
        case .trondelag: "Trøndelag"
        case .vestfold: "Vestfold"
        case .vestland: "Vestland"
        case .ostfold: "Østfold"
        }
    }

    /// MET Norway's documentation asks for two digits, but in December 2026 its service found the warnings for Oslo only
    /// under "3" and answered "03" with an empty list. Both are asked, so that a correction there cannot hide warnings here.
    var metNumbers: [String] { rawValue.hasPrefix("0") ? [String(rawValue.dropFirst()), rawValue] : [rawValue] }

    private static let east: Set<County> = [.oslo, .ostfold, .akershus, .buskerud, .innlandet, .vestfold, .telemark]
    private static let west: Set<County> = [.rogaland, .vestland, .moreOgRomsdal]
    private static let north: Set<County> = [.nordland, .troms, .finnmark]

    /// Places as Varsom writes them, in Bokmål and Nynorsk, with counties that no longer exist.
    private static let places: [(words: String, counties: Set<County>)] = [
        (#"\boslo"#, [.oslo]), (#"\bøstfold"#, [.ostfold]), (#"\bakershus"#, [.akershus]), (#"\bbuskerud"#, [.buskerud]),
        (#"\binnlandet\b|\bhedmark|\boppland"#, [.innlandet]), (#"\bvestfold"#, [.vestfold]), (#"\btelemark"#, [.telemark]),
        (#"\bagder|\b(aust|vest)-agder"#, [.agder]), (#"\brogaland"#, [.rogaland]), (#"\bvestland\b|\bhordaland|\bsogn"#, [.vestland]),
        (#"\bmøre\b|\bromsdal|\bsunnmøre|\bnordmøre"#, [.moreOgRomsdal]), (#"trøndelag"#, [.trondelag]), (#"\bnordland(?!et)"#, [.nordland]),
        (#"\btroms"#, [.troms]), (#"\bfinnmark"#, [.finnmark]), (#"\bviken\b"#, [.akershus, .buskerud, .ostfold]),
        (#"(øst|aust)landet|\b(øst|aust)afjells|sørøst-norge"#, east), (#"vestlandet|\bvestafjells"#, west), (#"\bsørlandet"#, [.agder]),
        (#"\bmidt-(norge|noreg)"#, [.trondelag, .moreOgRomsdal]), (#"\bnord-(norge|noreg)"#, north),
        (#"\bsør-(norge|noreg)"#, Set(allCases).subtracting(north)),
        (#"(?<!-)\b(norge|noreg)\b|\b(hele|heile) landet"#, Set(allCases)),
    ]

    /// False only when the text names other parts of the country and not this one. A warning that names no known place can be for everyone.
    func isMeant(in text: String) -> Bool {
        let text = text.precomposedStringWithCanonicalMapping.lowercased()
        let named = Self.places.filter { text.range(of: $0.words, options: .regularExpression) != nil }
        return named.isEmpty || named.contains { $0.counties.contains(self) }
    }
}
