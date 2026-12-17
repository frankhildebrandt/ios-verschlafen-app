import ActivityKit
import AlarmKit
import AppIntents
import Foundation
import SwiftUI

private struct WakeMetadata: AlarmMetadata {}

// AlarmKit's synchronous getters use XPC. Keep them off the main actor.
actor AlarmKitDevice: AlarmDevice {
    var permission: AlarmPermission { map(AlarmManager.shared.authorizationState) }

    private func map(_ state: AlarmManager.AuthorizationState) -> AlarmPermission {
        switch state {
        case .authorized: .allowed
        case .denied: .denied
        default: .undecided
        }
    }

    func askPermission() async throws -> AlarmPermission {
        let result = try await AlarmManager.shared.requestAuthorization()
        return map(result)
    }

    func inventory() throws -> [UUID: DeviceState] {
        try Dictionary(uniqueKeysWithValues: AlarmManager.shared.alarms.map {
            ($0.id, $0.state == .alerting ? .ringing : .waiting)
        })
    }

    func schedule(_ booking: Booking) async throws {
        let delivery = booking.delivery
        let trigger: Alarm.Schedule
        switch delivery.trigger {
        case .fixed(let date):
            trigger = .fixed(date)
        case .weekly(let time, let weekdays):
            let days = Weekday.allCases.filter(weekdays.contains).map(\.localeWeekday)
            trigger = .relative(.init(time: .init(hour: time.hour, minute: time.minute), repeats: .weekly(days)))
        }

        let button = delivery.walking == true
            ? AlarmButton(text: "Wecker öffnen", textColor: .white, systemImageName: "figure.walk")
            : AlarmButton(text: "Rätsel öffnen", textColor: .white, systemImageName: "puzzlepiece.fill")
        let title: LocalizedStringResource = switch delivery.kind {
        case .wake: "\(delivery.name) · Zeit zum Aufstehen"
        case .snooze: "\(delivery.name) · Snooze vorbei"
        case .deadline: "\(delivery.name) · Jetzt aufstehen!"
        case .backup, .retry: "\(delivery.name) · Weckaufgabe noch offen"
        }
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = .init(title: title, secondaryButton: button, secondaryButtonBehavior: .custom)
        } else {
            let stop = AlarmButton(text: "Stopp", textColor: .white, systemImageName: "stop.fill")
            alert = .init(title: title, stopButton: stop, secondaryButton: button, secondaryButtonBehavior: .custom)
        }

        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert), metadata: WakeMetadata(),
            tintColor: Color(red: 0.96, green: 0.47, blue: 0.19)
        )
        // No system countdown: a repeating post-alert duration would permit snoozing
        // past the deadline. The authenticated app books one clipped snooze at a time.
        let config = AlarmManager.AlarmConfiguration.alarm(
            schedule: trigger,
            attributes: attributes,
            stopIntent: SystemStopIntent(alarmID: delivery.alarmID),
            secondaryIntent: OpenPuzzleIntent(),
            sound: .named(delivery.systemFileName)
        )
        do {
            _ = try await AlarmManager.shared.schedule(id: booking.id, configuration: config)
        } catch AlarmManager.AlarmError.maximumLimitReached {
            throw AlarmProblem.full
        }
    }

    func cancel(_ id: UUID) throws { try AlarmManager.shared.cancel(id: id) }
    func stop(_ id: UUID) throws { try AlarmManager.shared.stop(id: id) }
}

private extension Weekday {
    var localeWeekday: Locale.Weekday {
        switch self {
        case .monday: .monday
        case .tuesday: .tuesday
        case .wednesday: .wednesday
        case .thursday: .thursday
        case .friday: .friday
        case .saturday: .saturday
        case .sunday: .sunday
        }
    }
}

/// AlarmKit stops the sound. Scope the pause or immediate follow-up to the
/// affected alarm, even when several clocks are ringing at the same time.
struct SystemStopIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Weckschutz prüfen"
    static var supportedModes: IntentModes { .background }
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Wecker")
    var alarmID: String?

    init() {}

    init(alarmID: UUID) {
        self.alarmID = alarmID.uuidString
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await LockedShake.shared.handleStop(in: .shared, alarmID: alarmID.flatMap(UUID.init(uuidString:)))
        return .result()
    }
}

struct OpenPuzzleIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Weckaufgabe öffnen"
    static var supportedModes: IntentModes { .foreground(.immediate) }
    static var isDiscoverable: Bool { false }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await AlarmEngine.shared.perform(.refresh)
        return .result()
    }
}
