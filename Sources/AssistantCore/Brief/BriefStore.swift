import Foundation

/// Keeps the schedule, the sources, the latest brief and the stories of the last days in a folder that only the user can read.
public struct BriefStore: Sendable {
    public struct Contents: Codable, Sendable, Equatable {
        public var schedule = BriefSchedule()
        public var latest: Brief?
        /// The feeds that a brief reads. Empty until the user chooses.
        public var chosen: Set<URL> = []
        /// Feeds that the user added, chosen or not.
        public var added: [BriefSource] = []
        /// Optional, as everything added after the first version, so that older files can still be read.
        public var language: NewsLanguage?
        /// Where official warnings are wanted. Nil for the whole country.
        public var county: County?
        /// Nil for everywhere.
        public var area: NewsArea?
        /// Nil for no, see `NewsLine.isToTranslate`.
        public var translatesNRK: Bool?
        public init() {}

        public var chosenSources: [BriefSource] {
            (BriefSource.known + added).filter { chosen.contains($0.url) }
        }

        public mutating func add(_ source: BriefSource) {
            if !(BriefSource.known + added).contains(where: { $0.url == source.url }) { added.append(source) }
            chosen.insert(source.url)
        }

        public mutating func remove(_ source: BriefSource) {
            added.removeAll { $0.url == source.url }
            chosen.remove(source.url)
        }
    }

    let directory: URL
    public init(directory: URL = .applicationSupportDirectory.appending(path: "\(appName)/Brief", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    private var file: URL { directory.appending(path: "brief.json") }

    public func load() -> Contents {
        guard let data = try? Data(contentsOf: file), let contents = try? JSONDecoder().decode(Contents.self, from: data) else { return Contents() }
        // Earlier versions saved the day's events and reminders too.
        if [#""events":"#, #""reminders":"#].contains(where: { data.range(of: Data($0.utf8)) != nil }) { try? save(contents) }
        return contents
    }

    private var memoryFile: URL { directory.appending(path: "seen.json") }

    /// Nil when there is none, or when it is damaged. Then a story can come twice, and the next brief starts a new one.
    public func loadMemory() -> BriefMemory? {
        (try? Data(contentsOf: memoryFile)).flatMap { try? JSONDecoder().decode(BriefMemory.self, from: $0) }
    }

    /// Nil deletes it.
    public func save(_ memory: BriefMemory?) throws {
        if let memory { try write(memory, to: memoryFile) }
        else if FileManager.default.fileExists(atPath: memoryFile.path) { try FileManager.default.removeItem(at: memoryFile) }
    }

    public func save(_ contents: Contents) throws { try write(contents, to: file) }

    private func write(_ contents: some Encodable, to file: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try JSONEncoder().encode(contents).write(to: file, options: .atomic)
    }
}
