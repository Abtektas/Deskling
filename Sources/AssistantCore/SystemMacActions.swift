import AppKit
import CoreServices
import EventKit
import IOKit.ps
import UniformTypeIdentifiers

/// The real Mac. Reached only through `ToolExecutor`.
public struct SystemMacActions: MacActions {
    public init() {}

    public var home: String { NSHomeDirectory() }

    // MARK: Apps

    /// Opens an installed app by name. Only known app folders are searched, so the model cannot pass a path.
    public func openApp(named name: String) async throws -> String {
        var wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if wanted.hasSuffix(".app") { wanted.removeLast(4) }
        guard !wanted.isEmpty else { throw MacActionError.notFound("an app without a name") }
        let apps = Self.installedApps()
        let exact = apps.filter { Self.names(of: $0).contains(wanted) }
        let matches = exact.isEmpty ? apps.filter { Self.names(of: $0).contains { $0.contains(wanted) } } : exact
        guard let app = matches.first else { throw MacActionError.notFound("an app named \(name)") }
        guard exact.count > 0 || matches.count == 1 else {
            let options = matches.prefix(5).map { $0.deletingPathExtension().lastPathComponent }
            throw MacActionError.notAllowed("several apps match: \(options.joined(separator: ", "))")
        }
        try await NSWorkspace.shared.openApplication(at: app, configuration: .init())
        return app.deletingPathExtension().lastPathComponent
    }

    private static func names(of app: URL) -> Set<String> {
        [app.deletingPathExtension().lastPathComponent.lowercased(),
         FileManager.default.displayName(atPath: app.path).lowercased().replacingOccurrences(of: ".app", with: "")]
    }

    static func installedApps() -> [URL] {
        let folders = ["/Applications", "/System/Applications", "/System/Cryptexes/App/System/Applications",
                       "/System/Library/CoreServices/Applications", NSHomeDirectory() + "/Applications"]
        func contents(_ folder: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                          options: .skipsHiddenFiles)) ?? []
        }
        let top = folders.flatMap { contents(URL(filePath: $0)) }
        let nested = top.filter { $0.pathExtension.isEmpty && $0.hasDirectoryPath }.flatMap(contents)
        let finder = URL(filePath: "/System/Library/CoreServices/Finder.app")
        return (top + nested).filter { $0.pathExtension == "app" } + [finder]
    }

    // MARK: Files

    /// Spotlight search in the home folder, ordered by `FileRanking`.
    @concurrent
    public func findFiles(_ query: FileQuery, limit: Int) async throws -> FileSearchResult {
        guard let text = query.spotlight else { return .init(files: [], total: 0) }
        let blocked = Self.blockedFolders()
        try Task.checkCancellation()
        let dateAttributes = [kMDItemLastUsedDate!, kMDItemContentModificationDate!, kMDItemDateAdded!]
        guard let search = MDQueryCreate(nil, text as CFString, dateAttributes as CFArray, nil) else {
            return .init(files: [], total: 0, blockedFolders: blocked)
        }
        MDQuerySetSearchScope(search, [home, "\(home)/\(FileRanking.iCloudDrive)"] as CFArray, 0)
        guard MDQueryExecute(search, CFOptionFlags(kMDQuerySynchronous.rawValue)) else {
            throw MacActionError.notAllowed("Spotlight search failed")
        }
        let found = (0..<MDQueryGetResultCount(search)).compactMap { index -> FileRanking.Candidate? in
            guard let result = MDQueryGetResultAtIndex(search, index) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(result).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { return nil }
            let dates = dateAttributes.compactMap { attribute in
                MDQueryGetAttributeValueOfResultAtIndex(search, attribute, index)
                    .map { Unmanaged<CFTypeRef>.fromOpaque($0).takeUnretainedValue() } as? Date
            }
            return .init(path: path, date: dates.max() ?? .distantPast)
        }
        let ranking = FileRanking(home: home) { FileManager.default.fileExists(atPath: $0 + "/.git") }
        let ranked = ranking.rank(found, for: query)
        return .init(files: ranked.prefix(limit).map { FoundFile(path: $0.path) }, total: ranked.count,
                     blockedFolders: blocked)
    }

    /// Spotlight silently leaves out folders the app may not read. Reading them first makes macOS ask
    /// the user once, and shows which ones are still off limits.
    private static func blockedFolders() -> [String] {
        ["Desktop", "Documents", "Downloads"].filter { folder in
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/" + folder)
                return false
            } catch {
                return (error as? CocoaError)?.code == .fileReadNoPermission
            }
        }
    }

    public func fileExists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

    public func openFile(_ path: String) async throws {
        let url = URL(filePath: path).resolvingSymlinksInPath()
        guard !Self.canRunCode(url) else {
            throw MacActionError.notAllowed("this kind of file can run code, so it can only be shown in Finder")
        }
        try await NSWorkspace.shared.open(url, configuration: .init())
    }

    /// Opening a script, an app or an installer would run it, which would amount to a shell tool.
    static func canRunCode(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey, .isExecutableKey])
        if values?.isDirectory != true && values?.isExecutable == true { return true }
        let risky: Set<String> = ["app", "command", "tool", "terminal", "sh", "zsh", "bash", "pkg", "mpkg", "dmg",
                                  "workflow", "action", "shortcut", "scpt", "scptd", "applescript", "jar",
                                  "mobileconfig", "prefpane", "inetloc", "fileloc", "webloc", "url"]
        if risky.contains(url.pathExtension.lowercased()) { return true }
        guard let type = values?.contentType else { return false }
        return [.executable, .script, .application, .bundle].contains { type.conforms(to: $0) }
    }

    @MainActor
    public func showInFinder(_ path: String) async throws {
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
    }

    // MARK: Status

    public func systemStatus() async throws -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return [Self.battery(), Self.disk(), Self.memory(),
                "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"]
            .compactMap(\.self).joined(separator: "\n")
    }

    private static func battery() -> String? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = details[kIOPSCurrentCapacityKey] as? Int,
                  let full = details[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            let plugged = details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let share = (Double(level) / Double(full)).formatted(.percent.precision(.fractionLength(0)))
            return "Battery: \(share), \(plugged ? "plugged in" : "on battery")"
        }
        return nil
    }

    private static func disk() -> String? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(filePath: NSHomeDirectory()).resourceValues(forKeys: keys),
              let free = values.volumeAvailableCapacityForImportantUsage, let total = values.volumeTotalCapacity
        else { return nil }
        return "Disk: \(free.formatted(.byteCount(style: .file))) free of \(Int64(total).formatted(.byteCount(style: .file)))"
    }

    private static func memory() -> String? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = Int64(stats.active_count) + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        let used = pages * Int64(getpagesize())
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        return "Memory: \(used.formatted(.byteCount(style: .memory))) used of \(total.formatted(.byteCount(style: .memory)))"
    }

    // MARK: Reminders

    public func createReminder(title: String, due: Date?) async throws {
        let store = EKEventStore()
        guard try await store.requestFullAccessToReminders() else {
            throw MacActionError.notAllowed("Reminders access is off in System Settings > Privacy & Security")
        }
        // The permission dialog can stay open for long. A reply stopped meanwhile must not create anything.
        try Task.checkCancellation()
        guard let list = store.defaultCalendarForNewReminders() else {
            throw MacActionError.notFound("a default Reminders list")
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = list
        if let due {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            reminder.addAlarm(EKAlarm(absoluteDate: due))
        }
        try store.save(reminder, commit: true)
    }
}
