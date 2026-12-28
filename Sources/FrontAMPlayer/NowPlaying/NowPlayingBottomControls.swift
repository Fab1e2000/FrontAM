// Direct source port from MeloX (GPL-3.0), b8bc60f.
import SwiftUI

struct NowPlayingBottomControls: View {
    nonisolated static let utilityHeight: CGFloat = 62
    nonisolated static let coreHeight: CGFloat = 279
    nonisolated static let overlayHeight = utilityHeight + coreHeight

    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion

    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.nowPlayingRotationAnimation) private var rotationAnimation
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(PlayerState.self) private var player

    private var displayedSong: PlayerTrack { player.presentedTrack ?? song }

    let song: PlayerTrack
    let page: NowPlayingPage
    let onPageTap: (NowPlayingPage) -> Void
    let hasLyrics: Bool
    let singAlong: PlayerSingAlong?
    let onSingAlongPressingChange: (Bool) -> Void
    let onSingAlongInteraction: () -> Void
    let showsLyricsOptions: Bool
    let showsTranslation: Bool
    let onToggleTranslation: () -> Void
    let onLyricsOptionsMenuVisibilityChange: ((Bool) -> Void)?
    let onImportLyrics: (() -> Void)?
    let landscapeRows: LandscapePlayerRows?
    let isPageChange: Bool
    let isInterfaceHidden: Bool

    init(
        song: PlayerTrack,
        page: NowPlayingPage,
        onPageTap: @escaping (NowPlayingPage) -> Void,
        hasLyrics: Bool,
        showsLyricsOptions: Bool = false,
        singAlong: PlayerSingAlong?,
        onSingAlongPressingChange: @escaping (Bool) -> Void = { _ in },
        onSingAlongInteraction: @escaping () -> Void,
        showsTranslation: Bool = true,
        onToggleTranslation: @escaping () -> Void = {},
        onLyricsOptionsMenuVisibilityChange: ((Bool) -> Void)? = nil,
        onImportLyrics: (() -> Void)?,
        isInterfaceHidden: Bool,
        landscapeRows: LandscapePlayerRows? = nil,
        isPageChange: Bool = false
    ) {
        self.landscapeRows = landscapeRows
        self.isPageChange = isPageChange
        self.song = song
        self.page = page
        self.onPageTap = onPageTap
        self.hasLyrics = hasLyrics
        self.singAlong = singAlong
        self.onSingAlongPressingChange = onSingAlongPressingChange
        self.onSingAlongInteraction = onSingAlongInteraction
        self.showsLyricsOptions = showsLyricsOptions
        self.showsTranslation = showsTranslation
        self.onToggleTranslation = onToggleTranslation
        self.onLyricsOptionsMenuVisibilityChange = onLyricsOptionsMenuVisibilityChange
        self.onImportLyrics = onImportLyrics
        self.isInterfaceHidden = isInterfaceHidden
    }

    var body: some View {
        if layout.hasSeparateControls && landscapeRows == nil {
            ScrollView {
                stackedControls
            }
            .scrollEdgeEffectHidden(true, for: .all)
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
        } else if dynamicTypeSize.isAccessibilitySize && landscapeRows == nil {
            stackedControls.padding(.top, max(0, layout.progressControlY - 26))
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
            if showsLyricsOptions || singAlong != nil {
                interfaceLayer(.progress) {
                    HStack {
                        if showsLyricsOptions {
                            NowPlayingLyricsOptionsButton(
                                showsTranslation: showsTranslation,
                                onToggleTranslation: onToggleTranslation,
                                onMenuVisibilityChange: onLyricsOptionsMenuVisibilityChange
                            )
                        }
                        Spacer()
                        if let singAlong {
                            NowPlayingSingAlongButton(
                                model: singAlong,
                                track: song,
                                onPressingChange: onSingAlongPressingChange,
                                onInteraction: onSingAlongInteraction
                            )
                            .padding(3)
                        }
                    }
                }
                .transition(.opacity)
            }
            interfaceLayer(.progress) {
                NowPlayingProgressControl(song: song)
            }
            interfaceLayer(.transport) {
                NowPlayingTransportControls(isHidden: isInterfaceHidden || hidesPlayback)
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
        let isLandscape = landscapeRows != nil
        let resolvedRotationAnimation = rotationAnimation
            ?? NowPlayingRotationTransition.geometryAnimation(reducesMotion: accessibilityReduceMotion)
        return GeometryReader { proxy in
            ZStack {
                interfaceLayer(.progress) {
                    NowPlayingProgressControl(song: song)
                }
                .position(x: proxy.size.width / 2, y: landscapeRows?.progressControlY ?? layout.progressControlY)

                interfaceLayer(.transport) {
                    NowPlayingTransportControls(isHidden: isInterfaceHidden || hidesPlayback)
                }
                .position(x: proxy.size.width / 2, y: landscapeRows?.transportY ?? layout.transportY)

                interfaceLayer(.volume) {
                    NowPlayingVolumeControl(isInterfaceHidden: isInterfaceHidden)
                }
                .position(x: proxy.size.width / 2, y: landscapeRows?.volumeY ?? layout.volumeControlY)

                interfaceLayer(.pageSelector) {
                    NowPlayingPageSelector(page: page, onPageTap: onPageTap, hasLyrics: hasLyrics)
                }
                .position(x: proxy.size.width / 2, y: landscapeRows?.selectorY ?? layout.selectorY)
            }
            .animation(resolvedRotationAnimation, value: isLandscape)
        }
        .frame(height: landscapeRows?.height ?? Self.overlayHeight)
        .animation(resolvedRotationAnimation, value: isLandscape)
    }

    private var hidesPlayback: Bool {
        landscapeRows != nil && page != .artwork
    }

    private func interfaceLayer<Content: View>(
        _ layer: NowPlayingInterfaceTransition.ControlLayer,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let hidden = layer != .pageSelector && hidesPlayback
        return content()
            .opacity(hidden ? 0 : 1)
            .allowsHitTesting(!hidden)
            .accessibilityHidden(hidden)
            .animation(
                NowPlayingRotationTransition.controlsOpacityAnimation(
                    isPageChange: isPageChange,
                    isShowing: !hidden,
                    reducesMotion: accessibilityReduceMotion
                ),
                value: hidden
            )
            .transformEnvironment(\.playerVisualsActive) {
                if layer == .progress && (isInterfaceHidden || hidden) { $0 = false }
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
