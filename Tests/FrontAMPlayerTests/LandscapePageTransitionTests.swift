import SwiftUI
import XCTest
@testable import FrontAMPlayer

@MainActor final class LandscapePageTransitionTests: XCTestCase {
    private let layout = ReferenceNowPlayingLayout(columnWidth: 380, height: 402)

    func testLyricsRiseFartherThanQueueAndOptionsStayNearVolumeRow() {
        let lyrics = NowPlayingPagePresentation(isVisible: false, page: .lyrics, phoneLandscape: true)
        let queue = NowPlayingPagePresentation(isVisible: false, page: .queue, phoneLandscape: true)
        let options = NowPlayingPagePresentation(isVisible: false, page: .lyrics, isLyricsAccessory: true, phoneLandscape: true)
        let rows = lyrics.verticalOffset(selection: .artwork, layout: layout)
        let list = queue.verticalOffset(selection: .artwork, layout: layout)
        let button = options.verticalOffset(selection: .artwork, layout: layout)
        XCTAssertGreaterThan(rows, list)
        XCTAssertGreaterThan(list, button)
        XCTAssertGreaterThan(button, 0)
        XCTAssertLessThan(button, layout.contentSize.height * 0.25)
    }

    func testTravelScalesWithHeightAndRespectsReducedMotion() {
        var lyrics = NowPlayingPagePresentation(isVisible: false, page: .lyrics, phoneLandscape: true)
        for height: CGFloat in [320, 375, 402, 440] {
            let viewport = ReferenceNowPlayingLayout(columnWidth: 360, height: height)
            XCTAssertEqual(lyrics.verticalOffset(selection: .artwork, layout: viewport), height * 0.85, accuracy: 0.001)
        }
        lyrics.animates = false
        XCTAssertEqual(lyrics.verticalOffset(selection: .artwork, layout: layout), 0)
    }

    func testDirectSwitchKeepsHeaderAndBothPagesAtRest() {
        for page in [NowPlayingPage.queue, .lyrics] {
            let layer = NowPlayingPagePresentation(isVisible: true, page: page, phoneLandscape: true)
            for selected in [NowPlayingPage.queue, .lyrics] {
                XCTAssertEqual(layer.verticalOffset(selection: selected, layout: layout), 0)
            }
        }
        let queue = LandscapeSongHeaderLayout(page: .queue, height: 402, rawPoints: 0)
        let lyrics = LandscapeSongHeaderLayout(page: .lyrics, height: 402, rawPoints: 0)
        XCTAssertEqual(queue.titleY, lyrics.titleY)
    }
}
