import Foundation

public struct FoundFile: Sendable, Equatable {
    public var path: String
    public init(path: String) { self.path = path }
    var name: String { (path as NSString).lastPathComponent }
}

/// A file that passed the safety check, as it was at that moment. The path has no symbolic links left.
public struct CheckedFile: Sendable, Equatable {
    public let path: String
    /// Changes when the file is replaced or edited.
    let version: String
    /// A folder is only shown in Finder, never opened.
    let isFolder: Bool

    public init(path: String, version: String, isFolder: Bool = false) {
        self.path = path
        self.version = version
        self.isFolder = isFolder
    }
}

/// What the tools can do to the Mac. The probe and the tests use a fake.
public protocol MacActions: Sendable {
    /// The user's home folder.
    var home: String { get }
    /// Returns the name of the app that was opened.
    func openApp(named name: String) async throws -> String
    func findFiles(_ query: FileQuery, limit: Int) async throws -> FileSearchResult
    func fileExists(_ path: String) -> Bool
    /// Finds out what opening the path would really open, and throws if that is not safe.
    func checkFile(_ path: String) async throws -> CheckedFile
    /// Opens the file, or shows the folder in Finder, only if it is still the one that was checked.
    func openFile(_ file: CheckedFile) async throws
    func showInFinder(_ path: String) async throws
    func systemStatus() async throws -> String
    func createReminder(title: String, due: Date?) async throws
}

public enum MacActionError: Error, Equatable {
    case notFound(String)
    case notAllowed(String)

    var explanation: String {
        switch self {
        case .notFound(let what): "Not found: \(what.showingHiddenCharacters)"
        case .notAllowed(let why): "Not allowed: \(why)"
        }
    }
}

/// An action the user must accept before it runs.
public enum ConfirmationRequest: Sendable, Equatable {
    case openFile(path: String)
    case createReminder(title: String, due: Date?)
}

