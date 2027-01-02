// Direct source port from MeloX (GPL-3.0), b8bc60f.
import FrontAMCore
import SwiftUI
import UIKit

struct NowPlayingQueuePage: View {
    @Environment(PlayerState.self) private var player
    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.nowPlayingControlsOverflow) private var controlsOverflow
    @Environment(\.playerVisualsActive) private var visualsActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let header: NowPlayingQueueSongHeader
    var showsSongHeader = true
    var landscapeHeaderHeight: CGFloat = 0
    var usesCompactPadHeader = false
    var extraBottomInset: CGFloat = 0
    let onScroll: (CGFloat) -> Void
    var headerOffset: QueueHeaderOffset?
    var onViewportHeightChange: (CGFloat) -> Void = { _ in }

    static let padHorizontalInset: CGFloat = 16
    static let songHeaderHeight = NowPlayingSongHeader.topInset + NowPlayingSongHeader.referenceHeight
        + NowPlayingSongHeader.bottomSpacing

    var body: some View {
        let expanded = !layout.hasSeparateControls && headerOffset?.isReordering == true
        let inset = Self.bottomContentInset(layout: layout, controlsOverflow: controlsOverflow)
        let horizontalInset: CGFloat = usesCompactPadHeader
            ? Self.padHorizontalInset
            : (layout.hasSeparateControls ? 0 : ReferenceNowPlayingLayout.horizontalInset)
        NowPlayingQueueList(
            entries: visualsActive ? player.upcomingQueueEntries : [],
            version: player.upcomingQueueVersion,
            history: visualsActive ? player.playbackHistory : [],
            trackTransitionKey: player.currentTrackTransitionKey,
            subtitle: player.automaticContinuationDescription,
            autoplayStartID: visualsActive ? player.automaticContinuationStartID : nil,
            songHeader: header,
            showsSongHeader: showsSongHeader,
            usesCompactPadHeader: usesCompactPadHeader,
            headerHeight: layout.hasSeparateControls ? landscapeHeaderHeight : Self.songHeaderHeight,
            horizontalInset: horizontalInset,
            extraBottomInset: extraBottomInset,
            onPlay: { player.playFromQueue(at: $0) },
            onMove: { player.moveUpcomingQueueItems(fromOffsets: $0, toOffset: $1) },
            onScroll: onScroll,
            headerOffset: headerOffset
        )
        .modifier(QueueViewportInset(animatableData: expanded ? 0 : inset))
        .animation(
            NowPlayingInterfaceTransition.controlAnimation(for: .progress, isVisible: !expanded, reducesMotion: reduceMotion),
            value: expanded
        )
        // Header visibility and swipe hit testing only need the destination viewport.
        // Publishing each intermediate height makes the whole player relayout during a drag.
        .onGeometryChange(for: CGFloat.self) { proxy in
            max(0, proxy.size.height - (expanded ? 0 : inset))
        } action: { onViewportHeightChange($0) }
    }

    static func bottomContentInset(layout: ReferenceNowPlayingLayout, controlsOverflow: CGFloat) -> CGFloat {
        layout.hasSeparateControls ? 0 : max(0, layout.contentSize.height - ReferenceNowPlayingLayout.bottomInset - layout.contentY(ReferenceNowPlayingLayout.progressY - 6.5)) + controlsOverflow
    }
}

// Drive the UIKit viewport and its row fades with the current inset on every frame.
// Animating padding alone sends the collection view straight to its final height.
private struct QueueViewportInset: ViewModifier, Animatable {
    var animatableData: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(.bottom, max(0, animatableData))
            .transaction { $0.animation = nil }
    }
}

struct NowPlayingQueueSongHeader: Equatable {
    let song: PlayerTrack
    let artworkNamespace: Namespace.ID
    var artworkDecodeSize: CGSize? = nil
}

struct NowPlayingQueueTopFade: View {
    let height: CGFloat

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .black.opacity(0.35), location: 0.3),
                .init(color: .black.opacity(0.8), location: 0.65),
                .init(color: .black, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: height)
    }
}

struct NowPlayingQueueModeControls: View {
    @Environment(PlayerState.self) private var player

