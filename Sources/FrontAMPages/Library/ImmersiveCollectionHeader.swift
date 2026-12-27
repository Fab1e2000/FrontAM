import FrontAMCore
import SwiftUI

struct ImmersiveCollectionHeaderArtwork<Content: View>: View {
    let pageBackground: Color
    var isZoomAlignmentTarget = true
    var horizontalBleed = EdgeInsets()
    @ViewBuilder let content: () -> Content
    @Environment(\.playlistScrollDistance) private var scroll
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .aspectRatio(1.28, contentMode: .fit)
            .fixedSize(horizontal: false, vertical: true)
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
                .padding(.leading, -horizontalBleed.leading)
                .padding(.trailing, -horizontalBleed.trailing)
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
                CollectionHeaderGradient(color: pageBackground)
                    .padding(.bottom, -2)
            }
            .background(pageBackground)
    }
}

struct CollectionHeaderGradient: View {
    let color: Color

    var body: some View {
        // Smoothstep keeps the slope continuous and flat at both ends of the fade.
        let stops = (0...32).map { index in
            let t = Double(index) / 32
            let opacity = t * t * (3 - 2 * t)
            return Gradient.Stop(color: color.opacity(opacity), location: 0.54 + 0.46 * t)
        }
        LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}
