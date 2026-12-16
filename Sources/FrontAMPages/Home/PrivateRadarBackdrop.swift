import FrontAMCore
import SwiftUI

struct PrivateRadarBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isActive: Bool
    @State private var clock = PausableAnimationClock()
    private static let playbackRate = 0.58

    private var runs: Bool { isActive && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !runs)) { tick in
            let elapsed = reduceMotion ? 0 : clock.elapsed(at: tick.date) * Self.playbackRate
            Canvas { context, size in
                HeartCornerWaveEngine.draw(context, size: size, time: elapsed)
            }
        }
        .onAppear { clock.setActive(runs) }
        .onChange(of: runs) { _, active in clock.setActive(active) }
        .onDisappear { clock.setActive(false) }
        .accessibilityHidden(true)
    }
}

private enum HeartCornerWaveEngine {
    private static let laminarRest: [Double] = [0.72, 0.51, 0.32, 0.16]
    private static let laminarOut: [(start: Double, end: Double)] = [
        (92, 172),
        (100, 196),
        (106, 222),
        (112, 248)
    ]
    private static let laminarIn: [(start: Double, end: Double)] = [
        (200, 274),
        (216, 288),
        (232, 302),
        (248, 314)
    ]

    private static func clamp01(_ x: Double) -> Double {
        x < 0 ? 0 : (x > 1 ? 1 : x)
    }

    private static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    private static func appleGlide(_ startFrame: Double, _ endFrame: Double, _ phase: Double) -> Double {
        let t = clamp01((phase - startFrame) / (endFrame - startFrame))
        let s3 = t * t * (3 - 2 * t)
        let s5 = t * t * t * (t * (t * 6 - 15) + 10)
        return 0.45 * s3 + 0.55 * s5
    }

    private static func laminarExtent(layer: Int, phase: Double) -> Double {
        if layer == 0 { return 1.0 }
        if layer <= 4 {
            let i = layer - 1
            let span = laminarOut[i]
            return lerp(laminarRest[i], 1.0, appleGlide(span.start, span.end, phase))
        }
        let i = layer - 5
        let span = laminarIn[i]
        return laminarRest[i] * appleGlide(span.start, span.end, phase)
    }

    // Smoothed, occlusion-artifact-free 80 x 9 x 9 x 3 normalized RGB table derived from RadarLightStops.rgb.
    static let laminarStops: [Double] = {
        guard let url = Bundle.module.url(forResource: "RadarLightStops", withExtension: "rgb"),
              let data = try? Data(contentsOf: url), data.count == 80 * 9 * 9 * 3 else { return [] }
        let raw = data.map { Double($0) / 255.0 }
        var out = raw

        func readLayer(_ sample: Int, _ layer: Int) -> [Double] {
            let base = (sample * 9 + layer) * 27
            return Array(raw[base..<(base + 27)])
        }

        func writeLayer(_ sample: Int, _ layer: Int, _ values: [Double]) {
            let base = (sample * 9 + layer) * 27
            for c in 0..<27 {
                out[base + c] = values[c]
            }
        }

        func lerpStops(_ a: [Double], _ b: [Double], _ t: Double) -> [Double] {
            (0..<27).map { lerp(a[$0], b[$0], t) }
        }

        let cleanCutoffs = [
            [15, 17, 16, 18],
            [15, 16, 16, 18]
        ]

        for act in 0..<2 {
            let base = act * 40
            let nextBase = (1 - act) * 40

            for lyr in 0..<4 {
                let hk = cleanCutoffs[act][lyr]
                var seq = (0..<40).map { k in readLayer(base + min(k, hk), lyr) }
                let passes = lyr == 3 ? 6 : 3
                for _ in 0..<passes {
                    var nextSeq = seq
                    for k in 1..<39 {
                        for c in 0..<27 {
                            nextSeq[k][c] = 0.25 * seq[k - 1][c] + 0.5 * seq[k][c] + 0.25 * seq[k + 1][c]
                        }
                    }
                    seq = nextSeq
                }
                for k in 0..<40 {
                    writeLayer(base + k, lyr, seq[k])
                }
            }

            var l4Pre = (0..<15).map { k in readLayer(base + k, 4) }
            for _ in 0..<2 {
                var nextPre = l4Pre
                for k in 1..<14 {
                    for c in 0..<27 {
                        nextPre[k][c] = 0.25 * l4Pre[k - 1][c] + 0.5 * l4Pre[k][c] + 0.25 * l4Pre[k + 1][c]
                    }
                }
                l4Pre = nextPre
            }
            let targetBg = readLayer(nextBase, 0)
            for k in 0..<40 {
                if k <= 14 {
                    writeLayer(base + k, 4, l4Pre[k])
                } else {
                    writeLayer(base + k, 4, lerpStops(l4Pre[14], targetBg, appleGlide(112, 256, Double(k * 8))))
                }
            }

            for idxIn in 0..<4 {
                let lyr = 5 + idxIn
                let span = laminarIn[idxIn]
                let flatEntry = readLayer(base, lyr)
                let targetRest = readLayer(nextBase, idxIn + 1)
                for k in 0..<40 {
                    writeLayer(base + k, lyr, lerpStops(flatEntry, targetRest, appleGlide(span.start, span.end, Double(k * 8))))
                }
            }
        }
        return out
    }()

    static func draw(_ context: GraphicsContext, size: CGSize, time: Double) {
        let rect = CGRect(origin: .zero, size: size)
        guard !laminarStops.isEmpty else {
            context.fill(Path(rect), with: .color(.orange))
            return
        }

        let frame = (time * 60).truncatingRemainder(dividingBy: 640)
        let phase = frame.truncatingRemainder(dividingBy: 320)
        let sample = min(79, max(0, Int(frame / 8)))
        let blend = frame / 8 - Double(sample)
        let oy = size.height * 0.78
        let maxR = hypot(size.width, oy) + 4.0

        for layer in 0..<9 {
            let w = laminarExtent(layer: layer, phase: phase)
            if layer > 0 && w <= 0.0005 { continue }

            let path: Path
            if layer == 0 || w >= 0.9995 {
                path = Path(rect)
            } else {
                let r = w * maxR
                path = Path(ellipseIn: CGRect(x: -r, y: oy - r, width: r * 2, height: r * 2))
            }

            let offset = (sample * 9 + layer) * 27
            let nextSample = (sample + 1) % 80
            let nextOffset: Int
            if sample % 40 == 39 {
                if layer >= 5 {
                    nextOffset = (nextSample * 9 + (layer - 4)) * 27
                } else if layer == 4 {
                    nextOffset = (nextSample * 9 + 0) * 27
                } else {
                    nextOffset = offset
                }
            } else {
                nextOffset = (nextSample * 9 + layer) * 27
            }

            let colors = (0..<9).map { stop in
                let c0 = stop * 3
                let r = lerp(laminarStops[offset + c0], laminarStops[nextOffset + c0], blend)
                let g = lerp(laminarStops[offset + c0 + 1], laminarStops[nextOffset + c0 + 1], blend)
                let b = lerp(laminarStops[offset + c0 + 2], laminarStops[nextOffset + c0 + 2], blend)
                return Color(.sRGB, red: r, green: g, blue: b)
            }

            let k = clamp01(max(0.005, w))
            let startPt = CGPoint(x: 0, y: oy)
            let endPt = CGPoint(x: k * size.width, y: lerp(oy, 0, k))
            context.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: startPt, endPoint: endPt))
        }
    }
}
