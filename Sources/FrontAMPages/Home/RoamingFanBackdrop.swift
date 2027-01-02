import FrontAMCore
import SwiftUI

struct RoamingFanBackdrop: View {
    let style: HomeRoamingBackdropStyle
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clock = PausableAnimationClock()
    private static let playbackRate = 0.58

    private var runs: Bool { isActive && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !runs)) { tick in
            let seconds = clock.elapsed(at: tick.date) * Self.playbackRate
            let phase = reduceMotion ? 0 : seconds.truncatingRemainder(dividingBy: 11.06)
            Rectangle().fill(.white).colorEffect(
                ShaderLibrary.bundle(.module).roamingFan(
                    .boundingRect,
                    .float(Float(phase)),
                    .float(style.shaderIndex)
                )
            )
        }
        .onAppear { clock.setActive(runs) }
        .onChange(of: runs) { _, active in clock.setActive(active) }
        .onDisappear { clock.setActive(false) }
        .accessibilityHidden(true)
    }
}
