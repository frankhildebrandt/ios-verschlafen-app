import Foundation
import Observation

enum AlarmPermission { case undecided, allowed, denied }
enum DeviceState { case waiting, ringing }

protocol AlarmDevice: Sendable {
    var permission: AlarmPermission { get async }
    func askPermission() async throws -> AlarmPermission
    func inventory() async throws -> [UUID: DeviceState]
    func schedule(_ booking: Booking) async throws
    func cancel(_ id: UUID) async throws
    func stop(_ id: UUID) async throws
}

@MainActor
protocol AlarmRepository {
    func load() throws -> AlarmBook
    func save(_ book: AlarmBook) throws
}

enum AlarmAction {
    case refresh
    case systemStop(alarmID: UUID? = nil)
    case backgroundRetry
    case interruptedSong(AlarmSound)
    case maintenance
    case authorize
    case saveAlarm(WakeAlarm)
    case removeAlarm(UUID)
    case saveHoliday(Holiday)
    case removeHoliday(UUID)
    case snooze(Occurrence, source: SnoozeSource = .button)
    case finish(Occurrence, WakeProof)

    var needsPermission: Bool {
        switch self {
        case .authorize: true
        case .saveAlarm(let alarm): alarm.enabled
        case .snooze: true
        default: false
        }
    }
}

enum AlarmProblem: LocalizedError, Equatable {
    case denied, full, inProgress, invalidDay, invalidHoliday, tooLate, unanswered, unreadable

    var errorDescription: String? {
        switch self {
        case .denied: "Erlaube Wecker in den iOS-Einstellungen, damit Verschlafen dich wecken kann."
        case .full: "iOS hat keinen Platz für weitere Weckzeiten. Deaktiviere einen Wecker und versuche es erneut."
        case .inProgress: "Schließe zuerst die aktuelle Weckaufgabe ab."
        case .invalidDay: "Wähle für den einmaligen Wecker eine Zeit in der Zukunft."
        case .invalidHoliday: "Das Urlaubsende darf nicht vor dem ersten Urlaubstag liegen."
        case .tooLate: "Snooze ist gerade nicht möglich. Schließe die Weckaufgabe ab."
        case .unanswered: "Schließe die Weckaufgabe ab, um diesen Wecker auszuschalten."
        case .unreadable: "Die gespeicherten Wecker konnten nicht gelesen werden. Die Daten bleiben erhalten."
        }
    }
}

@MainActor @Observable
final class AlarmEngine {
    private(set) var book = AlarmBook()
    private(set) var permission: AlarmPermission
    private(set) var warning: String?
    private(set) var capacityLimited = false

    @ObservationIgnored private let device: any AlarmDevice
    @ObservationIgnored private let repository: any AlarmRepository
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private var loadFailed = false
    @ObservationIgnored private var working = false
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []

    init(
        device: any AlarmDevice, repository: any AlarmRepository,
        clock: @escaping () -> Date = { .now }, calendar: @escaping () -> Calendar = { .localGregorian }
    ) {
        self.device = device
        self.repository = repository
        self.clock = clock
        self.calendar = calendar
        permission = .undecided
        do {
            book = try repository.load()
        } catch {
            loadFailed = true
            warning = AlarmProblem.unreadable.localizedDescription
        }
    }

