import SwiftUI

extension PlayerVisualHandoff {
    static let visualDuration: TimeInterval = 1

    func weight(at uptime: TimeInterval) -> Double {
        let t = min(1, max(0, (uptime - startedAt) / Self.visualDuration))
        return t * t * (3 - 2 * t)
    }

    func progressFraction(toward liveFraction: Double, at uptime: TimeInterval) -> Double {
        let weight = weight(at: uptime)
        return outgoingFraction * (1 - weight) + liveFraction * weight
    }

    func frameDates(now: Date = .now, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> [Date] {
        let start = now.addingTimeInterval(startedAt - uptime)
        let intervals = Int((Self.visualDuration * 60).rounded(.up))
        return (0...intervals).map { start.addingTimeInterval(Double($0) * Self.visualDuration / Double(intervals)) }
    }
}

struct HandoffOutgoingLayer<Content: View>: View {
    @Environment(\.playerVisualsActive) private var active
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let handoff: PlayerVisualHandoff
    @ViewBuilder let content: () -> Content

    var body: some View {
        if active, !reduceMotion, handoff.weight(at: ProcessInfo.processInfo.systemUptime) < 1 {
            TimelineView(.explicit(handoff.frameDates())) { _ in
                let weight = handoff.weight(at: ProcessInfo.processInfo.systemUptime)
                if weight < 1 { content().opacity(1 - weight) }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}

struct HandoffCover: ViewModifier {
    let handoff: PlayerVisualHandoff?
    let currentURL: URL?
    let decodeSize: CGSize?
    var cornerRadius: CGFloat = 12
    var fillsFrame = false

    func body(content: Content) -> some View {
        content.overlay {
            if let handoff, handoff.outgoingTrack.coverURL != currentURL {
                HandoffOutgoingLayer(handoff: handoff) {
                    ArtworkImage(url: handoff.outgoingTrack.coverURL, contentID: handoff.outgoingTrack.id,
                                 artworkLoadID: handoff.outgoingTrack.artworkLoadID, cornerRadius: cornerRadius,
                                 decodeSize: decodeSize, fillsFrame: fillsFrame)
                }
            }
        }
    }
}
