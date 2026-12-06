import SwiftUI

struct RoamingFanBackdrop: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !isActive)) { tick in
            let seconds = max(0, tick.date.timeIntervalSince(start))
            let phase = reduceMotion ? 0 : seconds.truncatingRemainder(dividingBy: 11.06)
            Rectangle().fill(.white).colorEffect(
                ShaderLibrary.bundle(.module).roamingFan(.boundingRect, .float(Float(phase)))
            )
        }
        .accessibilityHidden(true)
    }
}
