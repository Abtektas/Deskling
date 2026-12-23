import Foundation

/// Set once, in scripts/build-app.sh.
public let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Assistant"

/// Stores each conversation as one JSON file.
public struct ConversationStore: Sendable {
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    public static var standard: ConversationStore {
        ConversationStore(directory: .applicationSupportDirectory
            .appending(path: "\(appName)/Conversations", directoryHint: .isDirectory))
    }

    /// Newest first. An unreadable file is skipped and left on disk.
    public func load() -> [Conversation] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Conversation.self, from: Data(contentsOf: $0)) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    public func save(_ conversation: Conversation) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Private to the user. Set on every save, so folders from older versions are fixed too.
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try JSONEncoder().encode(conversation).write(to: url(for: conversation.id), options: .atomic)
    }

    public func delete(_ id: Conversation.ID) throws {
        let file = url(for: id)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }

    private func url(for id: Conversation.ID) -> URL {
        directory.appending(path: "\(id.uuidString).json")
    }
}