    /// AlarmKit calls, scene changes and button actions can interleave at every await.
    /// Serialize the whole read/plan/install transaction, including permission requests.
    func perform(_ action: AlarmAction) async throws {
        if working { await withCheckedContinuation { waiting.append($0) } }
        working = true
        defer {
            if waiting.isEmpty { working = false } else { waiting.removeFirst().resume() }
        }

        if loadFailed {
            guard let loaded = try? repository.load() else { throw AlarmProblem.unreadable }
            book = loaded
            loadFailed = false
        }
        if case .systemStop(let alarmID) = action {
            try await protectUnansweredAlarms(stoppedByUser: true, alarmID: alarmID)
            return
        }
        if case .backgroundRetry = action {
            try await protectUnansweredAlarms(stoppedByUser: false)
            return
        }
        if case .interruptedSong(let sound) = action {
            let now = clock()
            guard book.sessions.contains(where: {
                guard !$0.snoozing(at: now), let alarm = book.alarm($0.occurrence.alarmID) else { return false }
                return alarm.playsFullSong && alarm.sound == sound
            }) else { return }
            // A cutoff or another system alarm may itself have interrupted
            // our player. That alert must get its own uninterrupted playback.
            if let inventory = try? await device.inventory(), inventory.values.contains(.ringing) { return }
            try await protectUnansweredAlarms(stoppedByUser: false)
            return
        }
        permission = await device.permission
        if permission == .undecided && action.needsPermission {
            if case .snooze(_, .lockedShake) = action { throw AlarmProblem.denied }
            permission = try await device.askPermission()
        }
        guard permission == .allowed || !action.needsPermission else { throw AlarmProblem.denied }

        let cal = calendar()
        let inventory: [UUID: DeviceState]
        do {
            inventory = permission == .allowed ? try await device.inventory() : [:]
        } catch {
            // A foreground puzzle must remain usable during a temporary AlarmKit outage.
            var local = book
            local.recover(at: clock(), calendar: cal, alerting: [])
            if case .finish(let event, _) = action {
                try local.apply(action, now: clock(), calendar: cal)
                try await finishWithoutRefill(event, snapshot: local, now: clock(), calendar: cal)
                warning = "Bitte die nächsten Wecker prüfen. \(error.localizedDescription)"
                return
            }
            if local != book {
                try repository.save(local)
                book = local
            }
            throw error
        }
        let now = clock()
        let ringing = Set(inventory.compactMap { $1 == .ringing ? $0 : nil })
        if case .maintenance = action {
            guard permission == .allowed, ringing.isEmpty, book.sessions.isEmpty,
                  !book.bookings.contains(where: { $0.date.timeIntervalSince(now) < 120 }) else { return }
        }
        var snapshot = book
        if permission == .allowed {
            snapshot.recover(at: now, calendar: cal, alerting: ringing)
        } else {
            snapshot.bookings.removeAll()
        }
        if snapshot != book {
            // Save the lock before crossing an async boundary or processing edits.
            try repository.save(snapshot)
            book = snapshot
        }

        try snapshot.apply(action, now: now, calendar: cal)
        if permission != .allowed {
            try repository.save(snapshot)
            book = snapshot
            return
        }

        let schedule = Schedule(book: snapshot, now: now, calendar: cal)
        do {
            let cleaned = try await install(schedule, into: snapshot, inventory: inventory, now: now, calendar: cal)
            warning = cleaned ? nil : "iOS konnte einen alten Alarm nicht entfernen. Tippe hier, um es erneut zu versuchen."
        } catch {
            if case .finish(let event, _) = action {
                // A failed refill of future alarms must never keep a solved alarm ringing.
                try await finishWithoutRefill(event, snapshot: snapshot, now: now, calendar: cal)
                warning = "Bitte die nächsten Wecker prüfen. \(error.localizedDescription)"
                return
            }
            throw error
        }
    }

    func refresh() async {
        do { try await perform(.refresh) } catch { warning = error.localizedDescription }
    }

    /// Observing an AlarmKit alert must not silence it. Discover the candidate
    /// on a copy until the user actually shakes.
    func shakeTarget(alerting ids: Set<UUID>? = nil) -> Occurrence? {
        let now = clock()
        var snapshot = book
        if let ids {
            guard !ids.isEmpty else { return nil }
            snapshot.recover(at: now, calendar: calendar(), alerting: ids)
        }
        guard let event = snapshot.lockedShakeTarget(at: now) else { return nil }
        if let ids, !snapshot.bookings.contains(where: {
            ids.contains($0.id) && $0.delivery.alarmID == event.alarmID
        }) { return nil }
        return event
    }

