import Foundation

public enum FileKind: String, CaseIterable, Sendable {
    case pdf, image, document, spreadsheet, audio, video, folder

    var contentTypes: [String] {
        switch self {
        case .pdf: ["com.adobe.pdf"]
        case .image: ["public.image"]
        case .document: ["public.composite-content", "public.rtf"]
        case .spreadsheet: ["public.spreadsheet", "public.comma-separated-values-text"]
        case .audio: ["public.audio"]
        case .video: ["public.movie"]
        case .folder: ["public.folder"]
        }
    }

    /// Source files that macOS takes for media: TypeScript for MPEG streams, go.mod for tracker music.
    var misreadExtensions: [String] {
        switch self {
        case .audio: ["mod"]
        case .video: ["ts", "mts"]
        default: []
        }
    }

    /// Words that name the kind, not the file.
    var words: Set<String> {
        switch self {
        case .pdf: ["pdf", "pdfs"]
        case .image: ["image", "images", "photo", "photos", "picture", "pictures"]
        case .document: ["document", "documents", "doc", "docs"]
        case .spreadsheet: ["spreadsheet", "spreadsheets"]
        case .audio: ["audio", "music", "song", "songs"]
        case .video: ["video", "videos", "movie", "movies"]
        case .folder: ["folder", "folders"]
        }
    }
}

/// A search by name, by kind or by both.
public struct FileQuery: Sendable, Equatable {
    public var words: [String]
    public var kind: FileKind?

    /// The model often repeats the kind in the name ("PDF files"), which would match any name that
    /// contains "pdf". Such words select the kind instead. Returns nil when nothing is left to search for.
    public init?(name: String?, kind: FileKind?) {
        let filler: Set<String> = ["file", "files", "my", "the", "all", "latest", "recent", "newest"]
        let words = (name ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        func isGeneric(_ word: String) -> Bool {
            filler.contains(word.lowercased()) || FileKind.allCases.contains { $0.words.contains(word.lowercased()) }
        }
        if words.allSatisfy(isGeneric) {
            self.words = []
            self.kind = kind ?? FileKind.allCases.first { kind in
                words.contains { kind.words.contains($0.lowercased()) }
            }
        } else {
            self.words = words.filter { word in
                kind.map { !$0.words.contains(word.lowercased()) } ?? true
            }
            self.kind = kind
        }
        if self.words.isEmpty && self.kind == nil { return nil }
    }

    /// The Spotlight query. Quotes, backslashes and wildcards are dropped, so a name cannot change it.
    var spotlight: String? {
        let names = words
            .map { $0.filter { !"\"\\*'".contains($0) } }
            .filter { !$0.isEmpty }
            .map { "kMDItemFSName == \"*\($0)*\"cd" }
        let types = kind.map { kind in
            "(" + kind.contentTypes.map { "kMDItemContentTypeTree == \"\($0)\"" }.joined(separator: " || ") + ")"
        }
        let excluded = (kind?.misreadExtensions ?? []).map { "kMDItemFSName != \"*.\($0)\"c" }
        let parts = names + (types.map { [$0] } ?? []) + excluded
        return parts.isEmpty ? nil : parts.joined(separator: " && ")
    }

    var summary: String {
        [words.isEmpty ? nil : "name \"\(words.joined(separator: " ").showingHiddenCharacters)\"", kind.map { "type \($0.rawValue)" }]
            .compactMap(\.self).joined(separator: ", ")
    }
}

public struct FileSearchResult: Sendable, Equatable {
    public var files: [FoundFile]
    /// All matches, including the ones over the limit.
    public var total: Int
    /// Folders macOS did not let the app search.
    public var blockedFolders: [String]

