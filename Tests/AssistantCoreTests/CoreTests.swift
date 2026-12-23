@testable import AssistantCore
import FakeMac
import Foundation
import FoundationModels
import Testing

private actor Recorder {
    var runs: [ToolRun] = []
    var requests: [ConfirmationRequest] = []
    func add(_ run: ToolRun) { runs.append(run) }
    func add(_ request: ConfirmationRequest) { requests.append(request) }
}

private func makeExecutor(accepting: Bool) -> (ToolExecutor, FakeMacActions, Recorder) {
    let mac = FakeMacActions(), recorder = Recorder()
    let executor = ToolExecutor(actions: mac, confirm: { await recorder.add($0); return accepting },
                                record: { await recorder.add($0) })
    return (executor, mac, recorder)
}

private func turn(_ prompt: String, _ reply: String) -> Turn {
    var turn = Turn(prompt: prompt)
    turn.reply = reply
    return turn
}

private let budgetPath = "/Users/test/Documents/budget-2026.xlsx"

@Suite struct ConfirmationGateTests {
    @Test func decliningRunsNothing() async throws {
        let (executor, mac, recorder) = makeExecutor(accepting: false)
        #expect(try await executor.openFile(budgetPath, inFinder: false, arguments: "{}").contains("declined"))
        #expect(try await executor.createReminder(title: "Call", due: nil, arguments: "{}").contains("declined"))
        #expect(await mac.log.isEmpty)
        #expect(await mac.reminders.isEmpty)
        #expect(await recorder.runs.map(\.status) == [.declined, .declined])
    }

    @Test func acceptingRunsOnceWithWhatWasShown() async throws {
        let (executor, mac, recorder) = makeExecutor(accepting: true)
        _ = try await executor.openFile(budgetPath, inFinder: false, arguments: "{}")
        _ = try await executor.createReminder(title: "Call", due: "2027-01-05 15:00", arguments: "{}")
        #expect(await mac.log == ["openFile \(budgetPath)", "createReminder Call"])
        let due = try ToolExecutor.parseDue("2027-01-05 15:00")
        #expect(await recorder.requests == [.openFile(path: budgetPath), .createReminder(title: "Call", due: due)])
        #expect(await mac.reminders.first?.due == due)
    }

    @Test func otherToolsDoNotAsk() async throws {
        let (executor, _, recorder) = makeExecutor(accepting: false)
        _ = try await executor.openApp(name: "Safari", arguments: "{}")
        _ = try await executor.findFiles(name: "budget", kind: nil, arguments: "{}")
        _ = try await executor.openFile(budgetPath, inFinder: true, arguments: "{}")
        _ = try await executor.systemStatus(arguments: "{}")
        #expect(await recorder.requests.isEmpty)
        #expect(await recorder.runs.allSatisfy { $0.status == .succeeded })
    }

    @Test func unreadableDateNeverReachesTheUser() async throws {
        let (executor, mac, recorder) = makeExecutor(accepting: true)
        #expect(try await executor.createReminder(title: "Call", due: "tomorrow", arguments: "{}").contains("due date"))
        #expect(await recorder.requests.isEmpty)
        #expect(await mac.reminders.isEmpty)
    }

    @Test func fileNamesResolveOnlyWhenUnambiguous() async throws {
        let (executor, _, recorder) = makeExecutor(accepting: true)
        _ = try await executor.openFile("Budget-2026.xlsx", inFinder: false, arguments: "{}")
        #expect(await recorder.requests == [.openFile(path: budgetPath)])
        #expect(try await executor.openFile("e", inFinder: false, arguments: "{}").contains("several files"))
        #expect(try await executor.openFile("/etc/nothing", inFinder: false, arguments: "{}").contains("Not found"))
        #expect(await recorder.requests.count == 1)
    }

    @MainActor @Test func queueAnswersInOrderAndCancellationIsNo() async throws {
        let queue = ConfirmationQueue()
        func waitFor(_ request: ConfirmationRequest?) async { while queue.current != request { await Task.yield() } }
        let first = Task { await queue.ask(.openFile(path: "/a")) }
        await waitFor(.openFile(path: "/a"))
        let second = Task { await queue.ask(.openFile(path: "/b")) }
        await Task.yield()
        queue.answer(true)
        #expect(await first.value)
        await waitFor(.openFile(path: "/b"))
        second.cancel()
        #expect(await second.value == false)
        #expect(queue.current == nil)
    }
}

@Suite struct ContextTests {
    @Test func truncationKeepsTheLimitAndSaysSo() {
        #expect(ContextBudget.truncated("short", limit: 20) == "short")
        let long = ContextBudget.truncated(String(repeating: "a", count: 500), limit: 100)
        #expect(long.count == 100 && long.hasSuffix("[truncated]"))
    }