    /// Stop is delivered on the lock screen with a short background execution window.
    /// Use the saved schedule directly. The alarm inventory can still show the old
    /// ringing alert, and querying it or refilling the week here can delay the retry.
    private func protectUnansweredAlarms(stoppedByUser: Bool, alarmID: UUID? = nil) async throws {
        let now = clock()
        var pending = book
        pending.recover(at: now, calendar: calendar(), alerting: [])
        let active = pending.sessions.filter {
            !$0.snoozing(at: now) && (alarmID == nil || $0.occurrence.alarmID == alarmID)
        }
        // A late Stop must never undo a confirmed snooze or a solved challenge.
        guard !active.isEmpty else { return }
        pending.bookings.removeAll {
            [.retry, .backup, .snooze].contains($0.delivery.kind) && $0.date <= now
                && (alarmID == nil || $0.delivery.alarmID == alarmID)
        }

        // A genuine Stop gets the same bounded pause as the in-app button.
        // Leaving the app or losing audio must never grant a free snooze.
        var pauses: [(WakeAlarm, Occurrence, Date)] = []
        var urgent: [Occurrence] = []
        for session in active {
            let event = session.occurrence
            guard let alarm = pending.alarm(event.alarmID) else { continue }
            if stoppedByUser, let until = session.nextSnooze(minutes: alarm.snoozeMinutes, at: now) {
                pauses.append((alarm, event, until))
            } else {
                urgent.append(event)
            }
        }
        var firstFailure: Error?
        for event in urgent {
            guard let alarm = pending.alarm(event.alarmID) else { continue }
            let target = clock().addingTimeInterval(Schedule.retryDelay)
            // A second Stop callback or an imminent cutoff must not create duplicates.
            if pending.bookings.contains(where: {
                $0.occurrence == event && $0.date > now && $0.date <= target
            }) { continue }

            let next = Booking(alarm, event, .retry, .fixed(target))
            do {
                try await scheduleFollowUp(next, in: &pending)
                pending.bookings.append(next)
            } catch {
                if firstFailure == nil { firstFailure = error }
            }
        }
        for (alarm, event, until) in pauses {
            do {
                try await pauseAfterStop(alarm, event: event, until: until, in: &pending)
            } catch {
                if firstFailure == nil { firstFailure = error }
            }
        }
        // Keep a second chance even if the user dismisses a retry and iOS takes
        // time to invoke us again. Prioritize every immediate retry over reserves.
        for event in urgent {
            guard let alarm = pending.alarm(event.alarmID) else { continue }
            if alarm.playsFullSong {
                let target = clock().addingTimeInterval(Schedule.retryDelay)
                if let first = pending.bookings.filter({
                    $0.occurrence == event && $0.date > now && $0.date <= target
                }).min(by: { $0.date < $1.date }) {
                    await protectSongRestart(first, alarm: alarm, in: &pending)
                    continue
                }
            }
            let latest = clock().addingTimeInterval(Schedule.retryDelay + Schedule.safetyDelays[0])
            let soon = pending.bookings.filter { $0.occurrence == event && now < $0.date && $0.date <= latest }
            guard soon.count < 2 else { continue }
            let fallback = Booking(alarm, event, .backup, .fixed(latest))
            do {
                try await device.schedule(fallback)
                pending.bookings.append(fallback)
            } catch {
                capacityLimited = true
            }
        }
        // Never roll back an accepted follow-up because a different alarm failed.
        if pending != book {
            book = pending
            try repository.save(pending)
        }
        if let firstFailure { throw firstFailure }
    }

    /// Book the wake-up before retiring any earlier safety alerts. A saved
    /// deadline often already covers the entire remaining snooze interval.
    private func pauseAfterStop(
        _ alarm: WakeAlarm, event: Occurrence, until: Date, in pending: inout AlarmBook
    ) async throws {
        guard let index = pending.sessions.firstIndex(where: { $0.occurrence == event }) else { return }
        if !pending.bookings.contains(where: {
            $0.occurrence == event && $0.delivery.kind == .deadline && $0.date == event.deadline
        }) {
            let deadline = Booking(alarm, event, .deadline, .fixed(event.deadline))
            try await scheduleFollowUp(deadline, in: &pending)
            pending.bookings.append(deadline)
        }

        var resume = event.deadline
        if until < event.deadline {
            let snooze = Booking(alarm, event, .snooze, .fixed(until))
            do {
                try await scheduleFollowUp(snooze, in: &pending)
                pending.bookings.append(snooze)
                resume = until
            } catch {
                // There is still a confirmed alarm at the hard cutoff.
                warning = "iOS konnte Snooze nicht einplanen. Der Wecker klingelt zur Verschlafzeit."
                if error as? AlarmProblem == .full { capacityLimited = true }
            }
        }
        pending.sessions[index].quietUntil = resume
        // This includes old reservations from builds through 8 and a retry
        // previously armed while the app was leaving the foreground.
        let obsolete = pending.bookings.filter {
            $0.occurrence == event && $0.date < event.deadline &&
            ($0.delivery.kind == .retry || $0.delivery.kind == .backup)
        }
        for booking in obsolete {
            do {
                try await device.cancel(booking.id)
                pending.bookings.removeAll { $0.id == booking.id }
            } catch {
                warning = "iOS konnte einen früheren Folgealarm nicht entfernen. Der Wecker könnte vorzeitig klingeln."
            }
        }
    }

