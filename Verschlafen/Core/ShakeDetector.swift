import Foundation

/// Raw acceleration includes gravity. A change greater than 2 g cannot be
/// explained by simply rotating a stationary phone, even by 180 degrees.
struct ShakeDetector {
    struct Sample: Sendable {
        let time: TimeInterval  // Core Motion's monotonic clock
        let acceleration: SIMD3<Double>
    }

    private var recent: [Sample] = []
    private var lastSwing: SIMD3<Double>?
    private var lastTime: TimeInterval?
    private var swings = 0

    mutating func add(_ sample: Sample) -> Bool {
        let now = sample.time
        let vector = sample.acceleration
        guard now.isFinite, vector.x.isFinite, vector.y.isFinite, vector.z.isFinite else {
            self = Self()
            return false
        }
        if let latest = recent.last, now <= latest.time || now - latest.time > 0.15 {
            self = Self()
        }
        if let lastTime, now - lastTime > 0.34 {
            lastSwing = nil
            swings = 0
        }

        // Compare with a recent extremum, not just the preceding 25 ms sample.
        // Never reuse a sample from before the last accepted direction change.
        recent.removeAll { now - $0.time > 0.23 }
        defer { recent.append(sample) }
        if let lastTime, now - lastTime < 0.075 { return false }

        for previous in recent where now - previous.time >= 0.04 {
            let swing = vector - previous.acceleration
            let energy = (swing * swing).sum()
            guard energy >= 2.2 * 2.2 else { continue }
            if let lastSwing {
                // At least 120 degrees apart on any axis, independent of grip.
                let dot = (swing * lastSwing).sum()
                guard dot < 0, 4 * dot * dot >= energy * (lastSwing * lastSwing).sum() else { continue }
            }
            swings += 1
            lastSwing = swing
            lastTime = now
            recent.removeAll(keepingCapacity: true)
            if swings == 3 {
                self = Self()
                return true
            }
            break
        }
        return false
    }
}
