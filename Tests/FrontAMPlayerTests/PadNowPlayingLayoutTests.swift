import SwiftUI
import Testing
@testable import FrontAMPlayer

@Suite("iPad Now Playing layout")
struct PadNowPlayingLayoutTests {
    @Test("Background snapshots preserve the active stage until the window becomes active")
    func snapshotRotation() {
        let landscape = NowPlayingViewport(size: CGSize(width: 1210, height: 782),
                                           safeAreaInsets: EdgeInsets(top: 32, leading: 0, bottom: 20, trailing: 0))
        let portrait = NowPlayingViewport(size: CGSize(width: 834, height: 1158), safeAreaInsets: EdgeInsets())
        for phase in [ScenePhase.inactive, .background] {
            #expect(portrait.resolved(phase: phase, lastActive: landscape) == landscape)
            #expect(landscape.resolved(phase: phase, lastActive: portrait) == portrait)
            #expect(portrait.resolved(phase: phase, lastActive: nil) == portrait)
        }
        #expect(portrait.resolved(phase: .active, lastActive: landscape) == portrait)
    }

    @Test("Returns nil for iPhone viewport")
    func iPhoneReturnsNil() {
        #expect(NowPlayingPadStage(size: CGSize(width: 402, height: 874)) == nil)
    }

    @Test("Landscape 11-inch and 13-inch iPad use constant column width and generous split proportions")
    func landscapeSplitProportions() {
        for size in [
            CGSize(width: 1158, height: 756),
            CGSize(width: 1194, height: 834),
            CGSize(width: 1366, height: 1024)
        ] {
            let stage = NowPlayingPadStage(size: size)
            #expect(stage != nil)
            if let stage {
                #expect(stage.allowsSplit)
                // Landscape invariant: player column width & artwork size stay identical between artwork and split pages.
                #expect(stage.playerColumnWidth(isSplit: false) == stage.playerColumnWidth(isSplit: true))
                #expect(stage.artworkSide(isSplit: false) == stage.artworkSide(isSplit: true))
                #expect(stage.artworkSide(isSplit: true) >= 380)
                #expect(stage.splitTotalWidth <= size.width)
                #expect(stage.immersiveLeftBleedWidth(leadingSafeArea: 0) > stage.playerColumnWidth(isSplit: true))
                #expect((38...54).contains(stage.lyricsPrimaryFontSize))
                if size.width == 1194 {
                    #expect(stage.controlsScale == 1)
                } else if size.width == 1366 {
                    #expect(stage.controlsScale > 1.1)
                }
            }
        }
    }

    @Test("Portrait iPad stays single-column with ~80% column width, proportional thumbnail, and centered transport rhythm")
    func portraitStaysSingleColumn() {
        for size in [CGSize(width: 756, height: 1158), CGSize(width: 834, height: 1210)] {
            let stage = NowPlayingPadStage(size: size)
            #expect(stage != nil)
            if let stage {
                #expect(!stage.allowsSplit)
                #expect(stage.portraitContentWidth <= size.width)
                #expect(stage.portraitContentWidth >= size.width * 0.76)
                #expect(stage.portraitContentWidth <= size.width * 0.84)
                #expect(stage.artworkSide(isSplit: false) == stage.portraitContentWidth)
                #expect((60...76).contains(stage.portraitCompactThumbnailSide))
                #expect(stage.lyricsPrimaryFontSize >= 42)
                #expect(stage.controlsScale == 1)
                // Transport row sits vertically centered between progress track (+66) and volume track (+48).
                let gaps = stage.portraitControlGaps
                let progressToTransport = 66 + gaps.afterProgress
                let transportToVolume = 48 + gaps.afterTransport
                #expect(abs(progressToTransport - transportToVolume) <= 1)
            }
        }
    }

    @Test("Portrait 13-inch iPad Pro stays single-column instead of splitting")
    func portrait13InchStaysSingleColumn() {
        let stage = NowPlayingPadStage(size: CGSize(width: 1024, height: 1366))
        #expect(stage != nil)
        if let stage {
            #expect(!stage.allowsSplit)
            #expect(stage.controlsScale == 1)
            #expect(stage.portraitContentWidth <= 1024)
            #expect(stage.artworkSide(isSplit: false) >= 750)
            #expect(stage.artworkSide(isSplit: false) <= 820)
        }
    }

