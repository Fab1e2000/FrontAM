import SwiftUI

extension Range where Bound == TimeInterval {
    func handoffWeight(at uptime: TimeInterval) -> Double {
        guard upperBound > lowerBound else { return 1 }
        let t = min(1, max(0, (uptime - lowerBound) / (upperBound - lowerBound)))
        return t * t * (3 - 2 * t)
    }
}

struct HandoffCover: ViewModifier {
    @Environment(\.playerVisualsActive) private var active
    let mix: PlayerVisualHandoff?
    let outgoingURL: URL?
    let decodeSize: CGSize?

    func body(content: Content) -> some View {
        content.overlay {
            if let mix, mix.track.coverURL != outgoingURL {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { _ in
                    ArtworkImage(url: mix.track.coverURL, contentID: mix.track.id, artworkLoadID: mix.track.artworkLoadID,
                                 cornerRadius: 12, decodeSize: decodeSize)
                        .opacity(mix.interval.handoffWeight(at: ProcessInfo.processInfo.systemUptime))
                }
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            }
        }
    }
}
