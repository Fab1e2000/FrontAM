import SwiftUI
import XCTest
@testable import FrontAMPlayer

@MainActor final class LyricLineObservationTests: XCTestCase {
    func testOnlyVisibleTimedLyricsReadThePlaybackClock() {
        let source = TestPlaybackSource()
        source.isPlaying = true
        let player = PlayerState(source: source)
        let timed = PlayerLyrics(lines: [.init(id: 7, time: 0, text: "First line")])

        func clockReads(for lyrics: PlayerLyrics?, active: Bool) -> Int {
            source.timelineReads = 0
            let observer = LyricLineObserver(lyrics: lyrics, isActive: active, fallback: nil,
                                             lineID: .constant(nil), isScrubbing: .constant(false))
            let renderer = ImageRenderer(content: observer.environment(player).frame(width: 8, height: 8))
            XCTAssertNotNil(renderer.uiImage)
            return source.timelineReads
        }

        XCTAssertGreaterThan(clockReads(for: timed, active: true), 0)
        XCTAssertEqual(clockReads(for: timed, active: false), 0, "Hidden lyrics")
        XCTAssertEqual(clockReads(for: .init(plainText: "Untimed"), active: true), 0, "Plain lyrics")
        XCTAssertEqual(clockReads(for: nil, active: true), 0, "Lyrics still loading")
    }
}
