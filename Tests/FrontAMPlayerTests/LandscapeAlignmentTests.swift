import SwiftUI
import XCTest
@testable import FrontAMPlayer

@MainActor final class LandscapeAlignmentTests: XCTestCase {
    func testColumnEdgesAndControlAxes() throws {
        for size in [CGSize(width: 568, height: 320), CGSize(width: 750, height: 402),
                     CGSize(width: 812, height: 375), CGSize(width: 844, height: 390),
                     CGSize(width: 956, height: 440)] {
            let columns = try XCTUnwrap(NowPlayingColumns(size: size))
            let width = columns.controlsWidth
            let layout = ReferenceNowPlayingLayout(columnWidth: width, height: size.height)
            let transport = layout.transportCenters(width: width)
            let selector = layout.selectorCenters(width: width)
            XCTAssertEqual(columns.controlsMinX + width, size.width, accuracy: 0.001)
            XCTAssertEqual(columns.controlsMinX - columns.artworkMaxX, columns.spacing, accuracy: 0.001)
            XCTAssertEqual(transport.play, width / 2)
            XCTAssertEqual(selector.output, transport.play)
            XCTAssertEqual(layout.centerX, transport.play, accuracy: 0.001)
            XCTAssertEqual(transport.previous + transport.next, width, accuracy: 0.001)
            XCTAssertEqual(selector.lyrics + selector.queue, width, accuracy: 0.001)
            XCTAssertEqual(selector.lyrics, 22)
            XCTAssertGreaterThan(transport.previous, selector.lyrics)
            for playing in [true, false] {
                let cover = NowPlayingLandscapeArtworkLayout.resolve(
                    immersiveEnabled: false, isPlaying: playing, columns: columns, viewportHeight: size.height
                )
                XCTAssertEqual(cover.frame.midX, columns.artworkCenterX)
                XCTAssertEqual(cover.frame.midY, size.height / 2)
                XCTAssertEqual(cover.frame.maxX, columns.artworkMaxX)
            }
        }
    }

    func testRowsStayAlignedAcrossPages() {
        for height: CGFloat in [320, 375, 390, 402, 440] {
            let rows = LandscapePlayerRows(height: height)
            XCTAssertEqual(rows.progressControlY - 10.5, 0.38 * height, accuracy: 0.001)
            XCTAssertEqual(rows.transportY - rows.progressY, rows.volumeY - rows.transportY, accuracy: 0.001)
            XCTAssertEqual(rows.transportY, 0.525 * height, accuracy: 0.001)
            XCTAssertEqual(rows.selectorY, 0.85 * height)
            for page in [NowPlayingPage.artwork, .lyrics, .queue] {
                let header = LandscapeSongHeaderLayout(page: page, height: height, rawPoints: 0)
                XCTAssertEqual(header.titleY, height * (page == .artwork ? 0.245 : 0.185))
                XCTAssertEqual(header.queueBottom, height - rows.bottomInset, accuracy: 0.001)
                XCTAssertEqual(header.collapseDistance + LandscapeSongHeaderLayout.queueTop,
                               rows.lyricsTop, accuracy: 0.001)
            }
        }
    }
}
