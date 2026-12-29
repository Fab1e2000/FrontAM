import FrontAMCore
import SwiftUI
import UIKit

struct NowPlayingArtworkBackdrop: View {
    let artworkURL: URL?
    var trackID: String? = nil
    let nextArtworkURL: URL?
    var showsLyrics: Bool = false
    var pausesAmbientMotion: Bool = false
    var ignoresSafeArea = true
    var onFrameChange: ((CGRect) -> Void)? = nil
    var onPaletteChange: ((NowPlayingBackdropPalette?) -> Void)? = nil

    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerServices.self) private var services: PlayerServices?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.playerVisualsActive) private var visualsActive
    @State private var palette: NowPlayingBackdropPalette?
    @State private var renderedTrackID: String?
    @State private var hasDisplayedPalette = false

    init(
        artworkURL: URL?,
        trackID: String? = nil,
        nextArtworkURL: URL? = nil,
        showsLyrics: Bool = false,
        pausesAmbientMotion: Bool = false,
        ignoresSafeArea: Bool = true,
        onFrameChange: ((CGRect) -> Void)? = nil,
        onPaletteChange: ((NowPlayingBackdropPalette?) -> Void)? = nil
    ) {
        self.artworkURL = artworkURL
        self.trackID = trackID
        self.nextArtworkURL = nextArtworkURL
        self.showsLyrics = showsLyrics
        self.pausesAmbientMotion = pausesAmbientMotion
        _renderedTrackID = State(initialValue: trackID)
        self.ignoresSafeArea = ignoresSafeArea
        self.onFrameChange = onFrameChange
        self.onPaletteChange = onPaletteChange
        _palette = State(initialValue: artworkURL.flatMap {
            NowPlayingBackdropCache.shared.cached(for: $0)
        })
    }

    private struct BackdropRequestID: Equatable {
        let url: URL?
        let trackID: String?
    }

    private var canPrepare: Bool {
        visualsActive && scenePhase != .background
    }

    private var animatesGradient: Bool {
        visualsActive && scenePhase == .active && !accessibilityReduceMotion
    }

    private var crossfadesTracks: Bool {
        canPrepare && !accessibilityReduceMotion
    }

    private var displayedPalette: NowPlayingBackdropPalette? {
        if renderedTrackID != trackID {
            let cached = artworkURL.flatMap { NowPlayingBackdropCache.shared.cached(for: $0) }
            if cached != nil || artworkURL == nil { return cached }
        }
        return palette
    }

    var body: some View {
        let currentRequest = canPrepare ? BackdropRequestID(url: artworkURL, trackID: trackID) : nil
        let nextRequest = canPrepare && nextArtworkURL != artworkURL ? nextArtworkURL : nil
        GeometryReader { proxy in
            let backdrop = ignoresSafeArea
                ? NowPlayingRotationTransition.backdropFrame(for: proxy.size)
                : CGRect(origin: .zero, size: proxy.size)
            ZStack {
                Color.black

                if let displayedPalette {
                    mesh(for: displayedPalette)
                        .transition(.opacity)
                }
            }
            .animation(crossfadesTracks && hasDisplayedPalette ? .easeInOut(duration: 0.6) : nil,
                       value: displayedPalette)
            .frame(width: backdrop.width, height: backdrop.height)
            .position(x: backdrop.midX, y: backdrop.midY)
            .background {
                Color.clear
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .background { if let geometry { PlayerMenuAnchor(location: geometry.backdropAnchor) } }
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named(NowPlayingContentCoordinateSpace.name))
                    } action: {
                        onFrameChange?($0)
                    }
            }
        }
        .ignoresSafeArea(edges: ignoresSafeArea ? .all : [])
        .accessibilityHidden(true)
        .onChange(of: displayedPalette, initial: true) { _, newValue in
            if newValue != nil { hasDisplayedPalette = true }
            onPaletteChange?(newValue)
        }
        .task(id: currentRequest) {
            guard let currentRequest else { return }
            guard let artworkURL = currentRequest.url else {
                if currentRequest.trackID == nil || renderedTrackID != currentRequest.trackID {
                    palette = nil
                }
                return
            }
            let nextPalette = await loadPalette(for: artworkURL)
            guard !Task.isCancelled else { return }
            if nextPalette == nil, currentRequest.trackID != nil, renderedTrackID == currentRequest.trackID { return }
            renderedTrackID = currentRequest.trackID
            palette = nextPalette
        }
        .task(id: nextRequest) {
            if let nextRequest {
                _ = await loadPalette(for: nextRequest)
            }
        }
    }

    private func mesh(for palette: NowPlayingBackdropPalette) -> some View {
        NowPlayingMeshBackdrop(palette: palette, animates: animatesGradient,
                               pausesMotion: pausesAmbientMotion,
                               showsLyrics: showsLyrics)
    }

    private func loadPalette(for url: URL) async -> NowPlayingBackdropPalette? {
        let cache = NowPlayingBackdropCache.shared
        let artwork = services?.artwork
        let request = PlayerArtworkRequest(url: url, pixelWidth: 240, pixelHeight: 240)
        return await cache.prepare(for: url) {
            try? await artwork?.load(request)
        }
    }
}

