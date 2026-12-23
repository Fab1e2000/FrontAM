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
}
