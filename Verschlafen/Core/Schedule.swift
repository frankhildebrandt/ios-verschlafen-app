import Foundation

/// Exactly the fields that determine an AlarmKit registration. A weekly registration
/// stays installed as its next occurrence moves from one date to the following one.
struct Delivery: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case wake, deadline, snooze, backup, retry
    }

    enum Trigger: Codable, Hashable, Sendable {
        case weekly(ClockTime, Set<Weekday>)
        case fixed(Date)
    }

    let alarmID: UUID
    let name: String
    let sound: AlarmSound
    let kind: Kind
    let trigger: Trigger
    let walking: Bool?
    // This is part of the registration key. Legacy song registrations use
    // the short WAV and must not be reused for a full-length system alarm.
    let fullSong: Bool?
    // Older AlarmKit registrations did not identify which alarm was stopped.
    let targetedStop: Bool?

    var systemFileName: String { fullSong == true ? sound.systemFileName : sound.shortFileName }
}

struct Booking: Codable, Equatable, Sendable, Identifiable {
    var id = UUID()
    let delivery: Delivery
    let occurrence: Occurrence

    var date: Date {
        switch delivery.trigger {
        case .weekly: occurrence.start
        case .fixed(let date): date
        }
    }

    init(_ alarm: WakeAlarm, _ event: Occurrence, _ kind: Delivery.Kind, _ trigger: Delivery.Trigger) {
        delivery = Delivery(alarmID: alarm.id, name: alarm.title, sound: alarm.sound, kind: kind, trigger: trigger,
                            walking: alarm.options.method.usesSteps ? true : nil,
                            fullSong: alarm.playsFullSong ? true : nil, targetedStop: true)
        occurrence = event
    }
}

struct AlarmBook: Codable, Equatable, Sendable {
    var alarms: [WakeAlarm] = []
    var holidays: [Holiday] = []
    var sessions: [WakeSession] = []
    var bookings: [Booking] = []
    var zoneID = TimeZone.current.identifier

    func alarm(_ id: UUID) -> WakeAlarm? { alarms.first { $0.id == id } }

    func confirmedWakes(after now: Date) -> [Occurrence] {
        bookings.filter { $0.delivery.kind == .wake && $0.date > now }
            .map(\.occurrence).sorted { $0.start < $1.start }
    }

    /// Keep a song playing through a screen lock only when it is covering the
    /// one outstanding task and iOS already has a fallback for that task.
    func needsBackgroundRetry(at now: Date, playingSong: AlarmSound?) -> Bool {
        let ringing = sessions.filter { !$0.snoozing(at: now) }
        guard let event = ringing.first?.occurrence else { return false }
        guard ringing.count == 1, let alarm = alarm(event.alarmID),
              alarm.playsFullSong, alarm.sound == playingSong else { return true }
        return !bookings.contains {
            $0.occurrence == event && $0.date > now && $0.date <= now.addingTimeInterval(Schedule.songInterval)
                && [.retry, .backup, .deadline].contains($0.delivery.kind)
        }
    }

    /// Reconstruct an unanswered alarm even if the system stopped it before launching
    /// the app. A booked occurrence, not simply the current clock time, starts a session.
    mutating func recover(at now: Date, calendar: Calendar, alerting: Set<UUID>) {
        let moved = calendar.timeZone.identifier != zoneID
        var oldCalendar = calendar
        oldCalendar.timeZone = TimeZone(identifier: zoneID) ?? calendar.timeZone
        let rules = CalendarRules(holidays: holidays, calendar: calendar)
        var due: [UUID: Occurrence] = [:]
        for booking in bookings {
            let id = booking.delivery.alarmID
            guard let alarm = alarm(id), alarm.enabled, !sessions.contains(where: { $0.occurrence.alarmID == id })
            else { continue }
            var event = booking.occurrence
            if moved {
                // Anchor to the originally booked civil date. A time-zone change
                // must never resurrect yesterday's alarm or an already solved one.
                let day = Day(event.start, in: oldCalendar)
                event = Occurrence(alarm: alarm, day: day, in: calendar)
            }
            if case .weekly = booking.delivery.trigger {
                if now.timeIntervalSince(event.start) >= 23 * 3600 {
                    let today = Day(now, in: calendar)
                    let recent = today.adding(-1, in: calendar).date(in: calendar)
                    let start = calendar.startOfDay(for: recent).addingTimeInterval(-1)
                    if let latest = rules.upcoming(alarm, after: start, count: 2)
                        .last(where: { event.start <= $0.start && $0.start <= now }) {
                        event = latest
                    }
                }
            } else if booking.date > now && !moved {
                continue
            }
            guard event.start <= now else { continue }
            if moved && !alerting.contains(booking.id) && now.timeIntervalSince(event.start) > 25 * 3600 { continue }
            if due[id].map({ $0.start >= event.start }) != true { due[id] = event }
        }
        sessions.append(contentsOf: due.values.map { WakeSession(occurrence: $0) })
        sessions.sort { $0.occurrence.deadline < $1.occurrence.deadline }
        zoneID = calendar.timeZone.identifier
    }
}

struct Schedule {
    var required: [Booking] = []
    var reserve: [Booking] = []

    /// Stop becomes an immediate retry once snoozing is no longer allowed.
    static let retryDelay: TimeInterval = 2
    static let safetyDelays: [TimeInterval] = [5, 15]
    static let songInterval = AlarmSound.songDuration + 5

