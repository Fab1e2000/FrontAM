import SwiftUI

nonisolated struct NowPlayingViewport: Equatable {
    let size: CGSize
    let safeAreaInsets: EdgeInsets

    // iPadOS can propose the opposite orientation for a background snapshot.
    func resolved(phase: ScenePhase, lastActive: Self?) -> Self {
        phase == .active ? self : lastActive ?? self
    }
}

nonisolated enum NowPlayingContentCoordinateSpace {
    static let name = "NowPlayingContent"
}

@Observable
final class NowPlayingGeometry {
    var backdropFrame: CGRect = .zero
    var palette: NowPlayingBackdropPalette?
    var presentationColorScheme: ColorScheme {
        palette?.menuScheme(at: CGPoint(x: 0.5, y: 0.5)) ?? .dark
    }

    func scheme(at point: CGPoint) -> ColorScheme {
        guard let palette, backdropFrame.width > 0, backdropFrame.height > 0 else { return .dark }
        return palette.menuScheme(at: CGPoint(x: (point.x - backdropFrame.minX) / backdropFrame.width,
                                              y: (point.y - backdropFrame.minY) / backdropFrame.height))
    }

    let backdropAnchor = PlayerMenuAnchor.Location()

    @MainActor func menuScheme(at source: UIView?) -> ColorScheme {
        guard let source, let surface = backdropAnchor.view, source.window != nil,
              source.window === surface.window, surface.bounds.width > 0, surface.bounds.height > 0,
              let palette else { return .dark }
        let center = CGPoint(x: source.bounds.midX, y: source.bounds.midY)
        let point = surface.convert(center, from: source)
        return palette.menuScheme(at: CGPoint(x: (point.x - surface.bounds.minX) / surface.bounds.width,
                                              y: (point.y - surface.bounds.minY) / surface.bounds.height))
    }
}

struct PlayerMenuAnchor: UIViewRepresentable {
    final class Location { weak var view: UIView? }
    let location: Location

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { location.view = view }
}

struct ReferenceNowPlayingLayout {
    var contentSize = CGSize(width: 402, height: 778)
    var hasSeparateControls = false
    var horizontalScale: CGFloat { contentSize.width / 402 }
    var verticalScale: CGFloat { contentSize.height / 778 }
    static let horizontalInset: CGFloat = 32
    static let bottomInset: CGFloat = 3
    static let actionSpacing: CGFloat = 4.25
    static let actionWidth: CGFloat = 2 * 44 + actionSpacing
    static let actionOverhang: CGFloat = 6

    // Keep the original 402 × 778 portrait projection, including its optical offsets.
    var centerX: CGFloat { contentSize.width / 2 - Self.horizontalInset }
    var referenceSpan: CGFloat { width(402 - 2 * Self.horizontalInset) }
    var transportOffset: CGFloat { width(106.75) }
    var selectorOffset: CGFloat { width(114) }
    static let selectorEdgeCenter: CGFloat = 44 / 2

    func selectorCenters(width: CGFloat) -> (lyrics: CGFloat, output: CGFloat, queue: CGFloat) {
        let center = width / 2
        let offset = hasSeparateControls ? center - Self.selectorEdgeCenter : selectorOffset
        return (center - offset, center, center + offset)
    }

    func transportCenters(width: CGFloat) -> (previous: CGFloat, play: CGFloat, next: CGFloat) {
        let center = width / 2
        return (center - transportOffset, center, center + transportOffset)
    }
    var actionsCenterX: CGFloat {
        x(402 - Self.horizontalInset + Self.actionOverhang - Self.actionWidth / 2)
    }

    static let progressY: CGFloat = 560.5
    static let timeOffset: CGFloat = 10.5
    static let volumeY: CGFloat = 744.5
    var progressControlY: CGFloat { controlsY(Self.progressY + Self.timeOffset) }
    var transportY: CGFloat { controlsY((Self.progressY + Self.volumeY) / 2) }
    var volumeControlY: CGFloat { controlsY(Self.volumeY) }
    var selectorY: CGFloat { controlsY(Self.volumeY + 51.5) }
    var contentLimitY: CGFloat { contentY(Self.progressY - 3.5) }
    var pageLimitY: CGFloat { contentLimitY - NowPlayingDismissalHandleLayout.height }
    var artworkTop: CGFloat { pageY(95) }
    var artworkSide: CGFloat {
        return min(referenceSpan, max(170, contentY(490) - contentY(112) - 22))
    }

