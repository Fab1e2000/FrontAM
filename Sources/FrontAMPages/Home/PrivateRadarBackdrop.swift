import FrontAMCore
import SwiftUI
import UIKit

struct PrivateRadarBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var style: HomeHeartBackdropStyle = .cornerWave
    let isActive: Bool
    @State private var clock = PausableAnimationClock()
    private static let playbackRate = 0.58

    private var runs: Bool { isActive && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !runs)) { tick in
            let elapsed = reduceMotion ? 0 : clock.elapsed(at: tick.date) * Self.playbackRate
            Canvas { context, size in
                HeartCornerWaveEngine.draw(context, size: size, time: elapsed, style: style)
            }
        }
        .onAppear { clock.setActive(runs) }
        .onChange(of: runs) { _, active in clock.setActive(active) }
        .onDisappear { clock.setActive(false) }
        .accessibilityHidden(true)
    }
}

private enum HeartCornerWaveEngine {
    private static let referenceWidth: Double = 248.0
    private static let referenceHeight: Double = 330.0

    private static let origMotion: [(start: Double, keys: [Double])] = [
        (0, [1]),
        (96, [0.6563, 0.659, 0.668, 0.698, 0.748, 0.83, 0.912, 0.962, 0.988, 1]),
        (104, [0.3962, 0.398, 0.409, 0.439, 0.505, 0.624, 0.781, 0.897, 0.962, 0.992, 1, 1.212, 1.486, 1.684, 1.812, 1.898, 1.952, 1.986, 2]),
        (112, [0.1819, 0.182, 0.193, 0.225, 0.283, 0.367, 0.477, 0.616, 0.782, 0.954, 1.13, 1.334, 1.51, 1.654, 1.772, 1.866, 1.934, 1.98, 2]),
        (200, [0, 0.016, 0.068, 0.176, 0.372, 0.628, 0.824, 0.93, 0.984, 1]),
        (216, [0, 0.011, 0.044, 0.116, 0.244, 0.412, 0.54, 0.61, 0.644, 0.6563]),
        (232, [0, 0.011, 0.044, 0.102, 0.196, 0.292, 0.35, 0.382, 0.394, 0.3962]),
        (248, [0, 0.009, 0.036, 0.078, 0.124, 0.154, 0.172, 0.18, 0.1819])
    ]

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

    static let rawStops: [Double] = {
        guard let url = Bundle.module.url(forResource: "RadarLightStops", withExtension: "rgb"),
              let data = try? Data(contentsOf: url), data.count == 80 * 9 * 9 * 3 else { return [] }
        return data.map { Double($0) / 255.0 }
    }()

