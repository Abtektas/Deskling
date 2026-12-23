import Foundation

/// When a brief is due. Pure, so the tests can use any clock.
public struct BriefSchedule: Codable, Sendable, Equatable {
    public private(set) var isOn = false
    public private(set) var hour = 8
    public private(set) var minute = 0
    /// The last day with an automatic brief.
    private var handled: Date?
    /// A day whose time had already passed when the time was chosen.
    private var skipped: Date?

    public init() {}

    private func time(on day: Date, _ calendar: Calendar) -> Date {
        // On a day without this time, because clocks go forward, this is the next valid time.
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    private func isDone(on day: Date, _ calendar: Calendar) -> Bool {
        [handled, skipped].contains { $0.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
    }

    /// True from the chosen time until midnight, unless today's brief was made. This is also the catch-up
    /// after the Mac slept or the app was closed.
    public func isDue(at now: Date, calendar: Calendar = .current) -> Bool {
        isOn && now >= time(on: now, calendar) && !isDone(on: now, calendar)
    }

    public func next(after now: Date, calendar: Calendar = .current) -> Date? {
        guard isOn else { return nil }
        if isDue(at: now, calendar: calendar) { return now }
        let today = time(on: now, calendar)
        if !isDone(on: now, calendar) && today > now { return today }
        return calendar.date(byAdding: .day, value: 1, to: now).map { time(on: $0, calendar) }
    }

    /// Called before the brief is made, so a crash or a second check cannot make two.
    public mutating func markHandled(at now: Date) { handled = now }

    /// A time that has already passed starts tomorrow, not right after the click.
    public mutating func set(isOn: Bool, hour: Int, minute: Int, at now: Date, calendar: Calendar = .current) {
        (self.isOn, self.hour, self.minute) = (isOn, hour, minute)
        skipped = now >= time(on: now, calendar) ? now : nil
    }
}
