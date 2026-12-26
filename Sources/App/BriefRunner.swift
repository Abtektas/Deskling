import AppKit
import AssistantCore
import Observation
import os
import UserNotifications

/// Makes the brief at the chosen time while the app runs, and once later the same day if that time was missed.
@MainActor @Observable
final class BriefRunner: NSObject, UNUserNotificationCenterDelegate, DailyBriefWork {
    private(set) var contents: BriefStore.Contents
    private(set) var isRunning = false
    private(set) var problem: String?
    /// False only when the user refused notifications. The brief is still made.
    private(set) var canNotify = true

    @ObservationIgnored var show: () -> Void = {}
    @ObservationIgnored private let store = BriefStore()
    @ObservationIgnored private var translation: Task<Void, Never>?
    @ObservationIgnored private var memory: BriefMemory
    let timer = BriefTimer()
    /// The brief being made, or the check of a new source. Both use the network, so turning the brief off stops them.
    @ObservationIgnored private var work: Task<Void, Never>?

    var schedule: BriefSchedule {
        get { contents.schedule }
        set {
            contents.schedule = newValue
            save()
        }
    }

    override init() {
        var contents = store.load(), memory = store.loadMemory() ?? .init()
        // Version 1.0.0 kept no memory. Its last brief is the start of one.
        if memory.stories.isEmpty, let latest = contents.latest { memory.add(latest) }
        contents.latest?.putReportsTogether()
        contents.latest?.putInSections()
        (self.contents, self.memory) = (contents, memory)
        super.init()
        UNUserNotificationCenter.current().delegate = self
        for (center, name) in [(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
                               (.default, .NSSystemClockDidChange), (.default, .NSSystemTimeZoneDidChange)] {
            center.addObserver(self, selector: #selector(recheck), name: name, object: nil)
        }
        timer.start(self)
        translateTheRest()
    }

    @objc private func recheck() { timer.recheck() }

    func waitForCurrentWork() async {
        await work?.value
        try? await Task.sleep(for: .milliseconds(200))
    }

    func makeDailyBrief(mustConnect: Bool) async -> Bool {
        var isMade = true
        start { isMade = await $0.run(notifying: true, mustConnect: mustConnect) }
        await work?.value
        return isMade
    }

    func set(isOn: Bool, hour: Int, minute: Int) {
        let wasOn = schedule.isOn
        schedule.set(isOn: isOn, hour: hour, minute: minute, at: .now)
        if !isOn {
            work?.cancel()
            translation?.cancel()
            // The schedule and the sources stay for the next time.
            contents.latest = nil
            save()
            memory = .init()
            saveMemory()
        }
        timer.recheck()
        guard isOn && !wasOn else { return }
        // Asked now, while the user is here. A brief itself never waits for a permission dialog.
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
        Task { await SystemBriefDay.requestAccess() }
    }

    func runNow() {
        guard schedule.isOn else { return }
        // The day's own brief is still waiting for a connection. Another one would be the second of that day.
        if schedule.isDue(at: .now) { timer.recheck() } else { start { _ = await $0.run(notifying: false, mustConnect: false) } }
    }

    var language: NewsLanguage { contents.language ?? .original }

    func setLanguage(_ language: NewsLanguage) {
        contents.language = language
        save()
        translateTheRest()
    }

    var translatesNRK: Bool { contents.translatesNRK ?? false }

    func setTranslatesNRK(_ isOn: Bool) {
        contents.translatesNRK = isOn
        save()
        translateTheRest()
    }

    /// Used from the next brief on.
    func setCounty(_ county: County?) {
        contents.county = county
        save()
    }

    var area: NewsArea { contents.area ?? .everywhere }

    /// Also changes the brief that is shown: every story keeps its place.
    func setArea(_ area: NewsArea) {
        contents.area = area
        save()
        translateTheRest()
    }

    /// The day is not saved, so it is read again each time the brief is shown.
    func readDay() async {
        guard var brief = contents.latest else { return }
        await brief.readDay()
        guard contents.latest?.date == brief.date else { return }
        contents.latest?.takeDay(from: brief)
    }

    /// The user sees each part as soon as it is ready. Also continues after the app was closed in between.
    private func translateTheRest() {
        translation?.cancel()
        guard language == .english, let brief = contents.latest else { return }
        translation = Task {
            // What stays Norwegian is still marked as not translated, so a failure here needs no message of its own.
            for part in NewsTranslator.parts(of: brief, lines: BriefOverview(brief, area: area).shown + brief.news.indices, withNRK: translatesNRK) {
                guard let texts = try? await NewsTranslator().translate(part.map { brief.news[$0] }),
                      !Task.isCancelled, contents.latest?.date == brief.date else { return }
                for (line, text) in zip(part, texts) { contents.latest?.news[line].english = text }
                save()
            }
            // Now that everything is in English, a Norwegian report and an English one can be put together.
            contents.latest?.putReportsTogether()
            save()
        }
    }

    /// The brief is on screen in the window that the user works with, so its stories need not come again tomorrow.
    func markRead() {
        if let brief = contents.latest, memory.markRead(brief) { saveMemory() }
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

    private func start(_ make: @escaping (BriefRunner) async -> Void) {
        guard !isRunning else { return }
        isRunning = true
        work = Task {
            await make(self)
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

    /// False when there was no connection. Being stopped by the user is not a reason to try again.
    private func run(notifying: Bool, mustConnect: Bool) async -> Bool {
        var brief: Brief, leftOut: [BriefMemory.Story]
        do {
            (brief, leftOut) = try await BriefMaker(sources: contents.chosenSources, language: language, county: contents.county)
                .make(mustConnect: mustConnect, without: memory)
        } catch {
            return error as? FeedError != .noConnection
        }
        if language == .english {
            // Only what is seen first, so that the brief does not have to wait for everything.
            for part in NewsTranslator.parts(of: brief, lines: BriefOverview(brief, area: area).first, withNRK: translatesNRK) {
                guard let texts = try? await NewsTranslator().translate(part.map { brief.news[$0] }) else { break }
                for (line, text) in zip(part, texts) { brief.news[line].english = text }
            }
        }
        guard !Task.isCancelled else { return true }
        contents.latest = brief
        save()
        memory.add(brief, leftOut: leftOut)
        saveMemory()
        translateTheRest()
        if notifying { await notify() }
        return true
    }

    private func saveMemory() {
        do { try store.save(memory.stories.isEmpty ? nil : memory) } catch { problem = error.localizedDescription }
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
            show()
        }
    }
}
