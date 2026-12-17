#if os(iOS) && !SWIFT_PACKAGE
import AlarmKit
import AppIntents
import AVFoundation
import Foundation
import Testing
import UIKit
@testable import Verschlafen

@Suite(.serialized) struct AppIntegrationTests {
    @Test func alarmConfigurationIsBundled() throws {
        let bundle = Bundle.main
        #expect(bundle.bundleIdentifier == "io.hildebrandt.verschlafen")
        let reason = try #require(bundle.object(forInfoDictionaryKey: "NSAlarmKitUsageDescription") as? String)
        #expect(!reason.isEmpty)
        let consent = try #require(bundle.object(forInfoDictionaryKey: "NSMotionUsageDescription") as? String)
        #expect(consent.contains("Schritte"))
        #expect(consent.contains("Schütteln"))
        #expect(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") != nil)
        #expect(UIImage(named: "Schlummereule") != nil)
        #expect(UIImage(named: "Alpennacht") != nil)
        let modes = try #require(bundle.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])
        #expect(modes.contains("audio"))
        #expect(modes.contains("fetch"))
        #expect(SystemStopIntent.supportedModes == .background)
        #expect(OpenPuzzleIntent.supportedModes == .foreground(.immediate))
        #expect(!OpenPuzzleIntent.isDiscoverable && !SystemStopIntent.isDiscoverable)
    }

    @Test func parallaxRespectsReducedMotionAndScrollDirection() {
        let up = DawnMotion(scroll: 120, reduceMotion: false)
        #expect(up.skyOffset < 0 && up.owlOffset < up.skyOffset && up.owlOffset > -120)
        let pull = DawnMotion(scroll: -80, reduceMotion: false)
        #expect(pull.skyScale > 1 && pull.skyOffset == 0 && pull.owlOffset > 0)
        for offset in [-100.0, 0, 80, 600] {
            let reduced = DawnMotion(scroll: offset, reduceMotion: true)
            #expect(reduced.owlOffset == 0 && reduced.skyOffset == 0 && reduced.skyScale == 1)
            #expect((0...1).contains(reduced.skyOpacity) && (0...1).contains(reduced.owlOpacity))
        }
    }

    #if targetEnvironment(simulator)
    @MainActor
    @Test(.enabled("Nur im Simulator mit erteilter Weckerfreigabe") {
        await AlarmKitDevice().permission == .allowed
    })
    func alarmKitAcceptsAllFullLengthSongs() async throws {
        let device = AlarmKitDevice()
        let future = Date.now.addingTimeInterval(24 * 3600)
        for sound in AlarmSound.allCases where sound.isSong {
            let alarm = WakeAlarm(time: ClockTime(future), weekdays: [], singleDay: Day(future), sound: sound)
            let event = Occurrence(alarm: alarm, day: Day(future))
            let booking = Booking(alarm, event, .wake, .fixed(event.start))
            #expect(booking.delivery.systemFileName == sound.systemFileName)
            defer { try? AlarmManager.shared.cancel(id: booking.id) }
            try await device.schedule(booking)
            let registered = try await device.inventory()
            #expect(registered[booking.id] == .waiting)
        }
    }

