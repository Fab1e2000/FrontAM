import SwiftUI

struct HomeRibbonBackdrop: View {
    let action: HomeQuickAction
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let start = Date.now
    private static let playbackRate = 0.58

    var body: some View {
        let isDaily = action == .dailySongs
        let base = isDaily ? HomeRibbonField.dailyBase : HomeRibbonField.hotBase
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion || !isActive)) { tick in
            let elapsed = reduceMotion ? 0 : max(0, tick.date.timeIntervalSince(Self.start)) * Self.playbackRate
            let ribbons = isDaily ? HomeRibbonField.dailyRibbons(at: elapsed) : HomeRibbonField.hotRibbons(at: elapsed)
            Rectangle().fill(.white).colorEffect(
                ShaderLibrary.bundle(.module).homeRibbons(
                    .boundingRect,
                    .float(isDaily ? 1 : 0),
                    .floatArray(base),
                    .floatArray(ribbons)
                )
            )
        }
        .accessibilityHidden(true)
    }
}

private enum HomeRibbonField {
    private static let tau = Double.pi * 2

    struct RGB: Sendable {
        let r: Double
        let g: Double
        let b: Double

        init(_ r: Double, _ g: Double, _ b: Double) {
            self.r = r / 255.0
            self.g = g / 255.0
            self.b = b / 255.0
        }
    }

    // 每日推荐 · 晨曦丝流（清透樱粉玫）
    static let dailyBase: [Float] = [
        235.0 / 255.0, 33.0 / 255.0, 92.0 / 255.0,   // #eb215c
        189.0 / 255.0, 15.0 / 255.0, 68.0 / 255.0    // #bd0f44
    ]
    private static let dailyWaves: [RGB] = [
        RGB(245, 88, 130), // #f55882
        RGB(171, 12, 62)   // #ab0c3e
    ]
    private static let dailyStreams: [RGB] = [
        RGB(255, 143, 173), // #ff8fad
        RGB(247, 59, 108),  // #f73b6c
        RGB(255, 166, 192), // #ffa6c0
        RGB(209, 17, 75)    // #d1114b
    ]

    // 热歌 · 熔金流霞（舞台霓虹紫红金）
    static let hotBase: [Float] = [
        212.0 / 255.0, 28.0 / 255.0, 75.0 / 255.0,   // #d41c4b
        138.0 / 255.0, 16.0 / 255.0, 83.0 / 255.0    // #8a1053
    ]
    private static let hotWaves: [RGB] = [
        RGB(245, 128, 32), // #f58020
        RGB(117, 11, 75)   // #750b4b
    ]
    private static let hotStreams: [RGB] = [
        RGB(255, 194, 46),  // #ffc22e
        RGB(252, 98, 29),   // #fc621d
        RGB(242, 48, 100),  // #f23064
        RGB(153, 15, 92)    // #990f5c
    ]

    private static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    private static func lerpColor(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        let k = min(1, max(0, t))
        return RGB(
            (a.r + (b.r - a.r) * k) * 255.0,
            (a.g + (b.g - a.g) * k) * 255.0,
            (a.b + (b.b - a.b) * k) * 255.0
        )
    }

    private static func appendRibbon(
        into buffer: inout [Float],
        k0: Double, k1: Double, k2: Double, k3: Double,
        w0: Double, w1: Double,
        center: Double, spread: Double, alpha: Double,
        asymLeft: Double, asymRight: Double,
        color: RGB
    ) {
        buffer.append(Float(k0))
        buffer.append(Float(k1))
        buffer.append(Float(k2))
        buffer.append(Float(k3))
        buffer.append(Float(w0))
        buffer.append(Float(w1))
        buffer.append(Float(center))
        buffer.append(Float(spread))
        buffer.append(Float(alpha))
        buffer.append(Float(asymLeft))
        buffer.append(Float(asymRight))
        buffer.append(Float(color.r))
        buffer.append(Float(color.g))
        buffer.append(Float(color.b))
    }

