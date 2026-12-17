import Foundation

extension Calendar {
    static var localGregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }
}

/// A civil date, deliberately independent of midnight's UTC offset.
struct Day: Hashable, Codable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(_ date: Date, in calendar: Calendar = .localGregorian) {
        year = calendar.component(.year, from: date)
        month = calendar.component(.month, from: date)
        day = calendar.component(.day, from: date)
    }

    static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    func date(in calendar: Calendar = .localGregorian) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func adding(_ days: Int, in calendar: Calendar = .localGregorian) -> Self {
        Self(calendar.date(byAdding: .day, value: days, to: date(in: calendar))!, in: calendar)
    }
}

struct ClockTime: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    let hour: Int
    let minute: Int

    init(_ hour: Int, _ minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    init(_ date: Date, in calendar: Calendar = .localGregorian) {
        self.init(calendar.component(.hour, from: date), calendar.component(.minute, from: date))
    }

    var description: String { String(format: "%02d:%02d", hour, minute) }
    var minutes: Int { hour * 60 + minute }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.minutes < rhs.minutes }

    func adding(minutes offset: Int) -> Self {
        let value = (minutes + offset % 1440 + 1440) % 1440
        return ClockTime(value / 60, value % 60)
    }

    func on(_ day: Day, in calendar: Calendar = .localGregorian) -> Date {
        // Skip a missing spring hour, use the first occurrence of a repeated autumn hour.
        let start = calendar.startOfDay(for: day.date(in: calendar))
        return calendar.nextDate(
            after: start.addingTimeInterval(-1),
            matching: DateComponents(hour: hour, minute: minute, second: 0),
            matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .first
        )!
    }
}

enum Weekday: Int, Codable, CaseIterable, Sendable {
    case monday = 2, tuesday, wednesday, thursday, friday, saturday, sunday = 1

    static let weekdays: Set<Self> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    static let weekend: Set<Self> = [.saturday, .sunday]
    static let everyDay = Set(allCases)

    var name: String {
        switch self {
        case .monday: "Montag"
        case .tuesday: "Dienstag"
        case .wednesday: "Mittwoch"
        case .thursday: "Donnerstag"
        case .friday: "Freitag"
        case .saturday: "Samstag"
        case .sunday: "Sonntag"
        }
    }

    var shortName: String { String(name.prefix(2)) }
}

enum HolidayRule: String, CaseIterable, Codable, Sendable {
    case pause, always, only

    var title: String {
        switch self {
        case .pause: "Im Urlaub pausieren"
        case .always: "Auch im Urlaub"
        case .only: "Nur im Urlaub"
        }
    }
}

struct Holiday: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var name: String = ""
    var first: Day
    var last: Day

    var title: String { name.isEmpty ? "Urlaub" : name }

    func contains(_ day: Day) -> Bool { first <= day && day <= last }
}

enum AlarmSound: String, CaseIterable, Codable, Sendable {
    case sunrise, bells, pulse
    case apricotSky, openWindow, outOfBed

    var title: String {
        switch self {
        case .sunrise: "Morgenlicht"
        case .bells: "Waldglocken"
        case .pulse: "Aufbruch"
        case .apricotSky: "Aprikosenhimmel"
        case .openWindow: "Fenster auf"
        case .outOfBed: "Raus aus den Federn"
        }
    }

    var isSong: Bool {
        switch self {
        case .sunrise, .bells, .pulse: false
        case .apricotSky, .openWindow, .outOfBed: true
        }
    }

    // AlarmKit receives a self-contained PCM file. The editor and the
    // in-app alarm use the stereo version of the same recording.
    static let songDuration: TimeInterval = 360
    var shortFileName: String { rawValue + ".wav" }
    var systemFileName: String { isSong ? rawValue + "-full.wav" : shortFileName }
    var playbackFileName: String { isSong ? rawValue + ".m4a" : shortFileName }
}

enum SongLength: String, Codable, Hashable, Sendable {
    case full, excerpt
}

struct WakeAlarm: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var name: String = ""
    var enabled = true
    var time = ClockTime(7, 0)
    var limit = ClockTime(7, 20)
    var weekdays = Weekday.weekdays
    var singleDay: Day?
    var holidayRule = HolidayRule.pause
    var snoozeMinutes = 5
    var puzzle = PuzzleSettings()
    var sound = AlarmSound.sunrise
    // Older alarm files have no motion settings and must keep puzzle-only dismissal.
    var motion: WakeOptions?
    // Missing in builds through 7. Upgrade song alarms on the next refresh.
    var lockScreenLength: SongLength?

    var songLength: SongLength {
        get { lockScreenLength ?? .full }
        set { lockScreenLength = newValue }
    }

    var playsFullSong: Bool { sound.isSong && songLength == .full }

    var options: WakeOptions {
        get { motion ?? WakeOptions() }
        set { motion = newValue }
    }

    var title: String { name.isEmpty ? "Wecker" : name }
    var isOnce: Bool { weekdays.isEmpty }
    var snoozeWindow: Int { (limit.minutes - time.minutes + 1440) % 1440 }

    var repeatTitle: String {
        switch weekdays {
        case []: "Einmalig"
        case Weekday.weekdays: "Mo – Fr"
        case Weekday.weekend: "Sa + So"
        case Weekday.everyDay: "Täglich"
        default: Weekday.allCases.filter(weekdays.contains).map(\.shortName).joined(separator: ", ")
        }
    }

    func nextSingleDay(after now: Date, in calendar: Calendar = .localGregorian) -> Day {
        let today = Day(now, in: calendar)
        return time.on(today, in: calendar) > now ? today : today.adding(1, in: calendar)
    }
}

struct Occurrence: Hashable, Codable, Sendable, Identifiable {
    var id: Self { self }
    let alarmID: UUID
    let start: Date
    let deadline: Date

    init(alarm: WakeAlarm, day: Day, in calendar: Calendar = .localGregorian) {
        alarmID = alarm.id
        start = alarm.time.on(day, in: calendar)
        let endDay = alarm.limit < alarm.time ? day.adding(1, in: calendar) : day
        deadline = max(start, alarm.limit.on(endDay, in: calendar))
    }

    func snooze(untilMinutes minutes: Int, from now: Date) -> Date? {
        guard minutes > 0, now >= start, now < deadline else { return nil }
        return min(now.addingTimeInterval(TimeInterval(minutes * 60)), deadline)
    }
}

struct WakeSession: Codable, Equatable, Sendable {
    let occurrence: Occurrence
    var quietUntil: Date?

    func snoozing(at now: Date) -> Bool {
        guard let quietUntil else { return false }
        return now < min(quietUntil, occurrence.deadline)
    }

    func nextSnooze(minutes: Int, at now: Date) -> Date? {
        guard !snoozing(at: now) else { return nil }
        return occurrence.snooze(untilMinutes: minutes, from: now)
    }
}
