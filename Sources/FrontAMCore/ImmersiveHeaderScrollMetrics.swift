import CoreGraphics

/// Shared upward-scroll blur, fade, and parallax metrics for full-bleed immersive headers
/// across album, playlist, featured recommendation, hot chart, and artist detail pages.
package struct ImmersiveHeaderScrollMetrics: Equatable, Sendable {
    package static let fadeStartDistance: CGFloat = 150
    package static let fadeSpanDistance: CGFloat = 330
    package static let maxBlurRadius: CGFloat = 60
    package static let parallaxFactor: CGFloat = 0.6

    package let fadeProgress: CGFloat
    package let blurRadius: CGFloat
    package let opacity: Double
    package let parallaxOffset: CGFloat

    package init(scrollDistance: CGFloat, reduceMotion: Bool) {
        let upward = max(0, scrollDistance)
        let progress = min(1, max(0, (upward - Self.fadeStartDistance) / Self.fadeSpanDistance))
        self.fadeProgress = progress
        self.blurRadius = reduceMotion ? 0 : Self.maxBlurRadius * progress
        self.opacity = Double(1 - progress)
        self.parallaxOffset = reduceMotion ? 0 : upward * Self.parallaxFactor
    }
}
