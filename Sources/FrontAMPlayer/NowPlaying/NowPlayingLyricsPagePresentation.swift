// Player presentation for the MeloX-derived components (GPL-3.0).
import SwiftUI

struct NowPlayingPagePresentation: ViewModifier {
    @Environment(\.nowPlayingLayout) private var layout
    let isVisible: Bool
    let page: NowPlayingPage
    var selectedPage: NowPlayingPage? = nil
    var change: NowPlayingPageChange? = nil
    var animates = true
    var clipsAboveControls = true
    var usesVerticalSlide = true
    var isLyricsAccessory = false
    var phoneLandscape = false

    func verticalOffset(selection: NowPlayingPage, layout: ReferenceNowPlayingLayout) -> CGFloat {
        guard usesVerticalSlide else { return 0 }
        if phoneLandscape {
            guard animates, selection == .artwork else { return 0 }
            let height = layout.contentSize.height
            if isLyricsAccessory { return height * 0.14 }
            return height * (page == .lyrics ? 0.85 : 0.60)
        }
        if selection == .artwork { return 470 * layout.verticalScale }
        // Park only the hidden lyric rows below their resting position after the queue settles.
        guard selection == .queue, page == .lyrics, !isLyricsAccessory,
              !layout.hasSeparateControls, change == nil, animates else { return 0 }
        return 156 * layout.verticalScale
    }

    static func scaleAnchor(top: CGFloat, height: CGFloat) -> UnitPoint {
        guard height > 0, height.isFinite, top.isFinite else { return .center }
        let fraction = top / height
        return fraction.isFinite ? UnitPoint(x: 0.5, y: fraction) : .center
    }

    func body(content: Content) -> some View {
        let selection = selectedPage ?? (isVisible ? page : .artwork)
        let direct = change.map {
            NowPlayingPageTransition.isDirectLyricsQueueTransition(from: $0.source, to: $0.destination)
        } ?? false
        let hiddenScale: CGFloat = if phoneLandscape {
            isLyricsAccessory ? 1 : 0.95
        } else if usesVerticalSlide {
            selection == .artwork && change == nil ? 0.95 : 0.9
        } else {
            // Avoid scaling live Gaussian-blurred iPad lyric cells during crossfade so unfocused rows
            // never shimmer or force per-frame offscreen re-rasterization.
            page == .lyrics ? 1 : 0.98
        }
        let spatialAnimation: Animation? = if !animates {
            nil
        } else if phoneLandscape && !direct {
            NowPlayingPageTransition.animation.delay(isVisible && page == .lyrics && !isLyricsAccessory ? 0.06 : 0)
        } else if !usesVerticalSlide {
            isVisible
                ? (direct ? .smooth(duration: 0.28) : .smooth(duration: 0.30).delay(0.05))
                : .smooth(duration: 0.24)
        } else if direct {
            isVisible
                ? .interpolatingSpring(mass: 1, stiffness: 447, damping: 42.13).delay(0.069)
                : .timingCurve(0.35, 0, 0.18, 1, duration: 0.31)
        } else {
            selection == .artwork
                ? NowPlayingPageTransition.animation
                : NowPlayingPageTransition.motion.artworkCollapse.animation
        }
        let opacityAnimation: Animation? = if !animates {
            nil
        } else if phoneLandscape && !direct {
            if isVisible {
                Animation.easeInOut(duration: 0.22).delay(page == .queue ? 0.09 : (isLyricsAccessory ? 0.12 : 0.16))
            } else {
                Animation.easeInOut(duration: 0.16)
            }
        } else if !usesVerticalSlide {
            isVisible
                ? (direct ? .easeInOut(duration: 0.20) : .easeInOut(duration: 0.24).delay(0.05))
                : .easeInOut(duration: 0.16)
        } else if isVisible {
            direct ? .easeInOut(duration: 0.205).delay(0.055)
                : (page == .queue ? .easeInOut(duration: 0.301).delay(0.105)
                                  : .easeInOut(duration: 0.246).delay(0.167))
        } else {
            direct ? .easeInOut(duration: 0.18)
                : (page == .queue ? .easeInOut(duration: 0.17)
                                  : .easeOut(duration: 0.22))
        }
        GeometryReader { proxy in
            let topExtension = page == .queue ? NowPlayingSongHeader.lift : 0
            let anchor = usesVerticalSlide
                ? Self.scaleAnchor(top: layout.pageY(319.3) + topExtension, height: proxy.size.height)
                : .center
            let yOffset = verticalOffset(selection: selection, layout: layout)
            // Allow the two lyric buttons to travel with the controls below the lyric viewport.
            let slidesWithControls = isLyricsAccessory && isVisible && change == nil
            let clipHeight = clipsAboveControls && !slidesWithControls
                ? layout.visiblePageHeight(proxy.size.height, topExtension: topExtension)
                : proxy.size.height
            Color.clear
                .frame(width: proxy.size.width, height: clipHeight)
                .overlay(alignment: .top) {
                    content
                        .scaleEffect(isVisible ? 1 : hiddenScale, anchor: anchor)
                        .offset(y: yOffset)
                        .animation(spatialAnimation, value: usesVerticalSlide ? selection : (isVisible ? page : .artwork))
                        .opacity(isVisible ? 1 : 0)
                        .animation(opacityAnimation, value: isVisible)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .clipped()
        }
        .transaction { $0.animation = nil }
    }
}

struct NowPlayingPageChange {
    let id = UUID()
    let source: NowPlayingPage
    let destination: NowPlayingPage
    // Lyrics keep their artwork geometry when the queue cover is offscreen.
    let stationaryArtworkPage: NowPlayingPage?

    var matchesQueueAndArtwork: Bool {
        (source == .queue && destination == .artwork)
            || (source == .artwork && destination == .queue)
    }

    static let stationaryFade = Animation.easeInOut(duration: 0.18)

    static func resolveStationaryArtworkPage(
        from source: NowPlayingPage,
        to destination: NowPlayingPage,
        queueArtworkOffscreen: Bool
    ) -> NowPlayingPage? {
        queueArtworkOffscreen && NowPlayingPageTransition.isDirectLyricsQueueTransition(from: source, to: destination)
            ? .lyrics : nil
    }
}
