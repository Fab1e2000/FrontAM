import XCTest
import AVFoundation
@testable import FrontAMPlayer

final class VolumeInertiaPhysicsTests: XCTestCase {
    func testStepDecaysVelocityAndAdvancesValue() {
        let result = VolumeInertiaPhysics.step(value: 0.5, velocity: 2.0, dt: 1.0 / 60.0)
        XCTAssertGreaterThan(result.value, 0.5)
        XCTAssertLessThan(result.value, 1.0)
        XCTAssertGreaterThan(result.velocity, 0)
        XCTAssertLessThan(result.velocity, 2.0)
        XCTAssertFalse(result.shouldStop)
    }

    func testStepStopsAtLowerAndUpperBounds() {
        let upper = VolumeInertiaPhysics.step(value: 0.99, velocity: 8.0, dt: 1.0 / 60.0)
        XCTAssertEqual(upper.value, 1.0)
        XCTAssertTrue(upper.shouldStop)

        let lower = VolumeInertiaPhysics.step(value: 0.01, velocity: -8.0, dt: 1.0 / 60.0)
        XCTAssertEqual(lower.value, 0.0)
        XCTAssertTrue(lower.shouldStop)
    }

    func testStepStopsBelowMinimumVelocity() {
        let result = VolumeInertiaPhysics.step(value: 0.5, velocity: 0.01, dt: 1.0 / 60.0)
        XCTAssertTrue(result.shouldStop)
    }

    func testStepClampsLargeFrameDelta() {
        let normal = VolumeInertiaPhysics.step(value: 0.2, velocity: 3.0, dt: VolumeInertiaPhysics.maxStepDuration)
        let huge = VolumeInertiaPhysics.step(value: 0.2, velocity: 3.0, dt: 5.0)
        XCTAssertEqual(normal, huge)
    }

    func testReleaseVelocityEstimatesWindowAndClamps() {
        let samples = [
            VolumeInertiaPhysics.TouchSample(timestamp: 1.000, x: 10),
            VolumeInertiaPhysics.TouchSample(timestamp: 1.020, x: 40),
            VolumeInertiaPhysics.TouchSample(timestamp: 1.040, x: 110)
        ]
        let velocity = VolumeInertiaPhysics.releaseVelocity(
            samples: samples,
            lastMotionTimestamp: 1.040,
            endTimestamp: 1.045,
            trackWidth: 200
        )
        XCTAssertEqual(velocity, 12.0, accuracy: 0.001)
    }

    func testReleaseVelocityReturnsZeroWhenStaleOrTooShort() {
        let samples = [
            VolumeInertiaPhysics.TouchSample(timestamp: 1.000, x: 10),
            VolumeInertiaPhysics.TouchSample(timestamp: 1.035, x: 60)
        ]
        let stale = VolumeInertiaPhysics.releaseVelocity(
            samples: samples,
            lastMotionTimestamp: 1.035,
            endTimestamp: 1.200,
            trackWidth: 200
        )
        XCTAssertEqual(stale, 0)

        let tooShort = VolumeInertiaPhysics.releaseVelocity(
            samples: [
                VolumeInertiaPhysics.TouchSample(timestamp: 1.000, x: 10),
                VolumeInertiaPhysics.TouchSample(timestamp: 1.002, x: 60)
            ],
            lastMotionTimestamp: 1.002,
            endTimestamp: 1.003,
            trackWidth: 200
        )
        XCTAssertEqual(tooShort, 0)
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testReleaseDoesNotRollBackToDelayedSystemVolume() {
        let view = AlignedSystemVolumeView(frame: CGRect(x: 0, y: 0, width: 280, height: 44))
        let old = AVAudioSession.sharedInstance().outputVolume
        let target: Float = old > 0.5 ? 0.2 : 0.8
        _ = view.beginDrag()
        view.applyVolumeValue(target)
        view.endDrag(velocity: 0)
        XCTAssertEqual(view.lastReportedFraction, target)
        view.applySystemVolume(old)
        XCTAssertEqual(view.lastReportedFraction, target)
        XCTAssertEqual(view.beginDrag(), target)
        view.applyVolumeValue(0.45)
        view.endDrag(velocity: 0)
        view.applySystemVolume(target)
        XCTAssertEqual(view.lastReportedFraction, 0.45)
        view.applySystemVolume(0.45)
        view.applySystemVolume(0.35)
        XCTAssertEqual(view.lastReportedFraction, 0.35)
    }

    @MainActor
    func testFlickKeepsItsDirectionThroughTouchUpAndAcceptsANewDrag() async throws {
        let view = AlignedSystemVolumeView(frame: CGRect(x: 0, y: 0, width: 280, height: 44))
        for direction: Float in [1, -1] {
            _ = view.beginDrag()
            view.applyVolumeValue(0.5)
            view.endDrag(velocity: direction * 2)
            var previous: Float = 0.5
            let deadline = ContinuousClock.now + .seconds(2)
            while view.isCoasting && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
                view.applySystemVolume(0.5)
                let current = view.lastReportedFraction
                XCTAssertGreaterThanOrEqual((current - previous) * direction, 0)
                previous = current
            }
            XCTAssertFalse(view.isCoasting)
            XCTAssertGreaterThan((previous - 0.5) * direction, 0.1)
            XCTAssertEqual(view.beginDrag(), previous)
            view.applyVolumeValue(0.4)
            view.endDrag(velocity: -direction)
            XCTAssertTrue(view.isCoasting)
            XCTAssertEqual(view.beginDrag(), 0.4)
            XCTAssertFalse(view.isCoasting)
            view.endDrag(velocity: 0)
        }
    }

    @MainActor
    func testUnconfirmedWriteFallsBackToActualSystemVolume() async throws {
        let view = AlignedSystemVolumeView(frame: CGRect(x: 0, y: 0, width: 280, height: 44))
        let actual = AVAudioSession.sharedInstance().outputVolume
        let target: Float = actual > 0.5 ? 0.2 : 0.8
        _ = view.beginDrag()
        view.applyVolumeValue(target)
        view.endDrag(velocity: 0)
        XCTAssertEqual(view.lastReportedFraction, target)
        let deadline = ContinuousClock.now + .seconds(2)
        while view.lastReportedFraction != actual && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(view.lastReportedFraction, actual)
    }
    #endif
}