    /// A Stop halfway through a song also shifts its reserves. Never touch
    /// a primary alarm, the cutoff or its independent protection before it fires.
    private func protectSongRestart(_ first: Booking, alarm: WakeAlarm, in pending: inout AlarmBook) async {
        let event = first.occurrence
        let dates = Schedule.reserves(for: alarm, event: event, after: first.date)
        let displaced = pending.bookings.filter {
            $0.occurrence == event && $0.id != first.id && $0.date >= first.date &&
            ($0.delivery.kind == .backup || $0.delivery.kind == .retry) &&
            (first.date >= event.deadline || $0.date < event.deadline) && !dates.contains($0.date)
        }
        for booking in displaced {
            do {
                try await device.cancel(booking.id)
                pending.bookings.removeAll { $0.id == booking.id }
            } catch {
                warning = "iOS konnte einen früheren Folgealarm nicht entfernen. Der Song könnte neu starten."
            }
        }
        for date in dates {
            if pending.bookings.contains(where: { $0.occurrence == event && $0.date == date }) { continue }
            let backup = Booking(alarm, event, .backup, .fixed(date))
            do {
                try await device.schedule(backup)
                pending.bookings.append(backup)
            } catch {
                capacityLimited = true
                break
            }
        }
    }

    private func scheduleFollowUp(_ next: Booking, in pending: inout AlarmBook) async throws {
        do {
            try await device.schedule(next)
        } catch AlarmProblem.full {
            // Trade only a reserve of this wake-up for the required appointment.
            // Never evict the deadline, a snooze, or another alarm's primary alert.
            let reserves = pending.bookings.filter {
                $0.occurrence == next.occurrence && ($0.delivery.kind == .backup || $0.delivery.kind == .retry)
            }
            let displaced = next.delivery.kind == .retry ? nil : reserves.first { $0.date < next.occurrence.deadline }
            let distant = reserves.filter { $0.date > next.date.addingTimeInterval(Schedule.safetyDelays[0]) }
            guard let spare = displaced ?? distant.max(by: { $0.date < $1.date }) else { throw AlarmProblem.full }
            try await device.cancel(spare.id)
            pending.bookings.removeAll { $0.id == spare.id }
            do {
                try await device.schedule(next)
            } catch {
                if (try? await device.schedule(spare)) != nil { pending.bookings.append(spare) }
                throw error
            }
        }
    }

    private func install(
        _ plan: Schedule, into snapshot: AlarmBook, inventory: [UUID: DeviceState], now: Date, calendar: Calendar
    ) async throws -> Bool {
        let existing = Dictionary(book.bookings.map { ($0.delivery, $0.id) }, uniquingKeysWith: { first, _ in first })
        let wanted = Set(plan.required.map(\.delivery))
        var installed: [Booking] = []
        var added: [UUID] = []
        var removed: Set<UUID> = []
        var limited = false

        // Keep the old required alarms intact until all replacements are accepted.
        // On devices at capacity only redundant future registrations may be evicted.
        var spare: [UUID]?
        do {
            for (index, request) in (plan.required + plan.reserve).enumerated() {
                var booking = request
                if let id = existing[request.delivery], inventory[id] != nil, !removed.contains(id) {
                    booking.id = id
                } else {
                    do {
                        try await device.schedule(booking)
                    } catch AlarmProblem.full where wanted.contains(booking.delivery) {
                        if spare == nil {
                            let old = Schedule(book: book, now: now, calendar: calendar)
                            let keep = wanted.union(old.required.map(\.delivery))
                            spare = book.bookings.filter {
                                let replacingRetry = $0.delivery.kind == .retry && !wanted.contains($0.delivery)
                                return inventory[$0.id] == .waiting && $0.date > now
                                    && (replacingRetry || !keep.contains($0.delivery))
                            }.sorted { $0.date < $1.date }.map(\.id)
                        }
                        guard let unused = spare?.popLast() else { throw AlarmProblem.full }
                        try await device.cancel(unused)
                        removed.insert(unused)
                        try await device.schedule(booking)
                    } catch {
                        guard index >= plan.required.count else { throw error }
                        limited = true
                        continue
                    }
                    added.append(booking.id)
                }
                installed.append(booking)
            }
            var accepted = snapshot
            accepted.bookings = installed
            if accepted != book {
                try repository.save(accepted)
                book = accepted
            }
        } catch {
            for id in added { try? await device.cancel(id) }
            for booking in book.bookings where removed.contains(booking.id) {
                try? await device.schedule(booking)
            }
            throw error
        }
        capacityLimited = limited
        let retain = Set(installed.map(\.id))
        var failed: Set<UUID> = []
        for (id, state) in inventory where !removed.contains(id) {
            do {
                if !retain.contains(id) {
                    try await device.cancel(id)
                } else if state == .ringing {
                    // Stop only this occurrence, preserving the weekly registration.
                    try await device.stop(id)
                }
            } catch {
                // iOS may have removed a just-stopped alarm since the inventory read.
                // Still clean up every other follow-up, including the backup.
                failed.insert(id)
            }
        }
        guard !failed.isEmpty else { return true }
        guard let remaining = try? await device.inventory() else { return false }
        return failed.allSatisfy { retain.contains($0) ? remaining[$0] != .ringing : remaining[$0] == nil }
    }

