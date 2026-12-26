import SwiftUI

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
    var artworkSide: CGFloat {
        return min(width(338), max(170, contentY(490) - contentY(112) - 22))
    }

    var informationCenterY: CGFloat { contentY(501) }

    // Portrait controls express their coordinates relative to a 32-point inset.
    init(columnWidth: CGFloat, height: CGFloat) {
        contentSize = CGSize(width: columnWidth + 64, height: height)
        hasSeparateControls = true
    }

    init(contentSize: CGSize = CGSize(width: 402, height: 778)) {
        self.contentSize = contentSize
    }

    func width(_ value: CGFloat) -> CGFloat { value * horizontalScale }
    func contentY(_ screenY: CGFloat) -> CGFloat { (screenY - 62) * verticalScale }
    func pageY(_ screenY: CGFloat) -> CGFloat { contentY(screenY) - 22 }
    func visiblePageHeight(_ height: CGFloat, topExtension: CGFloat = 0) -> CGFloat {
        hasSeparateControls ? height : min(height, max(0, pageY(557) + topExtension))
    }
    func controlsY(_ screenY: CGFloat) -> CGFloat {
        contentY(screenY) - (contentSize.height - 3 - NowPlayingBottomControls.overlayHeight)
    }
    func x(_ screenX: CGFloat) -> CGFloat { width(screenX) - 32 }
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
        let bottomY = layout.pageY(557) - controlsOverflow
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
        let controlsMinX = columns.inset + columns.contentWidth + columns.spacing
        let availableWidth = max(0, controlsMinX - screenLeftX)
        let width = min(fullHeight, availableWidth)
        let visualCenterX = columns.inset + columns.contentWidth / 2
        let rawMinX = visualCenterX - width / 2
        let minX = min(max(screenLeftX, rawMinX), controlsMinX - width)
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
    let size: CGSize

    init?(size: CGSize) {
        guard size.width >= 680, size.height >= 580 else { return nil }
        self.size = size
    }

    var allowsSplit: Bool {
        size.width >= 860 && size.width > size.height
    }

    func artworkSide(isSplit: Bool) -> CGFloat {
        if !allowsSplit {
            return min(size.width - max(112, size.width * 0.15), size.height * 0.59, 860)
        }
        let maxHeightFitted = max(140, size.height - 360 * controlsScale)
        if isSplit {
            return min(size.height * 0.50, size.width * 0.37, maxHeightFitted, 680)
        }
        return min(size.height * 0.52, size.width * 0.44, maxHeightFitted, 700)
    }

    var controlsScale: CGFloat {
        guard allowsSplit else { return 1 }
        let raw = min(size.width / 1194, size.height / 834)
        return min(max(raw, 1), 1.40)
    }

    func playerColumnWidth(isSplit: Bool) -> CGFloat {
        max(300, artworkSide(isSplit: isSplit))
    }

    var portraitContentWidth: CGFloat {
        playerColumnWidth(isSplit: false)
    }

    var columnSpacing: CGFloat {
        min(120, max(48, size.width * 0.062))
    }

    var horizontalMargin: CGFloat {
        min(140, max(44, size.width * 0.055))
    }

    func sidePanelWidth() -> CGFloat {
        let left = playerColumnWidth(isSplit: true)
        let available = size.width - left - columnSpacing - horizontalMargin * 2
        let balancedMax = min(740, max(560, (left * 1.22).rounded()))
        return min(balancedMax, max(380, available))
    }

    var lyricsPrimaryFontSize: CGFloat {
        let target: CGFloat
        if allowsSplit {
            target = min(size.height * 0.050, sidePanelWidth() * 0.075)
        } else {
            target = min(size.height * 0.036, portraitContentWidth * 0.062)
        }
        return min(max(target.rounded(), allowsSplit ? 42 : 40), 54)
    }

    var lyricsFontScale: CGFloat {
        lyricsPrimaryFontSize / CGFloat(AppleMusicLyricsTypographyProfile.iOS26_6.primaryFontSize)
    }

    var splitTotalWidth: CGFloat {
        playerColumnWidth(isSplit: true) + columnSpacing + sidePanelWidth()
    }

    var splitContentMinX: CGFloat {
        max(horizontalMargin, (size.width - splitTotalWidth) / 2)
    }

    func playerColumnMinX(isSplit: Bool) -> CGFloat {
        if allowsSplit && isSplit {
            return splitContentMinX
        }
        return (size.width - playerColumnWidth(isSplit: false)) / 2
    }

    var splitSidePanelMinX: CGFloat {
        splitContentMinX + playerColumnWidth(isSplit: true) + columnSpacing
    }

    func immersiveLeftBleedWidth(leadingSafeArea: CGFloat) -> CGFloat {
        max(0, leadingSafeArea) + horizontalMargin + playerColumnWidth(isSplit: true) + columnSpacing * 0.85
    }
}

struct NowPlayingColumns {
    static let lyricsTopFraction: CGFloat = 0.28
    static let lyricsMidpointFraction = (0.5 - lyricsTopFraction) / (1 - lyricsTopFraction)
    let inset: CGFloat
    let spacing: CGFloat
    let contentWidth: CGFloat
    let controlsWidth: CGFloat

    init?(size: CGSize) {
        guard size.width > size.height, NowPlayingPadStage(size: size) == nil else { return nil }
        inset = 8
        spacing = 40
        let available = max(0, size.width - inset)
        contentWidth = max(0, min(size.height * 0.85, available * 0.435))
        controlsWidth = max(0, available - spacing - contentWidth)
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

    var nowPlayingLayout: ReferenceNowPlayingLayout {
        get { self[NowPlayingLayoutKey.self] }
        set { self[NowPlayingLayoutKey.self] = newValue }
    }
}
