@testable import FrontAMPlayer
import SwiftUI
import Testing

@Suite("Immersive Now Playing artwork layout")
struct ImmersiveNowPlayingLayoutTests {
    private let portraitLayout = ReferenceNowPlayingLayout(contentSize: CGSize(width: 402, height: 778))
    private let standardArtworkFrame = CGRect(x: 0, y: 11, width: 338, height: 338)
    private let thumbnailFrame = CGRect(x: 0, y: -3, width: 72, height: 72)

    @Test("Non-immersive mode preserves standard frame, corner radius, shadow, and paused scale")
    func nonImmersivePreservesStandardBehavior() {
        let playing = NowPlayingImmersiveArtworkLayout.resolve(
            immersiveEnabled: false,
            hasSeparateControls: false,
            page: .artwork,
            isPlaying: true,
            layout: portraitLayout,
            screenTop: -84,
            horizontalPadding: 32,
            controlsOverflow: 0,
            standardFrame: standardArtworkFrame
        )
        #expect(playing.frame == standardArtworkFrame)
        #expect(playing.cornerRadius == 12)
        #expect(playing.bottomFadeStrength == 0)
        #expect(playing.playbackScale == 1)
        #expect(playing.showsShadow == true)
        #expect(playing.usesPopupTransitionTarget == true)

        let paused = NowPlayingImmersiveArtworkLayout.resolve(
            immersiveEnabled: false,
            hasSeparateControls: false,
            page: .artwork,
            isPlaying: false,
            layout: portraitLayout,
            screenTop: -84,
            horizontalPadding: 32,
            controlsOverflow: 0,
            standardFrame: standardArtworkFrame
        )
        #expect(paused.playbackScale == NowPlayingArtworkPage.pausedArtworkScale)
    }

    @Test("Immersive portrait artwork spans full bleed from screen top with soft bottom fade and no paused shrink")
    func immersivePortraitArtwork() {
        let paused = NowPlayingImmersiveArtworkLayout.resolve(
            immersiveEnabled: true,
            hasSeparateControls: false,
            page: .artwork,
            isPlaying: false,
            layout: portraitLayout,
            screenTop: -84,
            horizontalPadding: 32,
            controlsOverflow: 0,
            standardFrame: standardArtworkFrame
        )
        #expect(paused.frame.minX == -32)
        #expect(paused.frame.minY == -84)
        #expect(paused.frame.width == 402)
        #expect(paused.frame.height == portraitLayout.pageY(557) - (-84))
        #expect(paused.cornerRadius == 0)
        #expect(paused.bottomFadeStrength == 1)
        #expect(paused.playbackScale == 1)
        #expect(paused.showsShadow == false)
        #expect(paused.usesPopupTransitionTarget == false)

        let decodeSize = NowPlayingImmersiveArtworkLayout.fullBleedDecodeSize(
            layout: portraitLayout,
            screenTop: -84,
            horizontalPadding: 32,
            controlsOverflow: 0,
            fallbackSide: 338
        )
        #expect(decodeSize == CGSize(width: paused.frame.height, height: paused.frame.height))
    }

    @Test("Immersive portrait transitions to rounded unmasked thumbnail for lyrics and queue")
    func immersivePortraitLyricsAndQueueThumbnail() {
        for page in [NowPlayingPage.lyrics, .queue] {
            let resolved = NowPlayingImmersiveArtworkLayout.resolve(
                immersiveEnabled: true,
                hasSeparateControls: false,
                page: page,
                isPlaying: true,
                layout: portraitLayout,
                screenTop: -84,
                horizontalPadding: 32,
                controlsOverflow: 0,
                standardFrame: thumbnailFrame
            )
            #expect(resolved.frame == thumbnailFrame)
            #expect(resolved.cornerRadius == 12)
            #expect(resolved.bottomFadeStrength == 0)
            #expect(resolved.playbackScale == 1)
            #expect(resolved.showsShadow == false)
            #expect(resolved.usesPopupTransitionTarget == true)
        }
    }

