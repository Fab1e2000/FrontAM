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
}
