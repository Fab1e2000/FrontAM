// Direct source port from MeloX (GPL-3.0), b8bc60f.
import SwiftUI

struct NowPlayingArtworkTransitionModifier<ID: Hashable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID
    let isEnabled: Bool
    let isSource: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.matchedGeometryEffect(
                id: id,
                in: namespace,
                properties: .frame,
                isSource: isSource
            )
        } else {
            content
        }
    }
}

extension View {
    func nowPlayingArtworkTransition<ID: Hashable>(
        id: ID,
        in namespace: Namespace.ID,
        isEnabled: Bool,
        isSource: Bool = true
    ) -> some View {
        modifier(
            NowPlayingArtworkTransitionModifier(
                id: id,
                namespace: namespace,
                isEnabled: isEnabled,
                isSource: isSource
            )
        )
    }
}

struct NowPlayingSongHeader: View {
    static let referenceHeight: CGFloat = 72
    // The list extends above its normal pinning edge to contain the entire lifted cover.
    static let lift: CGFloat = 4
    static let topInset: CGFloat = 1
    static var sharedTopInset: CGFloat { topInset - lift }
    static let bottomSpacing: CGFloat = 4.75
    static let height = referenceHeight

    let song: PlayerTrack
    let artworkNamespace: Namespace.ID
    let landscapeColumn: Bool
    let usesReferenceLayout: Bool
    let usesArtworkTransition: Bool
    let showsArtwork: Bool
    let artworkDecodeSize: CGSize?
    let clipsToQueueEdges: Bool
    var onArtworkTap: (() -> Void)? = nil
    var onImportLyrics: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.nowPlayingRotationAnimation) private var rotationAnimation
    @Environment(PlayerState.self) private var player

    private var displayedSong: PlayerTrack { player.presentedTrack ?? song }

    init(
        song: PlayerTrack,
        artworkNamespace: Namespace.ID,
        usesReferenceLayout: Bool,
        usesArtworkTransition: Bool = true,
        showsArtwork: Bool = true,
        artworkDecodeSize: CGSize? = nil,
        clipsToQueueEdges: Bool = false,
        onArtworkTap: (() -> Void)? = nil,
        onImportLyrics: (() -> Void)? = nil,
        landscapeColumn: Bool = false
    ) {
        self.landscapeColumn = landscapeColumn
        self.onArtworkTap = onArtworkTap
        self.onImportLyrics = onImportLyrics
        self.song = song
        self.artworkNamespace = artworkNamespace
        self.usesReferenceLayout = usesReferenceLayout
        self.usesArtworkTransition = usesArtworkTransition
        self.showsArtwork = showsArtwork
        self.artworkDecodeSize = artworkDecodeSize
        self.clipsToQueueEdges = clipsToQueueEdges
    }

    var body: some View {
        let content = HStack(spacing: landscapeColumn ? 8 : 12) {
            if showsArtwork, !landscapeColumn { artworkSlot }

            NowPlayingTrackSwipe(song: song, rowSpacing: 2, viewportInsets: .header) { track, marqueeActive in
                NowPlayingMarqueeText(text: track.title, isActive: marqueeActive)
                    .font(.headline)
                    .nowPlayingPrimary()
                    .lineLimit(1)
                    .offset(y: usesReferenceLayout ? 5 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } artist: { track, interactive in
                NowPlayingArtistButton(track: track, interactive: interactive, lineHeight: landscapeColumn ? 21 : (usesReferenceLayout ? 18 : 26), fontSize: landscapeColumn ? 17 : 15)
                    .font(.subheadline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            NowPlayingSongActions(
                track: displayedSong, onImportLyrics: onImportLyrics
            )
            .offset(x: usesReferenceLayout ? ReferenceNowPlayingLayout.actionOverhang : 0)
        }
        if showsArtwork {
            content
        } else {
            content
                .padding(.leading, landscapeColumn ? 0 : artworkSize + 12)
                .animation(
                    rotationAnimation ?? NowPlayingRotationTransition.geometryAnimation(reducesMotion: accessibilityReduceMotion),
                    value: landscapeColumn
                )
                .overlay(alignment: .leading) {
                    if !landscapeColumn { artworkSlot }
                }
        }
    }

    @ViewBuilder
    private var artworkSlot: some View {
        if let onArtworkTap {
            Button(action: onArtworkTap) {
                artwork
                    .frame(width: artworkSize, height: artworkSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playerText("返回封面"))
            .accessibilityIdentifier("player.header.artwork")
        } else {
            artwork
                .frame(width: artworkSize, height: artworkSize)
        }
    }

    @ViewBuilder
    private var artwork: some View {
        if showsArtwork {
            NowPlayingPortraitArtwork(song: song, isArtworkPage: false, decodeSize: artworkDecodeSize,
                                      clipsToQueueEdges: clipsToQueueEdges)
            .nowPlayingArtworkTransition(
                id: song.id,
                in: artworkNamespace,
                isEnabled: usesArtworkTransition,
                isSource: false
            )
        } else {
            Color.clear
        }
    }

    private var artworkSize: CGFloat {
        usesReferenceLayout ? Self.referenceHeight : 68
    }
}
