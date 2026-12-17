import Foundation

struct CalendarRules {
    let holidays: [Holiday]
    var calendar = Calendar.localGregorian

    /// A one-off date is an explicit exception. Recurring alarms follow the vacation policy.
    func upcoming(_ alarm: WakeAlarm, after now: Date, count: Int = 1) -> [Occurrence] {
        guard alarm.enabled, count > 0 else { return [] }
        if alarm.isOnce {
            guard let day = alarm.singleDay else { return [] }
            let event = Occurrence(alarm: alarm, day: day, in: calendar)
            return event.start > now ? [event] : []
        }

        var day = Day(now, in: calendar)
        var events: [Occurrence] = []
        search: while events.count < count {
            switch alarm.holidayRule {
            case .always: break
            case .pause:
                if let until = holidays.filter({ $0.contains(day) }).map(\.last).max() {
                    day = until.adding(1, in: calendar)
                    continue
                }
            case .only:
                guard let next = holidays.filter({ $0.last >= day }).map(\.first).min() else { break search }
                day = max(next, day)
            }

            let weekday = calendar.component(.weekday, from: day.date(in: calendar))
            if alarm.weekdays.contains(where: { $0.rawValue == weekday }) {
                let event = Occurrence(alarm: alarm, day: day, in: calendar)
                if event.start > now { events.append(event) }
            }
            day = day.adding(1, in: calendar)
        }
        return events
    }

    func supportsWeeklySchedule(_ alarm: WakeAlarm, after now: Date) -> Bool {
        guard !alarm.isOnce else { return false }
        switch alarm.holidayRule {
        case .always: return true
        case .only: return false
        case .pause:
            let today = Day(now, in: calendar)
            return !holidays.contains { $0.last >= today }
        }
    }
}
