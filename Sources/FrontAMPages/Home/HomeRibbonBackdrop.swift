import CoreGraphics
import CoreImage
import FrontAMCore
import Metal
import MetalKit
import SwiftUI
import UIKit

/// Eleven curated fluid-mesh palettes for featured home cards and their detail pages,
/// tuned for consistent visual polish and white-typography legibility.
public enum HomeRibbonPalette: String, CaseIterable, Codable, Hashable, Sendable {
    case sakuraPink
    case crimsonRose
    case coralOrange
    case amberGold
    case forestGreen
    case lakeTeal
    case skyBlue
    case deepIndigo
    case irisPurple
    case plumMagenta
    case graphiteSilver

    public static let chromaticPalettes: [HomeRibbonPalette] = [
        .sakuraPink,
        .crimsonRose,
        .coralOrange,
        .amberGold,
        .forestGreen,
        .lakeTeal,
        .skyBlue,
        .deepIndigo,
        .irisPurple,
        .plumMagenta,
    ]

    public static func defaultPalette(for action: HomeQuickAction) -> HomeRibbonPalette {
        switch action {
        case .dailySongs: return .sakuraPink
        case .styleDailySongs, .hotSongs: return .irisPurple
        default: return .graphiteSilver
        }
    }

    public var detailBackdrop: AlbumArtworkBackdrop {
        detailBackdrop(for: .meshGradient)
    }

    public var artistsBackground: Color {
        artistsBackground(for: .meshGradient)
    }

    public func detailBackdrop(for style: HomeFeaturedBackdropStyle) -> AlbumArtworkBackdrop {
        let rgb = adjustedDetailRGB(for: style, isArtistsShelf: false)
        return AlbumArtworkBackdrop(red: rgb.0, green: rgb.1, blue: rgb.2)
    }

    public func artistsBackground(for style: HomeFeaturedBackdropStyle) -> Color {
        let rgb = adjustedDetailRGB(for: style, isArtistsShelf: true)
        return Color(.sRGB, red: rgb.0, green: rgb.1, blue: rgb.2)
    }

    private func adjustedDetailRGB(
        for style: HomeFeaturedBackdropStyle,
        isArtistsShelf: Bool
    ) -> (Double, Double, Double) {
        let blendParams: (t: Double, chromaScale: Double)? = switch style {
        case .meshGradient, .firstSongCover: nil
        case .swirl:        (t: 0.42, chromaScale: 0.92)
        case .neuroNoise:   (t: 0.30, chromaScale: 0.92)
        case .liquidMetal:  (t: 0.35, chromaScale: 0.62)
        case .grainCorners: (t: 0.32, chromaScale: 0.84)
        }
        guard let blendParams else {
            return isArtistsShelf ? artistsBackgroundRGB : detailBackdropRGB
        }
        let dark = meshStops.darkBase
        let darkRGB = (Double(dark.x), Double(dark.y), Double(dark.z))
        let midRGB = detailBackdropRGB
        let effectiveT = isArtistsShelf ? max(0.18, blendParams.t - 0.09) : blendParams.t
        let effectiveChroma = isArtistsShelf ? blendParams.chromaScale * 0.96 : blendParams.chromaScale
        return Self.blendOKLab(from: darkRGB, to: midRGB, t: effectiveT, chromaScale: effectiveChroma)
    }

