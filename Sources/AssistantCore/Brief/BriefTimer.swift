import Foundation
import Observation

/// What the timer needs from the app.
@MainActor public protocol DailyBriefWork: AnyObject {
    var schedule: BriefSchedule { get set }
    var isRunning: Bool { get }
    func waitForCurrentWork() async
    /// Returns false, and saves nothing, when `mustConnect` is set and no news source could be reached.
    func makeDailyBrief(mustConnect: Bool) async -> Bool
}

/// Makes one brief a day at the chosen time, or as soon as possible later that day.
@MainActor @Observable
public final class BriefTimer {
    /// Right after login or a wake-up the network can need a while. After the last wait, about 19 minutes in all,
    /// the brief is made without news.
    static let waits: [Duration] = [10, 20, 30, 60, 120, 300, 600].map { .seconds($0) }

    public private(set) var isWaitingForConnection = false
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private weak var work: (any DailyBriefWork)?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: @Sendable (Duration) async -> Void

    public init(now: @escaping () -> Date = { .now },
                sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0, tolerance: .seconds(1), clock: .continuous) }) {
        (self.now, self.sleep) = (now, sleep)
    }

    public func start(_ work: any DailyBriefWork) {
        attach(work)
        loop = Task { [weak self] in while !Task.isCancelled, let self, self.work != nil { await step() } }
    }

    func attach(_ work: any DailyBriefWork) { self.work = work }

    /// Looks at the clock again at once. For a changed schedule, a wake-up or a clock change.
    public func recheck() {
        tries = 0
        pause?.cancel()
    }

    func step() async {
        guard let work else { return }
        let next = work.schedule.next(after: now())
        guard let next, next <= now() else {
            (tries, isWaitingForConnection) = (0, false)
            return await wait(next.map { .seconds(max($0.timeIntervalSince(now()), 0.5)) } ?? .seconds(24 * 3600))
        }
        // For example, a new source is being checked. The day's brief comes right after it.
        if work.isRunning { return await work.waitForCurrentWork() }
        // Marked first, so that a brief that crashes the app is not made again at every start.
        work.schedule.markHandled(at: now())
        let mustConnect = tries < Self.waits.count
        if await work.makeDailyBrief(mustConnect: mustConnect) || !mustConnect {
            (tries, isWaitingForConnection) = (0, false)
            return
        }
        work.schedule.unmarkHandled()
        isWaitingForConnection = true
        // `recheck` can have been called in the meantime, for example by a wake-up.
        tries += 1
        await wait(Self.waits[tries - 1])
    }

    private func wait(_ time: Duration) async {
        let pause = Task { [sleep] in await sleep(time) }
        self.pause = pause
        await pause.value
    }
}
