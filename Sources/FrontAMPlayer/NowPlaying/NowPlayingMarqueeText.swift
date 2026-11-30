import SwiftUI

public struct NowPlayingMarqueeText: View {
    let text: String
    var isActive = true

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.playerVisualsActive) private var visualsActive
    @Environment(\.scenePhase) private var scenePhase
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0

    private var scrolls: Bool {
        isActive && visualsActive && scenePhase == .active && !accessibilityReduceMotion
            && containerWidth > 0 && textWidth > containerWidth + 0.5
    }

    public init(text: String, isActive: Bool = true) { self.text = text; self.isActive = isActive }

    public var body: some View {
        Text(text)
            .lineLimit(1)
            .truncationMode(.tail)
            .opacity(scrolls ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                guard containerWidth != width else { return }
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { containerWidth = width }
            }
            .background(alignment: .leading) {
                Text(text)
                    .lineLimit(1)
                    .fixedSize()
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                        guard textWidth != width else { return }
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) { textWidth = width }
                    }
            }
            .overlay(alignment: .leading) {
                if scrolls {
                    ScrollingTitle(text: text, textWidth: textWidth, width: containerWidth)
                        .id(ScrollingTitle.Identity(text: text, textWidth: textWidth))
                        .transition(.identity)
                        .accessibilityHidden(true)
                }
            }
            .geometryGroup()
            .accessibilityLabel(text)
    }

    private struct ScrollingTitle: View {
        struct Identity: Hashable {
            let text: String
            let textWidth: CGFloat
        }

        let text: String
        let textWidth: CGFloat
        let width: CGFloat
        @State private var started = false

        private static let gap: CGFloat = 40
        private static let speed: CGFloat = 30
        private static let startDelay: TimeInterval = 2.5
        private static let fadeWidth: CGFloat = 12

        var body: some View {
            let distance = textWidth + Self.gap
            let movement = Animation.linear(duration: TimeInterval(distance / Self.speed))
                .repeatForever(autoreverses: false)
                .delay(Self.startDelay)
            let leadingFade = Animation.linear(duration: TimeInterval(Self.fadeWidth / Self.speed))
                .delay(Self.startDelay)
            HStack(spacing: Self.gap) {
                Text(text).lineLimit(1).fixedSize()
                Text(text).lineLimit(1).fixedSize()
            }
            .offset(x: started ? -distance : 0)
            .animation(movement, value: started)
            .frame(width: width, alignment: .leading)
            .clipped()
            .modifier(MarqueeHorizontalEdgeMask(width: width, fadeWidth: Self.fadeWidth,
                                               leadingFadeOpacity: started ? 1 : 0))
            .animation(leadingFade, value: started)
            .onAppear { started = true }
        }
    }
}

nonisolated private struct MarqueeHorizontalEdgeMask: ViewModifier, Animatable {
    let width: CGFloat
    let fadeWidth: CGFloat
    var leadingFadeOpacity: Double

    var animatableData: Double {
        get { leadingFadeOpacity }
        set { leadingFadeOpacity = newValue }
    }

    func body(content: Content) -> some View {
        let total = max(width, 1)
        let leadStop = min(Double(fadeWidth / total), 0.45)
        let trailStop = max(1.0 - leadStop, leadStop)
        let leadingAlpha = 1.0 - leadingFadeOpacity
        content.mask {
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(leadingAlpha), location: 0),
                    .init(color: .black, location: leadStop),
                    .init(color: .black, location: trailStop),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }
}