    private static func blendOKLab(
        from c0: (Double, Double, Double),
        to c1: (Double, Double, Double),
        t: Double,
        chromaScale: Double
    ) -> (Double, Double, Double) {
        let lab0 = ArtworkColorSpace.linearToOKLab(
            r: ArtworkColorSpace.sRGBToLinear(c0.0, power: pow),
            g: ArtworkColorSpace.sRGBToLinear(c0.1, power: pow),
            b: ArtworkColorSpace.sRGBToLinear(c0.2, power: pow),
            cubeRoot: cbrt
        )
        let lab1 = ArtworkColorSpace.linearToOKLab(
            r: ArtworkColorSpace.sRGBToLinear(c1.0, power: pow),
            g: ArtworkColorSpace.sRGBToLinear(c1.1, power: pow),
            b: ArtworkColorSpace.sRGBToLinear(c1.2, power: pow),
            cubeRoot: cbrt
        )
        let l = Float(min(0.95, max(0.06, lab0.l + (lab1.l - lab0.l) * t)))
        let a = Float((lab0.a + (lab1.a - lab0.a) * t) * chromaScale)
        let b = Float((lab0.b + (lab1.b - lab0.b) * t) * chromaScale)

        let direct = ArtworkColorSpace.oklabToLinearSRGB(l: l, a: a, b: b)
        let inGamut: SIMD3<Float>
        if direct.x >= 0, direct.x <= 1, direct.y >= 0, direct.y <= 1, direct.z >= 0, direct.z <= 1 {
            inGamut = direct
        } else {
            var low: Float = 0
            var high: Float = 1
            for _ in 0..<12 {
                let mid = (low + high) * 0.5
                let candidate = ArtworkColorSpace.oklabToLinearSRGB(l: l, a: a * mid, b: b * mid)
                if candidate.x >= 0, candidate.x <= 1,
                   candidate.y >= 0, candidate.y <= 1,
                   candidate.z >= 0, candidate.z <= 1 {
                    low = mid
                } else {
                    high = mid
                }
            }
            let mapped = ArtworkColorSpace.oklabToLinearSRGB(l: l, a: a * low, b: b * low)
            inGamut = SIMD3<Float>(
                min(1, max(0, mapped.x)),
                min(1, max(0, mapped.y)),
                min(1, max(0, mapped.z))
            )
        }
        return (
            Double(ArtworkColorSpace.linearToSRGB(inGamut.x)),
            Double(ArtworkColorSpace.linearToSRGB(inGamut.y)),
            Double(ArtworkColorSpace.linearToSRGB(inGamut.z))
        )
    }

    private var detailBackdropRGB: (Double, Double, Double) {
        switch self {
        case .sakuraPink:     (223 / 255,  79 / 255, 130 / 255) // #DF4F82
        case .crimsonRose:    (224 / 255,  58 / 255,  77 / 255) // #E03A4D
        case .coralOrange:    (230 / 255,  96 / 255,  46 / 255) // #E6602E
        case .amberGold:      (217 / 255, 140 / 255,  24 / 255) // #D98C18
        case .forestGreen:    ( 31 / 255, 168 / 255, 104 / 255) // #1FA868
        case .lakeTeal:       ( 25 / 255, 166 / 255, 172 / 255) // #19A6AC
        case .skyBlue:        ( 43 / 255, 137 / 255, 235 / 255) // #2B89EB
        case .deepIndigo:     ( 59 / 255,  88 / 255, 224 / 255) // #3B58E0
        case .irisPurple:     (128 / 255,  88 / 255, 237 / 255) // #8058ED
        case .plumMagenta:    (206 / 255,  61 / 255, 196 / 255) // #CE3DC4
        case .graphiteSilver: (102 / 255, 110 / 255, 127 / 255) // #666E7F
        }
    }

    private var artistsBackgroundRGB: (Double, Double, Double) {
        switch self {
        case .sakuraPink:     (204 / 255,  61 / 255, 114 / 255) // #CC3D72
        case .crimsonRose:    (202 / 255,  44 / 255,  63 / 255) // #CA2C3F
        case .coralOrange:    (209 / 255,  80 / 255,  34 / 255) // #D15022
        case .amberGold:      (194 / 255, 122 / 255,  16 / 255) // #C27A10
        case .forestGreen:    ( 23 / 255, 147 / 255,  88 / 255) // #179358
        case .lakeTeal:       ( 18 / 255, 145 / 255, 151 / 255) // #129197
        case .skyBlue:        ( 32 / 255, 118 / 255, 214 / 255) // #2076D6
        case .deepIndigo:     ( 46 / 255,  73 / 255, 204 / 255) // #2E49CC
        case .irisPurple:     (110 / 255,  70 / 255, 220 / 255) // #6E46DC
        case .plumMagenta:    (184 / 255,  46 / 255, 174 / 255) // #B82EAE
        case .graphiteSilver: ( 85 / 255,  92 / 255, 108 / 255) // #555C6C
        }
    }

