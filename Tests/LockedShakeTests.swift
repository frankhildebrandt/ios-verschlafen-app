#if os(iOS) && !SWIFT_PACKAGE
import Foundation
import Testing
@testable import Verschlafen

@MainActor final class TestAccelerometer: AccelerometerInput {
    var started = 0
    var stopped = 0
    var onStart: (() -> Void)?
    var receive: (@MainActor (ShakeDetector.Sample?) -> Void)?

    func start(_ receive: @escaping @MainActor (ShakeDetector.Sample?) -> Void) -> Bool {
        started += 1
        self.receive = receive
        onStart?()
        return true
    }

    func stop() {
        stopped += 1
        receive = nil
    }

    func shake(age: TimeInterval = 0) {
        let start = ProcessInfo.processInfo.systemUptime - age - 0.24
        for index in 0...3 {
            let time = start + Double(index) * 0.08
            let acceleration = SIMD3(index.isMultiple(of: 2) ? -1.6 : 1.6, 0, -1.0)
            receive?(.init(time: time, acceleration: acceleration))
        }
    }
}

@MainActor
struct LockedShakeTests {
    private let fixture = AlarmFixture()
    private let input = TestAccelerometer()

    private func ready(shake: Bool = true, minutes: Int = 5) -> AlarmEngine {
        let start = Date.now.addingTimeInterval(-10)
        fixture.now = start.addingTimeInterval(10)
        let time = ClockTime(start, in: berlin)
        let day = Day(start, in: berlin)
        var alarm = WakeAlarm(time: time, limit: time.adding(minutes: 10), weekdays: [], singleDay: day,
                              snoozeMinutes: minutes)
        alarm.options.shakeToSnooze = shake
        let event = Occurrence(alarm: alarm, day: day, in: berlin)
        fixture.saved = AlarmBook(alarms: [alarm], sessions: [WakeSession(occurrence: event)],
                                  zoneID: berlin.timeZone.identifier)
        return fixture.engine()
    }

    @Test func stopSnoozesOnceWithoutWaitingForAShake() async throws {
        let engine = ready()
        let locked = LockedShake(sensor: ShakeSensor(input: input))
        let event = try #require(engine.book.sessions.first?.occurrence)
        try await locked.handleStop(in: engine, alarmID: event.alarmID)
        #expect(engine.book.sessions.first?.quietUntil == fixture.now.addingTimeInterval(300))
        #expect(engine.book.bookings.filter { $0.delivery.kind == .snooze }.count == 1)
        #expect(!engine.book.bookings.contains { $0.delivery.kind == .retry })
        #expect(engine.book.bookings.contains { $0.date == event.deadline && $0.delivery.kind == .deadline })
        let first = fixture.saved
        fixture.now.addTimeInterval(1)
        try await locked.handleStop(in: engine, alarmID: event.alarmID)
        #expect(fixture.saved == first && input.started == 0)
    }

    @Test func noSensorForDisabledOptionZeroSnoozeOrAfterCutoff() async throws {
        let locked = LockedShake(sensor: ShakeSensor(input: input))
        try await locked.handleStop(in: ready(shake: false))
        try await locked.handleStop(in: ready(minutes: 0))
        let late = ready()
        fixture.now = try #require(late.book.sessions.first?.occurrence.deadline)
        try await locked.handleStop(in: late)
        #expect(input.started == 0)
        #expect(late.book.bookings.contains { $0.delivery.kind == .retry })
    }

    @Test func sensorFailureWhileObservingCannotSnoozeOrCancelTheAlarm() async throws {
        let engine = ready()
        let locked = LockedShake(sensor: ShakeSensor(input: input))
        try await engine.perform(.backgroundRetry)
        let retry = try #require(engine.book.bookings.first { $0.delivery.kind == .retry })
        input.onStart = { [weak input] in input?.receive?(nil) }
        locked.observe(engine.shakeTarget(), in: engine)
        let end = ContinuousClock.now.advanced(by: .seconds(1))
        while input.stopped == 0 && ContinuousClock.now < end { await Task.yield() }
        #expect(input.started == 1 && input.stopped == 1)
        #expect(engine.book.sessions.first?.quietUntil == nil)
        #expect(fixture.registrations[retry.id] == .waiting)
    }

    @Test func lockingAnAlreadyPlayingAlarmAcceptsOneGesture() async throws {
        let engine = ready()
        let event = try #require(engine.shakeTarget())
        let locked = LockedShake(sensor: ShakeSensor(input: input))
        input.onStart = { [weak input] in input?.shake() }
        locked.observe(event, in: engine)
        locked.observe(event, in: engine)
        let end = ContinuousClock.now.advanced(by: .seconds(1))
        while engine.book.sessions.first?.quietUntil == nil && ContinuousClock.now < end { await Task.yield() }
        #expect(engine.book.sessions.first?.quietUntil == fixture.now.addingTimeInterval(300))
        #expect(input.started == 1 && input.stopped == 1)
        locked.observe(nil, in: engine)
    }

    @Test func stopCancelsAnOngoingListenerAndALateShakeCannotExtendThePause() async throws {
        let engine = ready()
        let event = try #require(engine.shakeTarget())
        let locked = LockedShake(sensor: ShakeSensor(input: input))
        locked.observe(event, in: engine)
        let end = ContinuousClock.now.advanced(by: .seconds(1))
        while input.started == 0 && ContinuousClock.now < end { await Task.yield() }
        #expect(input.started == 1)
        try await locked.handleStop(in: engine, alarmID: event.alarmID)
        let until = fixture.now.addingTimeInterval(300)
        fixture.now.addTimeInterval(2)
        input.shake()
        while input.stopped == 0 && ContinuousClock.now < end { await Task.yield() }
        #expect(input.stopped == 1)
        #expect(engine.book.sessions.first?.quietUntil == until)
        #expect(engine.book.bookings.filter { $0.delivery.kind == .snooze }.map(\.date) == [until])
    }

    @Test func staleDataAndTimeoutCannotTriggerSnooze() async {
        let sensor = ShakeSensor(input: input)
        input.onStart = { [weak input] in input?.shake(age: 5) }
        let detected = await sensor.wait(until: Date.now.addingTimeInterval(0.08))
        #expect(!detected)
        #expect(input.started == 1 && input.stopped == 1)
        let expired = await sensor.wait(until: .distantPast)
        #expect(!expired && input.started == 1)
    }

    @Test func foregroundingCancelsTheLockedListenerAndDropsLateCallbacks() async throws {
        let engine = ready()
        let locked = LockedShake(sensor: ShakeSensor(input: input))
        let event = try #require(engine.shakeTarget())
        let oldHandler = await withCheckedContinuation { continuation in
            input.onStart = { [weak input] in continuation.resume(returning: input?.receive) }
            locked.observe(event, in: engine)
        }
        locked.observe(nil, in: engine)
        let end = ContinuousClock.now.advanced(by: .seconds(1))
        while input.stopped == 0 && ContinuousClock.now < end { await Task.yield() }
        #expect(input.started == 1 && input.stopped == 1)
        let old = try #require(oldHandler)
        let now = ProcessInfo.processInfo.systemUptime
        for index in 0...3 {
            old(.init(time: now - 0.24 + 0.08 * Double(index),
                      acceleration: SIMD3(index % 2 == 0 ? 2 : -2, 0, 0)))
        }
        #expect(engine.book.sessions.first?.quietUntil == nil)
    }
}
#endif
