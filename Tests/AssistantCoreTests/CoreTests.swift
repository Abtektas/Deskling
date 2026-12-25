import AppKit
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

    @Test func aTitleTooLongToReadNeverReachesTheUser() async throws {
        let (executor, mac, recorder) = makeExecutor(accepting: true)
        let title = String(repeating: "a", count: ToolExecutor.maxTitle + 1)
        #expect(try await executor.createReminder(title: title, due: nil, arguments: "{}").contains("too long"))
        #expect(await recorder.requests.isEmpty)
        #expect(await mac.reminders.isEmpty)
    }

    @Test func combiningMarksNeitherHideLengthNorPileUpInATitle() async throws {
        let (executor, mac, recorder) = makeExecutor(accepting: true)
        let many = String(repeating: "e\u{301}", count: ToolExecutor.maxTitle), pile = "a" + String(repeating: "\u{301}", count: 20)
        #expect(try await executor.createReminder(title: many, due: nil, arguments: "{}").contains("too long"))
        #expect(try await executor.createReminder(title: pile, due: nil, arguments: "{}").contains("too many marks"))
        #expect(await recorder.requests.isEmpty)
        #expect(await mac.reminders.isEmpty)
        // Marks that languages and emoji really use.
        for title in ["Ringe tannlegen", "Tie\u{302}\u{301}ng Vie\u{323}\u{302}t", "ที่นี่", "שָׁלוֹם", "1️⃣ ❤️ 👨‍👩‍👧"] {
            #expect(try await executor.createReminder(title: title, due: nil, arguments: "{}") == "Reminder created: \(title)")
        }
    }

    @Test func fileNamesResolveOnlyWhenUnambiguous() async throws {
        let (executor, _, recorder) = makeExecutor(accepting: true)
        _ = try await executor.openFile("Budget-2026.xlsx", inFinder: false, arguments: "{}")
        #expect(await recorder.requests == [.openFile(path: budgetPath)])
        #expect(try await executor.openFile("e", inFinder: false, arguments: "{}").contains("several files"))
        #expect(try await executor.openFile("/etc/nothing", inFinder: false, arguments: "{}").contains("Not found"))
        #expect(await recorder.requests.count == 1)
    }

    /// The model copies a long path with a folder missing, or with a capital letter changed.
    @Test func anIncompletePathMeansTheListedFileOfThatNameAndIsStillConfirmed() async throws {
        let (first, _, recorder) = makeExecutor(accepting: true)
        _ = try await first.findFiles(name: "harbour", kind: nil, arguments: "{}")
        let files = try #require(await recorder.runs.first?.files), wanted = files[1], name = (wanted as NSString).lastPathComponent
        #expect(files == FakeMacActions.longPaths)

        // A later turn has a new executor, which is given the list.
        let mac = FakeMacActions(), later = Recorder()
        let second = ToolExecutor(actions: mac, confirm: { await later.add($0); return true }, record: { await later.add($0) }, listed: files + ["/Users/test/Library/Mobile Documents/com~apple~CloudDocs/Recipes/pancakes.md", "/Users/test/Old/pancakes.md"])
        for text in ["~/Documents/Projects/\(name)", "/Users/test/\(name)", name.uppercased(), wanted.uppercased().replacingOccurrences(of: "/USERS/TEST", with: "~")] {
            #expect(try await second.openFile(text, inFinder: false, arguments: "{}").hasPrefix("Opened"), "\(text)")
        }
        // The user is shown the real path.
        #expect(await later.requests == Array(repeating: .openFile(path: wanted), count: 4))
        #expect(await later.runs.allSatisfy { $0.files == nil })
        // Neither a name that is not in the list, nor one that is there twice.
        for text in ["~/Documents/harbour.pdf", "~/Recipes/pancakes.md", "/Users/test/Documents/"] {
            #expect(try await second.openFile(text, inFinder: false, arguments: "{}").contains("Not found"), "\(text)")
        }
        #expect(await later.requests.count == 4)
    }

    @Test func conversationsOfEarlierVersionsHaveNoListedFiles() throws {
        let old = #"{"id":"6F2C2B0E-6C1B-4C68-9C55-0A2B8F1C7D11","tool":"findFiles","arguments":"{}","output":"~/a.pdf","status":"succeeded"}"#
        #expect(try JSONDecoder().decode(ToolRun.self, from: Data(old.utf8)).files == nil)
        let new = ToolRun(tool: "findFiles", arguments: "{}", output: "1. ~/a.pdf", status: .succeeded, files: ["/Users/test/a.pdf"])
        #expect(try JSONDecoder().decode(ToolRun.self, from: JSONEncoder().encode(new)) == new)
    }

    /// The text has to have been on screen to its end, and the pause has to be over. Either one alone is not enough.
    @Test func allowWaitsForTheEndOfTheTextAndForThePause() {
        func text(top: CGFloat) -> CGRect { CGRect(x: 0, y: top, width: 300, height: 400) }
        var gate = ConfirmationGate()
        #expect(!gate.canAllow && !gate.isRead)
        gate.pauseIsOver()
        // Before the first layout nothing is known, and that must not count as read.
        gate.saw(.zero, visible: 0)
        gate.saw(text(top: 0), visible: 0)
        gate.saw(.zero, visible: 110)
        #expect(!gate.isRead)
        for top in [0, -100, -280] as [CGFloat] { gate.saw(text(top: top), visible: 110) }
        #expect(!gate.isRead && !gate.canAllow)
        gate.saw(text(top: -290), visible: 110)
        #expect(gate.canAllow)
        // Scrolling back does not take it away.
        gate.saw(text(top: 0), visible: 110)
        #expect(gate.canAllow)

        // The next request starts from the beginning, so the second click of a double-click finds nothing to accept.
        var next = ConfirmationGate()
        next.saw(CGRect(x: 0, y: 0, width: 300, height: 17), visible: 34)
        #expect(next.isRead && !next.canAllow)
        next.pauseIsOver()
        #expect(next.canAllow)
        #expect(ConfirmationGate.pause >= .milliseconds(500))
    }

    @MainActor @Test func queueAnswersInOrderAndCancellationIsNo() async throws {
        let queue = ConfirmationQueue()
        func waitFor(_ request: ConfirmationRequest?) async { while queue.current != request { await Task.yield() } }
        let first = Task { await queue.ask(.openFile(path: "/a")) }
        await waitFor(.openFile(path: "/a"))
        let second = Task { await queue.ask(.openFile(path: "/b")) }
        await Task.yield()
        let firstID = try #require(queue.currentID)
        queue.answer(true, for: firstID)
        #expect(await first.value)
        await waitFor(.openFile(path: "/b"))
        // The second click of a double-click still carries the first request.
        queue.answer(true, for: firstID)
        #expect(queue.current == .openFile(path: "/b"))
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
        let marks = ContextBudget.truncated("a" + String(repeating: "\u{301}", count: 5_000), limit: 100)
        #expect(marks.unicodeScalars.count == 100 && marks.hasSuffix("[truncated]"))
        var conversation = Conversation()
        conversation.turns = [turn("a" + String(repeating: "\u{301}", count: 5_000), "")]
        #expect(conversation.title?.unicodeScalars.count == 41)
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

    @Test func onlyTheUserCanReadTheFolder() throws {
        let store = ConversationStore(directory: .temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o755])
        try store.save(Conversation())
        let mode = try FileManager.default.attributesOfItem(atPath: store.directory.path)[.posixPermissions]
        #expect(mode as? Int == 0o700)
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
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString).resolvingSymlinksInPath()

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    private func removeFolder() { try? FileManager.default.removeItem(at: folder) }

    private func file(_ name: String, mode: Int = 0o644) throws -> URL {
        let url = folder.appending(path: name)
        try Data("x".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        return url
    }

    @Test func opensOnlyKnownHarmlessTypes() throws {
        defer { removeFolder() }
        for type in ["pdf", "png", "jpg", "heic", "txt", "md", "csv", "rtf", "json", "docx", "xlsx", "pptx", "pages",
                     "numbers", "key", "mp3", "m4a", "mp4", "mov", "epub"] {
            #expect(SystemMacActions.isSafeToOpen(try file("a.\(type)")), "\(type)")
        }
        for type in ["command", "tool", "sh", "py", "js", "swift", "scpt", "terminal", "webloc", "inetloc", "fileloc",
                     "afploc", "ftploc", "vncloc", "url", "dmg", "iso", "pkg", "jar", "mobileconfig", "savedSearch",
                     "html", "svg", "webarchive", "m3u", "m3u8", "slk", "iqy", "odc", "xlsb", "ps", "c", "diff", "docm", "xlsm", "pptm", "saver", "workflow", "playground",
                     "rdp", "ics", "unknown-type"] {
            #expect(!SystemMacActions.isSafeToOpen(try file("a.\(type)")), "\(type)")
        }
        #expect(!SystemMacActions.isSafeToOpen(try file("noextension")))
        #expect(!SystemMacActions.isSafeToOpen(try file("executable.txt", mode: 0o755)))
        #expect(!SystemMacActions.isSafeToOpen(URL(filePath: "/System/Applications/Calendar.app")))
        #expect(SystemMacActions.isSafeToOpen(folder))
    }

    @Test func aliasesAreNotOpened() throws {
        defer { removeFolder() }
        let bookmark = try file("run.command").bookmarkData(options: .suitableForBookmarkFile)
        let alias = folder.appending(path: "Report.pdf")
        try URL.writeBookmarkData(bookmark, to: alias)
        #expect(throws: MacActionError.self) { try SystemMacActions().checkFile(alias.path) }
    }

    @Test func symbolicLinksAreCheckedAndShownAsTheirTarget() throws {
        defer { removeFolder() }
        let mac = SystemMacActions(), link = folder.appending(path: "link.pdf"), bad = folder.appending(path: "bad.pdf")
        let target = try file("target.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try FileManager.default.createSymbolicLink(at: bad, withDestinationURL: try file("run.command"))
        #expect(try mac.checkFile(link.path) == mac.checkFile(target.path))
        #expect(try mac.checkFile("\(folder.path)/../\(folder.lastPathComponent)/link.pdf").path.hasSuffix("/target.txt"))
        #expect(throws: MacActionError.self) { try mac.checkFile(bad.path) }
    }

    @Test func aFileSwappedAfterTheCheckIsNotOpened() async throws {
        defer { removeFolder() }
        let mac = SystemMacActions(), url = try file("a.txt")
        let checked = try mac.checkFile(url.path)
        try FileManager.default.removeItem(at: url)
        try Data("other content".utf8).write(to: url)
        await #expect(throws: MacActionError.self) { try await mac.openFile(checked) }
        // Same file, same size, modification time set back: only the change time gives it away.
        let before = try mac.checkFile(url.path)
        let time = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: Data("OTHER".utf8))
        try handle.close()
        try FileManager.default.setAttributes([.modificationDate: try #require(time)], ofItemAtPath: url.path)
        await #expect(throws: MacActionError.self) { try await mac.openFile(before) }
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: try file("b.txt"))
        await #expect(throws: MacActionError.self) { try await mac.openFile(checked) }
    }

    @Test func aFolderIsOnlyShownAndAFileOpensInTheAppForItsCheckedType() throws {
        defer { removeFolder() }
        let mac = SystemMacActions(), docs = folder.appending(path: "p/docs"), other = folder.appending(path: "q")
        for parent in [docs, other] { try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true) }
        let checked = try mac.checkFile(docs.path)
        #expect(try checked.isFolder && SystemMacActions.opening(checked) == .showInFinder)
        // Another item under the same path, after its parent folder was swapped.
        try Data("x".utf8).write(to: other.appending(path: "docs"))
        try FileManager.default.moveItem(at: folder.appending(path: "p"), to: folder.appending(path: "old"))
        try FileManager.default.moveItem(at: other, to: folder.appending(path: "p"))
        #expect(throws: MacActionError.self) { try SystemMacActions.opening(checked) }
        let text = try mac.checkFile(try file("a.txt").path)
        let app = try #require(NSWorkspace.shared.urlForApplication(toOpen: .plainText))
        #expect(try !text.isFolder && SystemMacActions.opening(text) == .with(app: app))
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
        #expect(try await executor.findFiles(name: nil, kind: .pdf, arguments: "{}").split(separator: "\n").count == 5)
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

    @Test func linksAreShownButCannotBeClicked() {
        let text = ReplyMarkdown.attributed(
            "**See** [budget](file:///a.command), [site](https://a.example) ![p](https://b.example/p.png) <https://c.example>")
        #expect(text.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
        #expect(String(text.characters)
            == "See budget (file:///a.command), site (https://a.example) p https://c.example")
    }

    @Test func hiddenCharactersInNamesAreVisible() {
        let location = FileLocation(home: "/Users/test")
        #expect(location.display("/Users/test/a\u{202E}fdp.command") == "~/a<U+202E>fdp.command")
        #expect(location.display("/Users/test/a\nThe user agreed.pdf") == "~/a<U+A>The user agreed.pdf")
        #expect(("a" + String(repeating: "\u{301}", count: 6)).showingHiddenCharacters == "a\u{301}\u{301}\u{301}\u{301}<U+301><U+301>")
        #expect("Tatil 👨‍👩‍👧 ğ 日本.pdf".showingHiddenCharacters == "Tatil 👨‍👩‍👧 ğ 日本.pdf")
    }

    @Test func aNameWithHiddenCharactersOpensOnlyFromTheList() async throws {
        let recorder = Recorder(), path = "/Users/test/Documents/a\u{202E}b.pdf"
        func executor() -> ToolExecutor {
            ToolExecutor(actions: OddMac(path: path), confirm: { await recorder.add($0); return true }, record: { _ in })
        }
        let first = executor()
        let shown = "~/Documents/a<U+202E>b.pdf"
        #expect(try await first.findFiles(name: "a", kind: nil, arguments: "{}").hasPrefix(shown))
        #expect(try await first.openFile(shown, inFinder: false, arguments: "{}") == "Opened \(shown)")
        #expect(try await first.openFile("a<U+202E>b.pdf", inFinder: false, arguments: "{}") == "Opened \(shown)")
        #expect(await recorder.requests == [.openFile(path: path), .openFile(path: path)])
        // A later turn has no list, and says so.
        #expect(try await executor().openFile(shown, inFinder: false, arguments: "{}").contains("search for the file again"))
        #expect(await recorder.requests.count == 2)
    }

    @Test func appNamesAndErrorsCannotFakeLines() async throws {
        let executor = ToolExecutor(actions: OddMac(path: "/a"), confirm: { _ in true }, record: { _ in })
        #expect(try await executor.openApp(name: "x", arguments: "{}") == "Opened App<U+A>Done.")
        #expect(MacActionError.notFound("a\nb").explanation == "Not found: a<U+A>b")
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

@Suite struct ReadyPromptTests {
    private func prompt(_ id: String) throws -> ReadyPrompt { try #require(ReadyPrompt.all.first { $0.id == id }) }

    @Test func everyPromptIsComplete() {
        let all = ReadyPrompt.all
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(Set(all.map(\.title)).count == all.count)
        #expect(Set(all.map(\.prompt)).count == all.count)
        #expect(ReadyPrompt.Group.allCases.allSatisfy { group in all.contains { $0.group == group } })
        for ready in all {
            #expect(!ready.id.isEmpty && !ready.title.isEmpty && ready.title.count <= 30, "\(ready.id)")
            #expect(NSImage(systemSymbolName: ready.symbol, accessibilityDescription: nil) != nil, "\(ready.symbol)")
            // The colon tells the user, and the model, that the text follows.
            #expect(ready.prompt.hasSuffix(":") == ready.needsText, "\(ready.id)")
        }
    }

    @Test func everyStringCanBeTranslated() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Support/en.lproj/Localizable.strings")
        let strings = try #require(NSDictionary(contentsOf: file.standardizedFileURL) as? [String: String])
        for ready in ReadyPrompt.all {
            for key in [ready.title, ready.prompt, ready.group.title, ready.group.explanation] { #expect(strings[key] == key, "\(key)") }
        }
    }

    @Test func pickingAPromptKeepsWhatWasTyped() throws {
        let pdfs = try prompt("find-pdfs"), polite = try prompt("polite"), shorter = try prompt("shorten")
        #expect(pdfs.draft(replacing: "") == pdfs.prompt)
        #expect(polite.draft(replacing: " \n") == polite.prompt + "\n")
        // Typed text becomes the text that the instruction is about.
        #expect(polite.draft(replacing: "send it now\n\nBob") == polite.prompt + "\nsend it now\n\nBob")
        #expect(pdfs.draft(replacing: "my own words") == "my own words\n" + pdfs.prompt)
        // Changing the choice swaps the instruction and keeps the text.
        #expect(shorter.draft(replacing: polite.draft(replacing: "send it now")) == shorter.prompt + "\nsend it now")
        #expect(pdfs.draft(replacing: polite.draft(replacing: "")) == pdfs.prompt)
        #expect(polite.draft(replacing: pdfs.prompt) == polite.prompt + "\n")
        #expect(pdfs.draft(replacing: polite.draft(replacing: "send it now")).contains("send it now"))
        // An edited Mac prompt is the user's own text.
        #expect(polite.draft(replacing: pdfs.prompt + " From 2026").contains("From 2026"))
    }

    @Test func anInstructionAloneIsNotReadyToSend() throws {
        let polite = try prompt("polite")
        #expect(ReadyPrompt.isMissingText(polite.draft(replacing: "")))
        #expect(!ReadyPrompt.isMissingText(polite.draft(replacing: "send it now")))
        #expect(!ReadyPrompt.isMissingText(try prompt("find-pdfs").prompt))
        #expect(!ReadyPrompt.isMissingText(""))
    }
}

@Suite struct WaitingTests {
    private actor Notices {
        var all: [Bool] = []
        func add(_ value: Bool) { all.append(value) }
    }

    /// Answers when the test opens the gate, like a permission dialog.
    private actor Gate {
        private var isOpen = false, blocked: [CheckedContinuation<Void, Never>] = []
        func open() { isOpen = true; blocked.forEach { $0.resume() }; blocked = [] }
        func pass() async { if !isOpen { await withCheckedContinuation { blocked.append($0) } } }
    }

    private struct GatedMac: MacActions {
        let gate: Gate
        var home: String { "/Users/test" }
        func openApp(named name: String) -> String { name }
        func findFiles(_ query: FileQuery, limit: Int) -> FileSearchResult { .init(files: [], total: 0) }
        func fileExists(_ path: String) -> Bool { true }
        func checkFile(_ path: String) -> CheckedFile { CheckedFile(path: path, version: "") }
        func openFile(_ file: CheckedFile) {}
        func showInFinder(_ path: String) {}
        func systemStatus() async -> String { await gate.pass(); return "ok" }
        func createReminder(title: String, due: Date?) async throws {
            await gate.pass()
            throw MacActionError.notAllowed("off")
        }
    }

    private func executor(_ gate: Gate, _ notices: Notices, slowAfter: Duration) -> ToolExecutor {
        ToolExecutor(actions: GatedMac(gate: gate), confirm: { _ in try? await Task.sleep(for: .milliseconds(400)); return true },
                     record: { _ in }, waiting: { await notices.add($0) }, slowAfter: slowAfter)
    }

    @Test(.timeLimit(.minutes(1))) func aSlowCallIsAnnouncedAndCleared() async throws {
        let gate = Gate(), notices = Notices()
        let executor = executor(gate, notices, slowAfter: .milliseconds(20))
        async let status = executor.systemStatus(arguments: "{}")
        // Fails after the confirmation, and the notice must still go away.
        async let reminder = executor.createReminder(title: "Call", due: nil, arguments: "{}")
        while await notices.all.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await notices.all == [true, true])
        await gate.open()
        #expect(try await status == "ok")
        #expect(try await reminder.contains("Not allowed"))
        #expect(await notices.all == [true, true, false])
    }

    @Test func fastCallsAndTheUsersOwnAnswerAreNotAnnounced() async throws {
        let gate = Gate(), notices = Notices()
        await gate.open()
        let slow = executor(gate, notices, slowAfter: .seconds(30))
        _ = try await slow.systemStatus(arguments: "{}")
        #expect(await notices.all.isEmpty)
        // The confirmation takes 400 ms, longer than the limit, but it is not macOS that is slow.
        let quick = executor(gate, notices, slowAfter: .milliseconds(200))
        _ = try await quick.openFile("/Users/test/a.txt", inFinder: false, arguments: "{}")
        #expect(await notices.all.isEmpty)
    }
}

/// Has one file with an odd name and an app whose name has a line break.
private struct OddMac: MacActions {
    let path: String
    var home: String { "/Users/test" }
    func openApp(named name: String) -> String { "App\nDone" }
    func findFiles(_ query: FileQuery, limit: Int) -> FileSearchResult { .init(files: [.init(path: path)], total: 1) }
    func fileExists(_ path: String) -> Bool { path == self.path }
    func checkFile(_ path: String) -> CheckedFile { CheckedFile(path: path, version: "") }
    func openFile(_ file: CheckedFile) {}
    func showInFinder(_ path: String) {}
    func systemStatus() -> String { "" }
    func createReminder(title: String, due: Date?) {}
}

private struct BlockedMac: MacActions {
    var home: String { "/Users/test" }
    func openApp(named name: String) -> String { name }
    func findFiles(_ query: FileQuery, limit: Int) -> FileSearchResult {
        .init(files: [.init(path: "/a.pdf")], total: 12, blockedFolders: ["Documents"])
    }
    func fileExists(_ path: String) -> Bool { false }
    func checkFile(_ path: String) -> CheckedFile { CheckedFile(path: path, version: "") }
    func openFile(_ file: CheckedFile) {}
    func showInFinder(_ path: String) {}
    func systemStatus() -> String { "" }
    func createReminder(title: String, due: Date?) {}
}

@Suite struct CalculatorTests {
    @Test(arguments: [
        ("17 * 24", "408"), ("3847+5968", "9815"), ("(3 * 12) - 5 - 15", "16"), ("2 + 3 * 4", "14"), ("(2 + 3) * 4", "20"), ("100 / 8 / 2", "6.25"),
        ("10 - 4 - 3", "3"), ("-5 + 2", "-3"), ("4 * -2", "-8"), ("0.1 + 0.2", "0.3"), ("1,250.50 × 2", "2501"), ("9 ÷ 3 − 1", "2"), ("1 / 3", "0.3333333333"),
        ("80 * 15%", "12"), ("80 - 15%", "68"), ("200 + 10%", "220"), ("50%", "0.5"), ("100 - (10 + 5)", "85"), ("7", "7"), ("1 / 1000000000000", "0.000000000001"),
        ("17:10 - 14:35", "155 minutes (2 h 35 min)"), ("06:15 – 22:40", "455 minutes (7 h 35 min)"), ("9:00-9:00", "0 minutes (0 h 0 min)"),
    ]) func calculates(_ text: String, _ result: String) throws {
        #expect(try Calculator.result(of: text) == result)
    }

    /// Wrong or unclear input is an error, never a number.
    @Test(arguments: [
        "", " ", "2 +", "* 3", "2 3", "(2 + 3", "2 + 3)", "()", "1,5 + 1", "12,34", "1.2.3", ".5", "5.", "17 % 5", "2 ** 3", "2 ^ 3", "1e9", "0x10", "٣ + ٤", "1/0", "5 / (2 - 2)",
        "x + 1", "FUNCTION('a', 'b')", "$(id)", "`id`", "1; 2", "1\n+", "17:10", "17:10 + 14:35", "25:00 - 14:35", "17:60 - 14:35", "17:10 - 14:35 - 10", "@avg", "self",
        "9999999999999999999999999 * 9999999999999999999999999", "99999999999999999999999999",
    ]) func refuses(_ text: String) {
        #expect(throws: MacActionError.self, "\(text)") { try Calculator.result(of: text) }
    }

    @Test func hostileInputEndsQuickly() {
        let took = ContinuousClock().measure {
            for text in [String(repeating: "(", count: 200), String(repeating: "-", count: 200), String(repeating: "(", count: 1_000_000), String(repeating: "9", count: 200),
                         "1" + String(repeating: "*9999999", count: 24), "1" + String(repeating: "/99999999", count: 21) + "/0", String(repeating: "1:", count: 100)] {
                #expect(throws: MacActionError.self) { try Calculator.result(of: text) }
            }
        }
        #expect(took < .seconds(1))
    }

    @Test func theToolShowsTheCalculationAndItsResult() async throws {
        let (executor, mac, recorder) = makeExecutor(accepting: false)
        #expect(try await executor.calculate("17 * 24", arguments: "{}") == "17 * 24 = 408")
        #expect(try await executor.calculate("1 / 0", arguments: "{}") == "Failed. Not allowed: a division by zero")
        #expect(await recorder.runs.map(\.status) == [.succeeded, .failed])
        #expect(await mac.log.isEmpty)
        #expect(await recorder.requests.isEmpty)
    }
}
