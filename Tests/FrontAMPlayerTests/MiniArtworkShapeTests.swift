import UIKit
import XCTest
@testable import FrontAMPlayer

@MainActor final class MiniArtworkShapeTests: XCTestCase {
    private func cover(width: Int, height: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: .init(width: width, height: height), format: format).image { context in
            UIColor.red.setFill()
            context.fill(.init(x: 0, y: 0, width: width, height: height))
        }
    }

    func testMiniCoverTakesItsOwnRatioAndASquareOneFillsTheSlot() throws {
        let view = BackdropImageSurface.CrossfadeView()
        view.frame = .init(x: 0, y: 0, width: 30, height: 30)
        let base = try XCTUnwrap(view.subviews.first as? UIImageView)
        view.setImage(cover(width: 300, height: 150), animated: false)
        XCTAssertEqual(base.frame, .init(x: 0, y: 7.5, width: 30, height: 15))
        XCTAssertGreaterThan(base.layer.cornerRadius, 0)
        view.setImage(cover(width: 200, height: 200), animated: false)
        XCTAssertEqual(base.frame, view.bounds)
        XCTAssertEqual(base.layer.cornerRadius, 0)
    }

    func testInterruptedCrossfadeSnapshotFillsTheSlotWithoutStretching() throws {
        let view = BackdropImageSurface.CrossfadeView()
        view.frame = .init(x: 0, y: 0, width: 30, height: 30)
        let base = try XCTUnwrap(view.subviews.first as? UIImageView)
        view.setImage(cover(width: 300, height: 150), animated: false)
        view.setImage(cover(width: 150, height: 300), animated: true)
        view.setImage(cover(width: 200, height: 200), animated: true)
        XCTAssertEqual(base.image?.size, view.bounds.size)
        XCTAssertEqual(base.frame, view.bounds)
        view.stop()
    }
}
