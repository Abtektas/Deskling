import AppKit
import AssistantCore
import Observation
import os
import UserNotifications

/// Makes the brief at the chosen time while the app runs, and once later the same day if that time was missed.
@MainActor @Observable
final class BriefRunner: NSObject, UNUserNotificationCenterDelegate {
    private(set) var contents: BriefStore.Contents
    private(set) var isRunning = false
    private(set) var problem: String?
    /// False only when the user refused notifications. The brief is still made.
    private(set) var canNotify = true

    @ObservationIgnored var openWindow: () -> Void = {}
    @ObservationIgnored private let store = BriefStore()
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// The brief being made, or the check of a new source. Both use the network, so turning the brief off stops them.
    @ObservationIgnored private var work: Task<Void, Never>?

    var schedule: BriefSchedule { contents.schedule }

    override init() {
        contents = store.load()
        super.init()
        UNUserNotificationCenter.current().delegate = self
        for (center, name) in [(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
                               (.default, .NSSystemClockDidChange), (.default, .NSSystemTimeZoneDidChange)] {
            center.addObserver(self, selector: #selector(restart), name: name, object: nil)
        }
        restart()
    }

    /// Waits for the next brief. Started again after a change, a wake-up or a clock change.
    @objc private func restart() {
        timer?.cancel()
        timer = Task { [weak self] in
            while let self, !Task.isCancelled, let next = schedule.next(after: .now) {
                if schedule.isDue(at: .now) {
                    if isRunning {
                        // A new source is being checked. The day's brief comes right after it.
                        await work?.value
                        try? await Task.sleep(for: .milliseconds(200))
                        continue
                    }
                    contents.schedule.markHandled(at: .now)
                    save()
                    start(notifying: true)
                } else {
                    try? await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, 0.5)), tolerance: .seconds(1),
                                          clock: .continuous)
                }
            }
        }
    }

    func set(isOn: Bool, hour: Int, minute: Int) {
        let wasOn = schedule.isOn
        contents.schedule.set(isOn: isOn, hour: hour, minute: minute, at: .now)
        save()
        if !isOn { work?.cancel() }
        restart()
        guard isOn && !wasOn else { return }
        // Asked now, while the user is here. A brief itself never waits for a permission dialog.
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
        Task { await SystemBriefDay.requestAccess() }
    }

    func runNow() {
        guard schedule.isOn else { return }
        start(notifying: false)
    }

    func setChosen(_ source: BriefSource, _ isChosen: Bool) {
        if isChosen { contents.chosen.insert(source.url) } else { contents.chosen.remove(source.url) }
        save()
    }

    func remove(_ source: BriefSource) {
        contents.remove(source)
        save()
    }

    /// Reads the feed once to check it. Returns what went wrong, or nil.
    func add(_ address: String) async -> String? {
        guard schedule.isOn, !isRunning else { return nil }
        isRunning = true
        defer { isRunning = false }
        var failure: String?
        let task = Task {
            do {
                let source = try await BriefSource.adding(address, load: WebLoader().load)
                try Task.checkCancellation()
                contents.add(source)
                save()
            } catch { failure = error is CancellationError ? nil : error.localizedDescription }
        }
        work = task
        await task.value
        return failure
    }

    private func start(notifying: Bool) {
        guard !isRunning else { return }
        isRunning = true
        work = Task {
            await run(notifying: notifying)
            isRunning = false
        }
    }

    /// Reads the setting without asking for permission.
    func checkNotifications() async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        canNotify = status != .denied
        let dates = await center.deliveredNotifications().map { $0.date.formatted(.iso8601) }
        Logger(subsystem: "local.Deskling", category: "brief")
            .notice("notification status \(status.rawValue, privacy: .public), delivered \(dates, privacy: .public)")
    }

    private func run(notifying: Bool) async {
        guard let brief = try? await BriefMaker(sources: contents.chosenSources).make(), !Task.isCancelled else { return }
        contents.latest = brief
        save()
        if notifying { await notify() }
    }

    private func save() {
        do { try store.save(contents); problem = nil } catch { problem = error.localizedDescription }
    }

    /// Says only that the brief is ready. Its contents would otherwise show on a locked screen.
    private func notify() async {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Morning Brief")
        content.body = String(localized: "Your brief is ready.")
        content.sound = .default
        do {
            try await UNUserNotificationCenter.current().add(.init(identifier: "brief", content: content, trigger: nil))
        } catch { problem = error.localizedDescription }
        await checkNotifications()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            NSApp.activate()
            openWindow()
        }
    }
}
