import Foundation
import UIKit
import XCTest
@testable import FrontAMCore

final class CollectionPagePaletteTests: XCTestCase {
    private func linearRGB(of color: UIColor) -> (r: Double, g: Double, b: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        XCTAssertTrue(color.getRed(&r, green: &g, blue: &b, alpha: &a))
        return (
            ArtworkColorSpace.sRGBToLinear(Double(r), power: pow),
            ArtworkColorSpace.sRGBToLinear(Double(g), power: pow),
            ArtworkColorSpace.sRGBToLinear(Double(b), power: pow)
        )
    }

    private func okLab(of color: UIColor) -> (l: Double, a: Double, b: Double) {
        let lin = linearRGB(of: color)
        return ArtworkColorSpace.linearToOKLab(r: lin.r, g: lin.g, b: lin.b, cubeRoot: cbrt)
    }

    private func contrastRatio(_ c1: UIColor, _ c2: UIColor) -> Double {
        let l1 = linearRGB(of: c1)
        let l2 = linearRGB(of: c2)
        let y1 = 0.2126 * l1.r + 0.7152 * l1.g + 0.0722 * l1.b
        let y2 = 0.2126 * l2.r + 0.7152 * l2.g + 0.0722 * l2.b
        return (max(y1, y2) + 0.05) / (min(y1, y2) + 0.05)
    }

    func testSecondaryAndIconContrastAcrossRepresentativeBackdrops() {
        let cases: [(name: String, color: UIColor, isDark: Bool)] = [
            ("Pure Black", UIColor(red: 0, green: 0, blue: 0, alpha: 1), true),
            ("Pure White", UIColor(red: 1, green: 1, blue: 1, alpha: 1), false),
            ("Daily Recommendation Red", UIColor(red: 184 / 255, green: 39 / 255, blue: 59 / 255, alpha: 1), true),
            ("Hot Chart Crimson-Orange", UIColor(red: 174 / 255, green: 44 / 255, blue: 20 / 255, alpha: 1), true),
            ("Deep Cobalt Blue", UIColor(red: 16 / 255, green: 32 / 255, blue: 90 / 255, alpha: 1), true),
            ("Artist Dark Slate", UIColor(red: 44 / 255, green: 54 / 255, blue: 68 / 255, alpha: 1), true),
            ("Bright Yellow", UIColor(red: 242 / 255, green: 224 / 255, blue: 38 / 255, alpha: 1), false),
            ("Pastel Mint", UIColor(red: 175 / 255, green: 230 / 255, blue: 205 / 255, alpha: 1), false),
            ("Light Boundary Gray", UIColor(red: 152 / 255, green: 152 / 255, blue: 152 / 255, alpha: 1), false),
        ]

        for sample in cases {
            let palette = CollectionPagePalette(background: sample.color, isDark: sample.isDark)
            let secondaryCR = contrastRatio(palette.secondary, palette.background)
            let iconCR = contrastRatio(palette.icon, palette.background)

            XCTAssertGreaterThanOrEqual(secondaryCR, 4.45, "\(sample.name) secondary contrast too low: \(secondaryCR)")
            XCTAssertGreaterThanOrEqual(iconCR, 3.05, "\(sample.name) icon contrast too low: \(iconCR)")
            XCTAssertGreaterThan(secondaryCR, iconCR, "\(sample.name) secondary text should be stronger than icon")

            let bgL = okLab(of: palette.background).l
            let secL = okLab(of: palette.secondary).l
            let iconL = okLab(of: palette.icon).l
            let sepL = okLab(of: palette.separator).l
            let highL = okLab(of: palette.highlight).l
            let swipedL = okLab(of: palette.swiped).l

            if sample.isDark {
                XCTAssertLessThan(secL, 0.94, "\(sample.name) secondary text should stay softer than pure white primary")
                XCTAssertGreaterThan(secL, iconL, "\(sample.name) hierarchy: secondary > icon")
                XCTAssertGreaterThan(iconL, sepL, "\(sample.name) hierarchy: icon > separator")
                XCTAssertGreaterThan(sepL, highL, "\(sample.name) hierarchy: separator > highlight")
                XCTAssertGreaterThan(highL, swipedL, "\(sample.name) hierarchy: highlight > swiped")
                XCTAssertGreaterThan(swipedL, bgL, "\(sample.name) hierarchy: swiped > background")
            } else {
                XCTAssertGreaterThan(secL, 0.22, "\(sample.name) secondary text should stay softer than pure black primary")
                XCTAssertLessThan(secL, iconL, "\(sample.name) hierarchy: secondary < icon")
                XCTAssertLessThan(iconL, sepL, "\(sample.name) hierarchy: icon < separator")
                XCTAssertLessThan(sepL, highL, "\(sample.name) hierarchy: separator < highlight")
                XCTAssertLessThan(highL, swipedL, "\(sample.name) hierarchy: highlight < swiped")
                XCTAssertLessThan(swipedL, bgL, "\(sample.name) hierarchy: swiped < background")
            }
        }
    }

    func testBorderlineDarkBackdropPreservesHierarchyBelowPrimaryWhite() {
        let borderline = UIColor(red: 138 / 255, green: 138 / 255, blue: 138 / 255, alpha: 1) // okL ~ 0.65
        let palette = CollectionPagePalette(background: borderline, isDark: true)
        let secL = okLab(of: palette.secondary).l
        let iconL = okLab(of: palette.icon).l
        XCTAssertLessThanOrEqual(secL, 0.93)
        XCTAssertGreaterThan(secL - iconL, 0.03)
    }

    func testSaturatedBackdropPreservesHueWithoutChannelClipping() {
        let dailyRed = UIColor(red: 184 / 255, green: 39 / 255, blue: 59 / 255, alpha: 1)
        let palette = CollectionPagePalette(background: dailyRed, isDark: true)
        let bgLab = okLab(of: dailyRed)
        let secLab = okLab(of: palette.secondary)

        // Secondary text keeps the warm red hue direction while strongly attenuating chroma
        XCTAssertGreaterThan(secLab.a, 0)
        XCTAssertLessThan(hypot(secLab.a, secLab.b), hypot(bgLab.a, bgLab.b) * 0.45)

        let bgAngle = atan2(bgLab.b, bgLab.a)
        let secAngle = atan2(secLab.b, secLab.a)
        XCTAssertEqual(bgAngle, secAngle, accuracy: 0.12)
    }
}