    fileprivate var meshStops: HomeMeshColorStops {
        switch self {
        case .sakuraPink:
            return .init(
                darkBase: .rgb(43, 6, 21),   // #2B0615
                color0: .rgb(255, 77, 141),  // #FF4D8D
                color1: .rgb(255, 172, 198), // #FFACC6
                color2: .rgb(235, 16, 98),   // #EB1062
                color3: .rgb(255, 212, 226), // #FFD4E2
                veil:   .rgb(250, 139, 176)  // #FA8BB0
            )
        case .crimsonRose:
            return .init(
                darkBase: .rgb(41, 5, 11),   // #29050B
                color0: .rgb(255, 61, 82),   // #FF3D52
                color1: .rgb(255, 163, 173), // #FFA3AD
                color2: .rgb(223, 18, 43),   // #DF122B
                color3: .rgb(255, 209, 214), // #FFD1D6
                veil:   .rgb(247, 121, 135)  // #F77987
            )
        case .coralOrange:
            return .init(
                darkBase: .rgb(41, 13, 4),   // #290D04
                color0: .rgb(255, 110, 56),  // #FF6E38
                color1: .rgb(255, 186, 155), // #FFBA9B
                color2: .rgb(235, 63, 10),   // #EB3F0A
                color3: .rgb(255, 223, 207), // #FFDFCF
                veil:   .rgb(250, 149, 108)  // #FA956C
            )
        case .amberGold:
            return .init(
                darkBase: .rgb(36, 20, 3),   // #241403
                color0: .rgb(245, 166, 35),  // #F5A623
                color1: .rgb(255, 213, 128), // #FFD580
                color2: .rgb(212, 114, 8),   // #D47208
                color3: .rgb(255, 235, 188), // #FFEBBC
                veil:   .rgb(245, 189, 86)   // #F5BD56
            )
        case .forestGreen:
            return .init(
                darkBase: .rgb(5, 33, 20),   // #052114
                color0: .rgb(38, 202, 124),  // #26CA7C
                color1: .rgb(150, 240, 196), // #96F0C4
                color2: .rgb(13, 160, 91),   // #0DA05B
                color3: .rgb(206, 251, 228), // #CEFBE4
                veil:   .rgb(98, 223, 159)   // #62DF9F
            )
        case .lakeTeal:
            return .init(
                darkBase: .rgb(4, 30, 33),   // #041E21
                color0: .rgb(29, 200, 206),  // #1DC8CE
                color1: .rgb(147, 237, 240), // #93EDF0
                color2: .rgb(8, 149, 158),   // #08959E
                color3: .rgb(204, 248, 250), // #CCF8FA
                veil:   .rgb(94, 220, 224)   // #5EDCE0
            )
        case .skyBlue:
            return .init(
                darkBase: .rgb(6, 23, 46),   // #06172E
                color0: .rgb(58, 160, 255),  // #3AA0FF
                color1: .rgb(166, 214, 255), // #A6D6FF
                color2: .rgb(18, 110, 235),  // #126EEB
                color3: .rgb(214, 236, 255), // #D6ECFF
                veil:   .rgb(116, 188, 255)  // #74BCFF
            )
        case .deepIndigo:
            return .init(
                darkBase: .rgb(7, 13, 43),   // #070D2B
                color0: .rgb(75, 107, 255),  // #4B6BFF
                color1: .rgb(168, 184, 255), // #A8B8FF
                color2: .rgb(38, 63, 217),   // #263FD9
                color3: .rgb(214, 222, 255), // #D6DEFF
                veil:   .rgb(126, 149, 255)  // #7E95FF
            )
        case .irisPurple:
            return .init(
                darkBase: .rgb(20, 8, 54),   // #140836
                color0: .rgb(139, 87, 255),  // #8B57FF
                color1: .rgb(200, 179, 255), // #C8B3FF
                color2: .rgb(91, 31, 245),   // #5B1FF5
                color3: .rgb(228, 218, 255), // #E4DAFF
                veil:   .rgb(170, 139, 255)  // #AA8BFF
            )
        case .plumMagenta:
            return .init(
                darkBase: .rgb(36, 6, 33),   // #240621
                color0: .rgb(236, 76, 224),  // #EC4CE0
                color1: .rgb(248, 172, 243), // #F8ACF3
                color2: .rgb(184, 24, 173),  // #B818AD
                color3: .rgb(252, 215, 250), // #FCD7FA
                veil:   .rgb(242, 130, 234)  // #F282EA
            )
        case .graphiteSilver:
            return .init(
                darkBase: .rgb(20, 22, 28),  // #14161C
                color0: .rgb(120, 128, 145), // #788091
                color1: .rgb(180, 188, 203), // #B4BCCB
                color2: .rgb(76, 83, 98),    // #4C5362
                color3: .rgb(220, 225, 235), // #DCE1EB
                veil:   .rgb(150, 158, 174)  // #969EAE
            )
        }
    }

