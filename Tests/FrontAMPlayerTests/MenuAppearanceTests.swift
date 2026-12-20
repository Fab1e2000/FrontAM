import SwiftUI
import XCTest
@testable import FrontAMPlayer

@MainActor final class MenuAppearanceTests: XCTestCase {
    func testMenuUsesItsCurrentPositionInThePlayerBackdrop() {
        let geometry = NowPlayingGeometry()
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 400, height: 800)) as! UIWindow
        let surface = UIView(frame: window.bounds)
        let control = UIView(frame: CGRect(x: 330, y: 0, width: 44, height: 44))
        window.addSubview(surface)
        window.addSubview(control)
        geometry.backdropAnchor.view = surface
        XCTAssertEqual(geometry.menuScheme(at: control), .dark)

        let dark = NowPlayingBackdropPalette.Swatch(red: 0.1, green: 0.1, blue: 0.1)
        let light = NowPlayingBackdropPalette.Swatch(red: 0.9, green: 0.9, blue: 0.9)
        geometry.palette = NowPlayingBackdropPalette(
            swatches: [dark, dark, light, dark, dark, light, dark, dark, dark], seed: 0)
        XCTAssertEqual(geometry.menuScheme(at: control), .light)
        control.frame.origin.y = 728
        XCTAssertEqual(geometry.menuScheme(at: control), .dark)

        surface.frame.size = CGSize(width: 800, height: 400)
        control.frame.origin = CGPoint(x: 330, y: 0)
        XCTAssertEqual(geometry.menuScheme(at: control), .dark)
        control.frame.origin.x = 744
        XCTAssertEqual(geometry.menuScheme(at: control), .light)
        control.removeFromSuperview()
        XCTAssertEqual(geometry.menuScheme(at: control), .dark)
    }

    func testCenteredAlertAndRouteControlReadDifferentBackdropPositions() {
        let geometry = NowPlayingGeometry()
        geometry.backdropFrame = CGRect(x: -10, y: -40, width: 400, height: 800)
        XCTAssertEqual(geometry.presentationColorScheme, .dark)
        XCTAssertEqual(geometry.scheme(at: CGPoint(x: 190, y: 720)), .dark)

        let dark = NowPlayingBackdropPalette.Swatch(red: 0.1, green: 0.1, blue: 0.1)
        let light = NowPlayingBackdropPalette.Swatch(red: 0.9, green: 0.9, blue: 0.9)
        geometry.palette = NowPlayingBackdropPalette(
            swatches: [dark, dark, dark, dark, light, dark, dark, dark, dark], seed: 0)

        XCTAssertEqual(geometry.presentationColorScheme, .light)
        XCTAssertEqual(geometry.scheme(at: CGPoint(x: 190, y: 360)), .light)
        XCTAssertEqual(geometry.scheme(at: CGPoint(x: 190, y: 720)), .dark)
    }
}
