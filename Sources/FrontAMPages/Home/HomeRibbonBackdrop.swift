import SwiftUI

struct HomeRibbonBackdrop: View {
    let action: HomeQuickAction
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let dailyStart = Date.now
    @State private var start = Date.now

    var body: some View {
        let model = action == .dailySongs ? RibbonModel.discovery : .energy
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !isActive)) { tick in
            let elapsed = reduceMotion ? 0 : max(0, tick.date.timeIntervalSince(action == .dailySongs ? Self.dailyStart : start))
            Rectangle().fill(.white).colorEffect(ShaderLibrary.bundle(.module).homeRibbons(
                .boundingRect, .float(model.vertical ? 1 : 0), .floatArray(model.base),
                .floatArray(model.colors), .floatArray(model.pose(at: elapsed))))
        }
        .accessibilityHidden(true)
    }
}

private struct RibbonModel: Decodable {
    let vertical: Bool
    let period: Double
    let base: [Float]
    let colors: [Float]
    let times: [Double]
    let poses: [[Float]]

    static let discovery = load("DiscoveryRibbons")
    static let energy = load("EnergyRibbons")

    private static func load(_ name: String) -> Self {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let model = try? JSONDecoder().decode(Self.self, from: data) else {
            preconditionFailure("Missing bundled ribbon model \(name)")
        }
        return model
    }

    func pose(at elapsed: Double) -> [Float] {
        let t = elapsed.truncatingRemainder(dividingBy: period)
        let count = times.count
        let next = times.firstIndex { $0 > t } ?? 0
        let j = (next + count - 1) % count
        let prev = (j + count - 1) % count
        let after = (next + 1) % count
        func distance(_ a: Int, _ b: Int) -> Double {
            let delta = times[b] - times[a]
            return delta > 0 ? delta : delta + period
        }
        let span = distance(j, next)
        let p = Float((t - times[j]) / span)
        let lead = Float(span / distance(prev, next))
        let trail = Float(span / distance(j, after))
        return poses[j].indices.map { k in
            let a = poses[j][k], b = poses[next][k]
            let m = (b - poses[prev][k]) * lead, n = (poses[after][k] - a) * trail
            return a + (b-a)*p*p*(3-2*p) + p*(1-p)*((1-p)*m-p*n)
        }
    }
}
