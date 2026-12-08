import FrontAMCore
import SwiftUI

package struct ImmersiveHeaderScrollMetrics: Equatable, Sendable {
    package let blurRadius: CGFloat
    package let opacity: Double
    package let parallaxOffset: CGFloat

    package init(scrollDistance: CGFloat, reduceMotion: Bool) {
        let upward = max(0, scrollDistance)
        let blurProgress = min(1, max(0, (upward - 15) / 285))
        let fade = min(1, max(0, (upward - 55) / 275))
        self.blurRadius = reduceMotion ? 0 : 48 * blurProgress
        self.opacity = Double(1 - fade)
        self.parallaxOffset = reduceMotion ? 0 : upward * 0.42
    }
}

struct ImmersiveCollectionHeaderArtwork<Content: View>: View {
    let pageBackground: Color
    var isZoomAlignmentTarget = true
    @ViewBuilder let content: () -> Content
    @Environment(\.playlistScrollDistance) private var scroll
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear.aspectRatio(1.28, contentMode: .fit)
            .background {
                LibraryArtworkSurface(
                    content: ImmersiveCollectionArtworkLayer(
                        pageBackground: pageBackground,
                        scroll: scroll,
                        reduceMotion: reduceMotion,
                        content: content()
                    ),
                    cornerRadius: 0,
                    isZoomAlignmentTarget: isZoomAlignmentTarget,
                    alignsZoomToFilledSquare: true,
                    hostedBackgroundColor: UIColor(pageBackground)
                )
                .padding(.top, -140)
                .padding(.bottom, -86)
            }
            .accessibilityHidden(true)
    }
}

private struct ImmersiveCollectionArtworkLayer<Content: View>: View {
    let pageBackground: Color
    let scroll: PlaylistScrollDistance?
    let reduceMotion: Bool
    let content: Content

    var body: some View {
        let metrics = ImmersiveHeaderScrollMetrics(
            scrollDistance: scroll?.distance ?? 0,
            reduceMotion: reduceMotion
        )
        Color.clear
            .overlay {
                if metrics.opacity > 0.001 {
                    content
                        .aspectRatio(1, contentMode: .fill)
                        .offset(y: metrics.parallaxOffset)
                        .blur(radius: metrics.blurRadius)
                        .opacity(metrics.opacity)
                }
            }
            .clipped()
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.45),
                        .init(color: pageBackground.opacity(0.18), location: 0.60),
                        .init(color: pageBackground.opacity(0.56), location: 0.74),
                        .init(color: pageBackground.opacity(0.88), location: 0.85),
                        .init(color: pageBackground, location: 0.93),
                        .init(color: pageBackground, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .padding(.bottom, -2)
            }
            .background(pageBackground)
    }
}