    var informationCenterY: CGFloat {
        let referenceBottom: CGFloat = 95 + 402 - 2 * Self.horizontalInset
        return contentY((referenceBottom + Self.progressY) / 2 + 4.25)
    }

    // Portrait controls express their coordinates relative to a 32-point inset.
    init(columnWidth: CGFloat, height: CGFloat) {
        contentSize = CGSize(width: columnWidth + 2 * Self.horizontalInset, height: height)
        hasSeparateControls = true
    }

    init(contentSize: CGSize = CGSize(width: 402, height: 778)) {
        self.contentSize = contentSize
    }

    func width(_ value: CGFloat) -> CGFloat { value * horizontalScale }
    func contentY(_ screenY: CGFloat) -> CGFloat { (screenY - 62) * verticalScale }
    func pageY(_ screenY: CGFloat) -> CGFloat { contentY(screenY) - NowPlayingDismissalHandleLayout.height }
    func visiblePageHeight(_ height: CGFloat, topExtension: CGFloat = 0) -> CGFloat {
        hasSeparateControls ? height : min(height, max(0, pageLimitY + topExtension))
    }
    func controlsY(_ screenY: CGFloat) -> CGFloat {
        contentY(screenY) - (contentSize.height - Self.bottomInset - NowPlayingBottomControls.overlayHeight)
    }
    func x(_ screenX: CGFloat) -> CGFloat { width(screenX) - Self.horizontalInset }
}

struct NowPlayingImmersiveArtworkLayout: Equatable, Sendable {
    let frame: CGRect
    let cornerRadius: CGFloat
    let bottomFadeStrength: Double
    let playbackScale: CGFloat
    let showsShadow: Bool
    let usesPopupTransitionTarget: Bool

    static func fullBleedFrame(
        layout: ReferenceNowPlayingLayout,
        screenTop: CGFloat,
        horizontalPadding: CGFloat,
        controlsOverflow: CGFloat
    ) -> CGRect {
        let bottomY = layout.pageLimitY - controlsOverflow
        let width = layout.contentSize.width
        let height = max(width, bottomY - screenTop)
        return CGRect(x: -horizontalPadding, y: screenTop, width: width, height: height)
    }

    static func fullBleedDecodeSize(
        layout: ReferenceNowPlayingLayout,
        screenTop: CGFloat,
        horizontalPadding: CGFloat,
        controlsOverflow: CGFloat,
        fallbackSide: CGFloat = 0
    ) -> CGSize? {
        let frame = fullBleedFrame(
            layout: layout,
            screenTop: screenTop,
            horizontalPadding: horizontalPadding,
            controlsOverflow: controlsOverflow
        )
        let maxSide = max(frame.width, frame.height, fallbackSide)
        return maxSide > 0 ? CGSize(width: maxSide, height: maxSide) : nil
    }

    static func resolve(
        immersiveEnabled: Bool,
        hasSeparateControls: Bool,
        page: NowPlayingPage,
        isPlaying: Bool,
        layout: ReferenceNowPlayingLayout,
        screenTop: CGFloat,
        horizontalPadding: CGFloat,
        controlsOverflow: CGFloat,
        standardFrame: CGRect
    ) -> Self {
        let usesImmersiveArtwork = immersiveEnabled && !hasSeparateControls && page == .artwork
        if usesImmersiveArtwork {
            return Self(
                frame: fullBleedFrame(
                    layout: layout,
                    screenTop: screenTop,
                    horizontalPadding: horizontalPadding,
                    controlsOverflow: controlsOverflow
                ),
                cornerRadius: 0,
                bottomFadeStrength: 1,
                playbackScale: 1,
                showsShadow: false,
                usesPopupTransitionTarget: false
            )
        }
        return Self(
            frame: standardFrame,
            cornerRadius: 12,
            bottomFadeStrength: 0,
            playbackScale: page == .artwork && !isPlaying ? NowPlayingArtworkPage.pausedArtworkScale : 1,
            showsShadow: page == .artwork,
            usesPopupTransitionTarget: true
        )
    }
}

struct NowPlayingLandscapeArtworkLayout: Equatable, Sendable {
    struct HorizontalFade: Equatable, Sendable {
        let leadingFraction: Double
        let trailingFraction: Double

        static let none = Self(leadingFraction: 0, trailingFraction: 0)

        var isActive: Bool { leadingFraction > 0 || trailingFraction > 0 }
    }

