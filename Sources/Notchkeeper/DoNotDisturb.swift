import Combine
import Foundation

/// A recurring quiet period, such as 22:00–08:00 on weekdays.
struct QuietHours: Codable, Equatable, Identifiable {
    var id = UUID()
    /// Calendar weekdays it starts on: 1 is Sunday, 7 is Saturday.
    var days: Set<Int>
    /// Minutes after midnight. An end at or before the start runs past
    /// midnight into the next day.
    var start: Int
    var end: Int

    static let everyDay: Set<Int> = Set(1...7)
    static let weekdays: Set<Int> = Set(2...6)

    /// A new range with sensible starting values.
    static func evenings() -> QuietHours {
        QuietHours(days: weekdays, start: 22 * 60, end: 8 * 60)
    }

    var crossesMidnight: Bool { end <= start }

    /// When the block covering `date` ends, or nil when `date` is outside it.
    func end(ofBlockContaining date: Date, calendar: Calendar = .current) -> Date? {
        guard !days.isEmpty else { return nil }
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        let weekday = calendar.component(.weekday, from: date)
        let midnight = calendar.startOfDay(for: date)
        let yesterday = weekday == 1 ? 7 : weekday - 1

        if !crossesMidnight {
            guard days.contains(weekday), minute >= start, minute < end else { return nil }
            return calendar.date(byAdding: .minute, value: end, to: midnight)
        }
        if days.contains(weekday), minute >= start {
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: midnight)!
            return calendar.date(byAdding: .minute, value: end, to: tomorrow)
        }
        if days.contains(yesterday), minute < end {
            return calendar.date(byAdding: .minute, value: end, to: midnight)
        }
        return nil
    }
}

/// The pure decisions, kept apart from timers and storage so tests can set the clock.
enum DNDRules {
    /// "Until I turn it off" is stored as a timer that never runs out.
    static let indefinitely = Date.distantFuture

    /// When the quiet hours covering `now` end (the latest, if several
    /// overlap), or nil when none do.
    static func scheduledEnd(at now: Date, schedule: [QuietHours], calendar: Calendar = .current) -> Date? {
        schedule.compactMap { $0.end(ofBlockContaining: now, calendar: calendar) }.max()
    }

    /// On when the timer is running or quiet hours are, unless those quiet
    /// hours were turned off for the rest of their block.
    static func isOn(at now: Date, timer: Date?, skipUntil: Date?, schedule: [QuietHours],
                     calendar: Calendar = .current) -> Bool {
        if let timer, now < timer { return true }
        guard scheduledEnd(at: now, schedule: schedule, calendar: calendar) != nil else { return false }
        if let skipUntil, now < skipUntil { return false }
        return true
    }

    /// When Do Not Disturb turns off by itself; nil when it doesn't (or is off).
    static func endsAt(_ now: Date, timer: Date?, skipUntil: Date?, schedule: [QuietHours],
                       calendar: Calendar = .current) -> Date? {
        let timerEnd = timer.flatMap { now < $0 ? $0 : nil }
        if timerEnd == indefinitely { return nil }
        var scheduled = scheduledEnd(at: now, schedule: schedule, calendar: calendar)
        if let skipUntil, now < skipUntil { scheduled = nil }
        return [timerEnd, scheduled].compactMap { $0 }.max()
    }

    /// The next 9:00, for "Until tomorrow morning".
    static func nextMorning(after now: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0),
                          matchingPolicy: .nextTime) ?? now.addingTimeInterval(24 * 60 * 60)
    }
}

/// Notchkeeper's own Do Not Disturb: no sounds and no opening by itself,
/// turned on for a while from the menu or the notch, or by quiet hours.
final class DoNotDisturb: ObservableObject {
    static let shared = DoNotDisturb()

    @Published private(set) var isOn = false
    /// When it turns off by itself, for showing "until 3:40 PM".
    @Published private(set) var endsAt: Date?
    @Published var schedule: [QuietHours] {
        didSet {
            save(try? JSONEncoder().encode(schedule), "dndSchedule")
            update()
        }
    }

    /// The running timer's end, `DNDRules.indefinitely` for "until I turn it off".
    private var timer: Date? { didSet { save(timer, "dndUntil") } }
    /// Quiet hours turned off by hand stay off until this block ends.
    private var skipUntil: Date? { didSet { save(skipUntil, "dndSkipUntil") } }
    private let defaults = UserDefaults.standard
    private var clock: Timer?

    private init() {
        timer = defaults.object(forKey: "dndUntil") as? Date
        skipUntil = defaults.object(forKey: "dndSkipUntil") as? Date
        schedule = defaults.data(forKey: "dndSchedule")
            .flatMap { try? JSONDecoder().decode([QuietHours].self, from: $0) } ?? []
        update()
        // Quiet hours start and end on the minute; checking often keeps them close.
        clock = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.update() }
    }

    func turnOn(until date: Date) {
        timer = date
        skipUntil = nil
        update()
    }

    /// Ends the timer, and skips the rest of the current quiet hours.
    func turnOff() {
        let now = Date()
        timer = nil
        skipUntil = DNDRules.scheduledEnd(at: now, schedule: schedule)
        update()
    }

    func toggle() {
        if isOn { turnOff() } else { turnOn(until: DNDRules.indefinitely) }
    }

    private func update() {
        let now = Date()
        if let t = timer, now >= t { timer = nil }
        if let s = skipUntil, now >= s { skipUntil = nil }
        let on = DNDRules.isOn(at: now, timer: timer, skipUntil: skipUntil, schedule: schedule)
        let end = on ? DNDRules.endsAt(now, timer: timer, skipUntil: skipUntil, schedule: schedule) : nil
        if on != isOn { isOn = on }
        if end != endsAt { endsAt = end }
    }

    private func save(_ value: Any?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    /// "Until 3:40 PM", "Until tomorrow, 9:00 AM", or "Until you turn it off".
    var untilText: String {
        guard let endsAt else { return "Until you turn it off" }
        return "Until " + Self.describe(endsAt)
    }

    static func describe(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) { return "tomorrow, \(time)" }
        return date.formatted(.dateTime.weekday(.wide).hour().minute())
    }
}
