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
    ]

    public init() {}

    public func openApp(named name: String) throws -> String {
        log.append("openApp \(name)")
        return name
    }

    public func findFiles(named name: String, limit: Int) -> [FoundFile] {
        log.append("findFiles \(name)")
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        return Self.files
            .filter { path in words.allSatisfy { (path as NSString).lastPathComponent.lowercased().contains($0) } }
            .prefix(limit).map(FoundFile.init)
    }

    public nonisolated func fileExists(_ path: String) -> Bool { Self.files.contains(path) }

    public func openFile(_ path: String) { log.append("openFile \(path)") }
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