    @Test func toolOutputIsTruncated() async throws {
        let (executor, _, recorder) = makeExecutor(accepting: true)
        let output = try await executor.openApp(name: String(repeating: "x", count: 5000), arguments: "{}")
        #expect(output.count == 900)
        #expect(await recorder.runs.first?.output == output)
    }

    @Test func keepsTheMostRecentTurnsInOrder() {
        let turns = (1...10).map { turn("p\($0)", String(repeating: "a", count: 300)) }
        let kept = ContextBudget.recentTurns(turns, within: 320)
        #expect(kept.map(\.prompt) == ["p8", "p9", "p10"])
        #expect(ContextBudget.recentTurns(turns, within: 0).isEmpty)
    }

    @Test func skipsFailedTurns() {
        #expect(ContextBudget.recentTurns([turn("a", "b"), turn("failed", "")], within: 100).map(\.prompt) == ["a"])
    }

    @Test func historyBudgetFitsTheBaselineWindow() {
        #expect(ContextBudget.historyTokens(contextSize: 4096, prompt: "hi") == 4096 - 700 - 900 - 1)
        #expect(ContextBudget.historyTokens(contextSize: 4096, prompt: String(repeating: "a", count: 20000)) == 0)
    }

    @MainActor @Test func transcriptReplaysToolCalls() {
        var past = turn("find budget", "Here it is.")
        past.toolRuns = [ToolRun(tool: "findFiles", arguments: #"{"name":"budget"}"#, output: "x", status: .succeeded)]
        let kinds = Assistant.transcript([past], tools: [], instructions: "i").map { entry in
            switch entry {
            case .instructions: "instructions"
            case .prompt: "prompt"
            case .toolCalls: "toolCalls"
            case .toolOutput: "toolOutput"
            case .response: "response"
            default: "other"
            }
        }
        #expect(kinds == ["instructions", "prompt", "toolCalls", "toolOutput", "response"])
    }

    @Test func mapsModelErrors() {
        let context = LanguageModelSession.GenerationError.Context(debugDescription: "")
        #expect(ChatFailure(LanguageModelSession.GenerationError.exceededContextWindowSize(context)) == .contextOverflow)
        #expect(ChatFailure(LanguageModelSession.GenerationError.guardrailViolation(context)) == .guardrail)
        #expect(ChatFailure(CancellationError()) == .cancelled)
        if #available(macOS 27.0, *) {
            #expect(ChatFailure(LanguageModelError.contextSizeExceeded(
                .init(contextSize: 1, tokenCount: 2, debugDescription: ""))) == .contextOverflow)
            #expect(ChatFailure(LanguageModelError.refusal(.init(explanation: "", debugDescription: ""))) == .refusal)
        }
    }
}