    // MARK: - Cover Color Matching

    /// Extracts dominant artwork clusters and matches them to the closest curated palette.
    public static func match(cgImage: CGImage) -> HomeRibbonPalette {
        autoreleasepool {
            let candidates = AlbumArtworkBackdrop.candidates(from: CIImage(cgImage: cgImage))
            return match(candidates: candidates)
        }
    }

    /// Matches pre-extracted k-means candidates to the nearest curated palette using OKLab hue & lightness.
    public static func match(candidates: [AlbumArtworkBackdrop.Candidate]) -> HomeRibbonPalette {
        guard !candidates.isEmpty else { return .graphiteSilver }

        let accents = candidates.filter { $0.weight >= 0.04 && $0.chroma >= 0.10 }
        let selected = accents.max { $0.weight * $0.chroma < $1.weight * $1.chroma }
            ?? candidates.max { $0.weight < $1.weight }
        guard let color = selected?.color else { return .graphiteSilver }

        return match(red: color.red, green: color.green, blue: color.blue)
    }

    /// Matches a single sRGB color to the nearest curated palette. Low-saturation or very dark colors map to `.graphiteSilver`.
    public static func match(red: Double, green: Double, blue: Double) -> HomeRibbonPalette {
        let maxC = max(red, max(green, blue))
        let minC = min(red, min(green, blue))
        let delta = maxC - minC
        let saturation = maxC > 1e-4 ? (delta / maxC) : 0
        if saturation < 0.16 || maxC < 0.12 {
            return .graphiteSilver
        }

        let sample = okLabPolar(r: red, g: green, b: blue)
        var bestPalette: HomeRibbonPalette = .sakuraPink
        var bestScore = Double.greatestFiniteMagnitude

        for palette in chromaticPalettes {
            let stop = palette.meshStops.color0
            let target = okLabPolar(r: Double(stop.x), g: Double(stop.y), b: Double(stop.z))
            var hueDiff = abs(sample.hue - target.hue)
            if hueDiff > .pi { hueDiff = 2 * .pi - hueDiff }
            let lightnessDiff = abs(sample.lightness - target.lightness)
            let score = hueDiff * 2.2 + lightnessDiff * 0.55
            if score < bestScore {
                bestScore = score
                bestPalette = palette
            }
        }
        return bestPalette
    }

    private static func okLabPolar(r: Double, g: Double, b: Double) -> (lightness: Double, chroma: Double, hue: Double) {
        let lr = ArtworkColorSpace.sRGBToLinear(r, power: pow)
        let lg = ArtworkColorSpace.sRGBToLinear(g, power: pow)
        let lb = ArtworkColorSpace.sRGBToLinear(b, power: pow)
        let lab = ArtworkColorSpace.linearToOKLab(r: lr, g: lg, b: lb, cubeRoot: cbrt)
        let chroma = hypot(lab.a, lab.b)
        let hue = atan2(lab.b, lab.a)
        return (lab.l, chroma, hue)
    }
}

struct HomeRibbonShaderBackdrop: View {
    let action: HomeQuickAction
    var style: HomeFeaturedBackdropStyle = .meshGradient
    var palette: HomeRibbonPalette? = nil
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var runs: Bool { isActive && !reduceMotion }