    let frame: CGRect
    let cornerRadius: CGFloat
    let horizontalFade: HorizontalFade
    let playbackScale: CGFloat
    let showsShadow: Bool
    let fillsFrame: Bool
    let usesPopupTransitionTarget: Bool

    static func resolve(
        immersiveEnabled: Bool,
        isPlaying: Bool,
        columns: NowPlayingColumns,
        viewportHeight: CGFloat,
        leadingSafeArea: CGFloat = 0,
        topSafeArea: CGFloat = 0
    ) -> Self {
        let standardFrame = CGRect(
            x: columns.inset,
            y: (viewportHeight - columns.contentWidth) / 2,
            width: columns.contentWidth,
            height: columns.contentWidth
        )
        guard immersiveEnabled else {
            return Self(
                frame: standardFrame,
                cornerRadius: 12,
                horizontalFade: .none,
                playbackScale: isPlaying ? 1 : 0.95,
                showsShadow: true,
                fillsFrame: false,
                usesPopupTransitionTarget: true
            )
        }

        let safeLeading = max(0, leadingSafeArea)
        let safeTop = max(0, topSafeArea)
        let fullHeight = max(0, viewportHeight + safeTop)
        let screenLeftX = -safeLeading
        let availableWidth = max(0, columns.controlsMinX - screenLeftX)
        let width = min(fullHeight, availableWidth)
        let visualCenterX = columns.artworkCenterX
        let rawMinX = visualCenterX - width / 2
        let minX = min(max(screenLeftX, rawMinX), columns.controlsMinX - width)
        let fadesLeading = minX > screenLeftX + 0.5 || safeLeading > 0
        let fade = HorizontalFade(
            leadingFraction: fadesLeading ? 0.17 : 0,
            trailingFraction: 0.24
        )
        return Self(
            frame: CGRect(x: minX, y: -safeTop, width: width, height: fullHeight),
            cornerRadius: 0,
            horizontalFade: fade,
            playbackScale: 1,
            showsShadow: false,
            fillsFrame: true,
            usesPopupTransitionTarget: false
        )
    }
}

struct NowPlayingPadStage {
    static let pausedArtworkScale: CGFloat = 0.76
    static let dismissalHandleWidth: CGFloat = 60

    let size: CGSize

    init?(size: CGSize) {
        guard size.width >= 680, size.height >= 580 else { return nil }
        self.size = size
    }

    var allowsSplit: Bool {
        size.width >= 860 && size.width > size.height
    }

    var controlsScale: CGFloat {
        guard allowsSplit else { return 1 }
        let raw = min(size.width / 1194, size.height / 834)
        return min(max(raw, 1), 1.40)
    }

    var horizontalMargin: CGFloat {
        if allowsSplit {
            return min(84, max(32, (size.width * 0.038).rounded()))
        }
        return min(140, max(56, (size.width * 0.103).rounded()))
    }

    var portraitContentWidth: CGFloat {
        min(max(300, size.width - horizontalMargin * 2), 820)
    }

    var portraitCompactThumbnailSide: CGFloat {
        min(76, max(60, (portraitContentWidth * 0.12).rounded()))
    }

    private var landscapeColumnWidth: CGFloat {
        let byWidth = (size.width * 0.388).rounded()
        let byHeight = (size.height * 0.64).rounded()
        return min(max(300, min(byWidth, byHeight)), 620)
    }

    /// Landscape uses the exact same artwork size in single-column and split-column so switching
    /// pages glides horizontally without stretching or compressing controls.
    func artworkSide(isSplit: Bool) -> CGFloat {
        if !allowsSplit {
            return min(portraitContentWidth, (size.height * 0.56).rounded())
        }
        let maxHeightFitted = max(140, size.height - (296 * controlsScale).rounded())
        return min(landscapeColumnWidth, (size.height * 0.545).rounded(), maxHeightFitted, 620)
    }

    func playerColumnWidth(isSplit: Bool) -> CGFloat {
        allowsSplit ? landscapeColumnWidth : portraitContentWidth
    }

    var columnSpacing: CGFloat {
        min(104, max(44, (size.width * 0.054).rounded()))
    }

    func sidePanelWidth() -> CGFloat {
        let left = playerColumnWidth(isSplit: true)
        let available = size.width - left - columnSpacing - horizontalMargin * 2
        let balancedMax = min(840, max(620, (left * 1.48).rounded()))
        return min(balancedMax, max(360, available))
    }