    // Smoothed, occlusion-artifact-free 80 x 9 x 9 x 3 normalized RGB table derived from RadarLightStops.rgb.
    static let laminarStops: [Double] = {
        let raw = rawStops
        guard !raw.isEmpty else { return [] }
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

    private static func origChevronExtent(layer: Int, phase: Double) -> Double {
        if layer == 0 { return 2.0 }
        let entry = origMotion[layer - 1]
        let keys = entry.keys
        if keys.count == 1 { return keys[0] }
        let pos = min(max((phase - entry.start) / 8.0, 0), Double(keys.count - 1))
        let index = Int(pos)
        let nextIndex = min(index + 1, keys.count - 1)
        return lerp(keys[index], keys[nextIndex], pos - Double(index))
    }

    private static func origChevronPath(u: Double, rect: CGRect) -> Path {
        if u >= 1.9995 { return Path(rect) }
        let w = rect.width
        let h = rect.height
        let midY = h * 0.5
        var path = Path()
        if u <= 1.0 {
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: u * w, y: midY))
            path.addLine(to: CGPoint(x: 0, y: h))
            path.closeSubpath()
        } else {
            let anchorX = (u - 1.0) * w
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: anchorX, y: 0))
            path.addLine(to: CGPoint(x: w, y: midY))
            path.addLine(to: CGPoint(x: anchorX, y: h))
            path.addLine(to: CGPoint(x: 0, y: h))
            path.closeSubpath()
        }
        return path
    }

    private static func eccCircleGeometry(w: Double, size: CGSize) -> (cx: Double, cy: Double, r: Double) {
        let sx = size.width / referenceWidth
        let sy = size.height / referenceHeight
        let sMax = max(sx, sy)
        let w3 = w * w * w
        let r = (114.0 * w + 98.0 * w3) * sMax
        let s = sin(w * .pi * 0.5)
        let cx = (lerp(84.0, 132.0, s) - 8.0 * w3) * sx
        let cy = (lerp(162.0, 128.0, s) + 37.0 * w3) * sy
        return (cx, cy, r)
    }

    private static func laminarPath(style: HomeHeartBackdropStyle, w: Double, rect: CGRect) -> Path {
        if w >= 0.9995 { return Path(rect) }
        let width = rect.width
        let height = rect.height
        let sx = width / referenceWidth
        let sy = height / referenceHeight
        let sMax = max(sx, sy)

        switch style {
        case .originalChevron:
            return Path(rect)
        case .leadingArc:
            let r = 260.0 * sMax
            let xTip = w * 308.0 * sMax
            let cx = xTip - r
            let cy = height * 0.5
            return Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        case .cornerWave:
            let oy = height * 0.78
            let maxR = hypot(width, oy) + 4.0
            let r = w * maxR
            return Path(ellipseIn: CGRect(x: -r, y: oy - r, width: r * 2, height: r * 2))
        case .diagonalStrata:
            let v = w * 2.0
            var path = Path()
            if v <= 1.0 {
                path.move(to: CGPoint(x: 0, y: height))
                path.addLine(to: CGPoint(x: 0, y: height * (1.0 - v)))
                path.addLine(to: CGPoint(x: v * width, y: height))
                path.closeSubpath()
            } else {
                let k = v - 1.0
                path.move(to: CGPoint(x: 0, y: height))
                path.addLine(to: .zero)
                path.addLine(to: CGPoint(x: k * width, y: 0))
                path.addLine(to: CGPoint(x: width, y: height * (1.0 - k)))
                path.addLine(to: CGPoint(x: width, y: height))
                path.closeSubpath()
            }
            return path
        case .leftEdgeFan:
            let py = height * 0.74
            let r = hypot(width, height) * 1.25
            let deg = lerp(90.0, -90.5, w)
            let bezier = UIBezierPath()
            bezier.move(to: CGPoint(x: 0, y: py))
            bezier.addArc(
                withCenter: CGPoint(x: 0, y: py),
                radius: r,
                startAngle: deg * .pi / 180.0,
                endAngle: 90.5 * .pi / 180.0,
                clockwise: true
            )
            bezier.close()
            return Path(bezier.cgPath)
        case .eccentricCircles:
            let (cx, cy, r) = eccCircleGeometry(w: w, size: rect.size)
            return Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }
    }

    private static func laminarGradientEndpoints(style: HomeHeartBackdropStyle, w: Double, size: CGSize) -> (CGPoint, CGPoint) {
        let k = clamp01(max(0.005, w))
        let width = size.width
        let height = size.height
        let sx = width / referenceWidth
        let sy = height / referenceHeight
        let sMax = max(sx, sy)

        switch style {
        case .originalChevron:
            return (.zero, CGPoint(x: width, y: 0))
        case .leadingArc:
            return (.zero, CGPoint(x: lerp(2.0 * sx, width, k), y: 0))
        case .cornerWave:
            let oy = height * 0.78
            return (CGPoint(x: 0, y: oy), CGPoint(x: k * width, y: lerp(oy, 0, k)))
        case .diagonalStrata:
            return (CGPoint(x: 0, y: height), CGPoint(x: k * width, y: height * (1.0 - k)))
        case .leftEdgeFan:
            let py = height * 0.74
            return (CGPoint(x: 0, y: py), CGPoint(x: k * width, y: lerp(py, height * 0.18, k)))
        case .eccentricCircles:
            let (cx, cy, r) = eccCircleGeometry(w: k, size: size)
            let rr = max(2.0 * sMax, r)
            let blend = k * k
            return (
                CGPoint(
                    x: lerp(cx - rr * 0.92, 0, blend),
                    y: lerp(cy + rr * 0.36, height * 0.58, blend)
                ),
                CGPoint(
                    x: lerp(cx + rr * 0.92, width, blend),
                    y: lerp(cy - rr * 0.36, height * 0.30, blend)
                )
            )
        }
    }

    static func draw(_ context: GraphicsContext, size: CGSize, time: Double, style: HomeHeartBackdropStyle) {
        let rect = CGRect(origin: .zero, size: size)
        let stopsTable = style == .originalChevron ? rawStops : laminarStops
        guard !stopsTable.isEmpty else {
            context.fill(Path(rect), with: .color(.orange))
            return
        }

        let frame = (time * 60).truncatingRemainder(dividingBy: 640)
        let phase = frame.truncatingRemainder(dividingBy: 320)
        let sample = min(79, max(0, Int(frame / 8)))
        let blend = frame / 8 - Double(sample)

        for layer in 0..<9 {
            let path: Path
            let startPt: CGPoint
            let endPt: CGPoint

            if style == .originalChevron {
                if layer == 0 {
                    path = Path(rect)
                    startPt = .zero
                    endPt = CGPoint(x: size.width, y: 0)
                } else {
                    let u = origChevronExtent(layer: layer, phase: phase)
                    if u <= 0.0005 { continue }
                    path = origChevronPath(u: u, rect: rect)
                    startPt = .zero
                    endPt = CGPoint(x: max(1.0, min(1.0, u) * size.width), y: 0)
                }
            } else {
                let w = laminarExtent(layer: layer, phase: phase)
                if layer > 0 && w <= 0.0005 { continue }
                path = layer == 0 ? Path(rect) : laminarPath(style: style, w: w, rect: rect)
                (startPt, endPt) = laminarGradientEndpoints(style: style, w: w, size: size)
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
                let r = lerp(stopsTable[offset + c0], stopsTable[nextOffset + c0], blend)
                let g = lerp(stopsTable[offset + c0 + 1], stopsTable[nextOffset + c0 + 1], blend)
                let b = lerp(stopsTable[offset + c0 + 2], stopsTable[nextOffset + c0 + 2], blend)
                return Color(.sRGB, red: r, green: g, blue: b)
            }

            context.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: startPt, endPoint: endPt))
        }
    }
}
