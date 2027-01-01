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

    func testLateLyricsUseCurrentProgressAndKeepTrackingDuringFade() throws {
        struct Page: View {
            @Namespace var namespace
            let track: PlayerTrack
            let lyrics: PlayerLyrics?
            var body: some View {
                NowPlayingLyricsPage(song: track, lyrics: lyrics, errorMessage: nil,
                                     artworkNamespace: namespace, showsSongHeader: false)
            }
        }
        let source = TestPlaybackSource()
        let player = PlayerState(source: source)
        let track = try XCTUnwrap(source.currentTrack)
        let controller = UIHostingController(rootView: Page(track: track, lyrics: nil).environment(player))
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        window.layoutIfNeeded()

        func viewport(in view: UIView) -> NativeLyricsViewportView? {
            if let viewport = view as? NativeLyricsViewportView { return viewport }
            for child in view.subviews {
                if let found = viewport(in: child) { return found }
            }
            return nil
        }
        XCTAssertNil(viewport(in: controller.view))
        source.progress = 12
        let lyrics = PlayerLyrics(lines: [
            .init(id: 1, time: 0, text: "First"),
            .init(id: 2, time: 10, text: "Second"),
            .init(id: 3, time: 12.2, text: "Third")
        ])
        controller.rootView = Page(track: track, lyrics: lyrics).environment(player)
        controller.view.layoutIfNeeded()
        let scroll = try XCTUnwrap(viewport(in: controller.view)).lyricsView
        XCTAssertEqual(scroll.input?.activeID, 2)
        XCTAssertEqual(scroll.focusedIndex, 1)

        source.progress = 12.25
        controller.view.layoutIfNeeded()
        XCTAssertEqual(scroll.input?.activeID, 3)
        XCTAssertEqual(scroll.focusedIndex, 2)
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

    func testShortLandscapeViewportClampsHiddenBottomFadeBelowFocusedLine() {
        // iPhone landscape right-hand lyrics viewport: height ~283pt, shownBottom ~196.5pt, focused center ~86.5pt.
        let shown = LyricsViewportFade(
            height: 283,
            referenceHeight: 196.5,
            shownReferenceHeight: 196.5,
            topOverlayHeight: 0,
            isInterfaceHidden: false
        )
        let hidden = LyricsViewportFade(
            height: 283,
            referenceHeight: 283,
            shownReferenceHeight: 196.5,
            topOverlayHeight: 0,
            isInterfaceHidden: true
        )
        XCTAssertGreaterThan(
            hidden.bottomStart,
            shown.bottomStart,
            "Auto-hiding bottom controls in short landscape viewports must expand, not shrink, the unfaded lyric window"
        )
        XCTAssertGreaterThan(hidden.bottomStart, 160, "Focused line + translation (~53...137pt) must stay above bottom fade")

        // Tall portrait viewports retain the full 200pt hidden bottom fade.
        let portraitHidden = LyricsViewportFade(
            height: 778,
            referenceHeight: 778,
            shownReferenceHeight: 495,
            topOverlayHeight: 73,
            isInterfaceHidden: true
        )
        XCTAssertEqual(portraitHidden.bottomStart, 778 - LyricsViewportFade.hiddenBottomFadeHeight, accuracy: 0.001)
    }

    func testPortraitPlainLyricsCanScrollFinalLineAboveBottomFade() throws {
        let source = TestPlaybackSource()
        let player = PlayerState(source: source)
        let track = try XCTUnwrap(source.currentTrack)
        let longText = ((1...36).map { "第 \($0) 行纯文本歌词段落内容" } + ["", "创作者：Shogo Hamada"]).joined(separator: "\n")
        let lyrics = PlayerLyrics(plainText: longText)
        let layout = ReferenceNowPlayingLayout(contentSize: CGSize(width: 402, height: 778))

        struct Host: View {
            @Namespace var namespace
            let track: PlayerTrack
            let lyrics: PlayerLyrics
            let layout: ReferenceNowPlayingLayout
            var body: some View {
                NowPlayingLyricsPage(
                    song: track,
                    lyrics: lyrics,
                    errorMessage: nil,
                    isActive: true,
                    presentation: .portrait,
                    isInterfaceHidden: false,
                    artworkNamespace: namespace,
                    showsSongHeader: false
                )
                .environment(\.nowPlayingLayout, layout)
            }
        }

        let controller = UIHostingController(rootView: Host(track: track, lyrics: lyrics, layout: layout).environment(player))
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        window.layoutIfNeeded()
        controller.view.layoutIfNeeded()

        func findTextView(in root: UIView) -> UITextView? {
            if let textView = root as? UITextView { return textView }
            for subview in root.subviews {
                if let found = findTextView(in: subview) { return found }
            }
            return nil
        }

        let textView = try XCTUnwrap(findTextView(in: controller.view))
        textView.layoutIfNeeded()

        let overlayHeight = max(0, layout.contentSize.height - 3 - layout.contentY(557))
        let topOverlay = NowPlayingSongHeader.topInset + NowPlayingSongHeader.referenceHeight
        let fade = LyricsViewportFade(
            height: 778,
            referenceHeight: 778 - overlayHeight,
            shownReferenceHeight: 778 - overlayHeight,
            topOverlayHeight: topOverlay,
            isInterfaceHidden: false,
            topFadeHeight: LyricsViewportFade.plainTopFadeHeight,
            shownBottomFadeHeight: LyricsViewportFade.plainShownBottomFadeHeight,
            hiddenBottomFadeHeight: LyricsViewportFade.plainHiddenBottomFadeHeight
        )

        XCTAssertEqual(textView.verticalScrollIndicatorInsets.bottom, overlayHeight, accuracy: 0.5)
        XCTAssertEqual(
            textView.contentInset.bottom,
            overlayHeight + LyricsViewportFade.plainShownBottomFadeHeight,
            accuracy: 0.5
        )

        let maxRestingOffsetY = textView.contentSize.height + textView.contentInset.bottom - textView.bounds.height
        let finalTextBottomInViewport = textView.contentSize.height - maxRestingOffsetY
        XCTAssertLessThanOrEqual(
            finalTextBottomInViewport,
            fade.bottomStart + 0.5,
            "Resting max scroll must lift the final credit line completely out of the transparent bottom fade ramp"
        )
    }

    func testParagraphBreakBlankLinesDoNotSkipPrecedingSungLineOrSuppressReSeek() throws {
        // Reproduces NetEase songs (e.g. 3339096408 《聖心少女》) where contributors insert a +1ms blank
        // line right after the last line of each stanza for static spacing, while keeping true interludes.
        let lines: [PlayerLyricLine] = [
            .init(id: 0, time: 1.477, text: "ひとつまたひとつ", translation: "那一朵又一朵"),
            .init(id: 1, time: 15.558, text: "遠くまた遠く", translation: "往远方的更远方"),
            .init(id: 2, time: 21.734, text: "眼差しは遠く", translation: "那双眸凝望着更加遥远的彼方"),
            .init(id: 3, time: 21.735, text: ""),
            .init(id: 4, time: 28.552, text: "死してなお", translation: "纵使已然身死"),
            .init(id: 5, time: 120.447, text: "待ち望んでいます", translation: "期盼着时日到来"),
            .init(id: 6, time: 120.448, text: ""),
            .init(id: 7, time: 162.295, text: "薔薇の花の翼の", translation: "在蔷薇之翼"),
            // Word-timed line with premature +1ms blank line before words finish at 175.5s:
            PlayerLyricLine(id: 8, time: 170.0, text: "抱き守られた")
                .addingWordTimings([("抱き", 170.0, 172.0), ("守られた", 172.0, 175.5)]),
            .init(id: 9, time: 170.001, text: ""),
            .init(id: 10, time: 182.0, text: "本当のことしか"),
            // Short word-timed shout (0.3s) followed by an authored post-word interlude cue at 182.3s:
            PlayerLyricLine(id: 11, time: 185.0, text: "Hey!")
                .addingWordTimings([("Hey!", 185.0, 185.3)]),
            .init(id: 12, time: 185.3, text: ""),
            .init(id: 13, time: 192.0, text: "悲しき少女"),
            // Premature +1ms paragraph break followed by a genuine end-of-singing blank line 3.5s later:
            .init(id: 14, time: 195.0, text: "終幕の詩"),
            .init(id: 15, time: 195.001, text: ""),
            .init(id: 16, time: 198.5, text: ""),
            .init(id: 17, time: 206.0, text: "エピローグ"),
        ]

        let layout = NativeLyricsScrollView.displayLayout(from: lines)
        // Premature blank lines (3, 6, 9, 15) must fold onto their preceding sung line instead of becoming interludes;
        // genuine post-singing blank lines (12, 16) must still produce interlude intervals.
        XCTAssertNil(layout.interludeIntervals[3])
        XCTAssertNil(layout.interludeIntervals[6])
        XCTAssertNil(layout.interludeIntervals[9])
        XCTAssertNil(layout.interludeIntervals[15])
        XCTAssertEqual(layout.interludeIntervals[12], LyricsInterludeInterval(start: 185.3, end: 192.0))
        XCTAssertEqual(layout.interludeIntervals[16], LyricsInterludeInterval(start: 198.5, end: 206.0))
        XCTAssertEqual(layout.indices[3], layout.indices[2])
        XCTAssertEqual(layout.indices[6], layout.indices[5])
        XCTAssertEqual(layout.indices[9], layout.indices[8])
        XCTAssertEqual(layout.indices[15], layout.indices[14])

        // Verify live NowPlayingLyricsPage playback across 15.558 -> 21.734 -> 21.735 (with 0.1s headstart)
        // focuses row 2 ("眼差しは遠く") instead of jumping to an interlude ellipsis row.
        struct Page: View {
            @Namespace var namespace
            let track: PlayerTrack
            let lyrics: PlayerLyrics
            var body: some View {
                NowPlayingLyricsPage(song: track, lyrics: lyrics, errorMessage: nil,
                                     artworkNamespace: namespace, showsSongHeader: false)
            }
        }
        let source = TestPlaybackSource()
        source.isPlaying = true
        source.progress = 21.66 // liveProgress + 0.1s headstart = 21.76 >= 21.735
        let player = PlayerState(source: source)
        let track = try XCTUnwrap(source.currentTrack)
        let lyrics = PlayerLyrics(lines: lines)
        let controller = UIHostingController(rootView: Page(track: track, lyrics: lyrics).environment(player))
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        window.layoutIfNeeded()
        controller.view.layoutIfNeeded()

        func findScroll(in view: UIView) -> NativeLyricsScrollView? {
            if let viewport = view as? NativeLyricsViewportView { return viewport.lyricsView }
            for child in view.subviews {
                if let found = findScroll(in: child) { return found }
            }
            return nil
        }
        let scroll = try XCTUnwrap(findScroll(in: controller.view))
        let expectedRow = try XCTUnwrap(layout.indices[2])
        XCTAssertEqual(scroll.input?.activeID, 3)
        XCTAssertEqual(scroll.focusedIndex, expectedRow)
        XCTAssertFalse(scroll.isInterludeRow(expectedRow))
        XCTAssertEqual(scroll.renderedLines[expectedRow].text, "眼差しは遠く")

        // Tapping the already-focused row while activeID is the folded blank line (3) must seek to 21.734
        // without leaving a stale suppressedPreSeekActiveID behind.
        scroll.performSeek(row: expectedRow)
        XCTAssertEqual(source.progress, 21.734, accuracy: 0.0001)
        XCTAssertNil(scroll.suppressedPreSeekActiveID)
    }
}