@Suite struct StoreTests {
    @Test func savesLoadsAndDeletes() throws {
        let store = ConversationStore(directory: .temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        #expect(store.load().isEmpty)
        var old = Conversation(), new = Conversation()
        old.turns = [turn("first line\nsecond", "ğ 日本")]
        old.turns[0].toolRuns = [ToolRun(tool: "openApp", arguments: "{}", output: "Opened", status: .succeeded)]
        old.updatedAt = Date(timeIntervalSince1970: 1)
        new.updatedAt = Date(timeIntervalSince1970: 2)
        try store.save(old)
        try store.save(new)
        #expect(store.load().map(\.id) == [new.id, old.id])
        #expect(store.load().last?.turns == old.turns)
        #expect(old.title == "first line")
        try store.delete(new.id)
        #expect(store.load().map(\.id) == [old.id])
    }

    @Test func leavesUnreadableFilesInPlace() throws {
        let store = ConversationStore(directory: .temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.save(Conversation())
        let broken = store.directory.appending(path: "broken.json")
        try Data("{".utf8).write(to: broken)
        #expect(store.load().count == 1)
        #expect(FileManager.default.fileExists(atPath: broken.path))
    }
}

@Suite struct SystemMacTests {
    @Test func refusesToOpenFilesThatRunCode() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func file(_ name: String, mode: Int = 0o644) throws -> URL {
            let url = folder.appending(path: name)
            try Data("x".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
            return url
        }
        #expect(SystemMacActions.canRunCode(try file("a.command")))
        #expect(SystemMacActions.canRunCode(try file("a.py")))
        #expect(SystemMacActions.canRunCode(try file("noextension", mode: 0o755)))
        #expect(SystemMacActions.canRunCode(URL(filePath: "/System/Applications/Calendar.app")))
        #expect(!SystemMacActions.canRunCode(try file("a.txt")))
        #expect(!SystemMacActions.canRunCode(try file("a.pdf")))
        #expect(!SystemMacActions.canRunCode(folder))
    }

    @Test func readsTheRealSystemStatus() async throws {
        let status = try await SystemMacActions().systemStatus()
        #expect(status.contains("Disk:") && status.contains("Memory:") && status.contains("macOS"))
    }

    @Test func knowsTheBuiltInApps() {
        let names = Set(SystemMacActions.installedApps().map(\.lastPathComponent))
        #expect(names.isSuperset(of: ["Safari.app", "Calendar.app", "Finder.app"]))
    }
}

@Suite struct FileSearchTests {
    private let home = "/Users/test"

    private func rank(_ paths: [String], name: String? = nil, kind: FileKind? = nil, repositories: Set<String> = []) throws -> [String] {
        // Later paths are newer.
        let candidates = paths.enumerated().map {
            FileRanking.Candidate(path: "\(home)/\($0.element)", date: Date(timeIntervalSince1970: Double($0.offset)))
        }
        let query = try #require(FileQuery(name: name, kind: kind))
        return FileRanking(home: home) { repositories.contains($0) }.rank(candidates, for: query)
            .map { String($0.path.dropFirst(home.count + 1)) }
    }

    @Test func queryFiltersByNameAndType() {
        #expect(FileQuery(name: "tax 2026", kind: nil)?.spotlight
            == "kMDItemFSName == \"*tax*\"cd && kMDItemFSName == \"*2026*\"cd")
        #expect(FileQuery(name: nil, kind: .pdf)?.spotlight == "(kMDItemContentTypeTree == \"com.adobe.pdf\")")
        #expect(FileQuery(name: "tax", kind: .spreadsheet)?.spotlight == "kMDItemFSName == \"*tax*\"cd && "
            + "(kMDItemContentTypeTree == \"public.spreadsheet\" || kMDItemContentTypeTree == \"public.comma-separated-values-text\")")
    }

    @Test func sourceFilesAreNotMedia() {
        #expect(FileQuery(name: nil, kind: .video)?.spotlight == "(kMDItemContentTypeTree == \"public.movie\")"
            + " && kMDItemFSName != \"*.ts\"c && kMDItemFSName != \"*.mts\"c")
    }

    @Test func folderSearchNeedsAName() async throws {
        let (executor, mac, _) = makeExecutor(accepting: false)
        #expect(try await executor.findFiles(name: nil, kind: .folder, arguments: "{}").contains("needs a name"))
        #expect(await mac.log.isEmpty)
    }

    @Test func queryCannotBeEscaped() {
        #expect(FileQuery(name: "a\"||*", kind: nil)?.spotlight == "kMDItemFSName == \"*a||*\"cd")
        #expect(FileQuery(name: "*", kind: nil)?.spotlight == nil)
        #expect(FileQuery(name: " ", kind: nil) == nil)
        #expect(FileQuery(name: "my files", kind: nil) == nil)
    }

    @Test func wordsForATypeSelectTheType() {
        #expect(FileQuery(name: "PDF files", kind: nil) == FileQuery(name: nil, kind: .pdf))
        #expect(FileQuery(name: "latest photos", kind: .image) == FileQuery(name: nil, kind: .image))
        #expect(FileQuery(name: "invoice pdf", kind: .pdf)?.words == ["invoice"])
        #expect(FileQuery(name: "team photo", kind: nil)?.words == ["team", "photo"])
        #expect(FileQuery(name: "budget.pdf", kind: .pdf)?.words == ["budget.pdf"])
    }

    @Test func personalFilesComeFirstThenNewest() throws {
        #expect(try rank(["Documents/old.pdf", "Downloads/new.pdf", "Music/other.pdf",
                          "Library/Mobile Documents/com~apple~CloudDocs/cloud.pdf"], kind: .pdf)
            == ["Library/Mobile Documents/com~apple~CloudDocs/cloud.pdf", "Downloads/new.pdf", "Documents/old.pdf", "Music/other.pdf"])
    }

    @Test func developerFilesAreLeftOutOfTypeSearches() throws {
        let paths = ["Documents/a.pdf", "Documents/repo/docs/b.pdf", "Qt/6.12.0/c.pdf", "Documents/web/node_modules/d.pdf"]
        let repositories: Set = ["/Users/test/Documents/repo"]
        #expect(try rank(paths, kind: .pdf, repositories: repositories) == ["Documents/a.pdf"])
        #expect(try rank(Array(paths.dropFirst()), kind: .pdf, repositories: repositories).count == 3)
        #expect(try rank(paths, name: ".pdf", repositories: repositories).first == "Documents/a.pdf")
        #expect(try rank(paths, name: ".pdf", repositories: repositories).count == 4)
    }

    @Test func hiddenAndLibraryFilesAreNeverShown() throws {
        #expect(try rank(["Library/x.pdf", ".cache/x.pdf", "Documents/.secret/x.pdf"], kind: .pdf).isEmpty)
    }

    @Test func exactNameWins() throws {
        #expect(try rank(["Documents/invoice.pdf", "Documents/invoice-template.docx"], name: "Invoice").first == "Documents/invoice.pdf")
    }

    @Test func outputSaysWhatMatchedAndWhatWasNotSearched() async throws {
        let (executor, _, _) = makeExecutor(accepting: false)
        #expect(try await executor.findFiles(name: nil, kind: .video, arguments: "{}") == "Nothing matched: type video.")
        #expect(try await executor.findFiles(name: nil, kind: .pdf, arguments: "{}").split(separator: "\n").count == 3)
        #expect(try await executor.findFiles(name: nil, kind: nil, arguments: "{}").hasPrefix("Failed"))
        let blocked = ToolExecutor(actions: BlockedMac(), confirm: { _ in false }, record: { _ in })
        let output = try await blocked.findFiles(name: nil, kind: .pdf, arguments: "{}")
        #expect(output == "Not searched, macOS denied access: Documents.\nFirst 1 of 12:\n/a.pdf" + ToolExecutor.listNote)
    }
}