    var body: some View {
        let resolvedPalette = palette ?? HomeRibbonPalette.defaultPalette(for: action)
        let preset = HomeMeshPreset.make(action: action, style: style, palette: resolvedPalette)
        let stops = preset.stops
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !runs)) { _ in
            let simTime = HomeMeshMetalEngine.simTime(
                for: preset.action,
                style: preset.style,
                initialPhase: preset.phaseOffset,
                isReducedMotion: reduceMotion
            )
            Rectangle().fill(.white).colorEffect(
                ShaderLibrary.bundle(.module).homeRibbonPreview(
                    .boundingRect,
                    .float(simTime),
                    .float(Float(preset.style.shaderIndex)),
                    .float4(stops.darkBase.x, stops.darkBase.y, stops.darkBase.z, 1),
                    .float4(stops.color0.x, stops.color0.y, stops.color0.z, 1),
                    .float4(stops.color1.x, stops.color1.y, stops.color1.z, 1),
                    .float4(stops.color2.x, stops.color2.y, stops.color2.z, 1),
                    .float4(stops.color3.x, stops.color3.y, stops.color3.z, 1)
                )
            )
        }
        .accessibilityHidden(true)
    }
}

struct HomeRibbonBackdrop: View {
    let action: HomeQuickAction
    var style: HomeFeaturedBackdropStyle = .meshGradient
    var palette: HomeRibbonPalette? = nil
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let resolvedPalette = palette ?? HomeRibbonPalette.defaultPalette(for: action)
        let preset = HomeMeshPreset.make(action: action, style: style, palette: resolvedPalette)
        if HomeMeshMetalEngine.shared != nil {
            HomeMeshMetalViewRepresentable(
                preset: preset,
                isActive: isActive && !reduceMotion,
                isReducedMotion: reduceMotion
            )
            .accessibilityHidden(true)
        } else {
            LinearGradient(
                colors: [preset.midSwiftUIColor, preset.fallbackTrailingSwiftUIColor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .accessibilityHidden(true)
        }
    }
}

private struct HomeMeshColorStops: Equatable {
    var darkBase: SIMD4<Float>
    var color0: SIMD4<Float>
    var color1: SIMD4<Float>
    var color2: SIMD4<Float>
    var color3: SIMD4<Float>
    var veil: SIMD4<Float>

    func blended(toward target: HomeMeshColorStops, progress t: Float) -> HomeMeshColorStops {
        HomeMeshColorStops(
            darkBase: simd_mix(darkBase, target.darkBase, SIMD4<Float>(repeating: t)),
            color0: simd_mix(color0, target.color0, SIMD4<Float>(repeating: t)),
            color1: simd_mix(color1, target.color1, SIMD4<Float>(repeating: t)),
            color2: simd_mix(color2, target.color2, SIMD4<Float>(repeating: t)),
            color3: simd_mix(color3, target.color3, SIMD4<Float>(repeating: t)),
            veil:   simd_mix(veil, target.veil, SIMD4<Float>(repeating: t))
        )
    }
}

private extension SIMD4 where Scalar == Float {
    static func rgb(_ r: Float, _ g: Float, _ b: Float) -> SIMD4<Float> {
        SIMD4<Float>(r / 255.0, g / 255.0, b / 255.0, 1.0)
    }
}

private extension HomeFeaturedBackdropStyle {
    var fixedShaderSpeed: Double? {
        switch self {
        case .meshGradient, .firstSongCover: nil
        case .swirl: 0.45       // 1.00x * 0.45
        case .neuroNoise: 0.85  // 1.00x * 0.85
        case .liquidMetal: 0.75 // 1.00x * 0.75
        case .grainCorners: 2.25 // 2.50x * 0.90
        }
    }
}

private struct HomeMeshPreset: Equatable {
    let action: HomeQuickAction
    let style: HomeFeaturedBackdropStyle
    let phaseOffset: Double
    let distortion: Float
    let swirl: Float
    let grainMixer: Float
    let grainOverlay: Float
    let scale: Float
    let rotation: Float
    let stops: HomeMeshColorStops

    var midSwiftUIColor: Color {
        Color(.sRGB, red: Double(stops.color0.x), green: Double(stops.color0.y), blue: Double(stops.color0.z))
    }

