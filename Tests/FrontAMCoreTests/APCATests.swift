import SwiftUI
import XCTest
@testable import FrontAMCore

final class APCATests: XCTestCase {
    private func scheme(_ hex: UInt32) -> ColorScheme {
        AlbumArtworkBackdrop(red: Double((hex >> 16) & 0xFF) / 255,
                             green: Double((hex >> 8) & 0xFF) / 255,
                             blue: Double(hex & 0xFF) / 255).colorScheme
    }

    func testReferenceContrastMatchesPublishedValues() {
        // APCA reference pairs: #888 text on white ≈ Lc 63.1, white text on #888 ≈ Lc -68.5.
        let gray = APCA.luminance(linearRed: 0.2462, green: 0.2462, blue: 0.2462)
        XCTAssertEqual(APCA.contrast(text: gray, background: 1), 63.1, accuracy: 0.5)
        XCTAssertEqual(APCA.contrast(text: 1, background: gray), -68.5, accuracy: 0.5)
    }

    func testSaturatedMidTonesKeepWhiteText() {
        XCTAssertEqual(scheme(0xF7532D), .dark)   // red
        XCTAssertEqual(scheme(0xE055D2), .dark)   // magenta
        XCTAssertEqual(scheme(0x3456C4), .dark)   // royal blue
    }

    func testBrightColorsUseDarkText() {
        XCTAssertEqual(scheme(0xFFBD00), .light)  // amber
        XCTAssertEqual(scheme(0x40C5FC), .light)  // sky blue
        XCTAssertEqual(scheme(0xFFFFFF), .light)
        XCTAssertEqual(scheme(0x000000), .dark)
    }
}
