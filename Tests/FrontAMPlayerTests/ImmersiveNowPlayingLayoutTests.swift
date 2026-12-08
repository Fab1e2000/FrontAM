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
        }
    }

    @Test("Landscape separate-controls layout stays untouched when immersive mode is enabled")
    func landscapeRemainsUntouched() {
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
}
