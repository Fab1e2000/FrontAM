import SwiftUI
import UIKit
import XCTest
@testable import FrontAMPlayer

final class TimedLyricsRendererTests: XCTestCase {
    func testTokenClockSkipsOnlyUnchangingFrames() {
        let words = [PlayerLyricWord(text: "ma", start: 1, end: 1.4),
                     PlayerLyricWord(text: "tte", start: 1.6, end: 2)]
        func render(_ time: Double, hidden: Bool = false, exit: Double? = nil) -> TimedLyricsRenderer {
            TimedLyricsRenderer(words: words, time: time, fontSize: 20,
                                reducesMotion: false, increasedContrast: false,
                                inactiveOpacity: exit == nil ? nil : 0.2,
                                exitProgress: exit ?? 0, isExiting: exit != nil).forToken(hidden: hidden)
        }
        XCTAssertEqual(render(0), render(0.95))
        XCTAssertEqual(render(4), render(8))
        XCTAssertEqual(render(1.1, hidden: true), render(1.7, hidden: true))
        XCTAssertEqual(render(1.25).time, 1.25)
        XCTAssertEqual(render(1.7).time, 1.7)
        XCTAssertNotEqual(render(2.1), render(2.2))
        XCTAssertEqual(render(1.25, exit: 0).time, render(1.25).time)
        XCTAssertNotEqual(render(4, exit: 0), render(4, exit: 0.5))
    }