/// The only route from the model to the Mac. It holds `MacActions` privately, so a tool cannot
/// skip the confirmation, the output limit or the record of what ran.
public actor ToolExecutor {
    public typealias Confirm = @Sendable (ConfirmationRequest) async -> Bool
    public typealias Record = @Sendable (ToolRun) async -> Void
    /// Told true when macOS takes long to answer, which usually means a permission dialog is open, then false.
    public typealias Waiting = @Sendable (Bool) async -> Void

    static let maxFiles = 10
    static let maxTitle = 300
    /// Sent to the model after a file list, which the chat already shows. Not part of the recorded output.
    static let listNote = "\nThe user already sees this list. Reply with one short sentence and do not repeat it."

    private let actions: any MacActions
    private let confirm: Confirm
    private let record: Record
    private let waiting: Waiting
    private let slowAfter: Duration
    /// The model may run several tools at once.
    private var slowCalls = 0
    private var lastResults: [FoundFile]
    private var location: FileLocation { FileLocation(home: actions.home) }

    public init(actions: any MacActions, confirm: @escaping Confirm, record: @escaping Record,
                waiting: @escaping Waiting = { _ in }, slowAfter: Duration = .seconds(2), listed: [String] = []) {
        lastResults = listed.map(FoundFile.init)
        self.waiting = waiting
        self.slowAfter = slowAfter
        self.actions = actions
        self.confirm = confirm
        self.record = record
    }

    private struct Declined: Error {}

    private func confirmed(_ request: ConfirmationRequest, _ action: () async throws -> Void) async throws {
        guard await confirm(request) else { throw Declined() }
        try Task.checkCancellation()
        try await action()
    }

    /// Every slow call to the Mac goes through here. The user's own confirmation is not counted.
    private func onMac<Result>(_ call: (any MacActions) async throws -> Result) async throws -> Result {
        let notice = Task {
            try await Task.sleep(for: slowAfter)
            slowCalls += 1
            await waiting(true)
        }
        func finish() async {
            notice.cancel()
            // Waits for a notice that is just being sent, so it cannot arrive after the call has ended.
            guard case .success = await notice.result else { return }
            slowCalls -= 1
            if slowCalls == 0 { await waiting(false) }
        }
        do {
            let result = try await call(actions)
            await finish()
            return result
        } catch {
            await finish()
            throw error
        }
    }

    /// Runs one tool. Failures become output, so the model can tell the user what happened.
    private func run(_ tool: String, _ arguments: String, _ body: () async throws -> String) async throws -> String {
        try Task.checkCancellation()
        let before = lastResults
        let result: (String, ToolRun.Status)
        do {
            result = (try await body(), .succeeded)
        } catch is CancellationError {
            throw CancellationError()
        } catch is Declined {
            result = ("The user declined. Nothing was done.", .declined)
        } catch {
            let reason = (error as? MacActionError)?.explanation ?? error.localizedDescription.showingHiddenCharacters
            result = ("Failed. \(reason)", .failed)
        }
        let output = ContextBudget.truncated(result.0)
        // Kept for later messages, where the model may name one of these files incompletely.
        let files = tool == "findFiles" || lastResults != before ? lastResults.map(\.path) : nil
        await record(ToolRun(tool: tool, arguments: arguments, output: output, status: result.1, files: files))
        return output
    }

    func openApp(name: String, arguments: String) async throws -> String {
        try await run("openApp", arguments) { "Opened \(try await onMac { try await $0.openApp(named: name) }.showingHiddenCharacters)." }
    }

    func findFiles(name: String?, kind: FileKind?, arguments: String) async throws -> String {
        let output = try await run("findFiles", arguments) {
            lastResults = []
            guard let query = FileQuery(name: name, kind: kind) else {
                throw MacActionError.notAllowed("a file name or a type is needed")
            }
            // Listing every folder takes many seconds and helps nobody.
            guard query.kind != .folder || !query.words.isEmpty else {
                throw MacActionError.notAllowed("a folder search needs a name")
            }
            let result = try await onMac { try await $0.findFiles(query, limit: Self.maxFiles) }
            lastResults = Array(result.files.prefix(Self.maxFiles))
            var lines: [String] = []
            if lastResults.isEmpty {
                lines = ["Nothing matched: \(query.summary)."]
            } else {
                if result.total > lastResults.count { lines = ["First \(lastResults.count) of \(result.total):"] }
                lines.append(list(lastResults))
            }
            if !result.blockedFolders.isEmpty {
                lines.insert("Not searched, macOS denied access: \(result.blockedFolders.joined(separator: ", ")).", at: 0)
            }
            return lines.joined(separator: "\n")
        }
        return lastResults.isEmpty ? output : output + Self.listNote
    }

    func openFile(_ file: String, inFinder: Bool, arguments: String) async throws -> String {
        try await run("openFile", arguments) {
            let path = try await resolve(file)
            if inFinder {
                try await onMac { try await $0.showInFinder(path) }
                return "Shown in Finder: \(location.display(path))"
            }
            let file = try await onMac { try await $0.checkFile(path) }
            try await confirmed(.openFile(path: file.path)) { try await onMac { try await $0.openFile(file) } }
            return "\(file.isFolder ? "Shown in Finder:" : "Opened") \(location.display(file.path))"
        }
    }

    func systemStatus(arguments: String) async throws -> String {
        try await run("systemStatus", arguments) { try await onMac { try await $0.systemStatus() } }
    }

    func createReminder(title: String, due: String?, arguments: String) async throws -> String {
        try await run("createReminder", arguments) {
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw MacActionError.notAllowed("the title is empty") }
            // The user has to be able to read all of it before accepting.
            guard title.unicodeScalars.count <= Self.maxTitle else { throw MacActionError.notAllowed("the title is too long") }
            guard !title.hasPiledMarks else { throw MacActionError.notAllowed("the title has too many marks on one letter") }
            let date = try Self.parseDue(due)
            try await confirmed(.createReminder(title: title, due: date)) {
                try await onMac { try await $0.createReminder(title: title, due: date) }
            }
            let when = date.map { " for \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
            return "Reminder created: \(title.showingHiddenCharacters)\(when)"
        }
    }

    func calculate(_ expression: String, arguments: String) async throws -> String {
        try await run("calculate", arguments) { "\(expression.showingHiddenCharacters) = \(try Calculator.result(of: expression))" }
    }

    /// Accepts a path, a file name from the last search, or a name that matches exactly one file.
    /// Whatever it finds, the user sees the real path before it opens.
    private func resolve(_ file: String) async throws -> String {
        // The model only sees locations with hidden characters spelled out, so the list keeps the real paths.
        let listed = lastResults.filter { location.display($0.path).caseInsensitiveCompare(file) == .orderedSame }
        if listed.count == 1 { return listed[0].path }
        if let path = location.path(file) {
            if actions.fileExists(path) { return path }
            guard !file.contains("<U+") else {
                throw MacActionError.notAllowed("the name has hidden characters, so search for the file again first")
            }
            // The model can lose a folder of a long path. The name still tells which file of the list it means.
            guard let same = listedFile(named: (path as NSString).lastPathComponent) else { throw MacActionError.notFound(file) }
            return same
        }
        if let known = listedFile(named: file) { return known }
        guard let query = FileQuery(name: file, kind: nil) else { throw MacActionError.notFound(file) }
        let found = try await onMac { try await $0.findFiles(query, limit: Self.maxFiles) }.files
        let exact = found.filter { $0.name.caseInsensitiveCompare(file) == .orderedSame }
        if exact.count == 1 { return exact[0].path }
        if found.count == 1 { return found[0].path }
        guard !found.isEmpty else { throw MacActionError.notFound(file) }
        lastResults = found
        throw MacActionError.notAllowed("several files match, ask the user which one:\n\(list(found))")
    }

    /// Nil when no file of the last list has this name, or more than one.
    private func listedFile(named name: String) -> String? {
        let known = lastResults.filter {
            [$0.name, $0.name.showingHiddenCharacters].contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
        return known.count == 1 ? known[0].path : nil
    }

    private func list(_ files: [FoundFile]) -> String {
        files.map { location.display($0.path) }.joined(separator: "\n")
    }

    /// Local time as "yyyy-MM-dd HH:mm", or a date alone, which means 9:00. An unreadable date is an
    /// error, so a reminder is never created without the time the user asked for.
    static func parseDue(_ text: String?) throws -> Date? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.isLenient = false
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        formatter.dateFormat = "yyyy-MM-dd"
        if let day = formatter.date(from: text) {
            return Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day)
        }
        throw MacActionError.notAllowed("the due date must look like 2026-01-31 15:00")
    }
}
