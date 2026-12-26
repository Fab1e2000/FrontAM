// Direct source port from MeloX (GPL-3.0), b8bc60f.
import SwiftUI

struct NowPlayingBottomControls: View {
    nonisolated static let utilityHeight: CGFloat = 62
    nonisolated static let coreHeight: CGFloat = 279
    nonisolated static let overlayHeight = utilityHeight + coreHeight

    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion

    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(PlayerState.self) private var player

    private var displayedSong: PlayerTrack { player.presentedTrack ?? song }

    let song: PlayerTrack
    let page: NowPlayingPage
    let onPageTap: (NowPlayingPage) -> Void
    let hasLyrics: Bool
    let showsLyricsOptions: Bool
    let showsTranslation: Bool
    let onToggleTranslation: () -> Void
    let onLyricsOptionsMenuVisibilityChange: ((Bool) -> Void)?
    let onImportLyrics: (() -> Void)?
    let isInterfaceHidden: Bool

    init(
        song: PlayerTrack,
        page: NowPlayingPage,
        onPageTap: @escaping (NowPlayingPage) -> Void,
        hasLyrics: Bool,
        showsLyricsOptions: Bool = false,
        showsTranslation: Bool = true,
        onToggleTranslation: @escaping () -> Void = {},
        onLyricsOptionsMenuVisibilityChange: ((Bool) -> Void)? = nil,
        onImportLyrics: (() -> Void)?,
        isInterfaceHidden: Bool
    ) {
        self.song = song
        self.page = page
        self.onPageTap = onPageTap
        self.hasLyrics = hasLyrics
        self.showsLyricsOptions = showsLyricsOptions
        self.showsTranslation = showsTranslation
        self.onToggleTranslation = onToggleTranslation
        self.onLyricsOptionsMenuVisibilityChange = onLyricsOptionsMenuVisibilityChange
        self.onImportLyrics = onImportLyrics
        self.isInterfaceHidden = isInterfaceHidden
    }

    var body: some View {
        if layout.hasSeparateControls {
            ScrollView {
                stackedControls
            }
            .scrollEdgeEffectHidden(true, for: .all)
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
        } else if dynamicTypeSize.isAccessibilitySize {
            stackedControls.padding(.top, max(0, layout.controlsY(571) - 26))
        } else {
            referenceLayout
        }
    }

    private var stackedControls: some View {
        VStack(spacing: layout.hasSeparateControls ? 6 : 12) {
            if layout.hasSeparateControls {
                HStack(spacing: 8) {
                    NowPlayingTrackSwipe(song: song) { track, marqueeActive in
                        NowPlayingMarqueeText(text: track.title, isActive: marqueeActive)
                            .font(.title.bold())
                    } artist: { track, interactive in
                        NowPlayingArtistButton(track: track, interactive: interactive, lineHeight: 22, fontSize: 17)
                    }
                    NowPlayingSongActions(track: displayedSong, onImportLyrics: onImportLyrics)
                        .fixedSize()
                }
            }
            if showsLyricsOptions {
                interfaceLayer(.progress) {
                    HStack {
                        NowPlayingLyricsOptionsButton(
                            showsTranslation: showsTranslation,
                            onToggleTranslation: onToggleTranslation,
                            onMenuVisibilityChange: onLyricsOptionsMenuVisibilityChange
                        )
                        Spacer()
                    }
                }
                .transition(.opacity)
            }
            interfaceLayer(.progress) {
                NowPlayingProgressControl(song: song)
            }
            interfaceLayer(.transport) {
                NowPlayingTransportControls()
            }
            .frame(height: 82)
            interfaceLayer(.volume) {
                NowPlayingVolumeControl(isInterfaceHidden: isInterfaceHidden)
            }
            .frame(height: 52)
            interfaceLayer(.pageSelector) {
                NowPlayingPageSelector(page: page, onPageTap: onPageTap, hasLyrics: hasLyrics)
            }
            .frame(height: layout.hasSeparateControls ? nil : Self.utilityHeight)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var referenceLayout: some View {
        GeometryReader { proxy in
            ZStack {
                if showsLyricsOptions {
                    interfaceLayer(.progress) {
                        NowPlayingLyricsOptionsButton(
                            showsTranslation: showsTranslation,
                            onToggleTranslation: onToggleTranslation,
                            onMenuVisibilityChange: onLyricsOptionsMenuVisibilityChange
                        )
                    }
                    .position(x: 19, y: layout.controlsY(506))
                    .transition(.opacity)
                }

                interfaceLayer(.progress) {
                    NowPlayingProgressControl(song: song)
                }
                .position(x: proxy.size.width / 2, y: layout.controlsY(571))

                interfaceLayer(.transport) {
                    NowPlayingTransportControls()
                }
                .position(x: proxy.size.width / 2, y: layout.controlsY(652.5))

                interfaceLayer(.volume) {
                    NowPlayingVolumeControl(isInterfaceHidden: isInterfaceHidden)
                }
                .position(x: proxy.size.width / 2, y: layout.controlsY(744.5))

                interfaceLayer(.pageSelector) {
                    NowPlayingPageSelector(page: page, onPageTap: onPageTap, hasLyrics: hasLyrics)
                }
                .position(x: proxy.size.width / 2, y: layout.controlsY(796))
            }
        }
        .frame(height: Self.overlayHeight)
    }

    private func interfaceLayer<Content: View>(
        _ layer: NowPlayingInterfaceTransition.ControlLayer,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .transformEnvironment(\.playerVisualsActive) {
                if layer == .progress && isInterfaceHidden { $0 = false }
            }
            .animation(
                NowPlayingInterfaceTransition.controlAnimation(
                    for: layer,
                    isVisible: !isInterfaceHidden,
                    reducesMotion: accessibilityReduceMotion
                )
            ) {
                $0.offset(
                    y: isInterfaceHidden
                        ? NowPlayingInterfaceTransition.hiddenOffset(for: layer)
                            * layout.verticalScale
                        : 0
                )
            }
            .animation(
                NowPlayingInterfaceTransition.controlOpacityAnimation(
                    isVisible: !isInterfaceHidden,
                    reducesMotion: accessibilityReduceMotion
                )
            ) {
                $0.opacity(layer == .volume || !isInterfaceHidden ? 1 : 0)
            }
    }
}
