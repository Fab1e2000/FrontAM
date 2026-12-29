import SwiftUI

struct NowPlayingPageSelector: View {
    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion
    @Environment(PlayerState.self) private var player

    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.nowPlayingRotationAnimation) private var rotationAnimation
    @State private var showsAudioOutputName = false

    let page: NowPlayingPage
    let onPageTap: (NowPlayingPage) -> Void
    let hasLyrics: Bool

    var body: some View {
        GeometryReader { proxy in
            let centers = layout.selectorCenters(width: proxy.size.width)
            ZStack {
                pageButton(page: .lyrics, systemImage: "quote.bubble", accessibilityLabel: playerText("歌词"))
                    .disabled(!hasLyrics && page != .lyrics)
                    .opacity(hasLyrics || page == .lyrics ? 1 : 0.32)
                    .position(x: centers.lyrics, y: 25)
                ReferenceAirPlayButton(opacity: NowPlayingVisualHierarchy.airPlayOpacity) {
                    showsAudioOutputName = $0
                }
                    .frame(width: 44, height: 44)
                    .position(x: centers.output, y: 25)
                pageButton(page: .queue, systemImage: "list.bullet", accessibilityLabel: playerText("继续播放"),
                           badgeSystemImage: page == .queue ? nil : player.queueModeBadgeSystemImage)
                    .position(x: centers.queue, y: 25)
            }
            .animation(
                rotationAnimation ?? NowPlayingRotationTransition.geometryAnimation(reducesMotion: accessibilityReduceMotion),
                value: layout.hasSeparateControls
            )
        }
        .frame(height: 50)
        .padding(.bottom, layout.hasSeparateControls && showsAudioOutputName ? ReferenceAirPlayButton.outputLabelHeight : 0)
        .animation(accessibilityReduceMotion ? nil : .smooth(duration: 0.25), value: hasLyrics)
    }

    private func pageButton(
        page destination: NowPlayingPage,
        systemImage: String,
        accessibilityLabel: String,
        badgeSystemImage: String? = nil
    ) -> some View {
        let isSelected = page == destination

        return Button {
            onPageTap(destination)
        } label: {
            ZStack(alignment: .topTrailing) {
                Group {
                    if isSelected {
                        ZStack {
                            Circle()
                                .fill(.white.opacity(NowPlayingVisualHierarchy.bottomButtonSelectedFillOpacity))
                                .frame(width: 38, height: 38)
                            Image(systemName: systemImage)
                                .resizable()
                                .symbolVariant(.fill)
                                .fontWeight(.medium)
                                .scaledToFit()
                                .frame(width: destination == .queue ? 20 : 21,
                                       height: destination == .queue ? 15 : 21.5)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                        .blendMode(.plusLighter)
                        .frame(width: 44, height: 44)
                    } else {
                        Image(systemName: systemImage)
                            .resizable()
                            .symbolVariant(.none)
                            .fontWeight(.medium)
                            .scaledToFit()
                            .frame(width: destination == .queue ? 20 : 21,
                                   height: destination == .queue ? 15 : 21.5)
                            .frame(width: 44, height: 44)
                            .nowPlayingPlusLighter(NowPlayingVisualHierarchy.bottomButtonUnselectedOpacity)
                    }
                }
                .offset(y: isSelected && destination == .lyrics ? 1 : 0)

                if let badgeSystemImage {
                    Image(systemName: badgeSystemImage)
                        .font(.system(size: 9, weight: .bold))
                        .nowPlayingPlusLighter(0.85)
                        .frame(width: 17, height: 17)
                        .background {
                            Circle()
                                .fill(.white.opacity(NowPlayingVisualHierarchy.repeatBadgeOpacity))
                                .blendMode(.plusLighter)
                        }
                        .offset(x: 1, y: 1)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(.circle)
            .animation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.1), value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct NowPlayingPadBottomBar: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.nowPlayingControlScale) private var controlScale

    let page: NowPlayingPage
    let usesCornerLayout: Bool
    let columnWidth: CGFloat
    let splitTotalWidth: CGFloat
    let onPageTap: (NowPlayingPage) -> Void
    let hasLyrics: Bool
    var onOutputNameVisibilityChange: ((Bool) -> Void)? = nil

    var body: some View {
        let s = controlScale
        Group {
            if usesCornerLayout {
                HStack(spacing: 20 * s) {
                    ReferenceAirPlayButton(
                        opacity: NowPlayingVisualHierarchy.airPlayOpacity,
                        outputLabelAlignment: .leading,
                        onOutputNameVisibilityChange: onOutputNameVisibilityChange
                    )
                        .frame(width: 44 * s, height: 44 * s)
                        .padding(.leading, -10 * s)
                    Spacer(minLength: 24 * s)
                    HStack(spacing: 18 * s) {
                        padPageButton(page: .lyrics, systemImage: "quote.bubble", accessibilityLabel: playerText("歌词"))
                            .disabled(!hasLyrics && page != .lyrics)
                            .opacity(hasLyrics || page == .lyrics ? 1 : 0.32)
                        padPageButton(page: .queue, systemImage: "list.bullet", accessibilityLabel: playerText("继续播放"))
                    }
                    .padding(.trailing, -10 * s)
                }
                .frame(width: splitTotalWidth)
            } else {
                HStack {
                    padPageButton(page: .lyrics, systemImage: "quote.bubble", accessibilityLabel: playerText("歌词"))
                        .disabled(!hasLyrics && page != .lyrics)
                        .opacity(hasLyrics || page == .lyrics ? 1 : 0.32)
                    Spacer()
                    ReferenceAirPlayButton(
                        opacity: NowPlayingVisualHierarchy.airPlayOpacity,
                        onOutputNameVisibilityChange: onOutputNameVisibilityChange
                    )
                        .frame(width: 44 * s, height: 44 * s)
                    Spacer()
                    padPageButton(page: .queue, systemImage: "list.bullet", accessibilityLabel: playerText("继续播放"))
                }
                .frame(width: min(columnWidth, 272 * s))
            }
        }
        .frame(height: 48 * s)
        .animation(accessibilityReduceMotion ? nil : .smooth(duration: 0.25), value: hasLyrics)
    }

    private func padPageButton(
        page destination: NowPlayingPage,
        systemImage: String,
        accessibilityLabel: String
    ) -> some View {
        let s = controlScale
        let isSelected = page == destination
        return Button {
            onPageTap(destination)
        } label: {
            Group {
                if isSelected {
                    ZStack {
                        Circle()
                            .fill(.white.opacity(NowPlayingVisualHierarchy.bottomButtonSelectedFillOpacity))
                            .frame(width: 38 * s, height: 38 * s)
                        Image(systemName: systemImage)
                            .resizable()
                            .symbolVariant(.fill)
                            .fontWeight(.medium)
                            .scaledToFit()
                            .frame(width: (destination == .queue ? 21 : 22) * s,
                                   height: (destination == .queue ? 15.5 : 22) * s)
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
                    .blendMode(.plusLighter)
                    .frame(width: 44 * s, height: 44 * s)
                } else {
                    Image(systemName: systemImage)
                        .resizable()
                        .symbolVariant(.none)
                        .fontWeight(.medium)
                        .scaledToFit()
                        .frame(width: (destination == .queue ? 21 : 22) * s,
                               height: (destination == .queue ? 15.5 : 22) * s)
                        .frame(width: 44 * s, height: 44 * s)
                        .nowPlayingPlusLighter(NowPlayingVisualHierarchy.bottomButtonUnselectedOpacity)
                }
            }
            .offset(y: isSelected && destination == .lyrics ? 1 * s : 0)
            .frame(width: 44 * s, height: 44 * s)
            .contentShape(.circle)
            .animation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.1), value: isSelected)
        }
        .buttonStyle(
            NowPlayingTransportButtonStyle(
                reducesMotion: accessibilityReduceMotion,
                springsBack: true,
                diameter: 44 * s,
                showsHighlight: !isSelected
            )
        )
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
