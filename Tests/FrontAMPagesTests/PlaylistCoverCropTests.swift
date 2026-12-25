import SwiftUI
import UIKit
import XCTest
@testable import FrontAMPages

final class PlaylistCoverCropTests: XCTestCase {
    private func quadrantImage(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let halfW = size.width / 2
            let halfH = size.height / 2
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: halfW, height: halfH))
            UIColor.green.setFill()
            context.fill(CGRect(x: halfW, y: 0, width: halfW, height: halfH))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: halfH, width: halfW, height: halfH))
            UIColor.yellow.setFill()
            context.fill(CGRect(x: halfW, y: halfH, width: halfW, height: halfH))
        }
    }

    private func pixelRGB(of image: UIImage, at point: CGPoint) -> (r: UInt8, g: UInt8, b: UInt8) {
        let cgImage = image.cgImage!
        let width = cgImage.width
        let height = cgImage.height
        let x = min(max(0, Int(point.x)), width - 1)
        let y = min(max(0, Int(point.y)), height - 1)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(cgImage, in: CGRect(x: -x, y: -(height - 1 - y), width: width, height: height))
        return (pixel[0], pixel[1], pixel[2])
    }

    func testAspectFillAndViewportRoundTripPreserveCropAcrossResize() {
        let baseSize = PlaylistCoverCropGeometry.aspectFillSize(imageSize: CGSize(width: 2000, height: 1000), cropSide: 300)
        XCTAssertEqual(baseSize.width, 600, accuracy: 0.01)
        XCTAssertEqual(baseSize.height, 300, accuracy: 0.01)

        let offset = CGPoint(x: 420, y: 90)
        let normalized = PlaylistCoverCropGeometry.normalizedCropRect(
            cropSide: 300,
            baseSize: baseSize,
            zoomScale: 2,
            contentOffset: offset
        )
        XCTAssertEqual(normalized.origin.x, 420.0 / 1200.0, accuracy: 0.001)
        XCTAssertEqual(normalized.origin.y, 90.0 / 600.0, accuracy: 0.001)
        XCTAssertEqual(normalized.width, 0.25, accuracy: 0.001)
        XCTAssertEqual(normalized.height, 0.5, accuracy: 0.001)

        let resizedBase = PlaylistCoverCropGeometry.aspectFillSize(imageSize: CGSize(width: 2000, height: 1000), cropSide: 450)
        let restored = PlaylistCoverCropGeometry.viewport(for: normalized, cropSide: 450, baseSize: resizedBase)
        XCTAssertEqual(restored.zoomScale, 2, accuracy: 0.01)
        XCTAssertEqual(restored.contentOffset.x, 630, accuracy: 0.5)
        XCTAssertEqual(restored.contentOffset.y, 135, accuracy: 0.5)
    }

    func testCropExtractsRequestedQuadrantAndCapsResolution() {
        let source = quadrantImage(size: CGSize(width: 1600, height: 1600))
        let topRight = PlaylistCoverCropGeometry.crop(
            source,
            normalizedRect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
            maxPixels: 512
        )
        XCTAssertEqual(topRight.size, CGSize(width: 512, height: 512))
        let rgb = pixelRGB(of: topRight, at: CGPoint(x: 256, y: 256))
        XCTAssertLessThan(rgb.r, 20)
        XCTAssertGreaterThan(rgb.g, 230)
        XCTAssertLessThan(rgb.b, 20)
    }

    @MainActor func testCoverSelectionStagesCropAndAppliesOnlyOnConfirm() async throws {
        let selection = PlaylistCoverSelection()
        var confirmed: UIImage?
        selection.onConfirmCrop = { confirmed = $0 }
        let source = quadrantImage(size: CGSize(width: 120, height: 80))
        let png = try XCTUnwrap(source.pngData())

        await selection.loadPhoto { png }
        XCTAssertNil(selection.image)
        XCTAssertNotNil(selection.pendingCrop)

        selection.cancelCrop()
        XCTAssertNil(selection.pendingCrop)
        XCTAssertNil(selection.image)
        XCTAssertNil(confirmed)

        selection.stageCameraImage(source)
        XCTAssertNil(selection.pendingCrop)
        selection.presentStagedCameraCropIfNeeded()
        XCTAssertNotNil(selection.pendingCrop)

        let cropped = PlaylistCoverCropGeometry.crop(source, normalizedRect: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        selection.confirmCrop(cropped)
        XCTAssertNil(selection.pendingCrop)
        XCTAssertTrue(selection.image === cropped)
        XCTAssertTrue(confirmed === cropped)
    }

    func testExtractEditedImageHandlesPortraitOrientationClampingAndHDResolution() throws {
        // Build a raw 2400x1600 sensor bitmap that becomes an upright 1600x2400 portrait image under `.right` orientation.
        // In raw sensor coordinates (before 90° CW `.right` rotation):
        // - Top-right of upright (x: 800..<1600, y: 0..<800) maps from raw top-left? Let's verify by drawing directly
        //   an upright reference and encoding a `.right` rotated CGImage so we test true UIImage.Orientation handling!
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        // Raw 2400x1600 bitmap: left half (x: 0..<1200) is top of `.right` upright (y: 0..<1200),
        // right half (x: 1200..<2400) is bottom of `.right` upright (y: 1200..<2400).
        // Within raw right half (x: 1200..<2400):
        // raw top (y: 0..<800) becomes upright right (x: 800..<1600) -> MAGENTA
        // raw bottom (y: 800..<1600) becomes upright left (x: 0..<800) -> CYAN
        let rawSensor = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1600), format: format).image { ctx in
            UIColor.orange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 1600))
            UIColor.magenta.setFill()
            ctx.fill(CGRect(x: 1200, y: 0, width: 1200, height: 800))
            UIColor.cyan.setFill()
            ctx.fill(CGRect(x: 1200, y: 800, width: 1200, height: 800))
        }
        let rawCG = try XCTUnwrap(rawSensor.cgImage)
        let portrait = UIImage(cgImage: rawCG, scale: 1, orientation: .right)
        XCTAssertEqual(portrait.size, CGSize(width: 1600, height: 2400))

        // Crop bottom 1600x1600 square of upright portrait (y: 800..<2400), with slight rubber-band x: -40, y: 850
        let infoPortrait: [UIImagePickerController.InfoKey: Any] = [
            .originalImage: portrait,
            .cropRect: NSValue(cgRect: CGRect(x: -40, y: 850, width: 1600, height: 1600)),
        ]
        let extracted = try XCTUnwrap(PlaylistCoverCropGeometry.extractEditedImage(from: infoPortrait))
        XCTAssertEqual(extracted.scale, 1)
        XCTAssertEqual(extracted.size, CGSize(width: 1024, height: 1024))
        // Bottom half of extracted square (y = 900) corresponds to upright y > 1200:
        // left side (x = 200) must be CYAN, right side (x = 824) must be MAGENTA, and x = 2 must NOT be black!
        let leftBottom = pixelRGB(of: extracted, at: CGPoint(x: 2, y: 900))
        XCTAssertLessThan(leftBottom.r, 30)
        XCTAssertGreaterThan(leftBottom.g, 220)
        XCTAssertGreaterThan(leftBottom.b, 220)
        let rightBottom = pixelRGB(of: extracted, at: CGPoint(x: 824, y: 900))
        XCTAssertGreaterThan(rightBottom.r, 220)
        XCTAssertLessThan(rightBottom.g, 30)
        XCTAssertGreaterThan(rightBottom.b, 220)

        // Landscape zoomed-out letterbox cropRect (2000x1000 zoomed out to 2000x2000 at y = -500)
        // must produce an undistorted 1024x1024 @1x square with black letterbox bars top & bottom.
        let landscape = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1000), format: format).image { ctx in
            UIColor.green.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        }
        let infoLetterbox: [UIImagePickerController.InfoKey: Any] = [
            .originalImage: landscape,
            .cropRect: NSValue(cgRect: CGRect(x: 0, y: -500, width: 2000, height: 2000)),
        ]
        let letterboxed = try XCTUnwrap(PlaylistCoverCropGeometry.extractEditedImage(from: infoLetterbox))
        XCTAssertEqual(letterboxed.scale, 1)
        XCTAssertEqual(letterboxed.size, CGSize(width: 1024, height: 1024))
        let topBar = pixelRGB(of: letterboxed, at: CGPoint(x: 512, y: 100))
        XCTAssertEqual(topBar.r, 0)
        XCTAssertEqual(topBar.g, 0)
        XCTAssertEqual(topBar.b, 0)
        let centerBand = pixelRGB(of: letterboxed, at: CGPoint(x: 512, y: 512))
        XCTAssertLessThan(centerBand.r, 20)
        XCTAssertGreaterThan(centerBand.g, 230)
        XCTAssertLessThan(centerBand.b, 20)

        // Fallback to `.editedImage` when `.originalImage` is absent caps at <= 1024x1024 @1x.
        let oversizedEdited = UIGraphicsImageRenderer(size: CGSize(width: 1500, height: 1500), format: format).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1500, height: 1500))
        }
        let fallback = try XCTUnwrap(PlaylistCoverCropGeometry.extractEditedImage(from: [.editedImage: oversizedEdited]))
        XCTAssertEqual(fallback.scale, 1)
        XCTAssertEqual(fallback.size, CGSize(width: 1024, height: 1024))
    }
}