    @MainActor private func pixels(for line: PlayerLyricLine, at time: Double,
                                   reducesMotion: Bool = false, height: Int = 48) throws -> [UInt8] {
        let view = Text(verbatim: line.text).font(.system(size: 34, weight: .bold))
            .foregroundStyle(.white)
            .textRenderer(TimedLyricsRenderer(words: line.words, time: time, fontSize: 34,
                                              reducesMotion: reducesMotion, increasedContrast: false))
            .frame(width: 80, height: CGFloat(height), alignment: .leading).background(.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.cgImage)
        let rows = height * 3
        var pixels = [UInt8](repeating: 0, count: 240 * rows)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 240, height: rows,
                bitsPerComponent: 8, bytesPerRow: 240, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 240, height: rows))
        }
        return pixels
    }

    @MainActor func testLettersRiseInSequenceWithinOneWord() throws {
        let line = PlayerLyricLine(id: 0, time: 1, text: "HHH")
            .addingWordTimings([("HHH", 1, 2.5)])
        func tops(_ time: Double, reduced: Bool = false) throws -> [Int] {
            let image = try pixels(for: line, at: time, reducesMotion: reduced)
            return try [0..<70, 80..<143, 155..<220].map { columns in
                try XCTUnwrap((0..<144).first { y in columns.contains { image[y * 240 + $0] > 60 } })
            }
        }
        let before = try tops(0.9)
        let mid = try tops(2.0)
        let after = try tops(3.8)
        XCTAssertLessThan(mid[0], mid[1])
        XCTAssertLessThan(mid[1], mid[2])
        XCTAssertEqual(mid[2], before[2], accuracy: 1)
        for i in before.indices {
            XCTAssertEqual(before[i] - after[i], 6, accuracy: 1)
        }
        XCTAssertEqual(try tops(2.0, reduced: true), before)
        XCTAssertEqual(try tops(2.0), mid)
    }

    @MainActor func testWrappedRunKeepsOneTimeline() throws {
        let line = PlayerLyricLine(id: 0, time: 1, text: "off HH")
            .addingWordTimings([("off HH", 1, 3)])
        func tops(_ time: Double) throws -> [Int] {
            let image = try pixels(for: line, at: time, height: 100)
            return try [0..<150, 150..<300].map { rows in
                try XCTUnwrap(rows.first { y in image[(y * 240)..<((y + 1) * 240)].contains { $0 > 60 } })
            }
        }
        let before = try tops(0.9)
        let mid = try tops(1.85)
        let after = try tops(4.2)
        XCTAssertLessThan(mid[0], before[0])
        XCTAssertEqual(mid[1], before[1], accuracy: 1)
        XCTAssertEqual(before[1] - after[1], 6, accuracy: 1)
    }

    @MainActor func testRenderedSweepAndLift() throws {
        let line = PlayerLyricLine(id: 0, time: 1, text: "田田")
            .addingWordTimings([("田", 1, 1.2), ("田", 1.2, 2.4)])
        func peak(_ pixels: [UInt8], _ range: Range<Int>) -> UInt8 {
            (0..<144).map { y in pixels[(240*y + range.lowerBound)..<(240*y + range.upperBound)].max() ?? 0 }.max() ?? 0
        }
        let before = try pixels(for: line, at: 0.9)
        let mid = try pixels(for: line, at: 1.8)
        let after = try pixels(for: line, at: 2.8)
        XCTAssertLessThan(peak(before, 0..<96), 120)
        XCTAssertGreaterThan(peak(mid, 0..<96), 245)
        XCTAssertGreaterThan(peak(mid, 105..<124), peak(mid, 166..<186))
        XCTAssertGreaterThan(peak(after, 166..<186), 245)
        let topBefore = try XCTUnwrap(before.firstIndex { $0 > 60 }) / 240
        let topAfter = try XCTUnwrap(after.firstIndex { $0 > 60 }) / 240
        XCTAssertEqual(topBefore - topAfter, 6, accuracy: 1)
        XCTAssertEqual(try pixels(for: line, at: 1.8), mid)
    }

    @MainActor func testLongSyllableEmphasisGlowAndSettle() throws {
        let shortWord = PlayerLyricWord(text: "春", start: 1.0, end: 1.4)
        let longWord = PlayerLyricWord(text: "田", start: 1.0, end: 3.0)
        XCTAssertEqual(TimedLyricsRenderer.emphasisStrength(for: shortWord), 0)
        XCTAssertEqual(TimedLyricsRenderer.emphasisStrength(for: longWord), 1, accuracy: 0.001)
        XCTAssertEqual(TimedLyricsRenderer.emphasisPulse(at: 1.0, glyphStart: 1.0, wordEnd: 3.0, wordDuration: 2.0), 0)
        XCTAssertGreaterThan(TimedLyricsRenderer.emphasisPulse(at: 2.0, glyphStart: 1.0, wordEnd: 3.0, wordDuration: 2.0), 0.95)
        XCTAssertEqual(TimedLyricsRenderer.emphasisPulse(at: 3.4, glyphStart: 1.0, wordEnd: 3.0, wordDuration: 2.0), 0)

        let longLine = PlayerLyricLine(id: 0, time: 1, text: "田")
            .addingWordTimings([("田", 1.0, 3.0)])
        let shortLine = PlayerLyricLine(id: 0, time: 1, text: "田")
            .addingWordTimings([("田", 1.0, 1.4)])

        // At peak of the 2s sustained note vs already-finished 0.4s note: the sustained note emits a soft glow aura.
        let sustainedPeak = try pixels(for: longLine, at: 2.0)
        let normalLit = try pixels(for: shortLine, at: 2.0)
        let reducedSustained = try pixels(for: longLine, at: 2.0, reducesMotion: true)
        let glowSampleCount: ([UInt8]) -> Int = { img in img.filter { $0 >= 6 && $0 <= 120 }.count }
        XCTAssertGreaterThan(glowSampleCount(sustainedPeak), glowSampleCount(normalLit) + 40)
        XCTAssertLessThan(glowSampleCount(reducedSustained), glowSampleCount(sustainedPeak))
    }

    @MainActor func testExitProgressSmoothlySettlesToInactiveOpacity() throws {
        let line = PlayerLyricLine(id: 0, time: 1, text: "田田")
            .addingWordTimings([("田", 1.0, 1.5), ("田", 1.5, 2.0)])
        func render(inactive: Double?, exit: Double, isExiting: Bool = false, at time: Double) throws -> [UInt8] {
            let view = Text(verbatim: line.text).font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .textRenderer(TimedLyricsRenderer(
                    words: line.words, time: time, fontSize: 34,
                    reducesMotion: false, increasedContrast: false,
                    inactiveOpacity: inactive, exitProgress: exit, isExiting: isExiting
                ))
                .frame(width: 80, height: 48, alignment: .leading).background(.black)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let image = try XCTUnwrap(renderer.cgImage)
            var pixels = [UInt8](repeating: 0, count: 240 * 144)
            try pixels.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 240, height: 144,
                    bitsPerComponent: 8, bytesPerRow: 240, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                context.draw(image, in: CGRect(x: 0, y: 0, width: 240, height: 144))
            }
            return pixels
        }
        let activePeak = (try render(inactive: nil, exit: 0, at: 2.1)).max() ?? 0
        // Frame 0 of exit (isExiting=true, exit=0) must remain at active brightness instead of dipping to inactiveOpacity.
        let exitStartPeak = (try render(inactive: 0.175, exit: 0, isExiting: true, at: 2.1)).max() ?? 0
        let midExitPeak = (try render(inactive: 0.175, exit: 0.5, isExiting: true, at: 2.1)).max() ?? 0
        let settled = try render(inactive: 0.175, exit: 1.0, isExiting: true, at: 2.1)
        let plainInactive = try render(inactive: 0.175, exit: 0, isExiting: false, at: 2.1)
        XCTAssertEqual(exitStartPeak, activePeak)
        XCTAssertGreaterThan(activePeak, midExitPeak)
        XCTAssertGreaterThan(midExitPeak, settled.max() ?? 0)
        XCTAssertEqual(settled, plainInactive)
    }

    @MainActor func testFallbackWholeLineDrawInterpolatesExitOpacity() throws {
        // Pure RTL visual glyph ordering triggers the whole-line fallback branch in TimedLyricsRenderer.
        let rtlLine = PlayerLyricLine(id: 0, time: 1, text: "مرحبا بك")
            .addingWordTimings([("مرحبا", 1.0, 1.5), (" بك", 1.5, 2.0)])
        func renderPeak(inactive: Double?, exit: Double) throws -> UInt8 {
            let view = Text(verbatim: rtlLine.text).font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .textRenderer(TimedLyricsRenderer(
                    words: rtlLine.words, time: 1.6, fontSize: 34,
                    reducesMotion: false, increasedContrast: false,
                    inactiveOpacity: inactive, exitProgress: exit
                ))
                .frame(width: 180, height: 56, alignment: .leading).background(.black)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            var pixels = [UInt8](repeating: 0, count: 360 * 112)
            try pixels.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 360, height: 112,
                    bitsPerComponent: 8, bytesPerRow: 360, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                context.draw(image, in: CGRect(x: 0, y: 0, width: 360, height: 112))
            }
            return pixels.max() ?? 0
        }
        let activePeak = try renderPeak(inactive: nil, exit: 0)
        let midExitPeak = try renderPeak(inactive: 0.175, exit: 0.5)
        let settledPeak = try renderPeak(inactive: 0.175, exit: 1.0)
        XCTAssertGreaterThan(activePeak, midExitPeak)
        XCTAssertGreaterThan(midExitPeak, settledPeak)
    }

    @MainActor func testFastPathMatchesAdjacentSweepAndExitContinuity() throws {
        let line = PlayerLyricLine(id: 0, time: 1, text: "田")
            .addingWordTimings([("田", 1.0, 1.4)])

        let preFast = try pixels(for: line, at: 1.0)
        let preSweep = try pixels(for: line, at: 1.0001)
        let preMaxDiff = zip(preFast, preSweep).map { abs(Int($0) - Int($1)) }.max() ?? 0
        XCTAssertLessThanOrEqual(preMaxDiff, 3)

        // Post-tail fast path starts at maxEnd + 0.23 + 1.1 = 2.73
        let postSweep = try pixels(for: line, at: 2.72)
        let postFast = try pixels(for: line, at: 2.74)
        let postMaxDiff = zip(postSweep, postFast).map { abs(Int($0) - Int($1)) }.max() ?? 0
        XCTAssertLessThanOrEqual(postMaxDiff, 3)

        func exitPeak(at time: Double, exit: Double) throws -> UInt8 {
            let view = Text(verbatim: line.text).font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .textRenderer(TimedLyricsRenderer(
                    words: line.words, time: time, fontSize: 34,
                    reducesMotion: false, increasedContrast: false,
                    inactiveOpacity: 0.2, exitProgress: exit, isExiting: true
                ))
                .frame(width: 80, height: 48, alignment: .leading).background(.black)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            var buffer = [UInt8](repeating: 0, count: 160 * 96)
            try buffer.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 160, height: 96,
                    bitsPerComponent: 8, bytesPerRow: 160, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                context.draw(image, in: CGRect(x: 0, y: 0, width: 160, height: 96))
            }
            return buffer.max() ?? 0
        }
        let litStart = try exitPeak(at: 3.0, exit: 0.0)
        let litMid = try exitPeak(at: 3.0, exit: 0.5)
        let litEnd = try exitPeak(at: 3.0, exit: 1.0)
        XCTAssertGreaterThan(litStart, litMid)
        XCTAssertGreaterThan(litMid, litEnd)
    }

    func testHiddenTokenIgnoresExitTransitionChanges() {
        let words = [PlayerLyricWord(text: "matte", start: 1.0, end: 2.2)]
        let activeHidden = TimedLyricsRenderer(
            words: words, time: 1.5, fontSize: 20,
            reducesMotion: false, increasedContrast: false,
            inactiveOpacity: nil, exitProgress: 0, isExiting: false, allowsEmphasis: false
        ).forToken(hidden: true)
        let exitingEarlyHidden = TimedLyricsRenderer(
            words: words, time: 2.3, fontSize: 20,
            reducesMotion: false, increasedContrast: false,
            inactiveOpacity: 0.34, exitProgress: 0.15, isExiting: true, allowsEmphasis: false
        ).forToken(hidden: true)
        let exitingLateHidden = TimedLyricsRenderer(
            words: words, time: 2.5, fontSize: 20,
            reducesMotion: false, increasedContrast: false,
            inactiveOpacity: 0.34, exitProgress: 0.85, isExiting: true, allowsEmphasis: false
        ).forToken(hidden: true)

        XCTAssertEqual(activeHidden, exitingEarlyHidden)
        XCTAssertEqual(exitingEarlyHidden, exitingLateHidden)
        XCTAssertEqual(exitingLateHidden.exitProgress, 0)
        XCTAssertFalse(exitingLateHidden.isExiting)
    }

    @MainActor func testDisablingEmphasisSuppressesSustainedGlow() throws {
        let words = [PlayerLyricWord(text: "田", start: 1.0, end: 3.0)]
        func renderPixels(allowsEmphasis: Bool) throws -> [UInt8] {
            let view = Text(verbatim: "田").font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .textRenderer(TimedLyricsRenderer(
                    words: words, time: 2.0, fontSize: 34,
                    reducesMotion: false, increasedContrast: false,
                    allowsEmphasis: allowsEmphasis
                ))
                .frame(width: 80, height: 48, alignment: .leading).background(.black)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let image = try XCTUnwrap(renderer.cgImage)
            var buffer = [UInt8](repeating: 0, count: 240 * 144)
            try buffer.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 240, height: 144,
                    bitsPerComponent: 8, bytesPerRow: 240, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                context.draw(image, in: CGRect(x: 0, y: 0, width: 240, height: 144))
            }
            return buffer
        }

        let withEmphasis = try renderPixels(allowsEmphasis: true)
        let withoutEmphasis = try renderPixels(allowsEmphasis: false)
        // At identical timing (start=1, end=3, t=2), lift and sweep match exactly;
        // disabling emphasis must eliminate the blurred outer glow halo around the glyph.
        let glowSampleCount: ([UInt8]) -> Int = { img in img.filter { $0 >= 6 && $0 <= 120 }.count }
        let outerHaloCount = zip(withEmphasis, withoutEmphasis).filter { withGlow, plain in
            plain == 0 && withGlow >= 6
        }.count
        let reverseOuterHaloCount = zip(withEmphasis, withoutEmphasis).filter { withGlow, plain in
            withGlow == 0 && plain >= 6
        }.count

        XCTAssertGreaterThan(glowSampleCount(withEmphasis), glowSampleCount(withoutEmphasis) + 40)
        XCTAssertGreaterThan(outerHaloCount, 40)
        XCTAssertEqual(reverseOuterHaloCount, 0)
    }

    @MainActor func testPostSweepDirectDrawPreservesLitBrightnessAndLift() throws {
        let line = PlayerLyricLine(id: 0, time: 1, text: "田")
            .addingWordTimings([("田", 1.0, 1.4)])
        func topRow(_ img: [UInt8]) throws -> Int {
            try XCTUnwrap((0..<144).first { y in img[(y * 240)..<((y + 1) * 240)].contains { $0 > 60 } })
        }

        let before = try pixels(for: line, at: 0.9)
        let justFinishedSweep = try pixels(for: line, at: 1.41)
        let midTailLift = try pixels(for: line, at: 1.85)
        let settled = try pixels(for: line, at: 2.80)

        XCTAssertGreaterThan(justFinishedSweep.max() ?? 0, 245)
        XCTAssertGreaterThan(midTailLift.max() ?? 0, 245)
        let topBefore = try topRow(before)
        let topMidTail = try topRow(midTailLift)
        let topSettled = try topRow(settled)
        XCTAssertLessThan(topMidTail, topBefore)
        XCTAssertLessThanOrEqual(topSettled, topMidTail)
        XCTAssertEqual(topBefore - topSettled, 6, accuracy: 1)
    }

    @MainActor func testTimedPronouncedCellReuseAndSizingAcrossShrinkingTokenCounts() throws {
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
        let table = NativeLyricsScrollView(frame: window.bounds, style: .plain)
        window.addSubview(table)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let longLine = PlayerLyricLine(id: 1, time: 0, text: "忘れた物を取りに帰るように青い空を見上げて")
            .addingWordTimings([
                ("忘れた", 0.0, 0.5), ("物を", 0.5, 0.9), ("取りに", 0.9, 1.3),
                ("帰るように", 1.3, 1.9), ("青い", 1.9, 2.3), ("空を", 2.3, 2.7), ("見上げて", 2.7, 3.3)
            ])
        let shortLine = PlayerLyricLine(id: 2, time: 4, text: "空")
            .addingWordTimings([("空", 4.0, 4.6)])
        let mediumLine = PlayerLyricLine(id: 3, time: 6, text: "青い空の下")
            .addingWordTimings([("青い", 6.0, 6.4), ("空の", 6.4, 6.8), ("下", 6.8, 7.2)])
        let englishLine = PlayerLyricLine(id: 4, time: 8, text: "Hello world")
            .addingWordTimings([("Hello ", 8.0, 8.4), ("world", 8.4, 8.9)])
        let collidingIDLine = PlayerLyricLine(id: 2, time: 4, text: "海")
            .addingWordTimings([("海", 4.0, 4.8)])

        let longTokens = LyricPronunciation.tokens(for: longLine, language: .japanese)
        let shortTokens = LyricPronunciation.tokens(for: shortLine, language: .japanese)
        let mediumTokens = LyricPronunciation.tokens(for: mediumLine, language: .japanese)
        let collidingTokens = LyricPronunciation.tokens(for: collidingIDLine, language: .japanese)
        XCTAssertGreaterThan(longTokens.count, shortTokens.count + 4)

        let cell = NativeLyricCell(style: .default, reuseIdentifier: NativeLyricCell.reuseIdentifier)
        cell.frame = CGRect(x: 0, y: 0, width: 402, height: 120)
        table.addSubview(cell)

        let now = ProcessInfo.processInfo.systemUptime
        let anchor = PlayerTimelineAnchor(baseElapsed: 1.4, hostTimestamp: now, rate: 1, duration: 120)

        func measureHeight() -> CGFloat {
            let fitted = cell.systemLayoutSizeFitting(
                CGSize(width: 402, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel
            )
            cell.layoutIfNeeded()
            return fitted.height
        }

        for showsReadings in [false, true] {
            cell.configure(
                line: longLine, fontSize: 32, translationFontSize: 20,
                showsTranslation: false, foreground: .white, spacing: 12,
                focused: true, browsing: false, reducesMotion: false, increasedContrast: false,
                timelineAnchor: anchor, tokens: longTokens, showsReadings: showsReadings
            )
            XCTAssertGreaterThan(measureHeight(), 20)
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))

            // Mutate SyncKey on the same token count without flushing deferred .onChange,
            // leaving mounted TimedTokenView slots with syncedKey != expectedKey right before reuse.
            cell.appearance.focused = false
            cell.appearance.browsing = true
            cell.appearance.exitTransition = TimedLineExitTransition(
                startedAt: ProcessInfo.processInfo.systemUptime,
                duration: 0.25,
                fromTime: 1.4,
                toTime: 3.3
            )
            XCTAssertGreaterThan(measureHeight(), 20)

            // Immediate UITableView reuse + _heightForCell sizing into a 1-token row.
            cell.prepareForReuse()
            XCTAssertFalse(cell.appearance.isPageActive)
            cell.configure(
                line: shortLine, fontSize: 32, translationFontSize: 20,
                showsTranslation: false, foreground: .white, spacing: 12,
                focused: false, browsing: true, reducesMotion: false, increasedContrast: false,
                timelineAnchor: anchor, tokens: shortTokens, showsReadings: showsReadings
            )
            XCTAssertGreaterThan(measureHeight(), 20)

            // Reuse into 0-token English timed row, then grow back to medium & long rows,
            // and verify colliding line IDs with different text/tokens also size cleanly.
            for (line, tokens, preserves) in [
                (englishLine, [LyricPronunciation](), false),
                (mediumLine, mediumTokens, false),
                (longLine, longTokens, true),
                (shortLine, shortTokens, false),
                (collidingIDLine, collidingTokens, false)
            ] {
                if !preserves { cell.prepareForReuse() }
                cell.configure(
                    line: line, fontSize: 32, translationFontSize: 20,
                    showsTranslation: false, foreground: .white, spacing: 12,
                    focused: true, browsing: false, reducesMotion: false, increasedContrast: false,
                    timelineAnchor: anchor, preservesMotion: preserves,
                    tokens: tokens, showsReadings: !showsReadings
                )
                XCTAssertGreaterThan(measureHeight(), 20)
            }
        }
    }

    @MainActor func testScrollingVariedLengthTimedPronouncedTableRecyclesCellsSafely() throws {
        let lines: [PlayerLyricLine] = (0..<32).map { index in
            let t = Double(index) * 4.0
            switch index % 3 {
            case 0:
                return PlayerLyricLine(id: index, time: t, text: "忘れた物を取りに帰るように青い空を見上げて")
                    .addingWordTimings([
                        ("忘れた", t, t + 0.5), ("物を", t + 0.5, t + 0.9),
                        ("取りに", t + 0.9, t + 1.3), ("帰るように", t + 1.3, t + 1.9),
                        ("青い", t + 1.9, t + 2.3), ("空を", t + 2.3, t + 2.7), ("見上げて", t + 2.7, t + 3.4)
                    ])
            case 1:
                return PlayerLyricLine(id: index, time: t, text: "空")
                    .addingWordTimings([("空", t, t + 0.6)])
            default:
                return PlayerLyricLine(id: index, time: t, text: "Hello world")
                    .addingWordTimings([("Hello ", t, t + 0.5), ("world", t + 0.5, t + 1.1)])
            }
        }
        let lyrics = PlayerLyrics(lines: lines)
        let anchor = PlayerTimelineAnchor(
            baseElapsed: 2.0,
            hostTimestamp: ProcessInfo.processInfo.systemUptime,
            rate: 1,
            duration: 200
        )

        struct Harness: View {
            let lyrics: PlayerLyrics
            let activeID: Int
            let showsPronunciation: Bool
            let anchor: PlayerTimelineAnchor
            @State private var hidden = false

            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: activeID,
                    bottomOverlayHeight: 180,
                    isActive: true,
                    isPageVisible: true,
                    isInterfaceHidden: $hidden,
                    onSeek: { _ in },
                    topOverlayHeight: 80,
                    isPlaying: true,
                    timelineAnchor: anchor
                )
                .environment(\.lyricOptions, LyricOptions(
                    language: .japanese,
                    showsPronunciation: showsPronunciation,
                    hasTranslation: false
                ))
            }
        }

        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
        let host = UIHostingController(
            rootView: Harness(lyrics: lyrics, activeID: 0, showsPronunciation: false, anchor: anchor)
        )
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func findTable(in root: UIView) -> NativeLyricsScrollView? {
            if let table = root as? NativeLyricsScrollView { return table }
            for sub in root.subviews {
                if let found = findTable(in: sub) { return found }
            }
            return nil
        }

        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let table = try XCTUnwrap(findTable(in: host.view))

        for (active, pron) in [(1, false), (2, true), (3, true), (4, false)] {
            host.rootView = Harness(lyrics: lyrics, activeID: active, showsPronunciation: pron, anchor: anchor)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }

        table.scrollViewWillBeginDragging(table)
        let maxY = max(table.contentSize.height - table.bounds.height, 400)
        for fraction in stride(from: 0.0, through: 1.0, by: 0.12) {
            table.contentOffset.y = maxY * CGFloat(fraction)
            table.layoutIfNeeded()
        }
        for fraction in stride(from: 1.0, through: 0.0, by: -0.15) {
            table.contentOffset.y = maxY * CGFloat(fraction)
            table.layoutIfNeeded()
        }
        XCTAssertFalse(table.visibleRows.isEmpty)
    }

    @MainActor func testDidEndDisplayingAndStopDeactivateOffscreenCells() throws {
        let lines: [PlayerLyricLine] = (0..<12).map { index in
            let t = Double(index) * 4.0
            return PlayerLyricLine(id: index, time: t, text: "青い空を見上げて")
                .addingWordTimings([("青い", t, t + 0.8), ("空を", t + 0.8, t + 1.6), ("見上げて", t + 1.6, t + 2.6)])
        }
        let lyrics = PlayerLyrics(lines: lines)
        let anchor = PlayerTimelineAnchor(
            baseElapsed: 1.0,
            hostTimestamp: ProcessInfo.processInfo.systemUptime,
            rate: 1,
            duration: 120
        )

        struct Harness: View {
            let lyrics: PlayerLyrics
            let anchor: PlayerTimelineAnchor
            @State private var hidden = false

            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: 0,
                    bottomOverlayHeight: 180,
                    isActive: true,
                    isPageVisible: true,
                    isInterfaceHidden: $hidden,
                    onSeek: { _ in },
                    topOverlayHeight: 80,
                    isPlaying: true,
                    timelineAnchor: anchor
                )
            }
        }

        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
        let host = UIHostingController(rootView: Harness(lyrics: lyrics, anchor: anchor))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func findTable(in root: UIView) -> NativeLyricsScrollView? {
            if let table = root as? NativeLyricsScrollView { return table }
            for sub in root.subviews {
                if let found = findTable(in: sub) { return found }
            }
            return nil
        }

        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let table = try XCTUnwrap(findTable(in: host.view))
        let visibleCell = try XCTUnwrap(table.displayedCell(forRow: 0))
        XCTAssertTrue(visibleCell.appearance.isPageActive)

        visibleCell.appearance.exitTransition = TimedLineExitTransition(
            startedAt: ProcessInfo.processInfo.systemUptime,
            duration: 0.3,
            fromTime: 1.0,
            toTime: 2.6
        )
        table.tableView(table, didEndDisplaying: visibleCell, forRowAt: IndexPath(row: 0, section: 0))
        XCTAssertFalse(visibleCell.appearance.isPageActive)
        XCTAssertNil(visibleCell.appearance.exitTransition)

        table.tableView(table, willDisplay: visibleCell, forRowAt: IndexPath(row: 0, section: 0))
        XCTAssertTrue(visibleCell.appearance.isPageActive)

        // Simulate an off-screen reusable cell kept inside UITableView.subviews (not in visibleRows).
        let offscreenCell = NativeLyricCell(style: .default, reuseIdentifier: NativeLyricCell.reuseIdentifier)
        offscreenCell.isHidden = true
        offscreenCell.appearance.isPageActive = true
        offscreenCell.appearance.focused = true
        offscreenCell.appearance.exitTransition = TimedLineExitTransition(
            startedAt: ProcessInfo.processInfo.systemUptime,
            duration: 0.3,
            fromTime: 1.0,
            toTime: 2.6
        )
        table.addSubview(offscreenCell)
        XCTAssertFalse(table.visibleRows.contains(where: { $0 === offscreenCell }))

        table.stop()
        XCTAssertFalse(visibleCell.appearance.isPageActive)
        XCTAssertFalse(offscreenCell.appearance.isPageActive)
        XCTAssertNil(offscreenCell.appearance.exitTransition)
    }
}
