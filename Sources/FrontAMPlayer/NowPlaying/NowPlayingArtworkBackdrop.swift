import SwiftUI
import UIKit

struct NowPlayingArtworkBackdrop: View {
    let artworkURL: URL?
    var trackID: String? = nil
    let handoff: PlayerVisualHandoff?
    let nextArtworkURL: URL?
    var isPlaying: Bool = true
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
        handoff: PlayerVisualHandoff? = nil,
        nextArtworkURL: URL? = nil,
        isPlaying: Bool = true,
        ignoresSafeArea: Bool = true,
        onFrameChange: ((CGRect) -> Void)? = nil,
        onPaletteChange: ((NowPlayingBackdropPalette?) -> Void)? = nil
    ) {
        self.artworkURL = artworkURL
        self.trackID = trackID
        self.handoff = handoff
        self.nextArtworkURL = nextArtworkURL
        self.isPlaying = isPlaying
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
        visualsActive && scenePhase == .active
    }

    private var animatesGradient: Bool {
        canPrepare && isPlaying && !accessibilityReduceMotion
    }

    private var crossfadesTracks: Bool {
        canPrepare && !accessibilityReduceMotion
    }

    private var displayedPalette: NowPlayingBackdropPalette? {
        if renderedTrackID != trackID {
            let cached = artworkURL.flatMap { NowPlayingBackdropCache.shared.cached(for: $0) }
            if cached != nil || artworkURL == nil || handoff != nil { return cached }
        }
        return palette
    }

    var body: some View {
        let currentRequest = canPrepare ? BackdropRequestID(url: artworkURL, trackID: trackID) : nil
        let nextRequest = canPrepare && nextArtworkURL != artworkURL ? nextArtworkURL : nil
        GeometryReader { proxy in
            ZStack {
                Color.black

                if let displayedPalette {
                    mesh(for: displayedPalette)
                        .transition(.opacity)
                }
                if let handoff, handoff.outgoingTrack.coverURL != artworkURL {
                    HandoffOutgoingLayer(handoff: handoff) {
                        if let outgoingPalette = handoff.outgoingTrack.coverURL.flatMap({ NowPlayingBackdropCache.shared.cached(for: $0) }) {
                            mesh(for: outgoingPalette)
                        } else {
                            Color.black
                        }
                    }
                }
            }
            .animation(crossfadesTracks && hasDisplayedPalette && handoff == nil ? .easeInOut(duration: 0.6) : nil,
                       value: displayedPalette)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .background { if let geometry { PlayerMenuAnchor(location: geometry.backdropAnchor) } }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(NowPlayingContentCoordinateSpace.name))
            } action: {
                onFrameChange?($0)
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
        NowPlayingMeshBackdrop(palette: palette, animates: animatesGradient, reduceMotion: accessibilityReduceMotion)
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
    let reduceMotion: Bool

    @State private var isDrifting = false

    var body: some View {
        MeshGradient(
            width: NowPlayingBackdropPalette.columns,
            height: NowPlayingBackdropPalette.rows,
            points: points,
            colors: palette.swatches.map(\.color)
        )
        .animation(driftAnimation, value: isDrifting)
        .onAppear { isDrifting = animates }
        .onChange(of: animates) { _, enabled in isDrifting = enabled }
    }

    private var driftAnimation: Animation? {
        guard !reduceMotion else { return nil }
        return animates
            ? .easeInOut(duration: 24).repeatForever(autoreverses: true)
            : .easeInOut(duration: 1.2)
    }

    private var points: [SIMD2<Float>] {
        let drift = isDrifting
        let seed = palette.seed
        func direction(_ bit: UInt64) -> Float { (seed >> bit) & 1 == 0 ? -1 : 1 }

        let topX = drift ? 0.5 + 0.09 * direction(1) : 0.5
        let leftY = drift ? 0.5 + 0.08 * direction(3) : 0.5
        let centerX = drift ? 0.5 + 0.09 * direction(5) : 0.5
        let centerY = drift ? 0.5 + 0.08 * direction(7) : 0.5
        let rightY = drift ? 0.5 + 0.08 * direction(9) : 0.5
        let bottomX = drift ? 0.5 + 0.09 * direction(11) : 0.5

        return [
            SIMD2<Float>(0, 0), SIMD2<Float>(topX, 0), SIMD2<Float>(1, 0),
            SIMD2<Float>(0, leftY), SIMD2<Float>(centerX, centerY), SIMD2<Float>(1, rightY),
            SIMD2<Float>(0, 1), SIMD2<Float>(bottomX, 1), SIMD2<Float>(1, 1),
        ]
    }
}
