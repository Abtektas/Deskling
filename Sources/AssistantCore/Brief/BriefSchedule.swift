import Foundation

/// When a brief is due. Pure, so the tests can use any clock.
public struct BriefSchedule: Codable, Sendable, Equatable {
    public private(set) var isOn = false
    public private(set) var hour = 8
    public private(set) var minute = 0
    /// The last day with an automatic brief.
    private var handled: Date?
    /// Where the user was then, so that travelling neither repeats nor skips a day. Optional for older saved files.
    private var handledZone: String?
    /// A day whose time had already passed when the time was chosen.
    private var skipped: Date?

    public init() {}

    private func time(on day: Date, _ calendar: Calendar) -> Date {
        // On a day without this time, because clocks go forward, this is the next valid time.
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    private func isDone(on day: Date, _ calendar: Calendar) -> Bool {
        if let skipped, calendar.isDate(skipped, inSameDayAs: day) { return true }
        guard let handled else { return false }
        var there = calendar
        there.timeZone = handledZone.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone
        var parts = there.dateComponents([.year, .month, .day], from: handled)
        parts.hour = 12
        guard let noon = calendar.date(from: parts),
              let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: noon)).day
        else { return false }
        // After a flight west it can be the day before the one that was handled. More than that is a corrected clock.
        return days == 0 || days == 1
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
    public mutating func markHandled(at now: Date, calendar: Calendar = .current) {
        (handled, handledZone) = (now, calendar.timeZone.identifier)
    }

    /// For a brief that could not be made yet.
    public mutating func unmarkHandled() { (handled, handledZone) = (nil, nil) }

    /// A time that has already passed starts tomorrow, not right after the click.
    public mutating func set(isOn: Bool, hour: Int, minute: Int, at now: Date, calendar: Calendar = .current) {
        (self.isOn, self.hour, self.minute) = (isOn, hour, minute)
        skipped = now >= time(on: now, calendar) ? now : nil
    }
}