    var fallbackTrailingSwiftUIColor: Color {
        let c = style == .meshGradient ? stops.veil : stops.darkBase
        return Color(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }

    var baseSurfaceSIMD: SIMD4<Float> {
        style == .meshGradient ? stops.veil : stops.darkBase
    }

    var baseSurfaceUIColor: UIColor {
        let c = baseSurfaceSIMD
        return UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
    }

    static func make(
        action: HomeQuickAction,
        style: HomeFeaturedBackdropStyle,
        palette: HomeRibbonPalette
    ) -> HomeMeshPreset {
        HomeMeshPreset(
            action: action,
            style: style,
            phaseOffset: action == .dailySongs ? 0.0 : 6.5,
            distortion: 0.62,
            swirl: 0.30,
            grainMixer: 0.0,
            grainOverlay: 0.0,
            scale: 1.0,
            rotation: 0.0,
            stops: palette.meshStops
        )
    }
}

/// Integrates animation phase with a smoothly varying random playback speed in 0.90x...1.45x
/// so motion breathes organically without ever jumping backwards or desynchronizing zoom transitions.
@MainActor
final class HomeMeshSpeedTrack {
    static let baseShaderSpeed: Double = 0.85
    static let minMultiplier: Double = 0.90
    static let maxMultiplier: Double = 1.45
    static let minSegmentDuration: Double = 3.5
    static let maxSegmentDuration: Double = 7.5

    private let randomUnit: () -> Double
    private(set) var phase: Double
    private var lastElapsed: Double?
    private var fromSpeed: Double
    private var targetSpeed: Double
    private var segmentElapsed: Double = 0
    private var segmentDuration: Double

    init(initialPhase: Double, randomUnit: @escaping () -> Double = { Double.random(in: 0...1) }) {
        self.randomUnit = randomUnit
        self.phase = initialPhase
        let initial = Self.sampleSpeed(using: randomUnit)
        self.fromSpeed = initial
        self.targetSpeed = Self.nextTargetSpeed(awayFrom: initial, using: randomUnit)
        self.segmentDuration = Self.sampleDuration(using: randomUnit)
    }

    var currentSpeedMultiplier: Double {
        let u = min(max(segmentElapsed / max(segmentDuration, 0.001), 0), 1)
        let eased = u * u * (3 - 2 * u)
        return fromSpeed + (targetSpeed - fromSpeed) * eased
    }

    func phase(at elapsed: Double) -> Double {
        guard let previous = lastElapsed else {
            lastElapsed = elapsed
            return phase
        }
        let rawDelta = elapsed - previous
        guard rawDelta > 0 else { return phase }
        lastElapsed = elapsed

        let dt = min(rawDelta, 0.1)
        segmentElapsed += dt
        while segmentElapsed >= segmentDuration {
            segmentElapsed -= segmentDuration
            fromSpeed = targetSpeed
            targetSpeed = Self.nextTargetSpeed(awayFrom: fromSpeed, using: randomUnit)
            segmentDuration = Self.sampleDuration(using: randomUnit)
        }

        phase += dt * (currentSpeedMultiplier * Self.baseShaderSpeed)
        return phase
    }

    private static func sampleSpeed(using randomUnit: () -> Double) -> Double {
        let u = min(max(randomUnit(), 0), 1)
        return minMultiplier + (maxMultiplier - minMultiplier) * u
    }

    private static func nextTargetSpeed(awayFrom current: Double, using randomUnit: () -> Double) -> Double {
        let candidate = sampleSpeed(using: randomUnit)
        if abs(candidate - current) >= 0.14 {
            return candidate
        }
        let midpoint = (minMultiplier + maxMultiplier) * 0.5
        let u = min(max(randomUnit(), 0), 1)
        if current >= midpoint {
            return minMultiplier + (midpoint - minMultiplier) * u
        } else {
            return midpoint + (maxMultiplier - midpoint) * u
        }
    }

    private static func sampleDuration(using randomUnit: () -> Double) -> Double {
        let u = min(max(randomUnit(), 0), 1)
        return minSegmentDuration + (maxSegmentDuration - minSegmentDuration) * u
    }
}

private struct HomeMeshUniforms {
    var resolution: SIMD2<Float>
    var pixelRatio: Float
    var time: Float
    var distortion: Float
    var swirl: Float
    var grainMixer: Float
    var grainOverlay: Float
    var scale: Float
    var rotation: Float
    var colorCount: Int32
    var styleIndex: Int32
    var darkBase: SIMD4<Float>
    var color0: SIMD4<Float>
    var color1: SIMD4<Float>
    var color2: SIMD4<Float>
    var color3: SIMD4<Float>
}

@MainActor
private final class HomeMeshMetalEngine {
    static let shared: HomeMeshMetalEngine? = HomeMeshMetalEngine()
    static let clock = ForegroundAnimationClock()
    private static var speedTracks: [HomeQuickAction: HomeMeshSpeedTrack] = [:]

