// Direct source port from MeloX (GPL-3.0), b8bc60f.
import SwiftUI

enum NowPlayingLyricsPresentation: Equatable {
    case portrait
    case landscape
}

struct NowPlayingLyricsContent {
    let lyrics: PlayerLyrics?
    let error: NowPlayingLyricsModel.Failure?

    init(availability: NowPlayingLyricsModel.Availability, lyrics: PlayerLyrics?, error: NowPlayingLyricsModel.Failure?) {
        self.lyrics = availability == .available ? lyrics : nil
        self.error = availability == .loading ? nil : error
    }
}

struct NowPlayingLyricsPage: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.nowPlayingControlsOverflow) private var controlsOverflow
    @ScaledMetric(relativeTo: .title3) private var plainLyricsFontSize: CGFloat = 19
    @ScaledMetric(relativeTo: .title3) private var plainLyricsLineSpacing: CGFloat = 2
    @ScaledMetric(relativeTo: .title3) private var plainLyricsParagraphSpacing: CGFloat = 2
    private static let plainLyricsTopSpacing: CGFloat = 27

    let song: PlayerTrack
    let lyrics: PlayerLyrics?
    let failure: NowPlayingLyricsModel.Failure?
    private var errorMessage: String? { failure?.read }
    let isActive: Bool
    let isPageVisible: Bool
    let presentation: NowPlayingLyricsPresentation
    let isInterfaceHidden: Bool
    @Environment(PlayerState.self) private var player
    @Environment(NowPlayingProgressInteraction.self) private var progressInteraction: NowPlayingProgressInteraction?
    @State private var lastActiveLineID: Int?
    @State private var isScrubbingProgress = false
    @State private var loadingFeedback = NowPlayingLyricsLoadingFeedback()
    let artworkNamespace: Namespace.ID
    let usesArtworkTransition: Bool
    let showsSongHeader: Bool
    let showsTranslation: Bool
    let bottomOverlayExtension: CGFloat
    let fontScale: CGFloat
    let onRetry: (() -> Void)?
    let onArtworkTap: (() -> Void)?
    let onInterfaceInteraction: (() -> Void)?
    let onInterfaceVisibilityChange: ((Bool) -> Void)?
    let onUserInteractionChange: ((Bool) -> Void)?

    init(
        song: PlayerTrack,
        lyrics: PlayerLyrics?,
        errorMessage: NowPlayingLyricsModel.Failure?,
        isActive: Bool = true,
        isPageVisible: Bool? = nil,
        presentation: NowPlayingLyricsPresentation = .portrait,
        isInterfaceHidden: Bool = false,
        artworkNamespace: Namespace.ID,
        usesArtworkTransition: Bool = true,
        showsSongHeader: Bool = true,
        showsTranslation: Bool = false,
        bottomOverlayExtension: CGFloat = 0,
        fontScale: CGFloat = 1,
        onRetry: (() -> Void)? = nil,
        onArtworkTap: (() -> Void)? = nil,
        onInterfaceInteraction: (() -> Void)? = nil,
        onInterfaceVisibilityChange: ((Bool) -> Void)? = nil,
        onUserInteractionChange: ((Bool) -> Void)? = nil
    ) {
        self.song = song
        self.lyrics = lyrics
        self.failure = errorMessage
        self.isActive = isActive
        self.isPageVisible = isPageVisible ?? isActive
        self.presentation = presentation
        self.isInterfaceHidden = isInterfaceHidden
        self.artworkNamespace = artworkNamespace
        self.usesArtworkTransition = usesArtworkTransition
        self.showsSongHeader = showsSongHeader
        self.showsTranslation = showsTranslation
        self.bottomOverlayExtension = bottomOverlayExtension
        self.fontScale = fontScale
        self.onRetry = onRetry
        self.onArtworkTap = onArtworkTap
        self.onInterfaceInteraction = onInterfaceInteraction
        self.onInterfaceVisibilityChange = onInterfaceVisibilityChange
        self.onUserInteractionChange = onUserInteractionChange
    }

    var body: some View {
        lyricsStyleContent
            .transition(.opacity)
            .overlay(alignment: .top) {
                if presentation == .portrait, showsSongHeader {
                    songHeader
                        .frame(height: NowPlayingSongHeader.referenceHeight)
                        .padding(.top, NowPlayingSongHeader.topInset)
                }
            }
        .animation(
            accessibilityReduceMotion ? nil : .smooth(duration: 0.3),
            value: presentation
        )
        .background {
            LyricLineObserver(
                lyrics: lyrics,
                isActive: isActive,
                fallback: lastActiveLineID,
                lineID: $lastActiveLineID,
                isScrubbing: $isScrubbingProgress
            )
        }
    }

    private var songHeader: some View {
        NowPlayingSongHeader(
            song: song,
            artworkNamespace: artworkNamespace,
            usesReferenceLayout: usesReferencePortraitLayout,
            usesArtworkTransition: usesArtworkTransition,
            onArtworkTap: onArtworkTap
        )
    }

    private var contentReady: Bool { lyrics != nil || errorMessage != nil || showsLoadingFeedback }

    @ViewBuilder
    private var lyricsStyleContent: some View {
        Group {
            if lyrics == nil, let errorMessage {
                ContentUnavailableView {
                    Label(playerText("歌词读取失败"), systemImage: "exclamationmark.bubble")
                } description: {
                    Text(errorMessage)
                } actions: {
                    if let onRetry { Button(playerText("重试"), action: onRetry) }
                }
                .padding(.top, sharedSongHeaderInset)
            } else if let lyrics {
                if lyrics.isTimed {
                    let _ = lastActiveLineID
                    let liveAnchor = isActive ? player.presentedProgressTimeline : .zero
                    let resolvedActiveID = isActive
                        ? LyricLineObserver.resolveLine(
                            lyrics: lyrics,
                            anchor: liveAnchor,
                            progressInteraction: progressInteraction
                        )
                        : lastActiveLineID
                    AppleMusicLocalLyricsView(
                        lyrics: lyrics, activeID: resolvedActiveID,
                        bottomOverlayHeight: appleMusicBottomOverlayHeight,
                        isActive: isActive,
                        isPageVisible: isPageVisible,
                        isInterfaceHidden: Binding(get: { isInterfaceHidden }, set: { onInterfaceVisibilityChange?(!$0) }),
                        onSeek: { player.seekPresentedProgress(to: $0) },
                        topOverlayHeight: sharedSongHeaderInset - lyricsContentSpacing,
                        fontScale: fontScale,
                        showsTranslation: showsTranslation,
                        isPlaying: player.isPlaying,
                        isScrubbing: isScrubbingProgress,
                        timelineAnchor: liveAnchor,
                        progressInteraction: progressInteraction,
                        onInterfaceInteraction: onInterfaceInteraction,
                        onUserInteractionChange: onUserInteractionChange
                    )
                } else {
                    plainLyricsContent(lyrics.plainText)
                }
            } else {
                Group {
                    if showsLoadingFeedback {
                        ProgressView("正在载入歌词")
                            .font(.body)
                            .tint(.white)
                            .foregroundStyle(.white)
                            .padding(.top, 24)
                            .accessibilityIdentifier("player.lyrics.loading")
                    } else {
                        Color.clear.accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, sharedSongHeaderInset)
            }
        }
        .opacity(contentReady ? 1 : 0)
        .allowsHitTesting(contentReady)
        .accessibilityHidden(!contentReady)
        .transaction(value: contentReady) { $0.animation = nil; $0.disablesAnimations = true }
        .overlay {
            // Controls stay hidden while the next track loads, so the placeholder still has to reveal them.
            if isInterfaceHidden, lyrics == nil, errorMessage == nil {
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { onInterfaceInteraction?() }
                    .accessibilityHidden(true)
            }
        }
        .task(id: NowPlayingLyricsLoadingRequest(trackID: song.id, isLoading: lyrics == nil && errorMessage == nil,
                                                isActive: isActive)) {
            guard isActive, lyrics == nil, errorMessage == nil else {
                loadingFeedback.reset()
                return
            }
            await loadingFeedback.waitToShow(for: song.id)
        }
    }

    private var showsLoadingFeedback: Bool {
        isActive && loadingFeedback.visibleTrackID == song.id
    }

    @ViewBuilder
    private func plainLyricsContent(_ plainText: String) -> some View {
        let topOverlay = max(0, sharedSongHeaderInset - lyricsContentSpacing)
        let topInset = presentation == .landscape
            ? max(sharedSongHeaderInset, LyricsViewportFade.plainTopFadeHeight)
            : topOverlay + Self.plainLyricsTopSpacing
        let baseBottomInset = isInterfaceHidden ? CGFloat(24) : appleMusicBottomOverlayHeight
        let bottomFadeAllowance: CGFloat = isInterfaceHidden || appleMusicBottomOverlayHeight <= 0.5
            ? LyricsViewportFade.plainHiddenBottomFadeHeight
            : LyricsViewportFade.plainShownBottomFadeHeight
        let bottomInset = isInterfaceHidden
            ? max(baseBottomInset, LyricsViewportFade.plainHiddenBottomFadeHeight)
            : baseBottomInset + bottomFadeAllowance
        let bottomIndicatorInset = presentation == .landscape ? bottomInset : baseBottomInset
        let horizontalBleed: CGFloat = presentation == .landscape ? NativeLyricsScrollView.horizontalBleed : 32
        let attributedText = Self.makePlainLyricsAttributedText(
            plainText,
            fontSize: plainLyricsFontSize * fontScale,
            lineSpacing: plainLyricsLineSpacing * fontScale,
            paragraphSpacing: plainLyricsParagraphSpacing * fontScale
        )
        PlainLyricsScrollContent(
            attributedText: attributedText,
            topInset: topInset,
            bottomInset: bottomInset,
            topIndicatorInset: topOverlay,
            bottomIndicatorInset: bottomIndicatorInset,
            horizontalBleed: horizontalBleed,
            isInterfaceHidden: isInterfaceHidden,
            onRevealInterface: onInterfaceInteraction
        )
        .padding(.horizontal, -horizontalBleed)
        .animation(
            NowPlayingInterfaceTransition.interfaceAnimation(
                isVisible: !isInterfaceHidden,
                reducesMotion: accessibilityReduceMotion
            ),
            value: isInterfaceHidden
        )
        .mask {
            GeometryReader { proxy in
                let height = max(proxy.size.height, 1)
                let fade = LyricsViewportFade(
                    height: height,
                    referenceHeight: max(height - appleMusicBottomOverlayHeight, 1),
                    shownReferenceHeight: max(height - appleMusicBottomOverlayHeight, 1),
                    topOverlayHeight: topOverlay,
                    isInterfaceHidden: isInterfaceHidden,
                    topFadeHeight: LyricsViewportFade.plainTopFadeHeight,
                    shownBottomFadeHeight: LyricsViewportFade.plainShownBottomFadeHeight,
                    hiddenBottomFadeHeight: LyricsViewportFade.plainHiddenBottomFadeHeight
                )
                let topStart = min(max(fade.topStart / height, 0), 1)
                let topEnd = min(max(fade.topEnd / height, topStart), 1)
                let bottomStart = min(max(fade.bottomStart / height, topEnd), 1)
                let bottomEnd = min(max(fade.bottomEnd / height, bottomStart), 1)
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .clear, location: topStart),
                        .init(color: .black, location: topEnd),
                        .init(color: .black, location: bottomStart),
                        .init(color: .clear, location: bottomEnd),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    static func makePlainLyricsAttributedText(
        _ text: String,
        fontSize: CGFloat,
        lineSpacing: CGFloat,
        paragraphSpacing: CGFloat
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.paragraphSpacing = paragraphSpacing
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byWordWrapping
        return NSAttributedString(
            string: text,
            attributes: [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .bold),
                .foregroundColor: NowPlayingVisualHierarchy.primaryUIColor,
                .paragraphStyle: paragraph
            ]
        )
    }

    private var appleMusicBottomOverlayHeight: CGFloat {
        if layout.hasSeparateControls { return bottomOverlayExtension }
        return switch presentation {
        case .portrait:
            max(0, layout.contentSize.height - 3 - layout.contentY(557))
                + bottomOverlayExtension + controlsOverflow
        case .landscape:
            50
        }
    }

    private var usesReferencePortraitLayout: Bool {
        presentation == .portrait
    }

    private var lyricsContentSpacing: CGFloat {
        guard presentation == .portrait else { return 0 }
        return usesReferencePortraitLayout ? 16 : 18
    }

    private var sharedSongHeaderInset: CGFloat {
        guard presentation == .portrait else {
            return 0
        }
        return NowPlayingSongHeader.topInset
            + NowPlayingSongHeader.referenceHeight
            + lyricsContentSpacing
    }

}

private struct NowPlayingLyricsLoadingRequest: Equatable {
    let trackID: String
    let isLoading: Bool
    let isActive: Bool
}

@MainActor @Observable final class NowPlayingLyricsLoadingFeedback {
    private(set) var visibleTrackID: String?

    func reset() { visibleTrackID = nil }

    func waitToShow(for trackID: String,
                    wait: () async throws -> Void = { try await Task.sleep(for: .seconds(3)) }) async {
        reset()
        do {
            try await wait()
            try Task.checkCancellation()
            visibleTrackID = trackID
        } catch { }
    }
}

struct LyricLineObserver: View {
    let lyrics: PlayerLyrics?
    let isActive: Bool
    let fallback: Int?
    @Binding var lineID: Int?
    @Binding var isScrubbing: Bool
    @Environment(PlayerState.self) private var player
    @Environment(NowPlayingProgressInteraction.self) private var progressInteraction: NowPlayingProgressInteraction?

    private var scrubbing: Bool {
        guard isActive else { return false }
        return progressInteraction?.isPressed == true
    }

    static func resolveLine(
        lyrics: PlayerLyrics,
        anchor: PlayerTimelineAnchor,
        progressInteraction: NowPlayingProgressInteraction?
    ) -> Int? {
        guard lyrics.isTimed else { return nil }
        let liveProgress = anchor.elapsed()
        if let interaction = progressInteraction {
            if let scrubbingTime = interaction.scrubbingProgress {
                return lyrics.activeLine(at: scrubbingTime)
            }
            if interaction.isAwaitingCommittedSeek(live: liveProgress) {
                return lyrics.activeLine(at: interaction.displayProgress(live: liveProgress))
            }
        }
        let headstart = anchor.rate > 0 ? AppleMusicLyricsMotionProfile.iOS26_6.animationHeadstart : 0
        return lyrics.activeLine(at: liveProgress + headstart)
    }

    private func resolvedLine(anchor: PlayerTimelineAnchor) -> Int? {
        guard isActive, let lyrics else { return fallback }
        return Self.resolveLine(
            lyrics: lyrics,
            anchor: anchor,
            progressInteraction: progressInteraction
        )
    }

    var body: some View {
        let anchor = isActive && lyrics?.isTimed == true ? player.presentedProgressTimeline : .zero
        let animatesLive = anchor.rate > 0 && !scrubbing

        Group {
            if animatesLive {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { _ in
                    let activeLine = resolvedLine(anchor: anchor)
                    Color.clear
                        .frame(width: 0, height: 0)
                        .onChange(of: activeLine, initial: true) { _, value in
                            if lineID != value { lineID = value }
                        }
                }
            } else {
                let activeLine = resolvedLine(anchor: anchor)
                Color.clear
                    .frame(width: 0, height: 0)
                    .onChange(of: activeLine, initial: true) { _, value in
                        if lineID != value { lineID = value }
                    }
            }
        }
        .accessibilityHidden(true)
        .onChange(of: scrubbing, initial: true) { _, value in
            if isScrubbing != value { isScrubbing = value }
        }
    }
}

private struct PlainLyricsScrollContent: UIViewRepresentable {
    let attributedText: NSAttributedString
    let topInset: CGFloat
    let bottomInset: CGFloat
    let topIndicatorInset: CGFloat
    let bottomIndicatorInset: CGFloat
    let horizontalBleed: CGFloat
    let isInterfaceHidden: Bool
    let onRevealInterface: (() -> Void)?

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var lastText: NSAttributedString?
        var hasAppliedInitialOffset = false
        var isInterfaceHidden = false
        var onRevealInterface: (() -> Void)?

        @objc func handleTap() {
            guard isInterfaceHidden else { return }
            onRevealInterface?()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            isInterfaceHidden
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isEditable = false
        view.isSelectable = true
        view.alwaysBounceVertical = true
        view.alwaysBounceHorizontal = false
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = true
        view.indicatorStyle = .white
        view.contentInsetAdjustmentBehavior = .never
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = false
        view.linkTextAttributes = [.foregroundColor: NowPlayingVisualHierarchy.primaryUIColor]
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.isInterfaceHidden = isInterfaceHidden
        coordinator.onRevealInterface = onRevealInterface

        if coordinator.lastText != attributedText {
            coordinator.lastText = attributedText
            view.attributedText = attributedText
            coordinator.hasAppliedInitialOffset = false
        }

        let textInset = UIEdgeInsets(top: 0, left: horizontalBleed, bottom: 0, right: horizontalBleed)
        if view.textContainerInset != textInset {
            view.textContainerInset = textInset
        }

        let contentInset = UIEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
        if view.contentInset != contentInset {
            view.contentInset = contentInset
        }

        let indicatorInset = UIEdgeInsets(top: topIndicatorInset, left: 0, bottom: bottomIndicatorInset, right: 0)
        if view.verticalScrollIndicatorInsets != indicatorInset {
            view.verticalScrollIndicatorInsets = indicatorInset
        }

        if !coordinator.hasAppliedInitialOffset {
            view.setContentOffset(CGPoint(x: 0, y: -topInset), animated: false)
            coordinator.hasAppliedInitialOffset = true
        }
    }
}
