import SwiftUI
import XCTest
@testable import FrontAMPlayer

@MainActor final class PortraitPageTransitionTests: XCTestCase {
    func testLyricsRiseFromQueueWithoutChangingArtworkOrWideTransitions() {
        var lyrics = NowPlayingPagePresentation(isVisible: false, page: .lyrics)
        let layout = ReferenceNowPlayingLayout()
        let start = lyrics.verticalOffset(selection: .queue, layout: layout)
        XCTAssertGreaterThan(start, 0)
        XCTAssertLessThan(start, lyrics.verticalOffset(selection: .artwork, layout: layout))
        XCTAssertEqual(lyrics.verticalOffset(selection: .lyrics, layout: layout), 0)
        XCTAssertEqual(lyrics.verticalOffset(selection: .artwork, layout: layout), 470)
        lyrics.usesVerticalSlide = false
        XCTAssertEqual(lyrics.verticalOffset(selection: .queue, layout: layout), 0)
    }

    func testTranslationFollowsArtworkSlideButNotQueueRowMotion() {
        let layout = ReferenceNowPlayingLayout()
        var lyrics = NowPlayingPagePresentation(isVisible: false, page: .lyrics)
        var button = lyrics
        button.isLyricsAccessory = true
        XCTAssertEqual(button.verticalOffset(selection: .artwork, layout: layout),
                       lyrics.verticalOffset(selection: .artwork, layout: layout))
        XCTAssertEqual(button.verticalOffset(selection: .queue, layout: layout), 0)
        lyrics.animates = false
        XCTAssertEqual(lyrics.verticalOffset(selection: .queue, layout: layout), 0)
    }

    func testCollapsedQueueUsesStationaryLyricsHeader() {
        let header = QueueHeaderOffset()
        header.viewportHeight = 470
        func target() -> NowPlayingPage? {
            NowPlayingPageChange.resolveStationaryArtworkPage(
                from: .queue, to: .lyrics, queueArtworkOffscreen: header.isArtworkOffscreen
            )
        }
        XCTAssertNil(target())
        header.rawPoints = -NowPlayingQueuePage.songHeaderHeight
        XCTAssertEqual(target(), .lyrics)
        header.rawPoints = -200
        XCTAssertEqual(target(), .lyrics)
    }
}