    /// Use the real daemon but advance the clock one hour. All registrations
    /// stay safely in the future even if a test is paused in the debugger.
    @MainActor
    @Test(.enabled("Nur im Simulator mit erteilter Weckerfreigabe") {
        await AlarmKitDevice().permission == .allowed
    }, arguments: [false, true])
    func appleStopRegistersSnoozeOrImmediateRetryWithAlarmKit(afterCutoff: Bool) async throws {
        let calendar = Calendar.localGregorian
        let now = Date.now.addingTimeInterval(3600)
        let start = now.addingTimeInterval(afterCutoff ? -720 : -15)
        let time = ClockTime(start)
        var alarm = WakeAlarm(time: time, limit: time.adding(minutes: 10), weekdays: [], singleDay: Day(start),
                              sound: .apricotSky)
        alarm.options.shakeToSnooze = true
        let event = Occurrence(alarm: alarm, day: Day(start), in: calendar)
        let repository = TestStopBook()
        repository.value.alarms = [alarm]
        repository.value.sessions = [WakeSession(occurrence: event)]
        let engine = AlarmEngine(device: AlarmKitDevice(), repository: repository, clock: { now })
        let manager = AlarmManager.shared
        defer {
            for booking in engine.book.bookings { try? manager.cancel(id: booking.id) }
        }
        let intent = SystemStopIntent(alarmID: alarm.id)
        let target = try #require(intent.alarmID.flatMap(UUID.init(uuidString:)))
        #expect(target == alarm.id)
        let input = TestAccelerometer()
        try await LockedShake(sensor: ShakeSensor(input: input)).handleStop(in: engine, alarmID: target)
        let first = try #require(engine.book.bookings.min { $0.date < $1.date })
        #expect(first.delivery.systemFileName == alarm.sound.systemFileName)
        #expect(first.delivery.kind == (afterCutoff ? .retry : .snooze))
        #expect(input.started == 0)
        let registered = try manager.alarms
        let delivered = try #require(registered.first { $0.id == first.id })
        guard case .fixed(let scheduled) = delivered.schedule else {
            Issue.record("Kein fester Folgetermin in AlarmKit")
            return
        }
        #expect(abs(scheduled.timeIntervalSince(now) - (afterCutoff ? 2 : 300)) < 0.1)
        if afterCutoff {
            #expect(engine.book.sessions.first?.quietUntil == nil)
        } else {
            let cutoff = try #require(engine.book.bookings.first { $0.delivery.kind == .deadline })
            #expect(registered.contains { $0.id == cutoff.id })
            #expect(!engine.book.bookings.contains { $0.delivery.kind == .retry })
            #expect(engine.book.sessions.first?.quietUntil == first.date)
        }
    }
    #endif

    @Test(arguments: AlarmSound.allCases)
    func shortSoundIsPlayableAndAudible(_ sound: AlarmSound) throws {
        let path = try #require(Bundle.main.url(forResource: sound.shortFileName, withExtension: nil))
        let file = try AVAudioFile(forReading: path)
        let duration = Double(file.length) / file.processingFormat.sampleRate
        #expect(duration > 3 && duration < 30)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                   frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = try #require(buffer.floatChannelData?[0])
        let firstChannel = UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))
        let peak = firstChannel.reduce(Float(0)) { max($0, abs($1)) }
        #expect(peak > 0.5 && peak < 1)
        let onset = firstChannel.prefix(Int(file.processingFormat.sampleRate * 0.5))
        #expect(onset.contains { abs($0) > 0.03 })
    }

    @MainActor
    @Test(arguments: AlarmSound.allCases.filter(\.isSong))
    func fullSongIsPlayableInBothFormatsAndHasAShortAlternative(_ sound: AlarmSound) throws {
        let full = try AlarmAudio.load(sound.playbackFileName)
        let locked = try AlarmAudio.load(sound.systemFileName)
        let clip = try AlarmAudio.load(sound.shortFileName)
        #expect((4..<30).contains(clip.duration))
        #expect(full.url != clip.url && locked.url != clip.url && locked.url != full.url)
        let format = try AVAudioFile(forReading: #require(locked.url)).fileFormat
        #expect(format.sampleRate == 44100 && format.channelCount == 1)
        #expect(format.commonFormat == .pcmFormatInt16)
        for player in [full, locked] {
            #expect(abs(player.duration - AlarmSound.songDuration) < 0.1)
            try checkSongAudio(at: #require(player.url))
        }
    }

    private func checkSongAudio(at url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let frames = AVAudioFrameCount(file.processingFormat.sampleRate * 3)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
        for position in [0.0, 0.05, 0.5, 0.9, 0.98] {
            file.framePosition = AVAudioFramePosition(Double(file.length) * position)
            try file.read(into: buffer, frameCount: frames)
            let channel = try #require(buffer.floatChannelData?[0])
            let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
            #expect(samples.contains { abs($0) > 0.02 })
        }
    }
}

#if targetEnvironment(simulator)
@MainActor private final class TestStopBook: AlarmRepository {
    var value = AlarmBook()
    func load() throws -> AlarmBook { value }
    func save(_ book: AlarmBook) throws { value = book }
}
#endif
#endif
