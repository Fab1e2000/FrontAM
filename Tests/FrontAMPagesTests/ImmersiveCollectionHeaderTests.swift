import FrontAMCore
@testable import FrontAMPages
import SwiftUI
import Testing

@Suite("Immersive collection header")
struct ImmersiveCollectionHeaderTests {
    @Test("Environment key defaults to false")
    func environmentDefaultIsFalse() {
        let environment = EnvironmentValues()
        #expect(environment.immersiveCollectionDetailEnabled == false)
    }

    @Test("Scroll metrics at rest have no blur, full opacity, and neutral parallax")
    func restMetrics() {
        let metrics = ImmersiveHeaderScrollMetrics(scrollDistance: 0, reduceMotion: false)
        #expect(metrics.blurRadius == 0)
        #expect(metrics.opacity == 1)
        #expect(metrics.parallaxOffset == 0)
    }

    @Test("Scroll metrics hold crisp before threshold, then blur, fade, and parallax identically across immersive headers")
    func midAndFullScrollMetrics() {
        let beforeFade = ImmersiveHeaderScrollMetrics(scrollDistance: 120, reduceMotion: false)
        #expect(beforeFade.blurRadius == 0)
        #expect(beforeFade.opacity == 1)
        #expect(abs(beforeFade.parallaxOffset - 72) < 0.001)

        let mid = ImmersiveHeaderScrollMetrics(scrollDistance: 315, reduceMotion: false)
        #expect(abs(mid.blurRadius - 30) < 0.001)
        #expect(abs(mid.opacity - 0.5) < 0.001)
        #expect(abs(mid.parallaxOffset - 189) < 0.001)

        let far = ImmersiveHeaderScrollMetrics(scrollDistance: 480, reduceMotion: false)
        #expect(far.blurRadius == 60)
        #expect(far.opacity == 0)
        #expect(abs(far.parallaxOffset - 288) < 0.001)
    }

    @Test("Negative scroll distance clamps to rest without overscroll artifacts")
    func negativeDistanceClampsToRest() {
        let negative = ImmersiveHeaderScrollMetrics(scrollDistance: -84, reduceMotion: false)
        #expect(negative.blurRadius == 0)
        #expect(negative.opacity == 1)
        #expect(negative.parallaxOffset == 0)
    }

    @Test("Reduce motion disables blur and parallax while keeping opacity fade")
    func reduceMotionMetrics() {
        let mid = ImmersiveHeaderScrollMetrics(scrollDistance: 315, reduceMotion: true)
        #expect(mid.blurRadius == 0)
        #expect(mid.parallaxOffset == 0)
        #expect(abs(mid.opacity - 0.5) < 0.001)

        let negative = ImmersiveHeaderScrollMetrics(scrollDistance: -100, reduceMotion: true)
        #expect(negative.parallaxOffset == 0)
    }
}
