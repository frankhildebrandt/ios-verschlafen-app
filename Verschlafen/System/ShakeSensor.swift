import CoreMotion
import UIKit

enum ShakeAccess {
    case ready, unknown, denied, restricted

    static var current: Self {
        guard #available(iOS 27.2, *) else { return .ready }
        switch CMMotionManager.authorizationStatus {
        case .authorized: return .ready
        case .notDetermined: return .unknown
        case .denied: return .denied
        default: return .restricted
        }
    }

    /// Ask in the editor when the user opts in. A locked alarm must never
    /// present a permission prompt or wait for the user to answer one.
    @MainActor static func requestIfNeeded() async -> Self {
        guard current == .unknown, UIApplication.shared.applicationState == .active else { return current }
        _ = await ShakeSensor.shared.wait(until: Date.now.addingTimeInterval(1))
        return current
    }
}

@MainActor
protocol AccelerometerInput {
    func start(_ receive: @escaping @MainActor (ShakeDetector.Sample?) -> Void) -> Bool
    func stop()
}

@MainActor private final class PhoneAccelerometer: AccelerometerInput {
    private lazy var manager = CMMotionManager()
    private var running = false
    // Core Motion cancels outstanding operations on this queue when stopped.
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "io.hildebrandt.verschlafen.shake"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()

    func start(_ receive: @escaping @MainActor (ShakeDetector.Sample?) -> Void) -> Bool {
        let access = ShakeAccess.current
        guard access == .ready || (access == .unknown && UIApplication.shared.applicationState == .active),
              manager.isAccelerometerAvailable else { return false }
        manager.accelerometerUpdateInterval = 1.0 / 40
        running = true
        manager.startAccelerometerUpdates(to: queue, withHandler: Self.handler(receive))
        return true
    }

    func stop() {
        guard running else { return }
        running = false
        manager.stopAccelerometerUpdates()
    }

    private nonisolated static func handler(
        _ receive: @escaping @MainActor @Sendable (ShakeDetector.Sample?) -> Void
    ) -> CMAccelerometerHandler {
        { data, error in
            let sample: ShakeDetector.Sample?
            if let data, error == nil {
                let a = data.acceleration
                sample = .init(time: data.timestamp, acceleration: SIMD3(a.x, a.y, a.z))
            } else {
                sample = nil
            }
            Task { @MainActor in receive(sample) }
        }
    }
}

/// The Stop intent can overlap a ringing app going into the background. Share
/// one sensor stream, and stop it as soon as the last interested task leaves.
@MainActor final class ShakeSensor {
    static let shared = ShakeSensor(input: PhoneAccelerometer())

    private let input: any AccelerometerInput
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var detector = ShakeDetector()
    private var generation = UUID()

    init(input: any AccelerometerInput) { self.input = input }

    func wait(until end: Date) async -> Bool {
        let duration = end.timeIntervalSinceNow
        guard duration > 0, !Task.isCancelled else { return false }
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        listeners[id] = continuation
        defer {
            listeners[id] = nil
            if listeners.isEmpty {
                generation = UUID()
                input.stop()
                detector = ShakeDetector()
            }
        }
        if listeners.count == 1 {
            let token = generation
            let started = input.start { [weak self] sample in
                guard let self, self.generation == token else { return }
                self.accept(sample)
            }
            guard started else { return false }
        }
        let timeout = Task {
            try await Task.sleep(for: .seconds(duration))
            continuation.finish()
        }
        defer { timeout.cancel() }
        for await _ in stream { return !Task.isCancelled && Date.now < end }
        return false
    }

    private func accept(_ sample: ShakeDetector.Sample?) {
        guard let sample else {
            for listener in listeners.values { listener.finish() }
            return
        }
        // Never replay movements queued while iOS had suspended the process.
        let age = ProcessInfo.processInfo.systemUptime - sample.time
        guard (-0.05...0.3).contains(age) else {
            detector = ShakeDetector()
            return
        }
        if detector.add(sample) {
            for listener in listeners.values {
                listener.yield()
                listener.finish()
            }
        }
    }
}
