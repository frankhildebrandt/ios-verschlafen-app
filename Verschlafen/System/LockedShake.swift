import Foundation

/// AlarmKit does not launch a suspended app just because an alarm is alerting.
/// Only observe during real execution time, never use a silent audio loop.
@MainActor final class LockedShake {
    static let shared = LockedShake(sensor: .shared)

    private let sensor: ShakeSensor
    private var observed: Occurrence?
    private var observation: Task<Void, Never>?

    init(sensor: ShakeSensor) { self.sensor = sensor }

    /// The alarm is already being presented by iOS, or the user locked the
    /// device while the app was playing the wake-up tone.
    func observe(_ event: Occurrence?, in engine: AlarmEngine) {
        guard event != observed else { return }
        observation?.cancel()
        observed = event
        guard let event else {
            observation = nil
            return
        }
        observation = Task {
            await listen(for: event, in: engine, until: event.deadline)
            if !Task.isCancelled {
                observed = nil
                observation = nil
            }
        }
    }

    /// Stop is sufficient for snoozing. A concurrent gesture cannot add a
    /// second pause, and no movement access is required for the system button.
    func handleStop(in engine: AlarmEngine, alarmID: UUID? = nil) async throws {
        try await engine.perform(.systemStop(alarmID: alarmID))
        if alarmID == nil || observed?.alarmID == alarmID {
            observe(nil, in: engine)
        }
        if !engine.book.sessions.contains(where: { !$0.snoozing(at: .now) }) {
            AlarmAudio.shared.ring(nil)
        }
        await StepAccess.finishWalksIfReady(in: engine)
    }

    private func listen(for event: Occurrence, in engine: AlarmEngine, until end: Date) async {
        guard await sensor.wait(until: end), !Task.isCancelled else { return }
        do {
            try await engine.perform(.snooze(event, source: .lockedShake))
            if !engine.book.sessions.contains(where: { !$0.snoozing(at: .now) }) {
                AlarmAudio.shared.ring(nil)
            }
        } catch {
            // A cutoff, a competing action or failed registration must leave
            // the previously armed alarm and the app's tone intact.
        }
    }
}
