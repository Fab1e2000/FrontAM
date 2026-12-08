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
        .modifier(ImmersiveHorizontalFadeMask(fade: horizontalFade))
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

private struct ImmersiveHorizontalFadeMask: ViewModifier {
    let fade: NowPlayingLandscapeArtworkLayout.HorizontalFade

    @ViewBuilder
    func body(content: Content) -> some View {
        if fade.isActive {
            content.mask {
                LinearGradient(
                    stops: Self.stops(for: fade),
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        } else {
            content
        }
    }

    private static func stops(for fade: NowPlayingLandscapeArtworkLayout.HorizontalFade) -> [Gradient.Stop] {
        let leading = min(max(fade.leadingFraction, 0), 0.45)
        let trailing = min(max(fade.trailingFraction, 0), 0.45)
        var result: [Gradient.Stop] = []
        if leading > 0 {
            result.append(contentsOf: [
                .init(color: .black.opacity(0), location: 0),
                .init(color: .black.opacity(0.10), location: leading * 0.15625),
                .init(color: .black.opacity(0.42), location: leading * 0.375),
                .init(color: .black.opacity(0.84), location: leading * 0.6875),
                .init(color: .black, location: leading)
            ])
        } else {
            result.append(.init(color: .black, location: 0))
        }
        if trailing > 0 {
            let start = 1 - trailing
            result.append(contentsOf: [
                .init(color: .black, location: start),
                .init(color: .black.opacity(0.84), location: start + trailing * 0.3125),
                .init(color: .black.opacity(0.42), location: start + trailing * 0.625),
                .init(color: .black.opacity(0.10), location: start + trailing * 0.84375),
                .init(color: .black.opacity(0), location: 1)
            ])
        } else {
            result.append(.init(color: .black, location: 1))
        }
        return result
    }
}

private struct ImmersiveBottomFadeMask: ViewModifier {
    let strength: Double
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.68),
                        .init(color: .black.opacity(1 - 0.16 * strength), location: 0.78),
                        .init(color: .black.opacity(1 - 0.58 * strength), location: 0.88),
                        .init(color: .black.opacity(1 - 0.90 * strength), location: 0.95),
                        .init(color: .black.opacity(1 - strength), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        } else {
            content
        }
    }
}
