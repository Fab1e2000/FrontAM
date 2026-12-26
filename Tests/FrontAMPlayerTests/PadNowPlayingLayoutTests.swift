import CoreGraphics
import Testing
@testable import FrontAMPlayer

@Suite("iPad Now Playing layout")
struct PadNowPlayingLayoutTests {
    @Test("Returns nil for iPhone viewport")
    func iPhoneReturnsNil() {
        #expect(NowPlayingPadStage(size: CGSize(width: 402, height: 874)) == nil)
    }

    @Test("Landscape 11-inch and 13-inch iPad use generous split proportions")
    func landscapeSplitProportions() {
        for size in [CGSize(width: 1194, height: 834), CGSize(width: 1366, height: 1024)] {
            let stage = NowPlayingPadStage(size: size)
            #expect(stage != nil)
            if let stage {
                #expect(stage.allowsSplit)
                #expect(stage.artworkSide(isSplit: true) >= 410)
                #expect(stage.splitTotalWidth <= size.width)
                #expect(stage.immersiveLeftBleedWidth(leadingSafeArea: 0) > stage.playerColumnWidth(isSplit: true))
                #expect((42...48).contains(stage.lyricsPrimaryFontSize))
                if size.width == 1194 {
                    #expect(stage.controlsScale == 1)
                } else if size.width == 1366 {
                    #expect(stage.controlsScale > 1.1)
                }
            }
        }
    }

    @Test("Portrait iPad stays single-column with large ~85% cover")
    func portraitStaysSingleColumn() {
        let stage = NowPlayingPadStage(size: CGSize(width: 834, height: 1210))
        #expect(stage != nil)
        if let stage {
            #expect(!stage.allowsSplit)
            #expect(stage.portraitContentWidth <= 834)
            #expect(stage.artworkSide(isSplit: false) >= 680)
            #expect(stage.lyricsPrimaryFontSize >= 40)
            #expect(stage.controlsScale == 1)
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
            #expect(stage.artworkSide(isSplit: false) <= 860)
        }
    }

    @Test("Short landscape and Stage Manager windows bound artwork height to prevent vertical overflow")
    func shortLandscapeAndStageManagerWindowsFitVertically() {
        for size in [CGSize(width: 860, height: 580), CGSize(width: 1133, height: 700)] {
            let stage = NowPlayingPadStage(size: size)
            #expect(stage != nil)
            if let stage {
                #expect(stage.allowsSplit)
                #expect(stage.artworkSide(isSplit: true) + 360 * stage.controlsScale <= size.height)
                #expect(stage.artworkSide(isSplit: false) + 360 * stage.controlsScale <= size.height)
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
            #expect(stage.sidePanelWidth() <= stage.playerColumnWidth(isSplit: true) * 1.25)
            #expect(stage.artworkSide(isSplit: true) >= 590)
            #expect(stage.columnSpacing >= 100)
            #expect(stage.lyricsPrimaryFontSize >= 50)
            #expect(stage.controlsScale >= 1.35)
        }
    }

    @Test("Closing split panel anchors right panel coordinate while player column glides back to center")
    func landscapeSplitAnchorsSidePanelCoordinate() {
        for size in [
            CGSize(width: 860, height: 580),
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
            #expect(abs((centeredMinX + centeredWidth / 2) - size.width / 2) < 0.001)

            let splitPlayerMinX = stage.playerColumnMinX(isSplit: true)
            let splitPlayerWidth = stage.playerColumnWidth(isSplit: true)
            let sideMinX = stage.splitSidePanelMinX
            let sideWidth = stage.sidePanelWidth()

            #expect(splitPlayerMinX >= stage.horizontalMargin - 0.001)
            #expect(splitPlayerMinX < centeredMinX)
            #expect(abs(sideMinX - (splitPlayerMinX + splitPlayerWidth + stage.columnSpacing)) < 0.001)
            #expect(sideMinX + sideWidth <= size.width - stage.horizontalMargin + 0.001)
        }
    }
}