private struct NowPlayingMeshBackdrop: View {
    let palette: NowPlayingBackdropPalette
    let animates: Bool
    var pausesMotion: Bool = false
    let showsLyrics: Bool

    private static let modeTransitionDuration: TimeInterval = 0.55

    @State private var clock = PausableAnimationClock()
    @State private var transitionFromMix: Float
    @State private var transitionTargetMix: Float
    @State private var transitionStartElapsed: TimeInterval?

    init(palette: NowPlayingBackdropPalette, animates: Bool, pausesMotion: Bool = false, showsLyrics: Bool) {
        self.palette = palette
        self.animates = animates
        self.pausesMotion = pausesMotion
        self.showsLyrics = showsLyrics
        let initial: Float = showsLyrics ? 1 : 0
        _transitionFromMix = State(initialValue: initial)
        _transitionTargetMix = State(initialValue: initial)
        _transitionStartElapsed = State(initialValue: nil)
    }

    private var runsTimeline: Bool {
        animates && !pausesMotion
    }

    private func currentLyricsMix(at elapsed: TimeInterval) -> Float {
        guard animates, let start = transitionStartElapsed else {
            return showsLyrics ? 1 : 0
        }
        let progress = Float(min(max((elapsed - start) / Self.modeTransitionDuration, 0), 1))
        let eased = progress * progress * (3 - 2 * progress)
        return transitionFromMix + (transitionTargetMix - transitionFromMix) * eased
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !runsTimeline)) { tick in
            let elapsed = clock.elapsed(at: tick.date)
            let lyricsMix = currentLyricsMix(at: elapsed)
            MeshGradient(
                width: NowPlayingBackdropPalette.meshWidth,
                height: NowPlayingBackdropPalette.meshHeight,
                points: NowPlayingBackdropPalette.points,
                colors: palette.frame(at: elapsed, lyricsMix: lyricsMix).map(\.color)
            )
        }
        .onAppear { clock.setActive(runsTimeline) }
        .onChange(of: runsTimeline) { _, running in
            clock.setActive(running)
        }
        .onChange(of: animates) { _, active in
            if !active {
                let snapped: Float = showsLyrics ? 1 : 0
                transitionFromMix = snapped
                transitionTargetMix = snapped
                transitionStartElapsed = nil
            }
        }
        .onChange(of: showsLyrics) { _, nextShowsLyrics in
            let target: Float = nextShowsLyrics ? 1 : 0
            guard animates else {
                transitionFromMix = target
                transitionTargetMix = target
                transitionStartElapsed = nil
                return
            }
            let now = clock.elapsed(at: .now)
            transitionFromMix = currentLyricsMix(at: now)
            transitionTargetMix = target
            transitionStartElapsed = now
        }
        .onDisappear { clock.setActive(false) }
    }
}