    /// Until the cutoff, Stop schedules one ordinary snooze. Avoid early
    /// reserves that could ring through the pause if iOS delays the intent.
    static func reserves(for alarm: WakeAlarm, event: Occurrence, after date: Date) -> [Date] {
        guard alarm.snoozeMinutes == 0 || date >= event.deadline else { return [] }
        let delays = alarm.playsFullSong ? [songInterval, 2 * songInterval] : safetyDelays
        return delays.map { date.addingTimeInterval($0) }.filter { date >= event.deadline || $0 < event.deadline }
    }

    /// AlarmKit's capacity depends on the device. Only use spare capacity for later
    /// occurrences. The next wake and its exact snooze cutoff always take priority.
    init(book: AlarmBook, now: Date, calendar: Calendar, capacity: Int = 40) {
        let rules = CalendarRules(holidays: book.holidays, calendar: calendar)
        var later: [Booking] = []
        var backups: [Booking] = []
        var extraBackups: [Booking] = []
        var firstReserves: [Booking] = []
        var secondReserves: [Booking] = []

        // Opening the puzzle removes the reserves for the ring we have taken over.
        func protect(_ alarm: WakeAlarm, _ event: Occurrence, at date: Date) {
            for (index, next) in Self.reserves(for: alarm, event: event, after: date).enumerated() {
                let backup = Booking(alarm, event, .backup, .fixed(next))
                if index == 0 { firstReserves.append(backup) }
                else { secondReserves.append(backup) }
            }
        }

        for alarm in book.alarms where alarm.enabled {
            let session = book.sessions.first(where: { $0.occurrence.alarmID == alarm.id })
            if let session {
                let event = session.occurrence
                let backup = event.deadline.addingTimeInterval(60)
                let extra = event.deadline.addingTimeInterval(180)
                if event.deadline > now {
                    required.append(Booking(alarm, event, .deadline, .fixed(event.deadline)))
                    protect(alarm, event, at: event.deadline)
                }
                if session.snoozing(at: now), let until = session.quietUntil {
                    if until < event.deadline {
                        required.append(Booking(alarm, event, .snooze, .fixed(until)))
                        protect(alarm, event, at: until)
                    }
                } else if alarm.playsFullSong {
                    // The app is taking over a ringing song. An old Stop retry
                    // must not interrupt that recording when the screen locks.
                    let earliest = now.addingTimeInterval(AlarmSound.songDuration)
                    let latest = now.addingTimeInterval(Self.songInterval)
                    let retry = book.bookings.first {
                        $0.delivery.kind == .retry && $0.occurrence == event &&
                        earliest <= $0.date && $0.date <= latest
                    }?.date ?? latest
                    if event.deadline <= now || retry < event.deadline {
                        required.append(Booking(alarm, event, .retry, .fixed(retry)))
                        protect(alarm, event, at: retry)
                    }
                } else {
                    // This is the foreground puzzle's safety net. An explicit
                    // Stop replaces it with a snooze when still allowed.
                    let retry = book.bookings.filter {
                        $0.delivery.kind == .retry && $0.occurrence == event && $0.date > now
                    }.map(\.date).min() ?? now.addingTimeInterval(30)
                    // A cutoff due before the retry already covers this alert.
                    if event.deadline <= now || retry < event.deadline {
                        let imminent = [backup, extra].first(where: { now < $0 && $0 <= retry })
                        required.append(Booking(alarm, event, imminent == nil ? .retry : .backup, .fixed(imminent ?? retry)))
                    }
                }
                for date in [backup, extra] where !alarm.playsFullSong && date > now {
                    let request = Booking(alarm, event, .backup, .fixed(date))
                    if !required.contains(where: { $0.delivery == request.delivery }) { backups.append(request) }
                }
            }

            let weekly = rules.supportsWeeklySchedule(alarm, after: now)
            // Dates with holiday exceptions cannot be represented by a weekly system rule.
            let dates = rules.upcoming(alarm, after: now, count: weekly ? 7 : 20)
            guard let first = dates.first else { continue }
            let trigger: Delivery.Trigger = weekly ? .weekly(alarm.time, alarm.weekdays) : .fixed(first.start)
            required.append(Booking(alarm, first, .wake, trigger))
            protect(alarm, first, at: first.start)
            if first.deadline > first.start {
                let cutoff = Booking(alarm, first, .deadline, .fixed(first.deadline))
                if session == nil { required.append(cutoff) } else { later.append(cutoff) }
                protect(alarm, first, at: first.deadline)
            }
            if !alarm.playsFullSong {
                backups.append(Booking(alarm, first, .backup, .fixed(first.deadline.addingTimeInterval(60))))
                extraBackups.append(Booking(alarm, first, .backup, .fixed(first.deadline.addingTimeInterval(180))))
            }

            for event in dates.dropFirst() {
                if !weekly { later.append(Booking(alarm, event, .wake, .fixed(event.start))) }
                if event.deadline > event.start {
                    later.append(Booking(alarm, event, .deadline, .fixed(event.deadline)))
                } else if weekly {
                    let delay: TimeInterval = alarm.playsFullSong ? Self.songInterval : 60
                    later.append(Booking(alarm, event, .backup, .fixed(event.start.addingTimeInterval(delay))))
                }
            }
        }
        let byTime: (Booking, Booking) -> Bool = { $0.date < $1.date }
        required.sort(by: byTime)
        var prioritized = firstReserves.sorted(by: byTime) + secondReserves.sorted(by: byTime)
        prioritized += backups.sorted(by: byTime) + extraBackups.sorted(by: byTime) + later.sorted(by: byTime)
        reserve = Array(prioritized.prefix(max(0, capacity - required.count)))
    }
}
