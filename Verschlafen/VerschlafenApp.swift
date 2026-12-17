import AlarmKit
import AVFAudio
import BackgroundTasks
import SwiftUI

@main
struct VerschlafenApp: App {
    @State private var engine = AlarmEngine.shared

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environment(engine)
                .environment(\.locale, German.locale)
                .environment(\.calendar, Calendar.localGregorian)
                .fontDesign(.rounded)
                .preferredColorScheme(.dark)
        }
        .backgroundTask(.appRefresh(PlanningRefresh.identifier)) {
            await PlanningRefresh.refill()
        }
    }
}

enum AppTab { case alarms, holidays, protection }

private struct AppRoot: View {
    @Environment(AlarmEngine.self) private var engine
    @Environment(\.scenePhase) private var phase
    @State private var tab = AppTab.alarms
    @State private var alerting: Set<UUID> = []

    private func watchLockedShake() {
        let target: Occurrence?
        if UIApplication.shared.applicationState == .active {
            target = nil
        } else if AlarmAudio.shared.isRinging {
            target = engine.shakeTarget()
        } else {
            target = engine.shakeTarget(alerting: alerting)
        }
        LockedShake.shared.observe(target, in: engine)
    }

    private var nextAlert: Date? {
        guard phase == .active, engine.permission == .allowed else { return nil }
        return engine.book.bookings.map(\.date).min()
    }

    var body: some View {
        Group {
            if engine.book.sessions.isEmpty {
                TabView(selection: $tab) {
                    Tab("Wecker", systemImage: "alarm.fill", value: .alarms) { AlarmList() }
                    Tab("Urlaub", systemImage: "beach.umbrella.fill", value: .holidays) { Holidays() }
                    Tab("Schutz", systemImage: "shield.lefthalf.filled", value: .protection) {
                        Protection(selected: $tab)
                    }
                }
                .tint(Ink.peach)
            } else {
                ActiveSessions()
            }
        }
        .task(id: phase) {
            watchLockedShake()
            switch phase {
            case .active: await engine.refresh()
            case .background:
                AlarmAudio.shared.enterBackground()
                if engine.book.needsBackgroundRetry(at: .now, playingSong: AlarmAudio.shared.playingSong) {
                    try? await engine.perform(.backgroundRetry)
                }
                PlanningRefresh.requestIfNeeded()
            default: break
            }
        }
        .task {
            for await alarms in AlarmManager.shared.alarmUpdates {
                guard !Task.isCancelled else { break }
                alerting = Set(alarms.compactMap { $0.state == .alerting ? $0.id : nil })
                watchLockedShake()
                if UIApplication.shared.applicationState == .active, !alerting.isEmpty {
                    await engine.refresh()
                }
            }
        }
        .task(id: nextAlert) {
            // Foreground fallback for a delayed or already dismissed AlarmKit alert.
            guard let nextAlert else { return }
            try? await Task.sleep(for: .seconds(max(0.5, nextAlert.timeIntervalSinceNow + 0.6)))
            if !Task.isCancelled && UIApplication.shared.applicationState == .active { await engine.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            if phase == .active { Task { await engine.refresh() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            // An incoming call can interrupt the app's player after locking.
            // Don't leave the task silent until the end of the six-minute slot.
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue,
                  phase == .background, let sound = AlarmAudio.shared.currentAlarm, sound.isSong else { return }
            Task { try? await engine.perform(.interruptedSong(sound)) }
        }
        .onChange(of: engine.book.sessions) { _, sessions in
            if sessions.isEmpty {
                AlarmAudio.shared.ring(nil)
                tab = .alarms
            }
            watchLockedShake()
        }
    }
}

private struct ActiveSessions: View {
    @Environment(AlarmEngine.self) private var engine
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let sessions = engine.book.sessions
            let active = sessions.first { !$0.snoozing(at: now) } ?? sessions.first
            if let active, let alarm = engine.book.alarm(active.occurrence.alarmID) {
                let snoozing = active.snoozing(at: now)
                WakeView(session: active, alarm: alarm, now: now)
                    .id(active.occurrence)
                    .onChange(of: now, initial: true) { _, _ in
                        // Resume if the audio session was interrupted. Only take over
                        // a system alert in the foreground, never during a background intent.
                        if !snoozing && phase == .active { AlarmAudio.shared.ring(alarm.sound) }
                    }
                    .onChange(of: snoozing, initial: true) { _, value in
                        if value { AlarmAudio.shared.ring(nil) }
                    }
            }
        }
    }
}

private enum PlanningRefresh {
    static let identifier = "io.hildebrandt.verschlafen.planung"

    @MainActor static func requestIfNeeded() {
        let engine = AlarmEngine.shared
        guard engine.permission != .denied, engine.book.alarms.contains(where: \.enabled) else { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date.now.addingTimeInterval(6 * 3600)
        // Optional housekeeping only. Alarm delivery never requires background execution.
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor static func refill() async {
        let engine = AlarmEngine.shared
        defer { requestIfNeeded() }
        try? await engine.perform(.maintenance)
    }
}
