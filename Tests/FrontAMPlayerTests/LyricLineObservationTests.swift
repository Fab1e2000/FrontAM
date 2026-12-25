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

    func testResolveLineImmediatelyReflectsBackgroundPlaybackProgress() {
        let lyrics = PlayerLyrics(lines: [
            .init(id: 1, time: 0, text: "Line 1"),
            .init(id: 2, time: 10, text: "Line 2"),
            .init(id: 3, time: 25, text: "Line 3"),
        ])
        let now = ProcessInfo.processInfo.systemUptime
        let playingAnchor = PlayerTimelineAnchor(
            baseElapsed: 2,
            hostTimestamp: now - 24,
            rate: 1,
            duration: 180
        )
        XCTAssertEqual(
            LyricLineObserver.resolveLine(lyrics: lyrics, anchor: playingAnchor, progressInteraction: nil),
            3
        )
        let pausedAnchor = PlayerTimelineAnchor(
            baseElapsed: 12,
            hostTimestamp: now - 30,
            rate: 0,
            duration: 180
        )
        XCTAssertEqual(
            LyricLineObserver.resolveLine(lyrics: lyrics, anchor: pausedAnchor, progressInteraction: nil),
            2
        )
    }

    func testCommittedSeekClearsWhenLiveCatchesUpAndAfterTimeout() async throws {
        let interaction = NowPlayingProgressInteraction()
        interaction.commitSeek(to: 42, timeout: .milliseconds(80))

        XCTAssertTrue(interaction.isAwaitingCommittedSeek(live: 5))
        XCTAssertEqual(interaction.displayProgress(live: 5), 42)

        // Once live progress catches up within 1s, awaiting immediately becomes false so interlude dots animate.
        XCTAssertFalse(interaction.isAwaitingCommittedSeek(live: 42.2))
        XCTAssertEqual(interaction.displayProgress(live: 42.2), 42.2)

        // If playback stays paused/failed away from target, the timeout automatically clears committed state.
        try await Task.sleep(for: .milliseconds(140))
        XCTAssertNil(interaction.committedSeekProgress)
        XCTAssertNil(interaction.committedSeekDeadline)
        XCTAssertFalse(interaction.isAwaitingCommittedSeek(live: 5))
        XCTAssertEqual(interaction.displayProgress(live: 5), 5)
    }

    func testViewportFadeSeparatesTimedAndPlainLyricsGeometry() {
        let timed = LyricsViewportFade(
            height: 778,
            referenceHeight: 495,
            shownReferenceHeight: 495,
            topOverlayHeight: 73,
            isInterfaceHidden: false
        )
        XCTAssertEqual(timed.topStart, 73)
        XCTAssertEqual(timed.topEnd, 73 + 52)
        XCTAssertEqual(timed.bottomEnd, 495)
        XCTAssertEqual(timed.bottomStart, 495 - min(185, (495 - (73 + 52)) * 0.48), accuracy: 0.001)

        let plain = LyricsViewportFade(
            height: 778,
            referenceHeight: 495,
            shownReferenceHeight: 495,
            topOverlayHeight: 73,
            isInterfaceHidden: false,
            topFadeHeight: LyricsViewportFade.plainTopFadeHeight,
            shownBottomFadeHeight: LyricsViewportFade.plainShownBottomFadeHeight,
            hiddenBottomFadeHeight: LyricsViewportFade.plainHiddenBottomFadeHeight
        )
        XCTAssertEqual(plain.topStart, 73)
        XCTAssertEqual(plain.topEnd, 73 + 18)
        XCTAssertEqual(plain.bottomEnd, 495)
        XCTAssertEqual(plain.bottomStart, 495 - 128)
    }

    func testPlainLyricsPreservesCreditsAndParagraphBreaks() throws {
        let sample = """
        夕日のひと滴
        作词：浜田省吾

        飛べる気がした 両手ひろげ 屋上の上 青空の下 遠く
        今日は昨日より少し楽だな 息をするのが

        创作者：Shogo Hamada
        """
        let attributed = NowPlayingLyricsPage.makePlainLyricsAttributedText(
            sample,
            fontSize: 19,
            lineSpacing: 2,
            paragraphSpacing: 2
        )
        XCTAssertEqual(attributed.string, sample)
        let style = try XCTUnwrap(attributed.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(style.lineSpacing, 2)
        XCTAssertEqual(style.paragraphSpacing, 2)
        XCTAssertEqual(style.alignment, .left)

        func measuredHeight(_ text: NSAttributedString) -> CGFloat {
            let textView = UITextView(frame: CGRect(x: 0, y: 0, width: 338, height: 600))
            textView.textContainer.lineFragmentPadding = 0
            textView.textContainerInset = .zero
            textView.attributedText = text
            return textView.sizeThatFits(CGSize(width: 338, height: CGFloat.greatestFiniteMagnitude)).height
        }

        let compactHeight = measuredHeight(attributed)
        let spaced = NowPlayingLyricsPage.makePlainLyricsAttributedText(
            sample,
            fontSize: 19,
            lineSpacing: 2,
            paragraphSpacing: 12
        )
        let widerHeight = measuredHeight(spaced)
        XCTAssertGreaterThan(widerHeight, compactHeight + 40, "UITextView must apply NSParagraphStyle.paragraphSpacing")
    }
}
