import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import Weckkern
#else
@testable import Verschlafen
#endif

@MainActor
final class AlarmFixture: AlarmDevice, AlarmRepository {
    var now = at(12, 16, 6, 55)
    var permission = AlarmPermission.allowed
    var limit = 64
    var saved = AlarmBook()
    var registrations: [UUID: DeviceState] = [:]
    var asked = 0
    var writes = 0
    var stopCount = 0
    var rejectWrites = false
    var corrupt = false
    var offline = false
    var cannotCancel: UUID?

    func engine() -> AlarmEngine {
        AlarmEngine(device: self, repository: self, clock: { self.now }, calendar: { berlin })
    }

    func askPermission() async throws -> AlarmPermission {
        asked += 1
        permission = .allowed
        return permission
    }
    func inventory() throws -> [UUID: DeviceState] {
        if offline { throw CocoaError(.xpcConnectionInvalid) }
        return registrations
    }
    func schedule(_ booking: Booking) async throws {
        await Task.yield()
        guard registrations.count < limit else { throw AlarmProblem.full }
        registrations[booking.id] = .waiting
    }
    func cancel(_ id: UUID) throws {
        if id == cannotCancel { throw CocoaError(.xpcConnectionInterrupted) }
        registrations[id] = nil
    }
    func stop(_ id: UUID) throws {
        stopCount += 1
        registrations[id] = .waiting
    }
    func load() throws -> AlarmBook {
        if corrupt { throw AlarmProblem.unreadable }
        return saved
    }
    func save(_ book: AlarmBook) throws {
        if rejectWrites { throw CocoaError(.fileWriteOutOfSpace) }
        let data = try JSONEncoder().encode(book)
        saved = try JSONDecoder().decode(AlarmBook.self, from: data)
        writes += 1
    }
}

private func completed(_ settings: PuzzleSettings) -> WakeProof {
    var run = PuzzleRun(settings: settings)
    while !run.solved {
        for key in run.puzzle.solution { _ = run.enter(key) }
    }
    return .puzzle(run)
}

@MainActor
struct EngineTests {
    private let fixture = AlarmFixture()
    private let alarm = WakeAlarm(name: "Frühstart")
    private var once: WakeAlarm { WakeAlarm(weekdays: [], singleDay: day(12, 16)) }

    @Test(arguments: AlarmSound.allCases)
    func selectedSoundSurvivesRestartStopAndSnooze(_ sound: AlarmSound) async throws {
        var single = once
        single.sound = sound
        try await fixture.engine().perform(.saveAlarm(single))
        let restored = fixture.engine()
        #expect(restored.book.alarm(single.id)?.sound == sound)
        let event = try #require(restored.book.bookings.first?.occurrence)
        fixture.now = event.start
        try await restored.perform(.systemStop(alarmID: single.id))
        #expect(!restored.book.bookings.contains { $0.delivery.kind == .retry })
        #expect(restored.book.sessions.first?.quietUntil == event.start.addingTimeInterval(300))
        #expect(restored.book.bookings.contains { $0.delivery.kind == .snooze })
        #expect(restored.book.bookings.allSatisfy { $0.delivery.sound == sound })
        #expect(sound.systemFileName.hasSuffix(".wav"))
        #expect(sound.playbackFileName.hasSuffix(sound.isSong ? ".m4a" : ".wav"))
    }

    @Test func observingTheLockedAlertDoesNotTakeOverItsSound() async throws {
        let engine = fixture.engine()
        var single = once
        single.options.shakeToSnooze = true
        try await engine.perform(.saveAlarm(single))
        let wake = try #require(engine.book.bookings.first { $0.delivery.kind == .wake })
        let original = fixture.saved
        #expect(engine.shakeTarget(alerting: [wake.id]) == nil)
        fixture.now = wake.date
        fixture.registrations[wake.id] = .ringing
        #expect(engine.shakeTarget(alerting: [UUID()]) == nil)
        #expect(engine.shakeTarget(alerting: [wake.id]) == wake.occurrence)
        #expect(engine.shakeTarget() == nil)
        #expect(fixture.saved == original && engine.book == original)
        #expect(fixture.registrations[wake.id] == .ringing && fixture.stopCount == 0)
        try await engine.perform(.snooze(wake.occurrence, source: .lockedShake))
        #expect(fixture.registrations[wake.id] == nil)
        #expect(engine.book.sessions.first?.quietUntil == wake.date.addingTimeInterval(300))
        #expect(engine.shakeTarget(alerting: [wake.id]) == nil)
        #expect(engine.shakeTarget() == nil)
        try await engine.perform(.systemStop())
        #expect(!engine.book.bookings.contains { $0.delivery.kind == .retry })
    }

