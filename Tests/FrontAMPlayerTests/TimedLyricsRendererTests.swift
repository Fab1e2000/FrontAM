import SwiftUI
import XCTest
@testable import FrontAMPlayer

final class TimedLyricsRendererTests: XCTestCase {
    @MainActor func testRenderedSweepAndLift() throws {
        let line = PlayerLyricLine(id: 0, time: 1, text: "田田")
            .addingWordTimings([("田", 1, 1.2), ("田", 1.2, 2.4)])
        func sample(_ time: Double) throws -> [UInt8] {
            let view = Text(verbatim: line.text).font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .textRenderer(TimedLyricsRenderer(words: line.words, time: time, fontSize: 34,
                                                  reducesMotion: false, increasedContrast: false))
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
        func peak(_ pixels: [UInt8], _ range: Range<Int>) -> UInt8 {
            (0..<144).map { y in pixels[(240*y + range.lowerBound)..<(240*y + range.upperBound)].max() ?? 0 }.max() ?? 0
        }
        let before = try sample(0.9)
        let mid = try sample(1.8)
        let after = try sample(2.8)
        XCTAssertLessThan(peak(before, 0..<96), 120)
        XCTAssertGreaterThan(peak(mid, 0..<96), 245)
        XCTAssertGreaterThan(peak(mid, 105..<124), peak(mid, 166..<186))
        XCTAssertGreaterThan(peak(after, 166..<186), 245)
        let topBefore = try XCTUnwrap(before.firstIndex { $0 > 60 }) / 240
        let topAfter = try XCTUnwrap(after.firstIndex { $0 > 60 }) / 240
        XCTAssertEqual(topBefore - topAfter, 6, accuracy: 1)
        XCTAssertEqual(try sample(1.8), mid)
    }
}
