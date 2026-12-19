import Foundation
import SwiftUI
import UIKit

public struct CollectionPagePalette: Equatable, Sendable {
    public let background: UIColor
    public let isDark: Bool

    public static let separatorShift: CGFloat = 0.12

    private struct BackgroundMetrics: Sendable {
        let l: Double
        let a: Double
        let b: Double
        let luminance: Double
    }

    private let metrics: BackgroundMetrics?

    public let secondary: UIColor
    public let icon: UIColor
    public let separator: UIColor
    public let highlight: UIColor
    public let swiped: UIColor

    public init(background: UIColor, isDark: Bool) {
        let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
        let resolved = background.resolvedColor(with: traits)
        self.background = resolved
        self.isDark = isDark

        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            self.metrics = nil
            self.secondary = .secondaryLabel.resolvedColor(with: traits)
            self.icon = .tertiaryLabel.resolvedColor(with: traits)
            self.separator = .separator.resolvedColor(with: traits)
            self.highlight = .tertiarySystemFill.resolvedColor(with: traits)
            self.swiped = resolved
            return
        }

        let lr = ArtworkColorSpace.sRGBToLinear(Double(min(1, max(0, red))), power: pow)
        let lg = ArtworkColorSpace.sRGBToLinear(Double(min(1, max(0, green))), power: pow)
        let lb = ArtworkColorSpace.sRGBToLinear(Double(min(1, max(0, blue))), power: pow)
        let lab = ArtworkColorSpace.linearToOKLab(r: lr, g: lg, b: lb, cubeRoot: cbrt)
        let bgY = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
        let metrics = BackgroundMetrics(l: lab.l, a: lab.a, b: lab.b, luminance: bgY)
        self.metrics = metrics

        // Secondary text: Apple Music balanced tier — preserves a subtle hue tint while
        // guaranteeing WCAG >= 4.5:1 legibility whenever contrast headroom permits, yet
        // staying distinctly softer than pure primary text.
        let textChromaScale = 0.28
        let perceptualSecondaryL = isDark ? (metrics.l + (1 - metrics.l) * 0.64) : (metrics.l * 0.56)
        let contrastSecondaryL = Self.lightnessForContrast(
            target: 4.5,
            metrics: metrics,
            isDark: isDark,
            chromaScale: textChromaScale
        )
        let secondaryL = isDark
            ? min(0.92, max(perceptualSecondaryL, contrastSecondaryL))
            : max(0.24, min(perceptualSecondaryL, contrastSecondaryL))
        self.secondary = Self.colorFromOKLab(l: secondaryL, metrics: metrics, chromaScale: textChromaScale)

        // Secondary icons: one half-step softer than secondary text with WCAG >= 3.1:1
        // non-text contrast floor so utility glyphs never compete with titles or artist names.
        let iconChromaScale = 0.32
        let perceptualIconL = metrics.l + (secondaryL - metrics.l) * 0.80
        let contrastIconL = Self.lightnessForContrast(
            target: 3.1,
            metrics: metrics,
            isDark: isDark,
            chromaScale: iconChromaScale
        )
        let iconL: Double
        if isDark {
            let upperBound = max(metrics.l, secondaryL - 0.04)
            iconL = min(upperBound, max(perceptualIconL, contrastIconL))
        } else {
            let lowerBound = min(metrics.l, secondaryL + 0.04)
            iconL = max(lowerBound, min(perceptualIconL, contrastIconL))
        }
        self.icon = Self.colorFromOKLab(l: iconL, metrics: metrics, chromaScale: iconChromaScale)

