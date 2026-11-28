import CoreImage
import UIKit
import XCTest
@testable import FrontAMCore

final class ArtworkTests: XCTestCase {
    func testToastResourcesKeepChineseAndFormatEnglishCounts() throws {
        let chinese = try XCTUnwrap(Bundle.module.url(forResource: "zh-Hans", withExtension: "lproj").flatMap(Bundle.init(url:)))
        let english = try XCTUnwrap(Bundle.module.url(forResource: "en", withExtension: "lproj").flatMap(Bundle.init(url:)))
        XCTAssertEqual(String(localized: "已喜爱", bundle: chinese), "已喜爱")
        XCTAssertEqual(String(localized: "已喜爱", bundle: english), "Favorited")
        let count = 2
        XCTAssertEqual(String(localized: "已添加\(count)首歌曲", bundle: chinese), "已添加2首歌曲")
        XCTAssertEqual(String(localized: "已添加\(count)首歌曲", bundle: english), "Songs added: 2")
    }

    func testGradientBlurKeepsCoverDetailAndSoftensTheCaptionArea() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let coverSize = CGSize(width: 248, height: 248)
        let stripes = UIGraphicsImageRenderer(size: coverSize, format: format).image { renderer in
            UIColor.black.setFill()
            renderer.fill(CGRect(origin: .zero, size: coverSize))
            UIColor.white.setFill()
            for x in stride(from: 0, to: 248, by: 8) {
                renderer.fill(CGRect(x: x, y: 0, width: 4, height: 248))
            }
        }
        let context = CIContext()
        let rendered = try XCTUnwrap(ArtworkGradientBlur.render(stripes, width: 248, coverHeight: 248,
                                                                height: 330, scale: 1, context: context)?.cgImage)
        let image = CIImage(cgImage: rendered)
        func stripeContrast(atDepth depth: Int) -> Int {
            var row = [UInt8](repeating: 0, count: 8 * 4)
            let bounds = CGRect(x: 120, y: rendered.height - 1 - depth, width: 8, height: 1)
            context.render(image, toBitmap: &row, rowBytes: row.count, bounds: bounds,
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            return abs(Int(row[2 * 4]) - Int(row[6 * 4]))
        }
        let top = stripeContrast(atDepth: 100)
        let transition = stripeContrast(atDepth: 204)
        let caption = stripeContrast(atDepth: 285)
        XCTAssertGreaterThan(top, 245)
        XCTAssertGreaterThan(top, transition)
        XCTAssertGreaterThan(transition, caption)
        XCTAssertLessThan(caption, 10)
    }

    func testSRGBAndOKLabReferencePoints() {
        XCTAssertEqual(ArtworkColorSpace.sRGBToLinear(0.5, power: pow), 0.21404114, accuracy: 0.000001)

        let white = ArtworkColorSpace.linearToOKLab(r: 1.0, g: 1.0, b: 1.0, cubeRoot: cbrt)
        XCTAssertEqual(white.l, 1, accuracy: 0.000001)
        XCTAssertEqual(white.a, 0, accuracy: 0.000001)
        XCTAssertEqual(white.b, 0, accuracy: 0.000001)

        let red = ArtworkColorSpace.linearToOKLab(r: 1.0, g: 0.0, b: 0.0, cubeRoot: cbrt)
        let linear = ArtworkColorSpace.oklabToLinearSRGB(l: Float(red.l), a: Float(red.a), b: Float(red.b))
        XCTAssertEqual(linear.x, 1, accuracy: 0.00001)
        XCTAssertEqual(linear.y, 0, accuracy: 0.00001)
        XCTAssertEqual(linear.z, 0, accuracy: 0.00001)
    }

    @MainActor func testFileProviderDecodesAndReusesImageIOThumbnail() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 120), format: format).pngData { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 120))
        }
        try png.write(to: url)
        let provider = FrontAMLocalArtworkProvider()
        XCTAssertNil(provider.cached(url, pixels: 80))
        let first = await provider.load(url, pixels: 80)
        let image = try XCTUnwrap(first)
        XCTAssertEqual(image.cgImage?.width, 80)
        XCTAssertEqual(image.cgImage?.height, 40)

        provider.registerResolvedArtwork("opaque-cover", url: url)
        XCTAssertTrue(provider.cachedResolved("opaque-cover", pixels: 80) === image)
        let second = await provider.load(url, pixels: 80)
        XCTAssertTrue(second === image)

        let other = FrontAMLocalArtworkProvider()
        XCTAssertNil(other.resolvedURL(for: "opaque-cover"))
        XCTAssertNil(other.cached(url, pixels: 80))
    }
}
