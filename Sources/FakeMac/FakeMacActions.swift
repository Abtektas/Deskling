import AssistantCore
import Foundation

/// Records what would have happened and touches nothing.
public actor FakeMacActions: MacActions {
    public private(set) var log: [String] = []
    public private(set) var reminders: [(title: String, due: Date?)] = []

    public static let files = [
        "/Users/test/Documents/budget-2026.xlsx",
        "/Users/test/Documents/Trips/lisbon-itinerary.pdf",
        "/Users/test/Desktop/cover-letter.docx",
        "/Users/test/Pictures/team-photo.png",
        "/Users/test/Pictures/beach-sunset.jpg",
        "/Users/test/Documents/invoice.pdf",
        "/Users/test/Library/Mobile Documents/com~apple~CloudDocs/Recipes/pancakes.md",
        "/Users/test/Documents/pdf-export-notes.txt",
        "/Users/test/Documents/photo-editing-tips.txt",
    ] + longPaths

    /// Long enough that a model tends to copy them with a part missing.
    public static let longPaths = ["draft", "final"].map {
        "/Users/test/Documents/Projects/2026/Coastal infrastructure and ports/Phase 3 - environmental review/Deliverables for the municipality/Harbour report 2026-11-17 v4 (\($0), with comments from the steering group).pdf"
    }

    public init() {}

    public nonisolated var home: String { "/Users/test" }

    public func openApp(named name: String) throws -> String {
        log.append("openApp \(name)")
        return name
    }

    public func findFiles(_ query: FileQuery, limit: Int) -> FileSearchResult {
        log.append("findFiles")
        let matches = Self.files.filter { path in
            let name = (path as NSString).lastPathComponent.lowercased()
            return query.words.allSatisfy { name.contains($0.lowercased()) }
                && query.kind.map { Self.extensions[$0, default: []].contains((name as NSString).pathExtension) } ?? true
        }
        return .init(files: matches.prefix(limit).map(FoundFile.init), total: matches.count)
    }

    public static let extensions: [FileKind: Set<String>] = [
        .pdf: ["pdf"], .image: ["png", "jpg"], .document: ["pdf", "docx", "xlsx"], .spreadsheet: ["xlsx"],
    ]

    public nonisolated func fileExists(_ path: String) -> Bool { Self.files.contains(path) }

    public func checkFile(_ path: String) -> CheckedFile { CheckedFile(path: path, version: "1") }
    public func openFile(_ file: CheckedFile) { log.append("openFile \(file.path)") }
    public func showInFinder(_ path: String) { log.append("showInFinder \(path)") }

    public func systemStatus() -> String {
        log.append("systemStatus")
        return "Battery: 81%, not charging\nDisk: 212 GB free of 494 GB\nMemory: 9.1 GB used of 16 GB\nmacOS 27.3"
    }

    public func createReminder(title: String, due: Date?) {
        log.append("createReminder \(title)")
        reminders.append((title, due))
    }
}
