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

    @Test("Scroll metrics progressively blur, fade, and parallax on upward scroll")
    func midAndFullScrollMetrics() {
        let mid = ImmersiveHeaderScrollMetrics(scrollDistance: 150, reduceMotion: false)
        #expect(mid.blurRadius > 0)
        #expect(mid.blurRadius < 48)
        #expect(mid.opacity > 0)
        #expect(mid.opacity < 1)
        #expect(mid.parallaxOffset > 0)

        let far = ImmersiveHeaderScrollMetrics(scrollDistance: 350, reduceMotion: false)
        #expect(far.blurRadius == 48)
        #expect(far.opacity == 0)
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
        let mid = ImmersiveHeaderScrollMetrics(scrollDistance: 150, reduceMotion: true)
        #expect(mid.blurRadius == 0)
        #expect(mid.parallaxOffset == 0)
        #expect(mid.opacity > 0 && mid.opacity < 1)

        let negative = ImmersiveHeaderScrollMetrics(scrollDistance: -100, reduceMotion: true)
        #expect(negative.parallaxOffset == 0)
    }
}