    var lyricsPrimaryFontSize: CGFloat {
        let target: CGFloat
        if allowsSplit {
            target = min(size.height * 0.056, sidePanelWidth() * 0.072)
            return min(max(target.rounded(), 38), 54)
        } else {
            target = min(size.height * 0.040, portraitContentWidth * 0.074)
            return min(max(target.rounded(), 42), 56)
        }
    }

    var lyricsFontScale: CGFloat {
        lyricsPrimaryFontSize / CGFloat(AppleMusicLyricsTypographyProfile.iOS26_6.primaryFontSize)
    }

    var splitTotalWidth: CGFloat {
        playerColumnWidth(isSplit: true) + columnSpacing + sidePanelWidth()
    }

    var splitContentMinX: CGFloat {
        max(horizontalMargin, ((size.width - splitTotalWidth) / 2).rounded())
    }

    var splitTrailingMargin: CGFloat {
        max(horizontalMargin, size.width - (splitContentMinX + splitTotalWidth))
    }

    func playerColumnMinX(isSplit: Bool) -> CGFloat {
        if allowsSplit && isSplit {
            return splitContentMinX
        }
        return ((size.width - playerColumnWidth(isSplit: false)) / 2).rounded()
    }

    var splitSidePanelMinX: CGFloat {
        splitContentMinX + playerColumnWidth(isSplit: true) + columnSpacing
    }

    /// Vertical gaps that place the 5-button transport row strictly centered between
    /// the progress track and volume track in portrait.
    var portraitControlGaps: (afterProgress: CGFloat, afterTransport: CGFloat, afterVolume: CGFloat) {
        let centerGap = min(104, max(68, (size.height * 0.085).rounded()))
        let afterProgress = max(6, centerGap - 66)
        let afterTransport = max(14, centerGap - 48)
        let afterVolume = max(12, min(28, (size.height * 0.022).rounded()))
        return (afterProgress, afterTransport, afterVolume)
    }

    /// Vertical gaps that keep the 5-button transport row centered between the progress track
    /// and volume track in landscape.
    var landscapeControlGaps: (afterProgress: CGFloat, afterTransport: CGFloat) {
        let s = controlsScale
        let centerGap = min(76 * s, max(52 * s, (size.height * 0.078).rounded()))
        let afterProgress = max(0, (centerGap - 34 - 28 * s).rounded())
        let afterTransport = max(4, (centerGap - 48 * s).rounded())
        return (afterProgress, afterTransport)
    }

    func immersiveLeftBleedWidth(leadingSafeArea: CGFloat) -> CGFloat {
        max(0, leadingSafeArea) + splitContentMinX + playerColumnWidth(isSplit: true) + columnSpacing * 0.85
    }
}

struct LandscapePlayerRows {
    let height: CGFloat
    var progressY: CGFloat { height * 0.38 }
    var volumeY: CGFloat { height * 0.67 }
    var transportY: CGFloat { (progressY + volumeY) / 2 }
    var progressControlY: CGFloat { progressY + ReferenceNowPlayingLayout.timeOffset }
    var selectorY: CGFloat { height * 0.85 }
    var contentBottom: CGFloat { height * 0.78 }
    var bottomInset: CGFloat { height - contentBottom }
    var lyricsTop: CGFloat { height * NowPlayingColumns.lyricsTopFraction }
}

struct NowPlayingColumns {
    static let lyricsTopFraction: CGFloat = 0.28
    static let lyricsMidpointFraction = (0.5 - lyricsTopFraction) / (1 - lyricsTopFraction)
    let inset: CGFloat
    let spacing: CGFloat
    let contentWidth: CGFloat
    let controlsWidth: CGFloat
    var artworkCenterX: CGFloat { inset + contentWidth / 2 }
    var artworkMaxX: CGFloat { inset + contentWidth }
    var controlsMinX: CGFloat { artworkMaxX + spacing }

    init?(size: CGSize) {
        guard size.width > size.height, NowPlayingPadStage(size: size) == nil else { return nil }
        inset = 8
        spacing = 40
        let available = max(0, size.width - inset)
        contentWidth = max(0, min(size.height * 0.85, available * 0.435))
        controlsWidth = max(0, available - spacing - contentWidth)
    }
}

enum NowPlayingRotationTransition {
    static let duration: TimeInterval = 0.35
    static let controlsHideDuration: TimeInterval = 0.18
    static let controlsShowDuration: TimeInterval = 0.22
    static let controlsShowDelay: TimeInterval = 0.08
    static let pageControlsFadeDuration: TimeInterval = 0.16
    static let artworkHeaderHideDuration: TimeInterval = 0.12
    static let artworkHeaderShowDuration: TimeInterval = 0.16
    static let artworkHeaderShowDelay: TimeInterval = 0.12

