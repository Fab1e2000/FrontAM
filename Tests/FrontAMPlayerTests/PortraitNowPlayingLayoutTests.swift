@testable import FrontAMPlayer
import SwiftUI
import Testing

@MainActor
struct PortraitNowPlayingLayoutTests {
    @Test func iPhone17PortraitMatchesReference() {
        let layout = ReferenceNowPlayingLayout(contentSize: CGSize(width: 402, height: 778))
        let left = ReferenceNowPlayingLayout.horizontalInset
        let pageTop = 62 + NowPlayingDismissalHandleLayout.height
        let overlayTop = 62 + layout.contentSize.height - ReferenceNowPlayingLayout.bottomInset
            - NowPlayingBottomControls.overlayHeight
        #expect(left == 32)
        #expect(left + layout.centerX == 201)
        #expect(layout.artworkTop + pageTop == 95)
        #expect(layout.artworkSide == 338)
        #expect(layout.referenceSpan == layout.artworkSide)
        #expect(layout.informationCenterY + 62 == 501)
        #expect(layout.actionsCenterX + left == 329.875)
        #expect(layout.actionsCenterX + ReferenceNowPlayingLayout.actionWidth / 2
            == layout.referenceSpan + ReferenceNowPlayingLayout.actionOverhang)
        #expect(NowPlayingSongHeader.referenceHeight == 72)
        #expect(pageTop + NowPlayingSongHeader.sharedTopInset == 81)
        #expect(layout.pageLimitY + pageTop == 557)
        #expect(overlayTop + layout.progressControlY - ReferenceNowPlayingLayout.timeOffset == 560.5)
        #expect(overlayTop + layout.transportY == 652.5)
        #expect(overlayTop + layout.volumeControlY == 744.5)
        #expect(overlayTop + layout.selectorY == 796)
        #expect(layout.transportOffset == 106.75)
        #expect(layout.selectorOffset == 114)
    }

    @Test(arguments: [CGSize(width: 375, height: 647), CGSize(width: 390, height: 763),
                      CGSize(width: 402, height: 778), CGSize(width: 440, height: 860)])
    func preservesPhoneProjection(size: CGSize) {
        let layout = ReferenceNowPlayingLayout(contentSize: size)
        let progress = layout.progressControlY - ReferenceNowPlayingLayout.timeOffset * layout.verticalScale
        let primaryGap = layout.transportY - progress
        #expect(abs(primaryGap - (layout.volumeControlY - layout.transportY)) < 0.001)
        #expect(primaryGap > layout.selectorY - layout.volumeControlY)
        #expect(abs(layout.centerX - layout.transportOffset - layout.x(94.25)) < 0.001)
        #expect(abs(layout.centerX + layout.transportOffset - layout.x(307.75)) < 0.001)
        #expect(abs(layout.centerX - layout.selectorOffset - layout.x(87)) < 0.001)
        #expect(abs(layout.centerX + layout.selectorOffset - layout.x(315)) < 0.001)
        #expect(layout.artworkSide <= layout.referenceSpan)
        #expect(layout.visiblePageHeight(size.height) == layout.pageLimitY)
        #expect(layout.informationCenterY == layout.contentY(501))
    }
}
