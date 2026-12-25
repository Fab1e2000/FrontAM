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

    func testChromaticCoverPreservesSaturationAndSteadyDriftWithoutStalling() {
        func makeCover(withCrimsonAccent: Bool) -> [UInt8] {
            var pixels = [UInt8]()
            for y in 0..<64 {
                for x in 0..<64 {
                    if y < 18 {
                        pixels += [148, 184, 218, 255]
                    } else if y < 56 {
                        pixels += [30, 68, 100, 255]
                    } else if !withCrimsonAccent || x < 54 {
                        pixels += [6, 12, 22, 255]
                    } else {
                        pixels += [238, 48, 68, 255]
                    }
                }
            }
            return pixels
        }

        let palette = Palette.make(fromRGBA8: makeCover(withCrimsonAccent: true), width: 64, height: 64)
        let plainPalette = Palette.make(fromRGBA8: makeCover(withCrimsonAccent: false), width: 64, height: 64)
        var minStepDelta: Float = .greatestFiniteMagnitude
        var peakBlueMinusRed: Float = 0
        var peakRedGainFromAccent: Float = 0

        var previous = palette.frame(at: 0, lyrics: true)
        for second in 1...36 {
            let current = palette.frame(at: Double(second), lyrics: true)
            let plain = plainPalette.frame(at: Double(second), lyrics: true)
            var stepDelta: Float = 0
            var minLuma: Float = 1
            var maxLuma: Float = 0

            for index in current.indices {
                let c = current[index]
                let p = previous[index]
                let dr = c.red - p.red
                let dg = c.green - p.green
                let db = c.blue - p.blue
                stepDelta += (dr * dr + dg * dg + db * db).squareRoot()

                peakBlueMinusRed = max(peakBlueMinusRed, c.blue - c.red)
                peakRedGainFromAccent = max(peakRedGainFromAccent, (c.red - c.green) - (plain[index].red - plain[index].green))
                let luma = 0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue
                minLuma = min(minLuma, luma)
                maxLuma = max(maxLuma, luma)
                XCTAssertLessThan(luma, 0.52)
            }

            minStepDelta = min(minStepDelta, stepDelta / Float(current.count))
            XCTAssertGreaterThan(maxLuma - minLuma, 0.08)
            previous = current
        }

        XCTAssertGreaterThan(peakBlueMinusRed, 0.16)
        XCTAssertGreaterThan(peakRedGainFromAccent, 0.03)
        XCTAssertGreaterThan(minStepDelta, 0.005)
    }

    func testHighKeyPastelCoverLiftsBrightnessAndSoftensNeonStrokesIntoMist() {
        var pastel = [UInt8]()
        for y in 0..<64 {
            for x in 0..<64 {
                // Thin diagonal neon-lime strokes over pastel lavender & white
                let onNeonStroke = (x + y) % 13 == 0 && y > 32
                if onNeonStroke {
                    pastel += [80, 255, 95, 255]
                } else if (x / 8 + y / 8) % 3 == 0 {
                    pastel += [238, 232, 248, 255]
                } else if y < 36 {
                    pastel += [186, 156, 224, 255]
                } else {
                    pastel += [146, 110, 198, 255]
                }
            }
        }

        let palette = Palette.make(fromRGBA8: pastel, width: 64, height: 64)
        XCTAssertEqual(palette.menuScheme(at: CGPoint(x: 0.5, y: 0.25)), .dark)

        let upperVertices = Palette.points.indices.filter { Palette.points[$0].y <= 0.45 }
        let frame = palette.frame(at: 6, lyrics: true)
        let upperMeanLuma = upperVertices.reduce(Float(0)) { sum, idx in
            let c = frame[idx]
            return sum + (0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue)
        } / Float(upperVertices.count)
        XCTAssertGreaterThan(upperMeanLuma, 0.40)

        for second in stride(from: 0, through: 30, by: 3) {
            for color in palette.frame(at: Double(second), lyrics: true) {
                // Thin neon-lime strokes should diffuse into cool sage-lilac mist rather than a dark green patch.
                let isDarkSwampGreen = color.green > color.blue + 0.03 && color.green < 0.38
                XCTAssertFalse(isDarkSwampGreen)
            }
        }
    }

    func testLyricsMixInterpolatesSmoothlyBetweenArtworkAndLyricsModes() {
        var pixels = [UInt8]()
        for row in 0..<32 {
            for _ in 0..<32 {
                pixels += row < 16 ? [15, 35, 70, 255] : [140, 190, 235, 255]
            }
        }
        let palette = Palette.make(fromRGBA8: pixels, width: 32, height: 32)
        let artworkFrame = palette.frame(at: 5, lyrics: false)
        let midFrame = palette.frame(at: 5, lyricsMix: 0.5)
        let lyricsFrame = palette.frame(at: 5, lyrics: true)

        XCTAssertEqual(artworkFrame, palette.frame(at: 5, lyricsMix: 0))
        XCTAssertEqual(lyricsFrame, palette.frame(at: 5, lyricsMix: 1))
        XCTAssertNotEqual(artworkFrame, midFrame)
        XCTAssertNotEqual(lyricsFrame, midFrame)
    }
}