    static func geometryAnimation(
        duration: TimeInterval = duration,
        curve: UIView.AnimationCurve = .easeInOut,
        reducesMotion: Bool
    ) -> Animation? {
        guard !reducesMotion, duration > 0 else { return nil }
        return switch curve {
        case .linear: .linear(duration: duration)
        case .easeIn: .easeIn(duration: duration)
        case .easeOut: .easeOut(duration: duration)
        case .easeInOut: .easeInOut(duration: duration)
        @unknown default: .easeInOut(duration: duration)
        }
    }

    static func controlsOpacityAnimation(
        isPageChange: Bool,
        isShowing: Bool = false,
        reducesMotion: Bool
    ) -> Animation? {
        guard !reducesMotion else { return nil }
        if isPageChange {
            return .easeInOut(duration: pageControlsFadeDuration)
        }
        return isShowing
            ? .easeInOut(duration: controlsShowDuration).delay(controlsShowDelay)
            : .easeInOut(duration: controlsHideDuration)
    }

    static func artworkHeaderOpacityAnimation(isShowing: Bool, reducesMotion: Bool) -> Animation? {
        guard !reducesMotion else { return nil }
        return isShowing
            ? .easeInOut(duration: artworkHeaderShowDuration).delay(artworkHeaderShowDelay)
            : .easeInOut(duration: artworkHeaderHideDuration)
    }

    static let backdropRotationBleed: CGFloat = 128

    static func backdropFrame(for viewportSize: CGSize) -> CGRect {
        let maxSide = max(viewportSize.width, viewportSize.height)
        guard maxSide > 0 else { return .zero }
        let side = maxSide + backdropRotationBleed * 2
        return CGRect(x: -backdropRotationBleed, y: -backdropRotationBleed, width: side, height: side)
    }

    @MainActor
    static func fallbackPortraitArtworkFrame(
        layout: ReferenceNowPlayingLayout,
        controlsOverflow: CGFloat = 0
    ) -> CGRect {
        let side = NowPlayingArtworkPage.artworkSide(
            layout: layout,
            textScale: 1,
            controlsOverflow: controlsOverflow
        )
        let containerWidth = max(0, layout.contentSize.width - 2 * ReferenceNowPlayingLayout.horizontalInset)
        return CGRect(
            x: (containerWidth - side) / 2,
            y: layout.artworkTop,
            width: side,
            height: side
        )
    }

    static func preservedQueueOffset(
        previousOffset: CGFloat,
        previousHeaderHeight: CGFloat,
        newHeaderHeight: CGFloat,
        restTolerance: CGFloat
    ) -> CGFloat {
        guard previousOffset > restTolerance else { return 0 }
        guard previousHeaderHeight > 0 else { return max(0, previousOffset) }
        if previousOffset >= previousHeaderHeight - restTolerance {
            return max(newHeaderHeight, previousOffset + (newHeaderHeight - previousHeaderHeight))
        }
        return min(newHeaderHeight, max(0, previousOffset * (newHeaderHeight / previousHeaderHeight)))
    }
}

struct PhonePlayerStageLayout: Equatable, Sendable {
    let isLandscape: Bool
    let viewportSize: CGSize
    let portraitOrigin: CGPoint
    let portraitBottomInset: CGFloat
    let columnMinX: CGFloat
    let columnWidth: CGFloat
    let lyricsFrame: CGRect
    let queueFrame: CGRect
    let lyricsOptionsFrame: CGRect
    let artworkDetailsFrame: CGRect
    let controlsBottomOffset: CGFloat
    let dismissalTop: CGFloat

