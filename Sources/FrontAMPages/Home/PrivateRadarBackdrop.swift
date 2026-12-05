import SwiftUI

struct PrivateRadarBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isActive: Bool
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion || !isActive)) { tick in
            Canvas { context, size in
                Self.draw(context, size: size, time: reduceMotion ? 0 : max(0, tick.date.timeIntervalSince(start)))
            }
        }
        .accessibilityHidden(true)
    }

    // Eight source frames per sample. Each layer has nine horizontal RGB stops.
    nonisolated private static let stops: [UInt8] = {
        guard let url = Bundle.module.url(forResource: "RadarLightStops", withExtension: "rgb"),
              let data = try? Data(contentsOf: url), data.count == 80 * 9 * 9 * 3 else { return [] }
        return Array(data)
    }()
    private static let motion: [(start: Double, keys: [Double])] = [
        (0, [1]),
        (96, [0.6563, 0.659, 0.668, 0.698, 0.748, 0.83, 0.912, 0.962, 0.988, 1]),
        (104, [0.3962, 0.398, 0.409, 0.439, 0.505, 0.624, 0.781, 0.897, 0.962, 0.992, 1, 1.212, 1.486, 1.684, 1.812, 1.898, 1.952, 1.986, 2]),
        (112, [0.1819, 0.182, 0.193, 0.225, 0.283, 0.367, 0.477, 0.616, 0.782, 0.954, 1.13, 1.334, 1.51, 1.654, 1.772, 1.866, 1.934, 1.98, 2]),
        (200, [0, 0.016, 0.068, 0.176, 0.372, 0.628, 0.824, 0.93, 0.984, 1]),
        (216, [0, 0.011, 0.044, 0.116, 0.244, 0.412, 0.54, 0.61, 0.644, 0.6563]),
        (232, [0, 0.011, 0.044, 0.102, 0.196, 0.292, 0.35, 0.382, 0.394, 0.3962]),
        (248, [0, 0.009, 0.036, 0.078, 0.124, 0.154, 0.172, 0.18, 0.1819])
    ]

    private static func draw(_ context: GraphicsContext, size: CGSize, time: Double) {
        let frame = (time * 60).truncatingRemainder(dividingBy: 640)
        let phase = frame.truncatingRemainder(dividingBy: 320)
        let sample = Int(frame / 8)
        let blend = frame / 8 - Double(sample)
        let rect = CGRect(origin: .zero, size: size)
        guard !stops.isEmpty else { context.fill(Path(rect), with: .color(.orange)); return }
        for layer in 0..<9 {
            var extent = 1.0
            if layer > 0 {
                let track = motion[layer - 1]
                let position = min(Double(track.keys.count - 1), max(0, (phase - track.start) / 8))
                let index = Int(position)
                let next = track.keys[min(index + 1, track.keys.count - 1)]
                extent = track.keys[index] + (next - track.keys[index]) * (position - Double(index))
            }
            guard extent > 0.0005 else { continue }
            let width = min(1, extent) * size.width
            var path = Path(rect)
            if layer > 0 && extent < 1.9995 {
                let anchor = max(0, extent - 1) * size.width
                path = Path { p in
                    p.move(to: .zero)
                    p.addLine(to: CGPoint(x: anchor, y: 0))
                    p.addLine(to: CGPoint(x: width, y: size.height / 2))
                    p.addLine(to: CGPoint(x: anchor, y: size.height))
                    p.addLine(to: CGPoint(x: 0, y: size.height))
                    p.closeSubpath()
                }
            }
            let offset = (sample * 9 + layer) * 27
            var nextOffset = (((sample + 1) % 80) * 9 + layer) * 27
            if sample % 40 == 39 {
                nextOffset = layer >= 4 ? nextOffset - 4 * 27 : offset
            }
            let colors = (0..<9).map { stop in
                func channel(_ i: Int) -> Double {
                    let component = stop * 3 + i
                    let a = Double(stops[offset + component])
                    return (a + (Double(stops[nextOffset + component]) - a) * blend) / 255
                }
                return Color(.sRGB, red: channel(0), green: channel(1), blue: channel(2))
            }
            context.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: .zero,
                                                     endPoint: CGPoint(x: max(1, width), y: 0)))
        }
    }
}
