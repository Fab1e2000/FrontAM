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

    let song: PlayerTrack
    let page: NowPlayingPage
    let onPageTap: (NowPlayingPage) -> Void
    let hasLyrics: Bool
    let onImportLyrics: (() -> Void)?
    let isInterfaceHidden: Bool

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
                    NowPlayingSongActions(track: song, onImportLyrics: onImportLyrics)
                        .fixedSize()
                }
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
                if layer == .progress {
                    $0.modifier(NowPlayingProgressOpacity(opacity: isInterfaceHidden ? 0 : 1))
                } else {
                    $0.opacity(layer == .volume || !isInterfaceHidden ? 1 : 0)
                }
            }
    }
}


// The track and time labels follow the system-interpolated opacity through the fade.
nonisolated struct NowPlayingProgressOpacity: ViewModifier, Animatable {
    var opacity: Double
    var animatableData: Double {
        get { opacity }
        set { opacity = newValue }
    }

    func body(content: Content) -> some View {
        content
            .transformEnvironment(\.playerVisualsActive) { $0 = $0 && opacity > 0 }
            .opacity(opacity)
    }
}