    @Test func lockedShakeOnlyReplacesRetryAfterSuccessfulSnooze() async throws {
        let engine = fixture.engine()
        var single = once
        single.options.shakeToSnooze = true
        try await engine.perform(.saveAlarm(single))
        let event = try #require(engine.book.bookings.first?.occurrence)
        fixture.now = event.deadline.addingTimeInterval(-15)
        try await engine.perform(.backgroundRetry)
        #expect(engine.shakeTarget() == event)
        let retry = try #require(engine.book.bookings.first { $0.delivery.kind == .retry })
        fixture.permission = .undecided
        await #expect(throws: AlarmProblem.denied) {
            try await engine.perform(.snooze(event, source: .lockedShake))
        }
        #expect(fixture.asked == 0)
        fixture.permission = .allowed
        fixture.rejectWrites = true
        await #expect(throws: CocoaError.self) {
            try await engine.perform(.snooze(event, source: .lockedShake))
        }
        #expect(fixture.registrations[retry.id] == .waiting && engine.shakeTarget() == event)
        fixture.rejectWrites = false
        try await engine.perform(.snooze(event, source: .lockedShake))
        #expect(fixture.registrations[retry.id] == nil)
        #expect(engine.book.sessions.first?.quietUntil == event.deadline)
        #expect(engine.book.bookings.allSatisfy { $0.date >= event.deadline })
        fixture.now = event.deadline
        #expect(engine.shakeTarget() == nil)
        await #expect(throws: AlarmProblem.tooLate) {
            try await engine.perform(.snooze(event, source: .lockedShake))
        }
    }

    @Test func lockedShakeRejectsAmbiguousOrDisabledAlarms() async throws {
        let engine = fixture.engine()
        var first = once
        first.options.shakeToSnooze = true
        var second = once
        second.time = ClockTime(7, 1)
        try await engine.perform(.saveAlarm(first))
        try await engine.perform(.saveAlarm(second))
        fixture.now = at(12, 16, 7, 0)
        try await engine.perform(.backgroundRetry)
        let event = try #require(engine.shakeTarget())
        fixture.now = at(12, 16, 7, 1)
        // A second alarm falls due while the gesture is being detected.
        await #expect(throws: AlarmProblem.tooLate) {
            try await engine.perform(.snooze(event, source: .lockedShake))
        }
        #expect(engine.shakeTarget() == nil)
        #expect(engine.book.sessions.allSatisfy { $0.quietUntil == nil })
        try await engine.perform(.finish(event, completed(first.puzzle)))
        #expect(engine.shakeTarget() == nil)
        let other = try #require(engine.book.sessions.first?.occurrence)
        await #expect(throws: AlarmProblem.tooLate) {
            try await engine.perform(.snooze(other, source: .lockedShake))
        }
    }

    @Test func legacySettingsArePuzzleOnlyAndNewSettingsAreIndependent() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let oldData = try JSONEncoder().encode(fixture.saved)
        #expect(!String(decoding: oldData, as: UTF8.self).contains("\"motion\""))
        let original = try JSONDecoder().decode(AlarmBook.self, from: oldData)
        #expect(original.alarm(alarm.id)?.options == WakeOptions())
        var other = once
        other.options = WakeOptions(method: .either, shakeToSnooze: true, goal: .twoHundred)
        try await engine.perform(.saveAlarm(other))
        let restored = fixture.engine()
        #expect(restored.book.alarm(alarm.id)?.options == WakeOptions())
        #expect(restored.book.alarm(other.id)?.options == other.options)
        let event = try #require(restored.book.bookings.first { $0.delivery.alarmID == alarm.id }?.occurrence)
        fixture.now = event.start
        await #expect(throws: AlarmProblem.tooLate) { try await restored.perform(.snooze(event, source: .shake)) }
        await #expect(throws: AlarmProblem.unanswered) {
            try await restored.perform(.finish(event, .steps(.init(event: event, count: 500))))
        }
        try await restored.perform(.snooze(event))
        #expect(restored.book.sessions.first { $0.occurrence == event }?.snoozing(at: fixture.now) == true)
    }

    @Test func shakeObeysTheSameAbsoluteDeadlineAsTheButton() async throws {
        let engine = fixture.engine()
        var single = once
        single.options.shakeToSnooze = true
        try await engine.perform(.saveAlarm(single))
        let event = try #require(engine.book.bookings.first?.occurrence)
        fixture.now = event.deadline.addingTimeInterval(-12)
        try await engine.perform(.backgroundRetry)
        try await engine.perform(.snooze(event, source: .shake))
        #expect(engine.book.sessions.first?.quietUntil == event.deadline)
        #expect(engine.book.bookings.allSatisfy { $0.date >= event.deadline })
        await #expect(throws: AlarmProblem.tooLate) { try await engine.perform(.snooze(event, source: .shake)) }
        fixture.now = event.deadline
        await #expect(throws: AlarmProblem.tooLate) { try await engine.perform(.snooze(event, source: .shake)) }
        #expect(engine.book.sessions.first?.snoozing(at: fixture.now) == false)
    }

    @Test func oneHundredStepsEndOnlyThisAlarmAndAllItsRetries() async throws {
        let engine = fixture.engine()
        var single = once
        single.options.method = .steps
        try await engine.perform(.saveAlarm(single))
        let event = try #require(engine.book.bookings.first?.occurrence)
        fixture.now = event.deadline
        try await engine.perform(.systemStop())
        #expect(engine.book.bookings.allSatisfy { $0.delivery.walking == true })
        await #expect(throws: AlarmProblem.unanswered) { try await engine.perform(.finish(event, completed(single.puzzle))) }
        let yesterday = Occurrence(alarm: single, day: day(12, 15), in: berlin)
        for reading in [StepReading(event: event, count: 99), StepReading(event: yesterday, count: 120)] {
            await #expect(throws: AlarmProblem.unanswered) { try await engine.perform(.finish(event, .steps(reading))) }
        }
        #expect(!fixture.registrations.isEmpty && !engine.book.sessions.isEmpty)
        let restarted = fixture.engine()
        try await restarted.perform(.finish(event, .steps(.init(event: event, count: 100))))
        try await restarted.perform(.systemStop())
        #expect(fixture.registrations.isEmpty && restarted.book.sessions.isEmpty)
        #expect(restarted.book.alarm(single.id)?.enabled == false)
    }

    @Test func eitherMethodAcceptsOneSuccessAndFallbackStillRequiresAPuzzle() async throws {
        var single = once
        single.options = WakeOptions(method: .either, goal: .oneFifty)
        let event = Occurrence(alarm: single, day: day(12, 16), in: berlin)
        #expect(completed(single.puzzle).accepted(by: single, for: event))
        #expect(!WakeProof.steps(.init(event: event, count: 149)).accepted(by: single, for: event))
        #expect(WakeProof.steps(.init(event: event, count: 150)).accepted(by: single, for: event))
        single.options.method = .steps
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(single))
        fixture.now = event.start
        var run = PuzzleRun(settings: single.puzzle)
        await #expect(throws: AlarmProblem.unanswered) {
            try await engine.perform(.finish(event, .puzzle(run, fallback: .denied)))
        }
        for key in run.puzzle.solution { _ = run.enter(key) }
        try await engine.perform(.finish(event, .puzzle(run, fallback: .unavailable)))
        #expect(fixture.registrations.isEmpty && engine.book.sessions.isEmpty)
    }

    @Test func stopSchedulesInTwoSecondsOnColdStartEvenWithoutInventory() async throws {
        let engine = fixture.engine()
        var single = once
        single.snoozeMinutes = 0
        try await engine.perform(.saveAlarm(single))
        let first = try #require(engine.book.bookings.first)
        // Simulate the original app version with no early backup on the device.
        fixture.saved.bookings.removeAll { $0.delivery.kind == .backup }
        fixture.registrations = [fixture.saved.bookings[1].id: .waiting]
        fixture.now = first.date.addingTimeInterval(11.25)
        fixture.offline = true
        let restored = fixture.engine()
        try await restored.perform(.systemStop())
        let retry = try #require(fixture.saved.bookings.first { $0.delivery.kind == .retry })
        #expect(retry.date == fixture.now.addingTimeInterval(2))
        #expect(retry.id != first.id && retry.occurrence == first.occurrence)
        #expect(fixture.registrations[retry.id] == .waiting)
        #expect(fixture.saved.sessions.map(\.occurrence) == [first.occurrence])
        #expect(fixture.saved.bookings.contains { $0.delivery.kind == .backup && $0.date == fixture.now.addingTimeInterval(7) })
        #expect(fixture.asked == 0)
        let ids = fixture.registrations
        fixture.now = fixture.now.addingTimeInterval(0.25)
        try await fixture.engine().perform(.systemStop())
        #expect(fixture.registrations == ids)
    }

    @Test func repeatedStopKeepsRingingFromCutoffUntilSolved() async throws {
        let engine = fixture.engine()
        let single = once
        try await engine.perform(.saveAlarm(single))
        let event = try #require(engine.book.bookings.first?.occurrence)
        for start in [event.deadline, event.deadline.addingTimeInterval(240)] {
            fixture.now = start
            for _ in 0..<12 {
                for booking in engine.book.bookings where booking.date <= fixture.now {
                    fixture.registrations[booking.id] = nil
                }
                try await engine.perform(.systemStop())
                let next = try #require(engine.book.bookings.filter {
                    $0.date > fixture.now && fixture.registrations[$0.id] == .waiting
                }.map(\.date).min())
                #expect(next.timeIntervalSince(fixture.now) <= 2)
                #expect(engine.book.sessions.map(\.occurrence) == [event])
                #expect(engine.book.bookings.count <= 12)
                fixture.now = next.addingTimeInterval(0.4)
            }
        }
        await #expect(throws: AlarmProblem.tooLate) { try await engine.perform(.snooze(event)) }
        await #expect(throws: AlarmProblem.unanswered) {
            try await engine.perform(.finish(event, .puzzle(PuzzleRun(settings: single.puzzle))))
        }
        try await engine.perform(.finish(event, completed(single.puzzle)))
        try await fixture.engine().perform(.systemStop())
        #expect(fixture.registrations.isEmpty && fixture.saved.sessions.isEmpty)
        #expect(fixture.saved.alarm(single.id)?.enabled == false)
    }

    @Test func stopNearCutoffUsesExistingDeadlineAndProtectsSnooze() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(once))
        let event = try #require(engine.book.bookings.first?.occurrence)
        fixture.now = event.start.addingTimeInterval(1)
        try await engine.perform(.systemStop())
        let until = try #require(engine.book.sessions.first?.quietUntil)
        #expect(until == fixture.now.addingTimeInterval(300))
        let snoozePlan = fixture.registrations
        fixture.now.addTimeInterval(7)
        try await engine.perform(.systemStop())
        #expect(fixture.registrations == snoozePlan)
        #expect(engine.book.sessions.first?.quietUntil == until)
        #expect(engine.book.bookings.filter { $0.date > fixture.now }.allSatisfy { $0.date >= until })
        fixture.now = until
        try await engine.perform(.systemStop())
        #expect(engine.book.sessions.first?.quietUntil == until.addingTimeInterval(300))
        #expect(engine.book.bookings.filter { $0.delivery.kind == .snooze }.count == 1)
        fixture.now = event.deadline.addingTimeInterval(-1)
        try await engine.perform(.systemStop())
        #expect(engine.book.sessions.first?.quietUntil == event.deadline)
        #expect(engine.book.bookings.filter { $0.date > fixture.now && $0.date <= event.deadline }.map(\.delivery.kind) == [.deadline])
        fixture.now = event.deadline
        try await engine.perform(.systemStop())
        #expect(engine.book.bookings.contains { $0.delivery.kind == .retry && $0.date == event.deadline.addingTimeInterval(2) })
    }

    @Test func systemStopSnoozesOnlyTheChosenAlarmAndKeepsTheOtherOneProtected() async throws {
        let engine = fixture.engine()
        var first = once
        first.snoozeMinutes = 7
        first.sound = .openWindow
        var second = once
        second.limit = second.time
        try await engine.perform(.saveAlarm(first))
        try await engine.perform(.saveAlarm(second))
        let start = at(12, 16, 7)
        fixture.now = start
        try await engine.perform(.systemStop(alarmID: first.id))
        let quietUntil = start.addingTimeInterval(420)
        #expect(engine.book.sessions.first { $0.occurrence.alarmID == first.id }?.quietUntil == quietUntil)
        #expect(engine.book.sessions.first { $0.occurrence.alarmID == second.id }?.quietUntil == nil)
        #expect(engine.book.bookings.filter { $0.delivery.kind == .snooze }.map(\.date) == [quietUntil])
        #expect(!engine.book.bookings.contains { $0.delivery.kind == .retry })
        try await engine.perform(.systemStop(alarmID: second.id))
        let immediate = try #require(engine.book.bookings.first { $0.delivery.kind == .retry })
        #expect(immediate.delivery.alarmID == second.id && immediate.date == start.addingTimeInterval(2))
        #expect(engine.book.bookings.filter { $0.delivery.kind == .snooze }.map(\.date) == [quietUntil])
        let protected = fixture.saved
        try await engine.perform(.systemStop(alarmID: UUID()))
        #expect(fixture.saved == protected)
    }

    @Test func systemSnoozeSurvivesColdStartAndRemovesOldEarlyBackupsWithoutInventory() async throws {
        let alarm = once
        try await fixture.engine().perform(.saveAlarm(alarm))
        let wake = try #require(fixture.saved.bookings.first)
        let cutoff = try #require(fixture.saved.bookings.first { $0.delivery.kind == .deadline })
        // A Stop can precede the first foreground refresh after upgrading.
        let old = [5.0, 15, 365, 730].map {
            Booking(alarm, wake.occurrence, .backup, .fixed(wake.date.addingTimeInterval($0)))
        }
        fixture.saved.bookings += old
        for booking in old { fixture.registrations[booking.id] = .waiting }
        fixture.now = wake.date.addingTimeInterval(1)
        fixture.offline = true
        fixture.permission = .undecided
        try await fixture.engine().perform(.systemStop())
        let pause = try #require(fixture.saved.bookings.first { $0.delivery.kind == .snooze })
        #expect(pause.date == fixture.now.addingTimeInterval(300))
        #expect(fixture.registrations[pause.id] == .waiting && fixture.registrations[cutoff.id] == .waiting)
        #expect(old.allSatisfy { fixture.registrations[$0.id] == nil })
        #expect(fixture.asked == 0)
        fixture.offline = false
        fixture.permission = .allowed
        let restored = fixture.engine()
        try await restored.perform(.refresh)
        try await restored.perform(.backgroundRetry)
        #expect(restored.book.sessions.first?.quietUntil == pause.date)
        #expect(restored.book.bookings.first?.id == pause.id)
        #expect(restored.book.bookings.filter { $0.date < cutoff.date } == [pause])
        try await restored.perform(.finish(wake.occurrence, completed(alarm.puzzle)))
        try await restored.perform(.systemStop(alarmID: alarm.id))
        #expect(fixture.registrations.isEmpty && restored.book.sessions.isEmpty)
    }

    @Test func systemStopAtCapacityKeepsTheHardDeadlineEvenWhenSnoozeDoesNotFit() async throws {
        fixture.limit = 2
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let wake = try #require(engine.book.bookings.first)
        let deadline = try #require(engine.book.bookings.first { $0.delivery.kind == .deadline })
        fixture.now = wake.date
        try await engine.perform(.systemStop(alarmID: alarm.id))
        #expect(fixture.registrations[deadline.id] == .waiting && fixture.registrations[wake.id] == .waiting)
        #expect(engine.book.sessions.first?.quietUntil == deadline.date)
        #expect(engine.warning != nil && engine.capacityLimited)
        fixture.now = deadline.date
        fixture.registrations[deadline.id] = nil
        try await engine.perform(.systemStop(alarmID: alarm.id))
        let next = try #require(engine.book.bookings.first { $0.delivery.kind == .retry })
        #expect(next.date == fixture.now.addingTimeInterval(2))
    }

    @Test func systemStopAcrossMidnightUsesTheOriginalDeadline() async throws {
        let engine = fixture.engine()
        var night = once
        night.time = ClockTime(23, 55)
        night.limit = ClockTime(0, 4)
        try await engine.perform(.saveAlarm(night))
        fixture.now = at(12, 16, 23, 56)
        try await engine.perform(.systemStop(alarmID: night.id))
        #expect(engine.book.sessions.first?.quietUntil == at(12, 17, 0, 1))
        fixture.now = at(12, 17, 0, 1)
        try await engine.perform(.systemStop(alarmID: night.id))
        #expect(engine.book.sessions.first?.quietUntil == at(12, 17, 0, 4))
        #expect(!engine.book.bookings.contains { $0.delivery.kind == .snooze })
        fixture.now = at(12, 17, 0, 4)
        try await engine.perform(.systemStop(alarmID: night.id))
        #expect(engine.book.bookings.contains { $0.date == fixture.now.addingTimeInterval(2) })
    }

    @Test func stopReplacesDistantBackupAtCapacityAndPreservesWeeklyAlarm() async throws {
        let engine = fixture.engine()
        var weeklyAlarm = alarm
        weeklyAlarm.snoozeMinutes = 0
        try await engine.perform(.saveAlarm(weeklyAlarm))
        let weekly = try #require(engine.book.bookings.first)
        let cutoff = try #require(engine.book.bookings.first { $0.date == weekly.occurrence.deadline })
        fixture.limit = fixture.registrations.count
        fixture.now = weekly.date
        try await engine.perform(.systemStop())
        let retry = try #require(engine.book.bookings.first { $0.delivery.kind == .retry })
        #expect(retry.date == fixture.now.addingTimeInterval(2))
        #expect(fixture.registrations[retry.id] == .waiting)
        #expect(fixture.registrations[cutoff.id] == .waiting)
        #expect(fixture.registrations[weekly.id] == .waiting)
        fixture.limit = 64
        try await engine.perform(.finish(weekly.occurrence, completed(alarm.puzzle)))
        try await engine.perform(.systemStop())
        #expect(fixture.registrations[retry.id] == nil)
        #expect(engine.book.bookings.first?.id == weekly.id)
        #expect(engine.book.bookings.first?.date == at(12, 17, 7))
        #expect(engine.book.sessions.isEmpty)
    }

    @Test func leavingTheAppKeepsTheAlarmActiveAndStopReplacesTheRetryWithSnooze() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(once))
        fixture.now = at(12, 16, 7)
        try await engine.perform(.refresh)
        fixture.now = fixture.now.addingTimeInterval(3)
        try await engine.perform(.backgroundRetry)
        let expected = fixture.now.addingTimeInterval(2)
        #expect(engine.book.bookings.map(\.date).min() == expected)
        try await engine.perform(.refresh)
        #expect(engine.book.bookings.map(\.date).min() == expected)
        let retry = try #require(engine.book.bookings.first { $0.date == expected })
        try await engine.perform(.systemStop())
        #expect(fixture.registrations[retry.id] == nil)
        #expect(engine.book.bookings.map(\.date).min() == fixture.now.addingTimeInterval(300))
    }

    @Test func primaryDeadlineAndBackupsSurviveRestart() async throws {
        let engine = fixture.engine()
        let single = once
        try await engine.perform(.saveAlarm(single))
        let bookings = engine.book.bookings
        let start = at(12, 16, 7)
        let cutoff = at(12, 16, 7, 20)
        #expect(bookings.map(\.date).sorted() == [
            start,
            cutoff, cutoff.addingTimeInterval(5), cutoff.addingTimeInterval(15),
            at(12, 16, 7, 21), at(12, 16, 7, 23)
        ])
        fixture.now = at(12, 16, 7)
        fixture.registrations[bookings[0].id] = nil
        let restored = fixture.engine()
        try await restored.perform(.refresh)
        let event = try #require(restored.book.sessions.first?.occurrence)
        #expect(event.alarmID == single.id)
        #expect(restored.book.bookings.contains { $0.delivery.kind == .retry && $0.date == fixture.now.addingTimeInterval(30) })
        #expect(restored.book.bookings.contains { $0.id == bookings[1].id })
        await #expect(throws: AlarmProblem.inProgress) { try await restored.perform(.removeAlarm(single.id)) }
        let run = PuzzleRun(settings: single.puzzle)
        await #expect(throws: AlarmProblem.unanswered) { try await restored.perform(.finish(event, .puzzle(run))) }
        fixture.now = fixture.now.addingTimeInterval(12)
        try await restored.perform(.refresh)
        #expect(restored.book.bookings.first?.date == event.start.addingTimeInterval(30))
        fixture.now = event.deadline
        try await restored.perform(.refresh)
        await #expect(throws: AlarmProblem.tooLate) { try await restored.perform(.snooze(event)) }
        try await restored.perform(.finish(event, completed(single.puzzle)))
        #expect(restored.book.sessions.isEmpty)
        #expect(restored.book.alarms.first?.enabled == false)
        #expect(fixture.registrations.isEmpty)
        try await restored.perform(.refresh)
        #expect(restored.book.sessions.isEmpty)
    }

    @Test func snoozeDoesNotDuplicateOrCancelDeadline() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(once))
        let event = try #require(engine.book.bookings.first?.occurrence)
        let deadline = try #require(engine.book.bookings.first { $0.date == event.deadline })
        fixture.now = event.start
        try await engine.perform(.snooze(event))
        let first = fixture.now.addingTimeInterval(300)
        #expect(engine.book.sessions.first?.quietUntil == first)
        #expect(engine.book.bookings.first?.date == first)
        #expect(engine.book.bookings.map(\.id).contains(deadline.id))
        await #expect(throws: AlarmProblem.tooLate) { try await engine.perform(.snooze(event)) }
        let restored = fixture.engine()
        #expect(restored.book.sessions.first?.snoozing(at: fixture.now) == true)
        fixture.now = event.deadline.addingTimeInterval(-120)
        try await restored.perform(.snooze(event))
        #expect(restored.book.sessions.first?.quietUntil == event.deadline)
        #expect(restored.book.bookings.filter { $0.date == event.deadline }.count == 1)
        #expect(restored.book.bookings.first?.id == deadline.id)
        fixture.now = event.deadline
        await #expect(throws: AlarmProblem.tooLate) { try await restored.perform(.snooze(event)) }
        #expect(restored.book.sessions.first?.snoozing(at: fixture.now) == false)
    }

    @Test func weeklyAlarmKeepsIDAndOnlySolvesThisOccurrence() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let primary = try #require(engine.book.bookings.first)
        #expect(primary.delivery.trigger == .weekly(alarm.time, alarm.weekdays))
        let initialWrites = fixture.writes
        try await engine.perform(.refresh)
        #expect(fixture.writes == initialWrites)
        fixture.registrations[primary.id] = .ringing
        fixture.now = primary.date
        try await engine.perform(.refresh)
        #expect(fixture.stopCount == 1)
        try await engine.perform(.finish(primary.occurrence, completed(alarm.puzzle)))
        #expect(engine.book.bookings.first?.id == primary.id)
        #expect(engine.book.bookings.first?.date == at(12, 17, 7))
        #expect(engine.book.bookings.allSatisfy { $0.occurrence != primary.occurrence })
        #expect(engine.book.alarm(alarm.id)?.enabled == true)
        fixture.now = at(12, 16, 7, 21)
        try await engine.perform(.refresh)
        #expect(engine.book.sessions.isEmpty)
    }

    @Test func vacationReplacesRecurringScheduleAndRemovalRestoresIt() async throws {
        let engine = fixture.engine()
        let period = Holiday(first: day(12, 16), last: day(12, 20))
        try await engine.perform(.saveAlarm(alarm))
        let original = try #require(engine.book.bookings.first)
        try await engine.perform(.saveHoliday(period))
        #expect(fixture.registrations[original.id] == nil)
        #expect(engine.book.bookings.first?.delivery.trigger == .fixed(at(12, 21, 7)))
        #expect(engine.book.bookings.allSatisfy { $0.date >= at(12, 21) })
        try await engine.perform(.removeHoliday(period.id))
        #expect(engine.book.bookings.first?.delivery == original.delivery)
        #expect(Set(fixture.registrations.keys) == Set(engine.book.bookings.map(\.id)))
    }

    @Test func permissionOnlyRequestedOnDemand() async throws {
        fixture.permission = .undecided
        let engine = fixture.engine()
        try await engine.perform(.refresh)
        #expect(fixture.asked == 0)
        try await engine.perform(.saveAlarm(alarm))
        #expect(fixture.asked == 1 && engine.permission == .allowed)
        fixture.permission = .denied
        await #expect(throws: AlarmProblem.denied) { try await engine.perform(.saveAlarm(once)) }
        #expect(engine.book.alarms.count == 1)
    }

    @Test func concurrentActionsPreserveEachAlarmAndLockIndependently() async throws {
        let engine = fixture.engine()
        let other = WakeAlarm(name: "Zweiter Wecker", limit: ClockTime(7, 10))
        async let a: Void = engine.perform(.saveAlarm(alarm))
        async let b: Void = engine.perform(.saveAlarm(other))
        _ = try await (a, b)
        #expect(engine.book.alarms.count == 2)
        fixture.now = at(12, 16, 7)
        try await engine.perform(.refresh)
        #expect(engine.book.sessions.count == 2)
        let first = try #require(engine.book.sessions.first?.occurrence)
        #expect(first.alarmID == other.id)
        try await engine.perform(.finish(first, completed(other.puzzle)))
        #expect(engine.book.sessions.map(\.occurrence.alarmID) == [alarm.id])
        #expect(engine.book.bookings.contains { $0.delivery.alarmID == alarm.id && $0.date == at(12, 16, 7, 20) })
    }

    @Test func noHalfInstalledAlarmWhenBudgetOrDiskIsFull() async throws {
        let engine = fixture.engine()
        fixture.limit = 1
        await #expect(throws: AlarmProblem.full) { try await engine.perform(.saveAlarm(alarm)) }
        #expect(fixture.registrations.isEmpty && engine.book.alarms.isEmpty)
        fixture.limit = 3
        try await engine.perform(.saveAlarm(alarm))
        #expect(engine.capacityLimited && fixture.registrations.count == 3)
        let saved = engine.book
        fixture.limit = 64
        fixture.rejectWrites = true
        await #expect(throws: CocoaError.self) { try await engine.perform(.saveAlarm(once)) }
        #expect(engine.book == saved)
        #expect(Set(fixture.registrations.keys) == Set(saved.bookings.map(\.id)))
    }

    @Test func retriesContinueAfterBackupUntilSolved() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(once))
        let event = try #require(engine.book.bookings.first?.occurrence)
        fixture.now = event.deadline.addingTimeInterval(180)
        fixture.registrations.removeAll()
        for _ in 0..<4 {
            try await engine.perform(.refresh)
            #expect(engine.book.sessions.map(\.occurrence) == [event])
            #expect(engine.book.bookings.count == 1)
            let retry = try #require(engine.book.bookings.first)
            #expect(retry.delivery.kind == .retry)
            #expect(retry.date == fixture.now.addingTimeInterval(30))
            fixture.now = retry.date
            fixture.registrations.removeAll()
        }
        try await engine.perform(.finish(event, completed(alarm.puzzle)))
        #expect(engine.book.sessions.isEmpty && fixture.registrations.isEmpty)
    }

    @Test func malformedStorageNeverSilentlyErasesSystemAlarms() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let ids = fixture.registrations
        fixture.corrupt = true
        let cold = fixture.engine()
        await #expect(throws: AlarmProblem.unreadable) { try await cold.perform(.refresh) }
        #expect(fixture.registrations == ids)
        fixture.corrupt = false
        try await cold.perform(.refresh)
        #expect(cold.book.alarms == [alarm])
    }

    @Test func housekeepingNeverInterruptsARingingSystemAlarm() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let primary = try #require(engine.book.bookings.first)
        fixture.registrations[primary.id] = .ringing
        fixture.now = primary.date
        try await fixture.engine().perform(.maintenance)
        #expect(fixture.stopCount == 0)
        #expect(fixture.registrations[primary.id] == .ringing)
        try await engine.perform(.refresh)
        #expect(fixture.stopCount == 1)
        #expect(engine.book.sessions.first?.occurrence == primary.occurrence)
    }

    @Test func aFailingCancellationDoesNotSpareOtherFollowUps() async throws {
        let engine = fixture.engine()
        let single = once
        try await engine.perform(.saveAlarm(single))
        let primary = try #require(engine.book.bookings.first)
        fixture.now = primary.date
        try await engine.perform(.refresh)
        let stuck = try #require(engine.book.bookings.first?.id)
        fixture.cannotCancel = stuck
        try await engine.perform(.finish(primary.occurrence, completed(single.puzzle)))
        #expect(engine.warning != nil && engine.book.sessions.isEmpty)
        #expect(fixture.registrations == [stuck: .waiting])
        fixture.cannotCancel = nil
        try await engine.perform(.refresh)
        #expect(fixture.registrations.isEmpty && engine.warning == nil)
    }

    @Test func offlineInventoryStillRequiresAndAcceptsPuzzle() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let primary = try #require(engine.book.bookings.first)
        fixture.now = primary.date
        fixture.offline = true
        await engine.refresh()
        #expect(engine.book.sessions.first?.occurrence == primary.occurrence)
        await #expect(throws: AlarmProblem.unanswered) {
            try await engine.perform(.finish(primary.occurrence, .puzzle(PuzzleRun(settings: alarm.puzzle))))
        }
        try await engine.perform(.finish(primary.occurrence, completed(alarm.puzzle)))
        #expect(engine.book.sessions.isEmpty)
        fixture.offline = false
        await engine.refresh()
        #expect(engine.book.sessions.isEmpty && engine.warning == nil)
        #expect(engine.book.bookings.first?.date == at(12, 17, 7))
        #expect(engine.book.bookings.first?.id == primary.id)
    }

    @Test func missedOrRevokedPermissionDoesNotInventWakeSessions() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        fixture.permission = .denied
        fixture.now = at(12, 16, 8)
        await engine.refresh()
        #expect(engine.book.bookings.isEmpty && engine.book.sessions.isEmpty)
        fixture.permission = .allowed
        await engine.refresh()
        #expect(engine.book.sessions.isEmpty)
        #expect(engine.book.bookings.first?.date == at(12, 17, 7))
    }

    @Test func replanAfterTravelNeverReplaysThePreviousDay() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        var newYork = berlin
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        // 08:00 Berlin is 02:00 New York. The 07:00 local alarm is still ahead.
        fixture.now = at(12, 16, 8)
        let moved = AlarmEngine(device: fixture, repository: fixture, clock: { fixture.now }, calendar: { newYork })
        try await moved.perform(.refresh)
        #expect(moved.book.sessions.isEmpty)
        #expect(moved.book.bookings.first?.date == at(12, 16, 13))
        fixture.now = at(12, 16, 13)
        try await moved.perform(.refresh)
        #expect(moved.book.sessions.first?.occurrence.deadline == at(12, 16, 13, 20))
    }

    @Test func snoozeAndDeadlineTakePriorityOverReserves() async throws {
        fixture.limit = 2
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(once))
        let event = try #require(engine.book.confirmedWakes(after: fixture.now).first)
        #expect(engine.book.bookings.map(\.delivery.kind) == [.wake, .deadline])
        fixture.now = event.start
        fixture.registrations[engine.book.bookings[0].id] = nil
        try await engine.perform(.refresh)
        #expect(engine.book.bookings.map(\.delivery.kind) == [.retry, .deadline])
        try await engine.perform(.snooze(event))
        #expect(engine.book.bookings.map(\.delivery.kind) == [.snooze, .deadline])
        #expect(engine.book.bookings.last?.date == event.deadline)
        #expect(fixture.registrations.count == 2)
    }

    @Test func onlyHolidayAlarmWaitsForSuitableDates() async throws {
        let engine = fixture.engine()
        var vacation = alarm
        vacation.weekdays = Weekday.weekend
        vacation.holidayRule = .only
        try await engine.perform(.saveAlarm(vacation))
        #expect(engine.book.confirmedWakes(after: fixture.now).isEmpty)
        let period = Holiday(first: day(12, 18), last: day(12, 21))
        try await engine.perform(.saveHoliday(period))
        #expect(engine.book.confirmedWakes(after: fixture.now).map(\.start) == [at(12, 19, 7), at(12, 20, 7)])
        try await engine.perform(.removeHoliday(period.id))
        #expect(fixture.registrations.isEmpty)
    }

    @Test func solveDuringSnoozeRemovesAllBackups() async throws {
        let engine = fixture.engine()
        let single = once
        try await engine.perform(.saveAlarm(single))
        let first = try #require(engine.book.bookings.first)
        fixture.now = first.date
        try await engine.perform(.snooze(first.occurrence))
        let cutoff = first.occurrence.deadline
        let backups = engine.book.bookings.filter { $0.delivery.kind == .backup }.map(\.date).sorted()
        #expect(backups == [
            cutoff.addingTimeInterval(5), cutoff.addingTimeInterval(15),
            cutoff.addingTimeInterval(60), cutoff.addingTimeInterval(180)
        ])
        fixture.now = first.date.addingTimeInterval(30)
        try await engine.perform(.finish(first.occurrence, completed(single.puzzle)))
        #expect(fixture.registrations.isEmpty)
        #expect(engine.book.sessions.isEmpty)
        #expect(engine.book.alarm(single.id)?.enabled == false)
    }

    @Test func rejectedChangesLeaveExistingAlarmsAlone() async throws {
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        var past = once
        past.singleDay = day(12, 15)
        let prior = fixture.saved
        let reversed = Holiday(first: day(12, 20), last: day(12, 18))
        await #expect(throws: AlarmProblem.invalidDay) { try await engine.perform(.saveAlarm(past)) }
        await #expect(throws: AlarmProblem.invalidHoliday) { try await engine.perform(.saveHoliday(reversed)) }
        #expect(fixture.saved == prior)
        #expect(Set(fixture.registrations.keys) == Set(prior.bookings.map(\.id)))
    }
}
