import CoreImage
import UIKit
import XCTest
@testable import FrontAMPages

final class HomeQuickActionBackdropTests: XCTestCase {
    @MainActor func testCaptionUsesTheCoverAccentEvenWhenTheBottomOfTheCoverIsGray() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let bounds = CGRect(x: 0, y: 0, width: 248, height: 248)
        let cover = UIGraphicsImageRenderer(size: bounds.size, format: format).image { renderer in
            UIColor(white: 0.8, alpha: 1).setFill()
            renderer.fill(bounds)
            UIColor.green.setFill()
            renderer.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        }
        let renderer = HomePlaylistArtworkRenderer()
        let card = await renderer.render(cover, key: "gray-with-green-accent", scale: 1, usesGradientBlur: true)
        let image = CIImage(cgImage: try XCTUnwrap(card?.background.cgImage))
        let context = CIContext()
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.linearSRGB))
        func pixel(atDepth depth: Int) -> [Float] {
            var rgba = [Float](repeating: 0, count: 4)
            context.render(image, toBitmap: &rgba, rowBytes: 16,
                           bounds: CGRect(x: 150, y: 329 - depth, width: 1, height: 1),
                           format: .RGBAf, colorSpace: space)
            return rgba
        }
        let top = pixel(atDepth: 30), middle = pixel(atDepth: 200), bottom = pixel(atDepth: 329)
        XCTAssertEqual(top[0], 0.604, accuracy: 0.02)
        XCTAssertEqual(top[1], top[0], accuracy: 0.01)
        XCTAssertGreaterThan(top[0], middle[0])
        XCTAssertGreaterThan(middle[0], bottom[0])
        XCTAssertEqual(bottom[0], 0, accuracy: 0.01)
        XCTAssertEqual(bottom[1], 0.14 / 0.7152, accuracy: 0.015)
        XCTAssertEqual(bottom[2], 0, accuracy: 0.01)
    }

    func testHomeRibbonPaletteMatchesAllCuratedFamiliesAndMonochrome() {
        XCTAssertEqual(HomeRibbonPalette.match(red: 1.0, green: 0.30, blue: 0.55), .sakuraPink)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.90, green: 0.14, blue: 0.22), .crimsonRose)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.95, green: 0.38, blue: 0.14), .coralOrange)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.88, green: 0.62, blue: 0.12), .amberGold)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.12, green: 0.68, blue: 0.40), .forestGreen)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.08, green: 0.65, blue: 0.68), .lakeTeal)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.15, green: 0.55, blue: 0.96), .skyBlue)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.15, green: 0.26, blue: 0.82), .deepIndigo)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.50, green: 0.28, blue: 0.98), .irisPurple)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.78, green: 0.20, blue: 0.72), .plumMagenta)
        // Grayscale / black / white covers map to neutral graphiteSilver
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.95, green: 0.95, blue: 0.95), .graphiteSilver)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.50, green: 0.50, blue: 0.52), .graphiteSilver)
        XCTAssertEqual(HomeRibbonPalette.match(red: 0.05, green: 0.06, blue: 0.07), .graphiteSilver)
    }

    @MainActor func testHomeMeshSpeedTrackStaysWithinBoundsAndMonotonic() {
        var sequence: [Double] = [0.1, 0.9, 0.3, 0.8, 0.2, 0.7, 0.4, 0.95]
        var cursor = 0
        let track = HomeMeshSpeedTrack(initialPhase: 1.5) {
            let value = sequence[cursor % sequence.count]
            cursor += 1
            return value
        }

        let dt = 0.05
        var previousPhase = track.phase(at: 0)
        var minObservedRate = Double.greatestFiniteMagnitude
        var maxObservedRate = 0.0

        for step in 1...400 {
            let elapsed = Double(step) * dt
            let nextPhase = track.phase(at: elapsed)
            let rate = (nextPhase - previousPhase) / dt
            XCTAssertGreaterThan(nextPhase, previousPhase)
            minObservedRate = min(minObservedRate, rate)
            maxObservedRate = max(maxObservedRate, rate)
            previousPhase = nextPhase
        }

        let minAllowed = HomeMeshSpeedTrack.minMultiplier * HomeMeshSpeedTrack.baseShaderSpeed - 1e-6
        let maxAllowed = HomeMeshSpeedTrack.maxMultiplier * HomeMeshSpeedTrack.baseShaderSpeed + 1e-6
        XCTAssertGreaterThanOrEqual(minObservedRate, minAllowed)
        XCTAssertLessThanOrEqual(maxObservedRate, maxAllowed)
        XCTAssertGreaterThan(maxObservedRate - minObservedRate, 0.15)
        // Re-reading the same timestamp does not advance phase (keeps zoom transitions locked).
        XCTAssertEqual(track.phase(at: 20.0), previousPhase, accuracy: 1e-9)
    }

    func testHomeRibbonPaletteDetailBackdropsAdaptDarkToneAndChromaPerBackdropStyle() {
        func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
            0.2126 * r + 0.7152 * g + 0.0722 * b
        }

        for palette in HomeRibbonPalette.allCases {
            let mesh = palette.detailBackdrop(for: .meshGradient)
            XCTAssertEqual(mesh, palette.detailBackdrop)
            let meshLum = luminance(mesh.red, mesh.green, mesh.blue)

            for darkStyle in [
                HomeFeaturedBackdropStyle.swirl,
                .neuroNoise,
                .liquidMetal,
                .grainCorners,
            ] {
                let adapted = palette.detailBackdrop(for: darkStyle)
                XCTAssertEqual(adapted.colorScheme, .dark, "\(palette) \(darkStyle)")
                let adaptedLum = luminance(adapted.red, adapted.green, adapted.blue)
                XCTAssertLessThan(adaptedLum, meshLum, "\(palette) \(darkStyle)")
                XCTAssertGreaterThan(adaptedLum, 0.01, "\(palette) \(darkStyle)")
            }

            if palette != .graphiteSilver {
                let swirl = palette.detailBackdrop(for: .swirl)
                let liquid = palette.detailBackdrop(for: .liquidMetal)
                let swirlChroma = max(swirl.red, swirl.green, swirl.blue) - min(swirl.red, swirl.green, swirl.blue)
                let liquidChroma = max(liquid.red, liquid.green, liquid.blue) - min(liquid.red, liquid.green, liquid.blue)
                XCTAssertLessThan(liquidChroma, swirlChroma, "\(palette) liquidMetal should temper chroma")
            }
        }
    }
}
