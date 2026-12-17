import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import Weckkern
#else
@testable import Verschlafen
#endif

@MainActor
struct SongTests {
    private let fixture = AlarmFixture()
    private var song: WakeAlarm {
        WakeAlarm(weekdays: [], singleDay: day(12, 16), sound: .apricotSky)
    }

    private func offsets(_ book: AlarmBook, from date: Date) -> [TimeInterval] {
        book.bookings.filter { $0.date > date }.map { $0.date.timeIntervalSince(date) }.sorted()
    }

    @Test(arguments: AlarmSound.allCases.filter(\.isSong))
    func allSystemAlertsUseTheCompleteSongByDefault(_ sound: AlarmSound) async throws {
        var alarm = song
        alarm.sound = sound
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let event = try #require(engine.book.bookings.first?.occurrence)
        #expect(alarm.playsFullSong)
        #expect(sound.systemFileName == sound.rawValue + "-full.wav")
        #expect(engine.book.bookings.allSatisfy { $0.delivery.systemFileName == sound.systemFileName })
        #expect(offsets(engine.book, from: event.start) == [1200, 1565, 1930])

        fixture.now = event.start
        try await engine.perform(.systemStop(alarmID: alarm.id))
        let until = try #require(engine.book.sessions.first?.quietUntil)
        #expect(until == event.start.addingTimeInterval(300))
        #expect(engine.book.bookings.allSatisfy { $0.delivery.systemFileName == sound.systemFileName })
        #expect(offsets(engine.book, from: until) == [900, 1265, 1630])
        #expect(!engine.book.needsBackgroundRetry(at: fixture.now, playingSong: nil))
    }

    @Test func whenSnoozeIsOffStopRestartsImmediatelyAndMovesBothReserves() async throws {
        let engine = fixture.engine()
        var alarm = song
        alarm.snoozeMinutes = 0
        try await engine.perform(.saveAlarm(alarm))
        let event = try #require(engine.book.bookings.first?.occurrence)
        let oldBackups = engine.book.bookings.filter { $0.delivery.kind == .backup && $0.date < event.deadline }
        let cutoff = try #require(engine.book.bookings.first { $0.delivery.kind == .deadline })
        fixture.now = event.start.addingTimeInterval(100)
        fixture.offline = true
        try await engine.perform(.systemStop())
        #expect(offsets(engine.book, from: fixture.now) == [2, 367, 732, 1100, 1465, 1830])
        #expect(oldBackups.allSatisfy { fixture.registrations[$0.id] == nil })
        #expect(fixture.registrations[cutoff.id] == .waiting)
        #expect(engine.book.bookings.allSatisfy { $0.delivery.systemFileName == song.sound.systemFileName })

        let registered = fixture.registrations
        fixture.now.addTimeInterval(0.3)
        try await engine.perform(.systemStop())
        #expect(fixture.registrations == registered)
        fixture.now = event.deadline.addingTimeInterval(85)
        try await engine.perform(.systemStop())
        #expect(offsets(engine.book, from: fixture.now) == [2, 367, 732])
        #expect(engine.book.sessions.map(\.occurrence) == [event])
    }

    @Test func aCutoffWithinTheFirstSongStillBlocksSnooze() async throws {
        var alarm = song
        alarm.limit = alarm.time.adding(minutes: 3)
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let event = try #require(engine.book.bookings.first?.occurrence)
        #expect(offsets(engine.book, from: event.start) == [180, 545, 910])
        fixture.now = event.start
        try await engine.perform(.refresh)
        #expect(engine.book.bookings.first?.date == event.deadline)
        #expect(!engine.book.needsBackgroundRetry(at: fixture.now, playingSong: alarm.sound))
        fixture.now = event.deadline.addingTimeInterval(-1)
        try await engine.perform(.systemStop())
        #expect(offsets(engine.book, from: fixture.now) == [1, 366, 731])
        fixture.now = event.deadline
        await #expect(throws: AlarmProblem.tooLate) { try await engine.perform(.snooze(event)) }
        try await engine.perform(.systemStop())
        #expect(offsets(engine.book, from: fixture.now) == [2, 367, 732])
    }

    @Test func lockingAnAudibleSongOnlySkipsTheRetryWithAnArmedSafetyNet() async throws {
        let engine = fixture.engine()
        let alarm = song
        try await engine.perform(.saveAlarm(alarm))
        let event = try #require(engine.book.bookings.first?.occurrence)
        fixture.now = event.start
        try await engine.perform(.backgroundRetry)
        let urgent = try #require(engine.book.bookings.first { $0.delivery.kind == .retry })
        try await engine.perform(.refresh)
        #expect(fixture.registrations[urgent.id] == nil)
        #expect(engine.book.bookings.first?.date == fixture.now.addingTimeInterval(365))
        #expect(!engine.book.needsBackgroundRetry(at: fixture.now, playingSong: alarm.sound))
        #expect(engine.book.needsBackgroundRetry(at: fixture.now, playingSong: .openWindow))
        #expect(engine.book.needsBackgroundRetry(at: fixture.now, playingSong: nil))
        var local = engine.book
        local.bookings = []
        #expect(local.needsBackgroundRetry(at: fixture.now, playingSong: alarm.sound))
        local = engine.book
        local.sessions.append(WakeSession(occurrence: Occurrence(alarm: song, day: day(12, 16), in: berlin)))
        #expect(local.needsBackgroundRetry(at: fixture.now, playingSong: alarm.sound))
        try await engine.perform(.snooze(event))
        #expect(!engine.book.needsBackgroundRetry(at: fixture.now, playingSong: nil))
    }

