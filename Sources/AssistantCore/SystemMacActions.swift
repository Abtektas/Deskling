import AppKit
import CoreServices
import EventKit
import IOKit.ps
import UniformTypeIdentifiers

/// The real Mac. Reached only through `ToolExecutor`.
public struct SystemMacActions: MacActions {
    public init() {}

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

    /// Spotlight search in the home folder, without ~/Library, most recently changed first.
    @concurrent
    public func findFiles(named name: String, limit: Int) async throws -> [FoundFile] {
        guard let text = Self.spotlightQuery(for: name),
              let query = MDQueryCreate(nil, text as CFString, nil, nil) else { return [] }
        let home = NSHomeDirectory()
        MDQuerySetSearchScope(query, [home] as CFArray, 0)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else {
            throw MacActionError.notAllowed("Spotlight search failed")
        }
        let paths = (0..<min(MDQueryGetResultCount(query), 2000)).compactMap { index -> String? in
            guard let item = MDQueryGetResultAtIndex(query, index) else { return nil }
            return MDItemCopyAttribute(Unmanaged<MDItem>.fromOpaque(item).takeUnretainedValue(), kMDItemPath) as? String
        }
        func changed(_ path: String) -> Date {
            (try? URL(filePath: path).resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
        }
        return paths
            .filter { !$0.hasPrefix(home + "/Library/") }
            .map { ($0, changed($0)) }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map { FoundFile(path: $0.0) }
    }

    /// Every word must be in the name. Quotes, backslashes and wildcards are dropped, so the text
    /// cannot change the query.
    static func spotlightQuery(for name: String) -> String? {
        let words = name.split(whereSeparator: \.isWhitespace)
            .map { $0.filter { !"\"\\*'".contains($0) } }
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return nil }
        return words.map { "kMDItemFSName == \"*\($0)*\"cd" }.joined(separator: " && ")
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
