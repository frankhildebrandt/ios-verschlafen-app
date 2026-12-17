import Foundation

enum WakeMethod: String, Codable, Hashable, CaseIterable, Sendable {
    case puzzle, steps, either

    var usesSteps: Bool { self != .puzzle }

    var title: String {
        switch self {
        case .puzzle: "Rätsel"
        case .steps: "Schritte"
        case .either: "Rätsel oder Schritte"
        }
    }
}

enum StepGoal: Int, Codable, Hashable, CaseIterable, Sendable {
    case fifty = 50, hundred = 100, oneFifty = 150, twoHundred = 200, threeHundred = 300
}

struct WakeOptions: Codable, Hashable, Sendable {
    var method = WakeMethod.puzzle
    var shakeToSnooze = false
    var goal = StepGoal.hundred

    var instruction: String {
        switch method {
        case .puzzle: "Löse das Rätsel."
        case .steps: "Gehe \(goal.rawValue) Schritte mit deinem iPhone."
        case .either: "Löse das Rätsel oder gehe \(goal.rawValue) Schritte mit deinem iPhone."
        }
    }
}

enum SnoozeSource { case button, shake, lockedShake }

enum StepIssue: Sendable {
    case unavailable, denied, failed

    var message: String {
        switch self {
        case .unavailable: "Auf diesem Gerät ist kein Schrittzähler verfügbar."
        case .denied: "Der Zugriff auf „Bewegung & Fitness“ fehlt."
        case .failed: "Der Schrittzähler liefert gerade keine Daten."
        }
    }
}

/// A pedometer sample is cumulative from this alarm's first ring, never the
/// phone's daily total. Late callbacks cannot solve another alarm or tomorrow.
struct StepReading: Sendable {
    let event: Occurrence
    let count: Int
}

enum WakeProof: Sendable {
    case puzzle(PuzzleRun, fallback: StepIssue? = nil)
    case steps(StepReading)

    func accepted(by alarm: WakeAlarm, for event: Occurrence) -> Bool {
        guard alarm.id == event.alarmID else { return false }
        switch self {
        case .puzzle(let run, let fallback):
            return (alarm.options.method != .steps || fallback != nil)
                && run.solved && run.settings == alarm.puzzle
        case .steps(let reading):
            return alarm.options.method.usesSteps && reading.event == event
                && reading.count >= alarm.options.goal.rawValue
        }
    }
}
