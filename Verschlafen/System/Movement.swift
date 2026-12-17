import CoreMotion
import Observation
import SwiftUI

enum StepAccess {
    case ready, unknown, denied, unavailable

    static var current: Self {
        guard CMPedometer.isStepCountingAvailable() else { return .unavailable }
        switch CMPedometer.authorizationStatus() {
        case .authorized: return .ready
        case .notDetermined: return .unknown
        default: return .denied
        }
    }

    var issue: StepIssue? {
        switch self {
        case .unavailable: .unavailable
        case .denied: .denied
        default: nil
        }
    }

    /// Core Motion prompts on its first query. Request only after opting in.
    @MainActor static func requestIfNeeded() async -> Self {
        guard current == .unknown else { return current }
        _ = await steps(since: Date.now.addingTimeInterval(-1))
        return current
    }

    private static func steps(since date: Date) async -> Int? {
        let reader = CMPedometer()
        let total: Int? = await withCheckedContinuation { continuation in
            reader.queryPedometerData(from: date, to: .now) { data, error in
                continuation.resume(returning: error == nil ? data?.numberOfSteps.intValue : nil)
            }
        }
        return withExtendedLifetime(reader) { total }
    }

    /// An already authorized walker may reach the goal before opening the app.
    /// Check after scheduling the next alarm. Never prompt on the lock screen.
    @MainActor static func finishWalksIfReady(in engine: AlarmEngine) async {
        for session in engine.book.sessions {
            let event = session.occurrence
            guard let alarm = engine.book.alarm(event.alarmID), alarm.options.method.usesSteps,
                  current == .ready, let count = await steps(since: event.start),
                  count >= alarm.options.goal.rawValue else { continue }
            let reading = StepReading(event: event, count: count)
            try? await engine.perform(.finish(event, .steps(reading)))
        }
        if !engine.book.sessions.contains(where: { !$0.snoozing(at: .now) }) {
            AlarmAudio.shared.ring(nil)
        }
    }
}

/// A new query and the live stream can return overlapping cumulative totals.
/// Keep the highest reading for this start date. No samples are saved to disk.
@MainActor @Observable
final class StepTracker {
    private(set) var count = 0
    private(set) var issue: StepIssue?
    @ObservationIgnored private lazy var pedometer = CMPedometer()
    @ObservationIgnored private var watching = false
    @ObservationIgnored private var start: Date?
    @ObservationIgnored private var token = UUID()

    func watch(since date: Date, changed: @escaping @MainActor (Int) -> Void = { _ in }) {
        stop()
        if start != date { count = 0 }
        start = date
        issue = StepAccess.current.issue
        guard issue == nil else { return }
        let session = token
        let live = Self.handler { [weak self] total in
            guard let self, self.token == session else { return }
            if let total {
                self.accept(total, changed: changed)
            } else {
                self.issue = StepAccess.current.issue ?? .failed
            }
        }
        watching = true
        pedometer.startUpdates(from: date, withHandler: live)
        // Recover steps taken while iOS had suspended the app, including after relaunch.
        let now = Date()
        if now.timeIntervalSince(date) > 1 {
            pedometer.queryPedometerData(from: date, to: now, withHandler: Self.handler { [weak self] total in
                guard let self, self.token == session, let total else { return }
                self.accept(total, changed: changed)
            })
        }
    }

    func stop() {
        token = UUID()
        guard watching else { return }
        watching = false
        pedometer.stopUpdates()
    }

    private func accept(_ total: Int, changed: @MainActor (Int) -> Void) {
        guard total > count else { return }
        count = total
        changed(count)
    }

    // Core Motion calls its handler on a private queue. Only a value type crosses actors.
    private nonisolated static func handler(
        _ receive: @escaping @MainActor @Sendable (Int?) -> Void
    ) -> CMPedometerHandler {
        { data, error in
            let count = error == nil ? data?.numberOfSteps.intValue : nil
            Task { @MainActor in receive(count) }
        }
    }
}

/// UIKit reports deliberate shakes in the visible wake-up screen. The practice
/// screen also uses this fallback on devices without raw accelerometer data.
struct ShakeReceiver: UIViewRepresentable {
    let action: () -> Void

    final class Receiver: UIView {
        var action: (() -> Void)?

        override var canBecomeFirstResponder: Bool { true }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { becomeFirstResponder() }
        }

        override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
            if motion == .motionShake { action?() }
            else { super.motionEnded(motion, with: event) }
        }
    }

    func makeUIView(context: Context) -> Receiver {
        let view = Receiver()
        view.isAccessibilityElement = false
        view.action = action
        return view
    }

    func updateUIView(_ uiView: Receiver, context: Context) {
        uiView.action = action
        if uiView.window != nil && !uiView.isFirstResponder { uiView.becomeFirstResponder() }
    }

    static func dismantleUIView(_ uiView: Receiver, coordinator: ()) {
        uiView.action = nil
        uiView.resignFirstResponder()
    }
}