    @Test("Short landscape and Stage Manager windows bound artwork height to prevent vertical overflow")
    func shortLandscapeAndStageManagerWindowsFitVertically() {
        for size in [CGSize(width: 860, height: 580), CGSize(width: 1133, height: 700)] {
            let stage = NowPlayingPadStage(size: size)
            #expect(stage != nil)
            if let stage {
                #expect(stage.allowsSplit)
                #expect(stage.artworkSide(isSplit: true) + 296 * stage.controlsScale <= size.height)
                #expect(stage.artworkSide(isSplit: false) + 296 * stage.controlsScale <= size.height)
                #expect(stage.splitTotalWidth <= size.width)
            }
        }

        let narrowShortStage = NowPlayingPadStage(size: CGSize(width: 760, height: 580))
        #expect(narrowShortStage != nil)
        if let narrowShortStage {
            #expect(!narrowShortStage.allowsSplit)
            #expect(narrowShortStage.controlsScale == 1)
        }
    }

    @Test("Ultra-wide Mac full-screen expands split columns and lyrics typography")
    func ultraWideMacFullScreen() {
        let size = CGSize(width: 1920, height: 1200)
        let stage = NowPlayingPadStage(size: size)
        #expect(stage != nil)
        if let stage {
            #expect(stage.allowsSplit)
            #expect(stage.splitTotalWidth > 1350)
            #expect(stage.splitTotalWidth < size.width * 0.85)
            #expect(stage.sidePanelWidth() <= stage.playerColumnWidth(isSplit: true) * 1.48 + 1)
            #expect(stage.artworkSide(isSplit: true) >= 590)
            #expect(stage.columnSpacing >= 85)
            #expect(stage.lyricsPrimaryFontSize >= 50)
            #expect(stage.controlsScale >= 1.35)
        }
    }

    @Test("Closing split panel anchors right panel coordinate while player column glides back to center")
    func landscapeSplitAnchorsSidePanelCoordinate() {
        for size in [
            CGSize(width: 860, height: 580),
            CGSize(width: 1158, height: 756),
            CGSize(width: 1194, height: 834),
            CGSize(width: 1366, height: 1024),
            CGSize(width: 1920, height: 1200)
        ] {
            let stage = NowPlayingPadStage(size: size)
            #expect(stage != nil)
            guard let stage else { continue }
            #expect(stage.allowsSplit)

            let centeredMinX = stage.playerColumnMinX(isSplit: false)
            let centeredWidth = stage.playerColumnWidth(isSplit: false)
            #expect(abs((centeredMinX + centeredWidth / 2) - size.width / 2) <= 1.0)

            let splitPlayerMinX = stage.playerColumnMinX(isSplit: true)
            let splitPlayerWidth = stage.playerColumnWidth(isSplit: true)
            #expect(splitPlayerWidth == centeredWidth)
            let sideMinX = stage.splitSidePanelMinX
            let sideWidth = stage.sidePanelWidth()

            #expect(splitPlayerMinX >= stage.horizontalMargin - 0.001)
            #expect(splitPlayerMinX < centeredMinX)
            #expect(abs(sideMinX - (splitPlayerMinX + splitPlayerWidth + stage.columnSpacing)) < 0.001)
            #expect(sideMinX + sideWidth <= size.width - stage.horizontalMargin + 0.001)
        }
    }

    @Test("One-item history flicks do not fight rubber-band bounce or yank backward past Continue Playing")
    @MainActor
    func oneItemHistoryStopsAvoidJumpOnStrongFlicks() {
        let stops = NowPlayingQueueList.Coordinator.HistoryStops(height: 112, readableHeight: 600)
        #expect(stops.rest == -112)
        #expect(stops.revealThreshold == -96)

        // Flicking hard down into 1-item history lets UIKit decelerate/bounce smoothly to rest.
        #expect(stops.releaseTarget(from: 0, at: -30, projected: -112, velocity: -2.5) == nil)
        // Rubber-banding past the top of 1-item history does not fight UIKit's native spring.
        #expect(stops.releaseTarget(from: 0, at: -125, projected: -112, velocity: -1.0) == nil)
        // Upward flick from Continue Playing with tiny negative touch jitter continues into queue.
        #expect(stops.releaseTarget(from: 0, at: -2, projected: 80, velocity: 1.4) == nil)
        // Exiting 1-item history after finger already crossed past Continue Playing does not yank back to 0.
        #expect(stops.releaseTarget(from: -112, at: 24, projected: 420, velocity: 2.5) == nil)
        // Exiting 1-item history while still inside history stops cleanly at Continue Playing.
        #expect(stops.releaseTarget(from: -112, at: -20, projected: 80, velocity: 1.5) == 0)
    }
}