    @Test("Landscape separate-controls layout stays untouched by portrait immersive resolver")
    func landscapeRemainsUntouchedByPortraitResolver() {
        let landscape = ReferenceNowPlayingLayout(columnWidth: 320, height: 402)
        let resolved = NowPlayingImmersiveArtworkLayout.resolve(
            immersiveEnabled: true,
            hasSeparateControls: true,
            page: .artwork,
            isPlaying: false,
            layout: landscape,
            screenTop: -22,
            horizontalPadding: 32,
            controlsOverflow: 0,
            standardFrame: standardArtworkFrame
        )
        #expect(resolved.frame == standardArtworkFrame)
        #expect(resolved.cornerRadius == 12)
        #expect(resolved.bottomFadeStrength == 0)
        #expect(resolved.playbackScale == NowPlayingArtworkPage.pausedArtworkScale)
        #expect(resolved.showsShadow == true)
    }

    @Test("Non-immersive landscape preserves floating rounded artwork and paused shrink")
    func nonImmersiveLandscapePreservesStandardBehavior() throws {
        let columns = try #require(NowPlayingColumns(size: CGSize(width: 750, height: 381)))
        let playing = NowPlayingLandscapeArtworkLayout.resolve(
            immersiveEnabled: false,
            isPlaying: true,
            columns: columns,
            viewportHeight: 402,
            leadingSafeArea: 62
        )
        #expect(playing.frame.minX == columns.inset)
        #expect(playing.frame.width == columns.contentWidth)
        #expect(playing.frame.height == columns.contentWidth)
        #expect(abs(playing.frame.midY - 201) < 0.01)
        #expect(playing.cornerRadius == 12)
        #expect(playing.horizontalFade == .none)
        #expect(playing.playbackScale == 1)
        #expect(playing.showsShadow == true)
        #expect(playing.fillsFrame == false)
        #expect(playing.usesPopupTransitionTarget == true)

        let paused = NowPlayingLandscapeArtworkLayout.resolve(
            immersiveEnabled: false,
            isPlaying: false,
            columns: columns,
            viewportHeight: 402,
            leadingSafeArea: 62
        )
        #expect(paused.playbackScale == 0.95)
    }

    @Test("Immersive landscape preserves 1:1 full height, centers visually, fades both sides, and keeps paused scale at 1")
    func immersiveLandscapeModernPhone() throws {
        let columns = try #require(NowPlayingColumns(size: CGSize(width: 750, height: 381)))
        let controlsMinX = columns.inset + columns.contentWidth + columns.spacing
        let visualCenterX = columns.inset + columns.contentWidth / 2
        let resolved = NowPlayingLandscapeArtworkLayout.resolve(
            immersiveEnabled: true,
            isPlaying: false,
            columns: columns,
            viewportHeight: 402,
            leadingSafeArea: 62
        )
        #expect(resolved.frame.minY == 0)
        #expect(resolved.frame.height == 402)
        #expect(resolved.frame.width == 402)
        #expect(resolved.frame.minX >= -62)
        #expect(resolved.frame.maxX <= controlsMinX + 0.01)
        #expect(abs(resolved.frame.midX - visualCenterX) < 1)
        #expect(resolved.cornerRadius == 0)
        #expect(resolved.horizontalFade.leadingFraction > 0)
        #expect(resolved.horizontalFade.trailingFraction > 0)
        #expect(resolved.playbackScale == 1)
        #expect(resolved.showsShadow == false)
        #expect(resolved.fillsFrame == true)
        #expect(resolved.usesPopupTransitionTarget == false)
    }

    @Test("Immersive landscape caps width before controls and omits leading fade when flush to bezel")
    func immersiveLandscapeNarrowBezelPhone() throws {
        let columns = try #require(NowPlayingColumns(size: CGSize(width: 667, height: 375)))
        let controlsMinX = columns.inset + columns.contentWidth + columns.spacing
        let resolved = NowPlayingLandscapeArtworkLayout.resolve(
            immersiveEnabled: true,
            isPlaying: true,
            columns: columns,
            viewportHeight: 375,
            leadingSafeArea: 0
        )
        #expect(resolved.frame.minX == 0)
        #expect(resolved.frame.maxX == controlsMinX)
        #expect(resolved.frame.height == 375)
        #expect(resolved.horizontalFade.leadingFraction == 0)
        #expect(resolved.horizontalFade.trailingFraction > 0)
    }
}