@Suite struct DisplayTests {
    private let cloudFile = "/Users/test/Library/Mobile Documents/com~apple~CloudDocs/Recipes/pancakes.md"

    @Test(arguments: [
        "~/Library/Mobile Documents/com~apple~CloudDocs/a.pdf", "Saved ~~here~~ in ~/x and ~/y",
        "Edit __init__.py and _draft_ notes", "Unclosed `~/a~b~c", "a\nb",
    ])
    func pathsShowLiterally(text: String) {
        #expect(String(ReplyMarkdown.attributed(text).characters) == text)
    }

    @Test func emphasisAndCodeStillWork() {
        let text = ReplyMarkdown.attributed("**~/a_b~c** and `~/x_y~z`")
        #expect(String(text.characters) == "~/a_b~c and ~/x_y~z")
        #expect(text.runs.first?.inlinePresentationIntent == .stronglyEmphasized)
        #expect(text.runs.allSatisfy { $0.inlinePresentationIntent?.contains(.strikethrough) != true })
    }

    @Test func locationsAreFriendlyAndReversible() {
        let location = FileLocation(home: "/Users/test")
        #expect(location.display(cloudFile) == "iCloud Drive/Recipes/pancakes.md")
        #expect(location.display(budgetPath) == "~/Documents/budget-2026.xlsx")
        #expect(location.display("/Users/tester/a") == "/Users/tester/a")
        for path in [cloudFile, budgetPath, "/Volumes/USB/a.pdf"] { #expect(location.path(location.display(path)) == path) }
        #expect(location.path("budget.xlsx") == nil)
    }

    @Test func aListedFileOpensInALaterTurn() async throws {
        let (first, _, recorder) = makeExecutor(accepting: true)
        let toModel = try await first.findFiles(name: "pancakes", kind: nil, arguments: "{}")
        let shown = try #require(await recorder.runs.first?.output)
        #expect(shown == "iCloud Drive/Recipes/pancakes.md")
        #expect(toModel == shown + ToolExecutor.listNote)
        // Each turn has its own executor, so only the shown text carries over.
        let (second, mac, later) = makeExecutor(accepting: true)
        _ = try await second.openFile(shown, inFinder: true, arguments: "{}")
        _ = try await second.openFile(shown, inFinder: false, arguments: "{}")
        #expect(await mac.log == ["showInFinder \(cloudFile)", "openFile \(cloudFile)"])
        #expect(await later.requests == [.openFile(path: cloudFile)])
    }
}

private struct BlockedMac: MacActions {
    var home: String { "/Users/test" }
    func openApp(named name: String) -> String { name }
    func findFiles(_ query: FileQuery, limit: Int) -> FileSearchResult {
        .init(files: [.init(path: "/a.pdf")], total: 12, blockedFolders: ["Documents"])
    }
    func fileExists(_ path: String) -> Bool { false }
    func openFile(_ path: String) {}
    func showInFinder(_ path: String) {}
    func systemStatus() -> String { "" }
    func createReminder(title: String, due: Date?) {}
}
