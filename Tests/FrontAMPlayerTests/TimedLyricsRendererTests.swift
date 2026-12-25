import SwiftUI
import XCTest
@testable import FrontAMPlayer

final class TimedLyricsRendererTests: XCTestCase {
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
}