    static func simTime(
        for action: HomeQuickAction,
        style: HomeFeaturedBackdropStyle,
        initialPhase: Double,
        isReducedMotion: Bool
    ) -> Float {
        if isReducedMotion {
            return Float(initialPhase)
        }
        if let fixedSpeed = style.fixedShaderSpeed {
            return Float(initialPhase + clock.elapsed() * fixedSpeed)
        }
        let key: HomeQuickAction = action == .dailySongs ? .dailySongs : .styleDailySongs
        let track: HomeMeshSpeedTrack
        if let existing = speedTracks[key] {
            track = existing
        } else {
            let created = HomeMeshSpeedTrack(initialPhase: initialPhase)
            speedTracks[key] = created
            track = created
        }
        return Float(track.phase(at: clock.elapsed()))
    }

    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState

    private init?() {
        guard
            let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue(),
            let library = try? device.makeDefaultLibrary(bundle: .module),
            let vertexFn = library.makeFunction(name: "homeMeshVertex"),
            let fragmentFn = library.makeFunction(name: "homeMeshFragment")
        else {
            return nil
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFn
        descriptor.fragmentFunction = fragmentFn
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm

        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else {
            return nil
        }

        self.device = device
        self.commandQueue = queue
        self.pipeline = pipeline
    }
}

private struct HomeMeshMetalViewRepresentable: UIViewRepresentable {
    let preset: HomeMeshPreset
    let isActive: Bool
    let isReducedMotion: Bool

    func makeUIView(context: Context) -> HomeMeshMTKView {
        HomeMeshMTKView(preset: preset, isActive: isActive, isReducedMotion: isReducedMotion)
    }

    func updateUIView(_ view: HomeMeshMTKView, context: Context) {
        view.apply(preset: preset, isActive: isActive, isReducedMotion: isReducedMotion)
    }
}

@MainActor
private final class HomeMeshMTKView: MTKView, MTKViewDelegate {
    private static let colorTransitionDuration: CFTimeInterval = 0.45

    private let engine: HomeMeshMetalEngine?
    private var preset: HomeMeshPreset
    private var isReducedMotion: Bool
    private var desiredActive: Bool
    private var fromStops: HomeMeshColorStops
    private var displayedStops: HomeMeshColorStops
    private var transitionStart: CFTimeInterval?
    private var hasDrawnFrame = false
    private var lastDrawnDrawableSize: CGSize = .zero
    private var needsStaticRedraw = false
    private var staticDrawScheduled = false
    private var activeObserver: (any NSObjectProtocol)?

    private var canSubmitDrawNow: Bool {
        window != nil && UIApplication.shared.applicationState == .active && bounds.width > 1 && bounds.height > 1
    }

    private var isTransitioningColor: Bool {
        transitionStart != nil
    }

    init(preset: HomeMeshPreset, isActive: Bool, isReducedMotion: Bool) {
        self.engine = HomeMeshMetalEngine.shared
        self.preset = preset
        self.isReducedMotion = isReducedMotion
        self.desiredActive = isActive
        self.fromStops = preset.stops
        self.displayedStops = preset.stops
        super.init(frame: .zero, device: engine?.device)
        isOpaque = true
        backgroundColor = preset.baseSurfaceUIColor
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = false
        contentScaleFactor = 2.0
        preferredFramesPerSecond = 60
        isUserInteractionEnabled = false
        let baseSurface = preset.baseSurfaceSIMD
        clearColor = MTLClearColor(
            red: Double(baseSurface.x),
            green: Double(baseSurface.y),
            blue: Double(baseSurface.z),
            alpha: 1
        )
        delegate = self
        isPaused = !isActive
        activeObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.needsStaticRedraw || !self.hasDrawnFrame else { return }
                self.scheduleStaticDrawIfNeeded()
            }
        }
    }