    static func dailyRibbons(at t: Double) -> [Float] {
        let period = 9.6
        let p = ((t.truncatingRemainder(dividingBy: period)) + period).truncatingRemainder(dividingBy: period) / period
        let th = p * tau
        var out: [Float] = []
        out.reserveCapacity(6 * 14)

        appendRibbon(
            into: &out,
            k0: 0.78 + 0.16 * cos(th),
            k1: 0.56 + 0.18 * sin(th),
            k2: 0.36 + 0.16 * cos(th + 1.1),
            k3: 0.18 + 0.15 * sin(th + 1.1),
            w0: 0.22, w1: 0.17,
            center: 0.48 + 0.16 * sin(th - 0.5),
            spread: 0.56, alpha: 0.76,
            asymLeft: 0.85, asymRight: 1.25,
            color: dailyWaves[0]
        )

        appendRibbon(
            into: &out,
            k0: 0.18 + 0.15 * sin(th + 0.8),
            k1: 0.40 + 0.16 * cos(th + 0.4),
            k2: 0.66 - 0.15 * sin(th),
            k3: 0.88 - 0.14 * cos(th),
            w0: 0.18, w1: 0.22,
            center: 0.68 + 0.12 * cos(th),
            spread: 0.52, alpha: 0.78,
            asymLeft: 1.20, asymRight: 0.85,
            color: dailyWaves[1]
        )

        for i in 0..<4 {
            let s = (Double(i) + p) / 4.0
            let life = pow(max(0, sin(.pi * s)), 1.35)
            let sweep = lerp(1.16, -0.14, s)
            let waveA = 0.16 * sin(s * tau * 1.5 + 0.4)
            let waveB = 0.18 * cos(s * tau * 1.5 - 0.3)
            let cIdx = s * 3.0
            let seg = min(2, Int(floor(cIdx)))
            let col = lerpColor(dailyStreams[seg], dailyStreams[seg + 1], cIdx - Double(seg))

            appendRibbon(
                into: &out,
                k0: sweep + 0.28 + waveA,
                k1: sweep + 0.10 + waveB,
                k2: sweep - 0.10 - waveA * 0.8,
                k3: sweep - 0.28 + waveB * 0.6,
                w0: lerp(0.15, 0.09, s),
                w1: lerp(0.09, 0.16, s),
                center: lerp(0.82, 0.20, s) + 0.08 * sin(s * tau),
                spread: 0.46,
                alpha: 0.94 * life,
                asymLeft: 1.32, asymRight: 0.76,
                color: col
            )
        }
        return out
    }

    static func hotRibbons(at t: Double) -> [Float] {
        let period = 9.2
        let p = ((t.truncatingRemainder(dividingBy: period)) + period).truncatingRemainder(dividingBy: period) / period
        let th = p * tau
        var out: [Float] = []
        out.reserveCapacity(6 * 14)

        appendRibbon(
            into: &out,
            k0: 0.62 + 0.12 * cos(th),
            k1: 0.48 + 0.14 * sin(th),
            k2: 0.54 + 0.12 * cos(th + 1.3),
            k3: 0.42 + 0.12 * sin(th + 1.3),
            w0: 0.22, w1: 0.20,
            center: 0.50 + 0.18 * cos(th),
            spread: 0.58, alpha: 0.72,
            asymLeft: 1.0, asymRight: 1.0,
            color: hotWaves[0]
        )

        appendRibbon(
            into: &out,
            k0: 0.84 + 0.08 * sin(th),
            k1: 0.76 + 0.10 * cos(th),
            k2: 0.82 - 0.08 * sin(th),
            k3: 0.88 - 0.08 * cos(th),
            w0: 0.22, w1: 0.22,
            center: 0.52 - 0.14 * sin(th),
            spread: 0.64, alpha: 0.78,
            asymLeft: 1.0, asymRight: 1.0,
            color: hotWaves[1]
        )

        for i in 0..<4 {
            let s = (Double(i) + p) / 4.0
            let life = pow(max(0, sin(.pi * s)), 1.30)
            let yPos = lerp(1.10, -0.08, s)
            let crestA = 0.15 * sin(s * tau * 1.6 + 0.3)
            let crestB = 0.16 * cos(s * tau * 1.6 - 0.5)
            let cIdx = (1.0 - s) * 3.0
            let seg = min(2, Int(floor(cIdx)))
            let col = lerpColor(hotStreams[seg], hotStreams[seg + 1], cIdx - Double(seg))

            appendRibbon(
                into: &out,
                k0: yPos + 0.10 + crestA,
                k1: yPos + 0.03 - crestB,
                k2: yPos - 0.04 + crestA * 0.8,
                k3: yPos - 0.11 - crestB * 0.7,
                w0: lerp(0.16, 0.10, s),
                w1: lerp(0.11, 0.15, s),
                center: 0.50 + 0.22 * sin(s * tau + 0.7),
                spread: 0.56,
                alpha: 0.94 * life,
                asymLeft: 1.30, asymRight: 0.78,
                color: col
            )
        }
        return out
    }
}
