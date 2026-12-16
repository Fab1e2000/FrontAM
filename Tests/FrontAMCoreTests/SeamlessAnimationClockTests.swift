import Foundation
import FrontAMCore
import Testing

@Suite("Seamless animation clocks")
@MainActor
struct SeamlessAnimationClockTests {
    @Test("ForegroundAnimationClock freezes while paused and continues seamlessly on resume")
    func foregroundClockPreservesPhaseAcrossBackgroundPause() {
        let clock = ForegroundAnimationClock()
        clock.pause(at: 100)
        clock.resume(at: 100)
        #expect(abs(clock.elapsed(at: 112.5) - 12.5) < 0.001)

        clock.pause(at: 112.5)
        // 40 seconds pass in background — phase must stay frozen at 12.5s
        #expect(abs(clock.elapsed(at: 152.5) - 12.5) < 0.001)

        clock.resume(at: 152.5)
        #expect(abs(clock.elapsed(at: 152.5) - 12.5) < 0.001)
        #expect(abs(clock.elapsed(at: 155.0) - 15.0) < 0.001)
    }

    @Test("PausableAnimationClock preserves accumulated time across offscreen and background pauses")
    func pausableClockAccumulatesOnlyActiveTime() {
        let t0 = Date(timeIntervalSinceReferenceDate: 1_000)
        let clock = PausableAnimationClock(isActive: true, now: t0)
        #expect(abs(clock.elapsed(at: t0.addingTimeInterval(5)) - 5) < 0.001)

        clock.setActive(false, at: t0.addingTimeInterval(5))
        #expect(abs(clock.elapsed(at: t0.addingTimeInterval(65)) - 5) < 0.001)

        clock.setActive(true, at: t0.addingTimeInterval(65))
        #expect(abs(clock.elapsed(at: t0.addingTimeInterval(65)) - 5) < 0.001)
        #expect(abs(clock.elapsed(at: t0.addingTimeInterval(68.5)) - 8.5) < 0.001)
    }
}
