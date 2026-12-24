import XCTest
@testable import FrontAMPlayer

final class BackdropMotionTests: XCTestCase {
    private typealias Palette = NowPlayingBackdropPalette

    func testBothModesMoveAcrossCornersWithoutRepeatingTheOldLoop() {
        var pixels = [UInt8]()
        for row in 0..<32 {
            for _ in 0..<32 {
                pixels += row < 16 ? [0, 0, 0, 255] : [255, 0, 80, 255]
            }
        }
        let palette = Palette.make(fromRGBA8: pixels, width: 32, height: 32)
        for lyrics in [false, true] {
            let frames = (0...48).map { palette.frame(at: Double($0), lyrics: lyrics) }
            XCTAssertEqual(frames[0].count, Palette.points.count)
            XCTAssertNotEqual(frames[0], frames[48])
            for index in [0, Palette.meshWidth - 1, Palette.points.count - Palette.meshWidth, Palette.points.count - 1] {
                let reds = frames.map { $0[index].red }
                XCTAssertGreaterThan(reds.max()! - reds.min()!, 0.1)
            }
        }
    }

    func testNeutralArtworkStaysNeutralAndBelowWhiteControls() {
        let pixels = [UInt8](repeating: 255, count: 32 * 32 * 4)
        let palette = Palette.make(fromRGBA8: pixels, width: 32, height: 32)
        for color in palette.frame(at: 8, lyrics: true) {
            XCTAssertEqual(color.red, color.green, accuracy: 0.001)
            XCTAssertEqual(color.green, color.blue, accuracy: 0.001)
            XCTAssertLessThan(color.red, 0.5)
        }
    }
}