    @Test func reloadingAnOldSongReplacesShortRegistrationsOnlyOnce() async throws {
        var old = song
        old.songLength = .excerpt
        try await fixture.engine().perform(.saveAlarm(old))
        let short = try #require(fixture.saved.bookings.first)
        #expect(short.delivery.systemFileName == "apricotSky.wav")
        #expect(offsets(fixture.saved, from: short.date).prefix(3) == [1200, 1205, 1215])
        #expect(fixture.engine().book.alarm(old.id)?.songLength == .excerpt)

        // Simulate a build 7 JSON file: neither alarm nor delivery had a length key.
        fixture.saved.alarms[0].lockScreenLength = nil
        let json = try JSONEncoder().encode(fixture.saved)
        let text = String(decoding: json, as: UTF8.self)
        #expect(!text.contains("lockScreenLength") && !text.contains("fullSong"))
        fixture.saved = try JSONDecoder().decode(AlarmBook.self, from: json)
        let restored = fixture.engine()
        try await restored.perform(.refresh)
        #expect(restored.book.alarm(old.id)?.songLength == .full)
        #expect(fixture.registrations[short.id] == nil)
        let upgraded = try #require(restored.book.bookings.first)
        #expect(upgraded.id != short.id && upgraded.delivery.systemFileName == "apricotSky-full.wav")
        try await restored.perform(.refresh)
        #expect(restored.book.bookings.first?.id == upgraded.id)

        try await restored.perform(.saveAlarm(old))
        #expect(fixture.registrations[upgraded.id] == nil)
        #expect(restored.book.bookings.allSatisfy { $0.delivery.systemFileName == old.sound.shortFileName })
        fixture.now = short.date
        try await restored.perform(.refresh)
        #expect(restored.book.bookings.first?.date == fixture.now.addingTimeInterval(30))
        #expect(restored.book.needsBackgroundRetry(at: fixture.now, playingSong: old.sound))
    }

    @Test func aSongWithNoSnoozeStillPlaysPastTheOldOneMinuteReserve() async throws {
        var alarm = song
        alarm.limit = alarm.time
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let event = try #require(engine.book.bookings.first?.occurrence)
        #expect(offsets(engine.book, from: event.start) == [365, 730])
        fixture.now = event.start
        try await engine.perform(.refresh)
        #expect(offsets(engine.book, from: fixture.now) == [365, 730, 1095])
        await #expect(throws: AlarmProblem.tooLate) { try await engine.perform(.snooze(event)) }
    }

    @Test func anInterruptedPlayerRearmsOnlyWhenIOSIsNotAlreadyRinging() async throws {
        let engine = fixture.engine()
        let alarm = song
        try await engine.perform(.saveAlarm(alarm))
        let event = try #require(engine.book.bookings.first?.occurrence)
        fixture.now = event.start
        try await engine.perform(.refresh)
        let original = engine.book.bookings
        let retry = try #require(original.first)
        fixture.now.addTimeInterval(30)
        try await engine.perform(.interruptedSong(.openWindow))
        #expect(engine.book.bookings == original)
        fixture.registrations[retry.id] = .ringing
        try await engine.perform(.interruptedSong(alarm.sound))
        #expect(engine.book.bookings == original && fixture.registrations[retry.id] == .ringing)
        fixture.registrations[retry.id] = .waiting
        try await engine.perform(.interruptedSong(alarm.sound))
        #expect(offsets(engine.book, from: fixture.now).prefix(2) == [2, 1170])
        try await engine.perform(.snooze(event))
        let snoozing = fixture.registrations
        try await engine.perform(.interruptedSong(alarm.sound))
        #expect(fixture.registrations == snoozing)
    }

    @Test func atCapacityTheImmediateSongRetryPreservesTheWeeklyWakeAndCutoff() async throws {
        let alarm = WakeAlarm(snoozeMinutes: 0, sound: .outOfBed)
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        let weekly = try #require(engine.book.bookings.first { $0.delivery.kind == .wake })
        let cutoff = try #require(engine.book.bookings.first { $0.delivery.kind == .deadline })
        let otherDays = engine.book.bookings.filter { $0.occurrence != weekly.occurrence }
        fixture.limit = fixture.registrations.count
        fixture.now = weekly.date.addingTimeInterval(214)
        try await engine.perform(.systemStop())
        let retry = try #require(engine.book.bookings.first { $0.delivery.kind == .retry })
        #expect(retry.date == fixture.now.addingTimeInterval(2))
        #expect(fixture.registrations[retry.id] == .waiting)
        #expect(fixture.registrations[weekly.id] == .waiting)
        #expect(fixture.registrations[cutoff.id] == .waiting)
        #expect(otherDays.allSatisfy { fixture.registrations[$0.id] == .waiting })
        #expect(offsets(engine.book, from: fixture.now).prefix(2) == [2, 367])
    }

    @Test func restartingASongDoesNotMoveASimultaneousShortAlarm() async throws {
        var alarm = song
        alarm.snoozeMinutes = 0
        let short = WakeAlarm(weekdays: [], singleDay: day(12, 16), snoozeMinutes: 0, sound: .bells)
        let engine = fixture.engine()
        try await engine.perform(.saveAlarm(alarm))
        try await engine.perform(.saveAlarm(short))
        fixture.now = at(12, 16, 7)
        try await engine.perform(.systemStop())
        #expect(engine.book.sessions.count == 2)
        for item in [alarm, short] {
            let plans = engine.book.bookings.filter { $0.delivery.alarmID == item.id && $0.date > fixture.now }
            let times = plans.map { $0.date.timeIntervalSince(fixture.now) }.sorted()
            let expected: [TimeInterval] = item.playsFullSong ? [2, 367, 732] : [2, 5, 15]
            #expect(Array(times.prefix(3)) == expected)
            #expect(plans.allSatisfy { $0.delivery.systemFileName == item.sound.systemFileName })
        }
    }
}