    var body: some View {
        HStack(spacing: 13) {
            modeButton(
                systemImage: "shuffle",
                isSelected: player.isShuffled,
                isEnabled: true,
                accessibilityLabel:
                    player.isShuffled
                        ? "关闭随机播放"
                        : "随机播放",
                action: toggleShuffle
            )

            modeButton(
                systemImage: player.repeatMode.systemImage,
                isSelected: player.repeatMode != .off,
                isEnabled: true,
                accessibilityLabel:
                    player.repeatMode.accessibilityTitle,
                action: cycleRepeatMode
            )

            modeButton(
                systemImage: "infinity",
                isSelected: player.isAutomaticContinuationEnabled && player.canAutomaticallyContinue,
                isEnabled: player.canAutomaticallyContinue,
                accessibilityLabel: player.isAutomaticContinuationEnabled ? "关闭自动连播" : "自动连播",
                action: player.toggleAutomaticContinuation
            )

            modeButton(
                systemImage: "circle.lefthalf.filled.righthalf.striped.horizontal",
                isSelected: player.isCrossfadeEnabled,
                isEnabled: true,
                accessibilityLabel: player.crossfadeAccessibilityLabel,
                action: player.toggleCrossfade
            )

        }
    }

    private func modeButton(
        systemImage: String,
        isSelected: Bool,
        isEnabled: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Group {
                if isSelected {
                    ZStack {
                        RoundedRectangle(cornerRadius: 22)
                            .fill(.white.opacity(NowPlayingVisualHierarchy.bottomButtonSelectedFillOpacity))
                        modeIcon(systemImage: systemImage)
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
                    .blendMode(.plusLighter)
                } else {
                    modeIcon(systemImage: systemImage)
                        .nowPlayingPlusLighter(0.75)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            RoundedRectangle(cornerRadius: 22)
                                .fill(.white.opacity(0.12))
                                .blendMode(.plusLighter)
                        }
                }
            }
            .contentTransition(.symbolEffect(.replace.downUp.wholeSymbol))
            .font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .opacity(isEnabled ? 1 : 0.25)
            .frame(height: 44)
            .contentShape(.rect(cornerRadius: 22))
        }
        .padding(.vertical, -3)
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func toggleShuffle() {
        withAnimation(.smooth(duration: 0.34)) {
            player.toggleShuffle()
        }
    }

    @ViewBuilder
    private func modeIcon(systemImage: String) -> some View {
        if systemImage == "circle.lefthalf.filled.righthalf.striped.horizontal" {
            HStack(spacing: -7) {
                Circle().stroke(lineWidth: 2.5)
                Circle().fill()
            }.frame(width: 22, height: 13)
        } else {
            Image(systemName: systemImage)
        }
    }

    private func cycleRepeatMode() {
        withAnimation(.smooth(duration: 0.34)) {
            player.cycleRepeatMode()
        }
    }

}

struct NowPlayingPadQueueModeControls: View {
    @Environment(\.nowPlayingControlScale) private var controlScale
    @Environment(PlayerState.self) private var player

    var body: some View {
        let s = controlScale
        HStack(spacing: (12 * s).rounded()) {
            pillButton(
                systemImage: "infinity",
                isSelected: player.isAutomaticContinuationEnabled && player.canAutomaticallyContinue,
                isEnabled: player.canAutomaticallyContinue,
                accessibilityLabel: player.isAutomaticContinuationEnabled ? "关闭自动连播" : "自动连播",
                action: player.toggleAutomaticContinuation
            )

            pillButton(
                systemImage: "circle.lefthalf.filled.righthalf.striped.horizontal",
                isSelected: player.isCrossfadeEnabled,
                isEnabled: true,
                accessibilityLabel: player.crossfadeAccessibilityLabel,
                action: player.toggleCrossfade
            )
        }
    }