        // Surface accents: perceptual OKLab shifts with gamut-preserving chroma reduction
        // so saturated covers (yellow, crimson, cobalt) never clip into muddy or neon tints.
        self.separator = Self.surfaceColor(delta: 0.105, darkBoost: 0.165, chromaScale: 0.65, metrics: metrics, isDark: isDark)
        self.highlight = Self.surfaceColor(delta: 0.065, darkBoost: 0.145, chromaScale: 0.78, metrics: metrics, isDark: isDark)
        self.swiped = Self.surfaceColor(delta: 0.048, darkBoost: 0.125, chromaScale: 0.82, metrics: metrics, isDark: isDark)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.background == rhs.background && lhs.isDark == rhs.isDark
    }

    public static func page(_ backdrop: AlbumArtworkBackdrop?, fallback: UIColor = .systemBackground, scheme: ColorScheme) -> Self {
        let effectiveScheme = backdrop?.colorScheme ?? scheme
        return Self(background: backdrop?.uiColor ?? fallback, isDark: effectiveScheme == .dark)
    }

    public func shifted(_ amount: CGFloat) -> UIColor {
        guard amount != 0 else { return background }
        guard let metrics else { return secondary }
        let absAmount = min(1, max(0, Double(abs(amount))))
        let direction: Double = (isDark ? 1 : -1) * (amount >= 0 ? 1 : -1)
        let chromaScale = max(0.28, 1.0 - absAmount * 1.15)
        let darkBoost = direction > 0 ? min(0.18, absAmount * 1.6) * max(0, 1 - metrics.l / 0.35) : 0
        let targetL = min(1, max(0, metrics.l + direction * (absAmount * 0.92 + darkBoost)))
        return Self.colorFromOKLab(l: targetL, metrics: metrics, chromaScale: chromaScale)
    }

    public var controlFill: Color { Color(uiColor: highlight) }
    public var playForeground: Color { Color(uiColor: background) }
    public var secondaryColor: Color { Color(uiColor: secondary) }
    public var iconColor: Color { Color(uiColor: icon) }

    private static func surfaceColor(
        delta: Double,
        darkBoost: Double,
        chromaScale: Double,
        metrics: BackgroundMetrics,
        isDark: Bool
    ) -> UIColor {
        let targetL: Double
        if isDark {
            let nearBlack = max(0, 1 - metrics.l / 0.35)
            targetL = min(0.96, metrics.l + delta + darkBoost * nearBlack)
        } else {
            targetL = max(0.04, metrics.l - delta)
        }
        return colorFromOKLab(l: targetL, metrics: metrics, chromaScale: chromaScale)
    }

    private static func lightnessForContrast(
        target: Double,
        metrics: BackgroundMetrics,
        isDark: Bool,
        chromaScale: Double
    ) -> Double {
        var low = isDark ? metrics.l : 0.0
        var high = isDark ? 1.0 : metrics.l
        for _ in 0..<14 {
            let mid = (low + high) * 0.5
            let linear = inGamutLinearSRGB(l: mid, a: metrics.a * chromaScale, b: metrics.b * chromaScale)
            let cr = contrastRatio(relativeLuminance(linear), metrics.luminance)
            if isDark {
                if cr < target { low = mid } else { high = mid }
            } else {
                if cr < target { high = mid } else { low = mid }
            }
        }
        return isDark ? high : low
    }

    private static func colorFromOKLab(l: Double, metrics: BackgroundMetrics, chromaScale: Double) -> UIColor {
        let linear = inGamutLinearSRGB(l: l, a: metrics.a * chromaScale, b: metrics.b * chromaScale)
        return UIColor(
            red: CGFloat(ArtworkColorSpace.linearToSRGB(linear.x)),
            green: CGFloat(ArtworkColorSpace.linearToSRGB(linear.y)),
            blue: CGFloat(ArtworkColorSpace.linearToSRGB(linear.z)),
            alpha: 1
        )
    }

    private static func inGamutLinearSRGB(l: Double, a: Double, b: Double) -> SIMD3<Float> {
        let clampedL = Float(min(1, max(0, l)))
        let fa = Float(a)
        let fb = Float(b)
        let direct = ArtworkColorSpace.oklabToLinearSRGB(l: clampedL, a: fa, b: fb)
        if isInUnitGamut(direct) { return direct }

        var low: Float = 0
        var high: Float = 1
        for _ in 0..<12 {
            let mid = (low + high) * 0.5
            let candidate = ArtworkColorSpace.oklabToLinearSRGB(l: clampedL, a: fa * mid, b: fb * mid)
            if isInUnitGamut(candidate) { low = mid } else { high = mid }
        }
        let mapped = ArtworkColorSpace.oklabToLinearSRGB(l: clampedL, a: fa * low, b: fb * low)
        return SIMD3<Float>(
            min(1, max(0, mapped.x)),
            min(1, max(0, mapped.y)),
            min(1, max(0, mapped.z))
        )
    }

    private static func isInUnitGamut(_ linear: SIMD3<Float>) -> Bool {
        linear.x >= 0 && linear.x <= 1
            && linear.y >= 0 && linear.y <= 1
            && linear.z >= 0 && linear.z <= 1
    }

    private static func relativeLuminance(_ linear: SIMD3<Float>) -> Double {
        0.2126 * Double(linear.x) + 0.7152 * Double(linear.y) + 0.0722 * Double(linear.z)
    }

    private static func contrastRatio(_ y1: Double, _ y2: Double) -> Double {
        (max(y1, y2) + 0.05) / (min(y1, y2) + 0.05)
    }
}

private struct CollectionPagePaletteKey: EnvironmentKey {
    static let defaultValue: CollectionPagePalette? = nil
}

extension EnvironmentValues {
    public var collectionPagePalette: CollectionPagePalette? {
        get { self[CollectionPagePaletteKey.self] }
        set { self[CollectionPagePaletteKey.self] = newValue }
    }

    /// Enables the Apple Music-style full-bleed immersive cover header on regular Album and Playlist detail pages.
    @Entry public var immersiveCollectionDetailEnabled = false
}

public struct CollectionCircleButtonStyle: ButtonStyle {
    private struct CircleButtonBody: View {
        let configuration: Configuration
        @Environment(\.collectionPagePalette) private var palette

        var body: some View {
            configuration.label
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 48, height: 48)
                .background(palette?.controlFill ?? Color.primary.opacity(0.08), in: .circle)
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }

    public func makeBody(configuration: Configuration) -> some View {
        CircleButtonBody(configuration: configuration)
    }

    public init() {

    }
}