    public init(files: [FoundFile], total: Int, blockedFolders: [String] = []) {
        self.files = files
        self.total = total
        self.blockedFolders = blockedFolders
    }
}

extension String {
    /// Line breaks, text-direction marks and invisible characters as codes. In a file name they could fake
    /// extra lines of tool output, or make "fdp.command" read as "command.pdf".
    public var showingHiddenCharacters: String {
        var marks = 0
        return unicodeScalars.reduce(into: "") { result, scalar in
            marks = scalar.isMark ? marks + 1 : 0
            // Joiners are part of emoji and of some scripts.
            let isJoiner = scalar == "\u{200C}" || scalar == "\u{200D}"
            let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
            if (hidden.contains(scalar.properties.generalCategory) && !isJoiner) || marks > Self.maxMarks {
                result += "<U+" + String(scalar.value, radix: 16, uppercase: true) + ">"
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
    }

    /// More than any language puts on one letter. A longer pile is drawn over the lines around it.
    private static let maxMarks = 4

    /// For text that is only read, where codes would be in the way.
    var withoutPiledMarks: String {
        var marks = 0
        return String(String.UnicodeScalarView(unicodeScalars.filter { marks = $0.isMark ? marks + 1 : 0; return marks <= Self.maxMarks }))
    }

    var hasPiledMarks: Bool {
        var marks = 0
        return unicodeScalars.contains { marks = $0.isMark ? marks + 1 : 0; return marks > Self.maxMarks }
    }
}

private extension Unicode.Scalar {
    var isMark: Bool { [.nonspacingMark, .enclosingMark].contains(properties.generalCategory) }
}

/// Short locations for the chat and the model, which can be turned back into real paths in a later turn.
struct FileLocation {
    private static let iCloudName = "iCloud Drive"
    let home: String

    private var iCloud: String { "\(home)/\(FileRanking.iCloudDrive)" }

    func display(_ path: String) -> String {
        let path = path.showingHiddenCharacters
        if path.hasPrefix(iCloud + "/") { return Self.iCloudName + path.dropFirst(iCloud.count) }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// The real path for a displayed location, or nil when the text is not a location.
    func path(_ location: String) -> String? {
        for prefix in [Self.iCloudName + "/", "~/" + Self.iCloudName + "/"] where location.hasPrefix(prefix) {
            return "\(iCloud)/\(location.dropFirst(prefix.count))"
        }
        if location.hasPrefix("~/") { return home + location.dropFirst() }
        return location.hasPrefix("/") ? location : nil
    }
}

/// Orders matches the way a person would expect: their own files first, developer files last.
struct FileRanking {
    struct Candidate: Equatable {
        var path: String
        var date: Date
    }

    enum Tier: Int { case personal, other, developer }

    static let iCloudDrive = "Library/Mobile Documents/com~apple~CloudDocs"
    private static let personalFolders = ["Desktop", "Documents", "Downloads", iCloudDrive]
    private static let developerFolders: Set<String> = [
        "node_modules", "build", "include", "vendor", "pods", "deriveddata", "site-packages", "venv",
        "target", "dist", "sdk", "homebrew", "miniconda3", "anaconda3", "go", "qt",
    ]

    let home: String
    /// True for a folder that is the root of a source repository.
    let isRepository: (String) -> Bool

    func rank(_ candidates: [Candidate], for query: FileQuery) -> [Candidate] {
        var known: [String: Bool] = [:]
        let wanted = query.words.joined(separator: " ").lowercased()
        let entries = candidates.compactMap { candidate -> (candidate: Candidate, tier: Int, exact: Int)? in
            guard let tier = tier(of: candidate.path, known: &known) else { return nil }
            let name = (candidate.path as NSString).lastPathComponent.lowercased()
            let exact = !wanted.isEmpty && (name == wanted || (name as NSString).deletingPathExtension == wanted)
            return (candidate, tier.rawValue, exact ? 0 : 1)
        }
        let sorted = entries.sorted {
            ($0.tier, $0.exact, $1.candidate.date) < ($1.tier, $1.exact, $0.candidate.date)
        }
        // "My PDFs" does not mean files in a source tree, unless there is nothing else.
        if query.words.isEmpty, sorted.first.map({ $0.tier < Tier.developer.rawValue }) == true {
            return sorted.filter { $0.tier < Tier.developer.rawValue }.map(\.candidate)
        }
        return sorted.map(\.candidate)
    }

    /// Nil for paths that are never shown: outside the home folder, hidden, or in ~/Library except iCloud Drive.
    private func tier(of path: String, known: inout [String: Bool]) -> Tier? {
        guard path.hasPrefix(home + "/") else { return nil }
        let relative = String(path.dropFirst(home.count + 1))
        guard !relative.hasPrefix("Library/") || relative.hasPrefix(Self.iCloudDrive + "/") else { return nil }
        let parts = relative.split(separator: "/")
        guard !parts.contains(where: { $0.hasPrefix(".") }) else { return nil }
        let folders = parts.dropLast()
        if folders.contains(where: { Self.developerFolders.contains($0.lowercased()) })
            || insideRepository((path as NSString).deletingLastPathComponent, known: &known) {
            return .developer
        }
        return Self.personalFolders.contains { relative.hasPrefix($0 + "/") } ? .personal : .other
    }

    private func insideRepository(_ folder: String, known: inout [String: Bool]) -> Bool {
        guard folder.count > home.count else { return false }
        if let answer = known[folder] { return answer }
        let answer = isRepository(folder)
            || insideRepository((folder as NSString).deletingLastPathComponent, known: &known)
        known[folder] = answer
        return answer
    }
}
