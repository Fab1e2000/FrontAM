import SwiftUI
import XCTest
@testable import FrontAMPlayer

@MainActor final class LyricLineObservationTests: XCTestCase {
    func testWholeHiddenTimedPageDoesNotReadUIKitTimelineInput() throws {
        let source = TestPlaybackSource()
        let player = PlayerState(source: source)
        let track = try XCTUnwrap(source.currentTrack)
        let lyrics = PlayerLyrics(lines: [.init(id: 7, time: 0, text: "First line")])
        struct Page: View {
            @Namespace var namespace
            let track: PlayerTrack
            let lyrics: PlayerLyrics
            let active: Bool
            var body: some View {
                NowPlayingLyricsPage(song: track, lyrics: lyrics, errorMessage: nil, isActive: active,
                                     artworkNamespace: namespace, showsSongHeader: false)
            }
        }
        func reads(_ active: Bool) -> Int {
            source.timelineReads = 0
            let renderer = ImageRenderer(content: Page(track: track, lyrics: lyrics, active: active)
                .environment(player).frame(width: 320, height: 480))
            XCTAssertNotNil(renderer.uiImage)
            return source.timelineReads
        }
        XCTAssertEqual(reads(false), 0)
        source.progress = 15
        XCTAssertGreaterThan(reads(true), 0)
    }

    func testProgressClockVisibilityFollowsInterpolatedOpacityAndParentActivity() {
        struct Probe: View {
            @Environment(\.playerVisualsActive) var active
            let report: (Bool) -> Void
            var body: some View {
                report(active)
                return Color.clear
            }
        }
        for (opacity, parent, expected) in [(0.0, true, false), (0.5, true, true), (1, true, true), (1, false, false)] {
            var activity: Bool?
            let renderer = ImageRenderer(content: Probe(report: { activity = $0 })
                .modifier(NowPlayingProgressOpacity(opacity: opacity))
                .environment(\.playerVisualsActive, parent).frame(width: 4, height: 4))
            XCTAssertNotNil(renderer.uiImage)
            XCTAssertEqual(activity, expected)
        }
    }

    func testScaleAnchorRemainsFiniteDuringZeroHeightLayout() {
        for height in [CGFloat.zero, -1, .infinity, .nan] {
            XCTAssertEqual(NowPlayingPagePresentation.scaleAnchor(top: 319.3, height: height), .center)
        }
        for height in [CGFloat(874), 402] {
            XCTAssertEqual(NowPlayingPagePresentation.scaleAnchor(top: 319.3, height: height),
                           UnitPoint(x: 0.5, y: 319.3 / height))
        }
    }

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