    isolated deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func apply(preset: HomeMeshPreset, isActive: Bool, isReducedMotion: Bool) {
        let stopsChanged = self.preset.stops != preset.stops
        let motionChanged = self.isReducedMotion != isReducedMotion
        let otherChanged = self.preset != preset
        self.preset = preset
        self.isReducedMotion = isReducedMotion
        self.desiredActive = isActive
        backgroundColor = preset.baseSurfaceUIColor
        let baseSurface = preset.baseSurfaceSIMD
        clearColor = MTLClearColor(
            red: Double(baseSurface.x),
            green: Double(baseSurface.y),
            blue: Double(baseSurface.z),
            alpha: 1
        )

        if stopsChanged {
            if hasDrawnFrame && !isReducedMotion {
                fromStops = displayedStops
                transitionStart = CACurrentMediaTime()
            } else {
                fromStops = preset.stops
                displayedStops = preset.stops
                transitionStart = nil
            }
        }

        let shouldPause = !(isActive || isTransitioningColor)
        if isPaused != shouldPause {
            isPaused = shouldPause
        }

        if otherChanged || motionChanged || !hasDrawnFrame {
            if isPaused {
                needsStaticRedraw = true
                scheduleStaticDrawIfNeeded()
            } else {
                needsStaticRedraw = false
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1 else { return }
        if !hasDrawnFrame || lastDrawnDrawableSize != drawableSize {
            needsStaticRedraw = true
            scheduleStaticDrawIfNeeded()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, !hasDrawnFrame || needsStaticRedraw {
            needsStaticRedraw = true
            scheduleStaticDrawIfNeeded()
        }
    }

    private func scheduleStaticDrawIfNeeded() {
        guard isPaused, needsStaticRedraw, canSubmitDrawNow, !staticDrawScheduled else { return }
        staticDrawScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.staticDrawScheduled = false
            guard self.isPaused, self.needsStaticRedraw, self.canSubmitDrawNow else { return }
            self.draw()
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        if !hasDrawnFrame || lastDrawnDrawableSize != size {
            needsStaticRedraw = true
            scheduleStaticDrawIfNeeded()
        }
    }

    func draw(in view: MTKView) {
        guard
            window != nil,
            UIApplication.shared.applicationState != .background,
            let engine,
            drawableSize.width > 1,
            drawableSize.height > 1,
            let drawable = currentDrawable,
            let passDesc = currentRenderPassDescriptor,
            let cmd = engine.commandQueue.makeCommandBuffer()
        else {
            return
        }

        if let start = transitionStart {
            let raw = (CACurrentMediaTime() - start) / Self.colorTransitionDuration
            if raw >= 1.0 {
                displayedStops = preset.stops
                fromStops = preset.stops
                transitionStart = nil
                if !desiredActive {
                    isPaused = true
                }
            } else {
                let clamped = max(0.0, min(1.0, raw))
                // Smooth cubic ease-in-out
                let eased = clamped < 0.5
                    ? 4 * clamped * clamped * clamped
                    : 1 - pow(-2 * clamped + 2, 3) / 2
                displayedStops = fromStops.blended(toward: preset.stops, progress: Float(eased))
            }
        } else {
            displayedStops = preset.stops
        }

        let simTime = HomeMeshMetalEngine.simTime(
            for: preset.action,
            style: preset.style,
            initialPhase: preset.phaseOffset,
            isReducedMotion: isReducedMotion
        )

        passDesc.colorAttachments[0].loadAction = .dontCare

        var uniforms = HomeMeshUniforms(
            resolution: SIMD2<Float>(Float(drawableSize.width), Float(drawableSize.height)),
            pixelRatio: Float(contentScaleFactor),
            time: simTime,
            distortion: preset.distortion,
            swirl: preset.swirl,
            grainMixer: preset.grainMixer,
            grainOverlay: preset.grainOverlay,
            scale: preset.scale,
            rotation: preset.rotation,
            colorCount: 4,
            styleIndex: preset.style.shaderIndex,
            darkBase: displayedStops.darkBase,
            color0: displayedStops.color0,
            color1: displayedStops.color1,
            color2: displayedStops.color2,
            color3: displayedStops.color3
        )

        if let encoder = cmd.makeRenderCommandEncoder(descriptor: passDesc) {
            encoder.setRenderPipelineState(engine.pipeline)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<HomeMeshUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<HomeMeshUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.endEncoding()
        }

        cmd.present(drawable)
        cmd.commit()
        hasDrawnFrame = true
        lastDrawnDrawableSize = drawableSize
        needsStaticRedraw = false
    }
}
