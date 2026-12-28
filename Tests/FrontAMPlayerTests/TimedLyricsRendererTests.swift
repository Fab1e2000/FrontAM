import SwiftUI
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
}