    init(viewportSize: CGSize, layout: ReferenceNowPlayingLayout, columns: NowPlayingColumns?) {
        self.viewportSize = viewportSize
        let portraitTop = NowPlayingDismissalHandleLayout.height
        let portraitBottom = ReferenceNowPlayingLayout.bottomInset
        let portraitSpan = min(viewportSize.width, layout.contentSize.width)
        let portraitInsetX = (viewportSize.width - portraitSpan) / 2 + ReferenceNowPlayingLayout.horizontalInset
        let portraitWidth = max(0, portraitSpan - 2 * ReferenceNowPlayingLayout.horizontalInset)
        let portraitHeight = max(0, viewportSize.height - portraitTop - portraitBottom)

        portraitOrigin = CGPoint(x: portraitInsetX, y: portraitTop)
        portraitBottomInset = portraitBottom

        if let columns {
            let rows = LandscapePlayerRows(height: viewportSize.height)
            isLandscape = true
            columnMinX = columns.controlsMinX
            columnWidth = columns.controlsWidth
            lyricsFrame = CGRect(
                x: columns.controlsMinX,
                y: rows.lyricsTop,
                width: columns.controlsWidth,
                height: max(0, viewportSize.height - rows.lyricsTop)
            )
            queueFrame = CGRect(
                x: columns.controlsMinX,
                y: LandscapeSongHeaderLayout.queueTop,
                width: columns.controlsWidth,
                height: max(0, viewportSize.height - LandscapeSongHeaderLayout.queueTop - rows.bottomInset)
            )
            lyricsOptionsFrame = CGRect(
                x: columns.controlsMinX,
                y: 0,
                width: columns.controlsWidth,
                height: rows.contentBottom
            )
            artworkDetailsFrame = CGRect(
                x: columns.controlsMinX,
                y: portraitTop,
                width: columns.controlsWidth,
                height: max(0, viewportSize.height - portraitTop)
            )
            controlsBottomOffset = 0
            dismissalTop = 11
        } else {
            isLandscape = false
            columnMinX = portraitInsetX
            columnWidth = portraitWidth
            let portraitRect = CGRect(x: portraitInsetX, y: portraitTop, width: portraitWidth, height: portraitHeight)
            lyricsFrame = portraitRect
            queueFrame = portraitRect
            lyricsOptionsFrame = portraitRect
            artworkDetailsFrame = portraitRect
            controlsBottomOffset = portraitBottom
            dismissalTop = 0
        }
    }
}

@MainActor
final class NowPlayingRotationCoordinator {
    private(set) var transitionDuration: TimeInterval = NowPlayingRotationTransition.duration
    private(set) var transitionCurve: UIView.AnimationCurve = .easeInOut

    func recordTransition(duration: TimeInterval, curve: UIView.AnimationCurve) {
        guard duration > 0 else { return }
        transitionDuration = duration
        transitionCurve = curve
    }

    func geometryAnimation(reducesMotion: Bool) -> Animation? {
        NowPlayingRotationTransition.geometryAnimation(
            duration: transitionDuration,
            curve: transitionCurve,
            reducesMotion: reducesMotion
        )
    }
}

struct NowPlayingRotationObserver: UIViewControllerRepresentable {
    let coordinator: NowPlayingRotationCoordinator

    func makeUIViewController(context: Context) -> ObserverViewController {
        let controller = ObserverViewController()
        controller.coordinator = coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: ObserverViewController, context: Context) {
        uiViewController.coordinator = coordinator
    }

    final class ObserverViewController: UIViewController {
        weak var coordinator: NowPlayingRotationCoordinator?

        override func loadView() {
            let view = UIView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
            view.accessibilityElementsHidden = true
            self.view = view
        }

        override func viewWillTransition(
            to size: CGSize,
            with transitionCoordinator: any UIViewControllerTransitionCoordinator
        ) {
            super.viewWillTransition(to: size, with: transitionCoordinator)
            let duration = transitionCoordinator.isAnimated ? transitionCoordinator.transitionDuration : 0
            coordinator?.recordTransition(duration: duration, curve: transitionCoordinator.completionCurve)
        }
    }
}

enum NowPlayingDismissalHandleLayout {
    static let height: CGFloat = 22
    static let touchHeight: CGFloat = 44
    static let capsuleHeight: CGFloat = 3.8

    static func capsuleTop(in layout: ReferenceNowPlayingLayout) -> CGFloat { layout.contentY(69) }
}

private struct NowPlayingLayoutKey: EnvironmentKey {
    static let defaultValue = ReferenceNowPlayingLayout()
}

extension EnvironmentValues {
    @Entry var playerVisualsActive = true
    @Entry public var playerVolumeHUDRefreshID = 0
    @Entry public var playerArtworkTransitionTargetVisible = true
    @Entry var nowPlayingControlsOverflow: CGFloat = 0
    @Entry var nowPlayingControlScale: CGFloat = 1
    @Entry var nowPlayingRotationAnimation: Animation? = nil

    var nowPlayingLayout: ReferenceNowPlayingLayout {
        get { self[NowPlayingLayoutKey.self] }
        set { self[NowPlayingLayoutKey.self] = newValue }
    }
}