    private func finishWithoutRefill(_ event: Occurrence, snapshot: AlarmBook, now: Date, calendar: Calendar) async throws {
        var safe = snapshot
        safe.bookings.removeAll { $0.occurrence == event }
        let rules = CalendarRules(holidays: snapshot.holidays, calendar: calendar)
        for booking in snapshot.bookings where booking.delivery.alarmID == event.alarmID {
            if case .weekly = booking.delivery.trigger {
                try? await device.stop(booking.id)
                if booking.occurrence == event, let alarm = snapshot.alarm(event.alarmID),
                   let next = rules.upcoming(alarm, after: now).first {
                    var replacement = Booking(alarm, next, .wake, booking.delivery.trigger)
                    replacement.id = booking.id
                    safe.bookings.append(replacement)
                }
            } else if booking.occurrence == event {
                try? await device.cancel(booking.id)
            }
        }
        try repository.save(safe)
        book = safe
    }
}

private extension AlarmBook {
    func lockedShakeTarget(at now: Date) -> Occurrence? {
        // A locked phone has no visible selection for simultaneous wake-ups.
        let ringing = sessions.filter { !$0.snoozing(at: now) }
        guard ringing.count == 1, let session = ringing.first,
              let alarm = alarm(session.occurrence.alarmID), alarm.enabled, alarm.options.shakeToSnooze,
              session.nextSnooze(minutes: alarm.snoozeMinutes, at: now) != nil else { return nil }
        return session.occurrence
    }

    mutating func apply(_ action: AlarmAction, now: Date, calendar: Calendar) throws {
        switch action {
        case .refresh, .systemStop, .backgroundRetry, .interruptedSong, .maintenance, .authorize: break
        case .finish(let event, let proof):
            guard let alarm = alarm(event.alarmID), proof.accepted(by: alarm, for: event),
                  sessions.contains(where: { $0.occurrence == event }) else { throw AlarmProblem.unanswered }
            sessions.removeAll { $0.occurrence == event }
            if alarm.isOnce, let index = alarms.firstIndex(where: { $0.id == alarm.id }) {
                alarms[index].enabled = false
            }
        case .snooze(let event, let source):
            guard let alarm = alarm(event.alarmID),
                  source == .button || alarm.options.shakeToSnooze,
                  source != .lockedShake || lockedShakeTarget(at: now) == event,
                  let index = sessions.firstIndex(where: { $0.occurrence == event }),
                  let until = sessions[index].nextSnooze(minutes: alarm.snoozeMinutes, at: now)
            else { throw AlarmProblem.tooLate }
            sessions[index].quietUntil = until
        case .saveAlarm(var value):
            guard sessions.isEmpty else { throw AlarmProblem.inProgress }
            value.name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isOnce && value.enabled {
                guard let day = value.singleDay, value.time.on(day, in: calendar) > now
                else { throw AlarmProblem.invalidDay }
            }
            if !value.isOnce { value.singleDay = nil }
            alarms.removeAll { $0.id == value.id }
            alarms.append(value)
            alarms.sort { $0.time < $1.time }
        case .removeAlarm(let id):
            guard sessions.isEmpty else { throw AlarmProblem.inProgress }
            alarms.removeAll { $0.id == id }
        case .saveHoliday(var value):
            guard sessions.isEmpty else { throw AlarmProblem.inProgress }
            guard value.first <= value.last else { throw AlarmProblem.invalidHoliday }
            value.name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
            holidays.removeAll { $0.id == value.id }
            holidays.append(value)
            holidays.sort { $0.first < $1.first }
        case .removeHoliday(let id):
            guard sessions.isEmpty else { throw AlarmProblem.inProgress }
            holidays.removeAll { $0.id == id }
        }
    }
}
