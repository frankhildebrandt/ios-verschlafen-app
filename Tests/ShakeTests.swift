import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import Weckkern
#else
@testable import Verschlafen
#endif

struct ShakeTests {
    private let gravity = SIMD3<Double>(0, 0, -1)

    /// Model a held phone with gravity and 40 Hz sampling. Vary start phase,
    /// hand orientation and timing so detection doesn't require exact peaks.
    @Test func detectsSeveralQuickSwingsInAnyDirection() {
        let axes = [SIMD3<Double>(1, 0, 0), SIMD3(0, -1, 0), gravity, SIMD3(0.6, 0, 0.8)]
        for axis in axes {
            for hz in [2.5, 3.2, 4.0, 5.0] {
                for phase in [0.0, 0.9, 2.0] {
                    var detector = ShakeDetector()
                    var detected = false
                    for i in 0...38 {
                        let time = Double(i) / 40 + sin(Double(i)) * 0.002
                        let wave = 1.65 * sin(2 * .pi * hz * time + phase)
                        let sample = ShakeDetector.Sample(time: time, acceleration: gravity + axis * wave)
                        if detector.add(sample) { detected = true; break }
                    }
                    #expect(detected, "Axis \(axis), \(hz) Hz, phase \(phase)")
                }
            }
        }
    }

    @Test func noSnoozeForRotationWalkingVibrationOrOneBump() {
        var rotation = ShakeDetector()
        var walking = ShakeDetector()
        var vibration = ShakeDetector()
        var bump = ShakeDetector()
        for i in 0...240 {
            let time = Double(i) / 40
            let angle = Double.pi * 3 * time
            let tilt = SIMD3(sin(angle), 0, cos(angle))
            #expect(rotation.add(.init(time: time, acceleration: tilt)) == false)
            let stride = SIMD3(0.23 * cos(angle), 0.18 * sin(angle), 0.82 * cos(4 * .pi * time))
            #expect(walking.add(.init(time: time, acceleration: gravity + stride)) == false)
            let buzz = SIMD3(0.2 * sin(90 * time), 0, 0)
            #expect(vibration.add(.init(time: time, acceleration: gravity + buzz)) == false)
            let jolt = SIMD3((i == 6 || i == 150) ? 4.5 : 0.0, 0, 0)
            #expect(bump.add(.init(time: time, acceleration: gravity + jolt)) == false)
        }
    }

    @Test func gapsReversalsOfTimeAndInvalidDataDiscardProgress() {
        for interruption in [0.0, 5.0, .nan] as [Double] {
            var detector = ShakeDetector()
            for (index, time) in [0.0, 0.1, 0.2, interruption, 5.1, 5.2].enumerated() {
                let force = gravity + SIMD3(index.isMultiple(of: 2) ? -1.6 : 1.6, 0, 0)
                #expect(detector.add(.init(time: time, acceleration: force)) == false)
            }
        }
    }

    @Test func twoLargeChangesAloneAreInsufficient() {
        var detector = ShakeDetector()
        for i in 0...2 {
            let force = gravity + SIMD3(0, i == 1 ? -2.0 : 2.0, 0)
            #expect(detector.add(.init(time: Double(i) * 0.1, acceleration: force)) == false)
        }
        #expect(detector.add(.init(time: 0.3, acceleration: gravity + SIMD3(0, -2.0, 0))) == true)
    }
}
