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
        }
    }
}
