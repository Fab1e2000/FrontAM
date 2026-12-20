// Direct source port from MeloX (GPL-3.0), b8bc60f.
import SwiftUI

enum NowPlayingPortraitCoordinateSpace {
    static let name = "nowPlayingPortraitPageContent"
}

struct NowPlayingPortraitArtwork: View {
    @Environment(PlayerState.self) private var player

    let song: PlayerTrack
    let isArtworkPage: Bool
    var decodeSize: CGSize? = nil
    var clipsToQueueEdges = false
    var cornerRadius: CGFloat = 12
    var fillsFrame = false
    var showsShadow: Bool? = nil
    var bottomFadeStrength: Double = 0
    var appliesBottomFadeMask = false
    var horizontalFade: NowPlayingLandscapeArtworkLayout.HorizontalFade = .none
    private var artworkTrack: PlayerTrack { player.presentedArtworkTrack ?? song }

    private var image: ArtworkImage {
        ArtworkImage(
            url: artworkTrack.coverURL,
            contentID: artworkTrack.id,
            artworkLoadID: artworkTrack.artworkLoadID,
            cornerRadius: cornerRadius,
            decodeSize: decodeSize,
            fillsFrame: fillsFrame
        )
    }

    var body: some View {
        Group {
            if clipsToQueueEdges {
                NowPlayingQueueArtworkSurface(artwork: image, mix: player.visualHandoff)
            } else {
                image.modifier(HandoffCover(handoff: player.visualHandoff, currentURL: artworkTrack.coverURL,
                                            decodeSize: decodeSize, cornerRadius: cornerRadius, fillsFrame: fillsFrame))
            }
        }
        .modifier(ImmersiveBottomFadeMask(strength: bottomFadeStrength, enabled: appliesBottomFadeMask))
        .modifier(ImmersiveHorizontalFadeMask(leadingFraction: horizontalFade.leadingFraction,
                                              trailingFraction: horizontalFade.trailingFraction))
        .geometryGroup()
        .shadow(
            color: .black.opacity(shadowOpacity),
            radius: shadowRadius,
            y: shadowOffset
        )
        .accessibilityElement()
        .accessibilityLabel("\(artworkTrack.title)的封面")
    }

    private var shadowEnabled: Bool { showsShadow ?? isArtworkPage }

    private var shadowOpacity: Double {
        guard shadowEnabled else { return 0 }
        return player.isPlaying ? 0.34 : 0.18
    }

    private var shadowRadius: CGFloat {
        guard shadowEnabled else { return 0 }
        return player.isPlaying ? 26 : 14
    }

    private var shadowOffset: CGFloat {
        guard shadowEnabled else { return 0 }
        return player.isPlaying ? 15 : 8
    }

}

nonisolated private struct ImmersiveHorizontalFadeMask: ViewModifier, Animatable {
    var leadingFraction: Double
    var trailingFraction: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(leadingFraction, trailingFraction) }
        set {
            leadingFraction = newValue.first
            trailingFraction = newValue.second
        }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let leading = Float(min(max(leadingFraction, 0), 0.45))
        let trailing = Float(min(max(trailingFraction, 0), 0.45))
        content.visualEffect { effect, proxy in
            effect.colorEffect(
                PlayerResources.shaders.immersiveHorizontalFade(
                    .float(Float(proxy.size.width)),
                    .float(leading),
                    .float(trailing)
                ),
                isEnabled: (leading > 0.0005 || trailing > 0.0005) && proxy.size.width > 0.5
            )
        }
    }
}

nonisolated private struct ImmersiveBottomFadeMask: ViewModifier, Animatable {
    var strength: Double
    let enabled: Bool

    var animatableData: Double {
        get { strength }
        set { strength = newValue }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            let clamped = Float(min(max(strength, 0), 1))
            content.visualEffect { effect, proxy in
                effect.colorEffect(
                    PlayerResources.shaders.immersiveBottomFade(
                        .float(Float(proxy.size.height)),
                        .float(clamped)
                    ),
                    isEnabled: clamped > 0.0005 && proxy.size.height > 0.5
                )
            }
        } else {
            content
        }
    }
}