    private func pillButton(
        systemImage: String,
        isSelected: Bool,
        isEnabled: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        let s = controlScale
        return Button(action: action) {
            Group {
                if isSelected {
                    ZStack {
                        Capsule()
                            .fill(.white.opacity(NowPlayingVisualHierarchy.bottomButtonSelectedFillOpacity))
                        modeIcon(systemImage: systemImage)
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
                    .blendMode(.plusLighter)
                } else {
                    modeIcon(systemImage: systemImage)
                        .nowPlayingPlusLighter(0.75)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            Capsule()
                                .fill(.white.opacity(0.12))
                                .blendMode(.plusLighter)
                        }
                }
            }
            .contentTransition(.symbolEffect(.replace.downUp.wholeSymbol))
            .font(.system(size: (17 * s).rounded(), weight: .semibold))
            .frame(width: (72 * s).rounded(), height: (38 * s).rounded())
            .opacity(isEnabled ? 1 : 0.25)
            .frame(height: 44)
            .contentShape(.capsule)
        }
        .padding(.vertical, -6)
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func modeIcon(systemImage: String) -> some View {
        if systemImage == "circle.lefthalf.filled.righthalf.striped.horizontal" {
            HStack(spacing: -7) {
                Circle().stroke(lineWidth: 2.5)
                Circle().fill()
            }.frame(width: 22, height: 13)
        } else {
            Image(systemName: systemImage)
        }
    }
}

struct NowPlayingQueueRow: View {
    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?
    @State private var source = PlayerMenuAnchor.Location()
    private let readSong: @MainActor () -> PlayerTrack
    var showsMenu = true
    let onPlay: () -> Void

    init(song: PlayerTrack, showsMenu: Bool = true, onPlay: @escaping () -> Void) {
        self.readSong = { song }
        self.showsMenu = showsMenu
        self.onPlay = onPlay
    }

    init(song: @escaping @MainActor () -> PlayerTrack, showsMenu: Bool = true, onPlay: @escaping () -> Void) {
        self.readSong = song
        self.showsMenu = showsMenu
        self.onPlay = onPlay
    }

    var body: some View {
        let song = readSong()
        if showsMenu {
            SongMenuHost(track: song, play: onPlay) { configuration in
                row(for: song)
                    .background { PlayerMenuAnchor(location: source) }
                    .contextMenu {
                        ReferenceSongMenuContents(configuration: configuration)
                    } preview: {
                        let scheme = geometry?.menuScheme(at: source.view) ?? .dark
                        label(for: song, isPreview: true)
                            .padding(8)
                            .frame(width: source.view?.bounds.width)
                            .background(Color(uiColor: .systemBackground))
                            .menuPreviewAppearance(scheme)
                    }
            }
        } else {
            row(for: song)
        }
    }

    private func row(for song: PlayerTrack) -> some View {
        Button(action: onPlay) {
            label(for: song, isPreview: false)
        }
        .buttonStyle(.plain)
    }

    private func label(for song: PlayerTrack, isPreview: Bool) -> some View {
        HStack(spacing: 12) {
            NowPlayingQueueArtworkSurface(artwork: ArtworkImage(
                url: song.coverURL, contentID: song.id, artworkLoadID: song.artworkLoadID,
                cornerRadius: 6, decodeSize: CGSize(width: 48, height: 48)
            ))
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                let title = Text(song.title).font(.body).lineLimit(1)
                if isPreview {
                    title.foregroundStyle(.primary)
                    Text(song.artists).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    title.nowPlayingPrimary()
                    NowPlayingVibrantLabel(text: song.artists, fontSize: 13)
                }
            }
            Spacer(minLength: 4)
        }
        .contentShape(.rect)
    }
}

struct NowPlayingQueueArtworkSurface: UIViewRepresentable {
    let artwork: ArtworkImage
    @Environment(PlayerServices.self) private var services: PlayerServices?

    func makeUIView(context: Context) -> Surface {
        Surface(content: configuration.makeContentView())
    }

    func updateUIView(_ surface: Surface, context: Context) {
        surface.content.configuration = configuration
    }

    private var configuration: some UIContentConfiguration {
        UIHostingConfiguration { artwork.environment(services) }
            .margins(.all, 0)
            .minSize(width: 0, height: 0)
    }

    final class Surface: UIView {
        final class EdgeFadeLayer: CALayer {}
        override class var layerClass: AnyClass { EdgeFadeLayer.self }
        let content: UIView & UIContentView

        init(content: UIView & UIContentView) {
            self.content = content
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
            addSubview(content)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            content.frame = bounds
            // The host can first be laid out after its containing list cell.
            var ancestor = superview
            while let view = ancestor {
                if let cell = view as? NowPlayingQueueList.EdgeFadedListCell {
                    cell.edgeFadeCollectionView?.updateEdgeMask(for: cell)
                    break
                }
                ancestor = view.superview
            }
        }
    }
}
