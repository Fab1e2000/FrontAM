import SwiftUI
import UIKit

/// 歌词页的跟唱按钮：关闭时是圆形按钮，开启后变成竖向的人声音量滑块，按住或拖动时放大。
struct NowPlayingSingAlongButton<BelowAccessory: View>: View {
    @Environment(\.nowPlayingControlScale) private var controlScale
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    let model: PlayerSingAlong
    let track: PlayerTrack
    var expansionAlignment: Alignment = .bottomTrailing
    var belowSpacing: CGFloat = 0
    var onPressingChange: (Bool) -> Void = { _ in }
    var onInteraction: () -> Void = {}
    private let belowAccessory: BelowAccessory?

    @State private var isPressing = false
    @State private var didAdjust = false
    @State private var lastTranslation: CGFloat = 0
    @State private var anchorTranslation: CGFloat = 0
    @State private var anchorLevel: Double = 0
    @State private var holdTask: Task<Void, Never>?
    @State private var appearance = SingAlongAppearance.off
    @State private var transitionTask: Task<Void, Never>?
    /// 播放器页面会清掉外部 withAnimation，所以逐段动画通过 animation(_:value:) 挂在按钮自身上。
    @State private var appearanceAnimation: Animation?

    static var visualDiameter: CGFloat { 38 }
    static var hitDiameter: CGFloat { 44 }
    private static var holdDelay: Duration { .milliseconds(260) }
    private static var dragThreshold: CGFloat { 6 }

    init(
        model: PlayerSingAlong,
        track: PlayerTrack,
        expansionAlignment: Alignment = .bottomTrailing,
        belowSpacing: CGFloat = 0,
        onPressingChange: @escaping (Bool) -> Void = { _ in },
        onInteraction: @escaping () -> Void = {},
        @ViewBuilder belowAccessory: () -> BelowAccessory
    ) {
        self.model = model
        self.track = track
        self.expansionAlignment = expansionAlignment
        self.belowSpacing = belowSpacing
        self.onPressingChange = onPressingChange
        self.onInteraction = onInteraction
        self.belowAccessory = belowAccessory()
    }

    var body: some View {
        let diameter = Self.visualDiameter * controlScale
        let expanded = appearance.isSettledOn && model.isAdjusting
        let size = Self.capsuleSize(diameter: diameter, heightUnits: appearance.heightUnits, isExpanded: expanded)
        let fill = appearance.isSettledOn ? model.vocalLevel : appearance.fill
        let expansionAnimation: Animation = reducesMotion
            ? .easeInOut(duration: 0.15)
            : .spring(response: 0.3, dampingFraction: 0.74)
        let anchorHeight = belowAccessory == nil ? diameter : size.height
        let control = Color.clear
            .frame(width: diameter, height: anchorHeight)
            .overlay(alignment: expansionAlignment) {
                capsule(size: size, diameter: diameter, expanded: expanded, fill: fill)
                    .frame(width: size.width, height: size.height)
                    .accessibilityHidden(true)
                    .overlay {
                        SingAlongTouchSurface(
                            accessibility: .init(
                                label: playerText("唱歌"),
                                value: accessibilityValue,
                                hint: playerText("调低原唱人声，跟着伴奏唱"),
                                isAdjustable: model.isEnabled
                            ),
                            onChange: { pressChanged(translation: $0, expandedHeight: diameter * 4) },
                            onEnd: { pressEnded(translation: $0, cancelled: $1) },
                            onActivate: { toggle() },
                            onAdjust: { adjustVocalLevel(by: $0) }
                        )
                    }
            }
            .animation(expansionAnimation, value: expanded)
            .animation(appearanceAnimation, value: appearance)

        Group {
            if let belowAccessory {
                VStack(alignment: .trailing, spacing: belowSpacing) {
                    control
                        .zIndex(1)
                    belowAccessory
                }
                .animation(expansionAnimation, value: expanded)
                .animation(appearanceAnimation, value: appearance.heightUnits)
            } else {
                control
            }
        }
        .onAppear {
            transitionTask?.cancel()
            appearanceAnimation = nil
            appearance = model.isEnabled ? .on : .off
        }
        .onChange(of: model.isEnabled) { _, enabled in
            runTransition(enabled: enabled)
        }
        .onDisappear {
            transitionTask?.cancel()
            finishPress(cancelled: true)
        }
    }

    static func capsuleSize(diameter: CGFloat, heightUnits: CGFloat, isExpanded: Bool) -> CGSize {
        isExpanded
            ? CGSize(width: diameter * 2, height: diameter * 4)
            : CGSize(width: diameter, height: diameter * heightUnits)
    }

    private var accessibilityValue: String {
        guard model.isEnabled else { return playerText("关") }
        let percent = Int((model.vocalLevel * 100).rounded())
        return playerText("人声 \(percent)%")
    }

    /// 开启：先原地变亮 → 满亮拉长成胶囊 → 亮条下沉到当前人声音量；关闭按相反顺序。
    private func runTransition(enabled: Bool) {
        transitionTask?.cancel()
        guard !reducesMotion else {
            appearanceAnimation = .easeInOut(duration: 0.2)
            appearance = enabled ? .on : .off
            return
        }
        let level = model.vocalLevel
        let start = appearance
        var current = SingAlongAppearance(lit: start.lit, heightUnits: start.heightUnits,
                                          fill: start.isSettledOn ? level : start.fill,
                                          showsSparkles: false, isSettledOn: false)
        var steps: [(Animation, Double, SingAlongAppearance)] = []
        func add(_ animation: Animation, _ seconds: Double, _ change: (inout SingAlongAppearance) -> Void) {
            change(&current)
            steps.append((animation, seconds, current))
        }
        if enabled {
            // 从当前形态继续，避免中途反向时跳变。
            if start.lit == 0 { current.fill = 1 }
            if start.lit < 1 { add(.easeOut(duration: 0.15), 0.15) { $0.lit = 1; $0.fill = 1 } }
            if start.heightUnits < 2 { add(.spring(response: 0.24, dampingFraction: 0.86), 0.2) { $0.heightUnits = 2 } }
            add(.easeInOut(duration: 0.45), 0.45) { $0.fill = level }
            add(.easeInOut(duration: 0.15), 0) { $0.showsSparkles = true; $0.isSettledOn = true }
        } else {
            if start.heightUnits > 1 {
                add(.easeInOut(duration: 0.3), 0.3) { $0.fill = 1 }
                add(.spring(response: 0.24, dampingFraction: 0.9), 0.2) { $0.heightUnits = 1 }
            }
            add(.easeIn(duration: 0.18), 0.18) { $0.lit = 0 }
            add(.easeInOut(duration: 0.15), 0) { $0 = .off }
        }
        let initial = SingAlongAppearance(lit: start.lit, heightUnits: start.heightUnits,
                                          fill: enabled && start.lit == 0 ? 1 : (start.isSettledOn ? level : start.fill),
                                          showsSparkles: false, isSettledOn: false)
        let plan = steps
        transitionTask = Task { @MainActor in
            appearanceAnimation = nil
            appearance = initial
            for (animation, seconds, target) in plan {
                guard !Task.isCancelled else { return }
                appearanceAnimation = animation
                appearance = target
                if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            }
        }
    }

    @ViewBuilder
    private func capsule(size: CGSize, diameter: CGFloat, expanded: Bool, fill: Double) -> some View {
        let lit = appearance.lit
        let fillHeight = size.height * min(max(fill, 0), 1)
        let iconBox = expanded ? diameter * 2 : diameter
        let glyphSize = (expanded ? 30 : 16) * controlScale
        let glyph = SingAlongGlyph(size: glyphSize, showsSparkles: appearance.showsSparkles)
            .frame(width: size.width, height: iconBox)
            .frame(maxHeight: .infinity, alignment: .bottom)

        ZStack(alignment: .bottom) {
            // 白色图标：亮条以上始终显示；亮条覆盖的部分随变亮淡出，交给下面的镂空图标。
            glyph
                .foregroundStyle(.white.opacity(0.94))
                .mask(alignment: .top) {
                    Rectangle().frame(height: max(0, size.height - fillHeight))
                }
            glyph
                .foregroundStyle(.white.opacity(0.94))
                .mask(alignment: .bottom) {
                    Rectangle().frame(height: fillHeight)
                }
                .opacity(1 - lit)
            ZStack(alignment: .bottom) {
                Rectangle()
                    .fill(.white.opacity(0.84))
                    .frame(height: fillHeight)
                glyph
                    .foregroundStyle(.black)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
            .mask(alignment: .bottom) {
                Rectangle().frame(height: fillHeight)
            }
            .opacity(lit)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.capsule)
        .background {
            Capsule().fill(.clear).glassEffect(.regular, in: .capsule)
        }
        .environment(\.colorScheme, .dark)
    }

    private func pressChanged(translation: CGSize, expandedHeight: CGFloat) {
        lastTranslation = translation.height
        if !isPressing {
            isPressing = true
            didAdjust = false
            onPressingChange(true)
            onInteraction()
            scheduleHold()
        }
        guard model.isEnabled, appearance.isSettledOn else { return }
        if !didAdjust, abs(translation.height) > Self.dragThreshold {
            beginAdjusting()
        }
        if didAdjust {
            let delta = Double((lastTranslation - anchorTranslation) / max(expandedHeight, 1))
            model.setVocalLevel(anchorLevel - delta, for: track)
        }
    }

    private func pressEnded(translation: CGSize, cancelled: Bool) {
        let moved = hypot(translation.width, translation.height) > Self.dragThreshold
        let adjusted = didAdjust
        finishPress(cancelled: false)
        if !cancelled, !adjusted, !moved { toggle() }
    }

    private func adjustVocalLevel(by step: Double) {
        guard model.isEnabled else { return }
        model.setVocalLevel(model.vocalLevel + step, for: track)
        model.commitVocalLevel(for: track)
    }

    private func scheduleHold() {
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: Self.holdDelay)
            guard !Task.isCancelled, isPressing, model.isEnabled, appearance.isSettledOn, !didAdjust else { return }
            beginAdjusting()
        }
    }

    private func beginAdjusting() {
        didAdjust = true
        anchorTranslation = lastTranslation
        anchorLevel = model.vocalLevel
        model.isAdjusting = true
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func finishPress(cancelled: Bool) {
        holdTask?.cancel()
        holdTask = nil
        let adjusted = didAdjust
        if isPressing { onPressingChange(false) }
        isPressing = false
        didAdjust = false
        if model.isAdjusting { model.isAdjusting = false }
        if adjusted, !cancelled { model.commitVocalLevel(for: track) }
        if !cancelled { onInteraction() }
    }

    private func toggle() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        model.setEnabled(!model.isEnabled, for: track)
        onInteraction()
    }
}

extension NowPlayingSingAlongButton where BelowAccessory == EmptyView {
    init(
        model: PlayerSingAlong,
        track: PlayerTrack,
        expansionAlignment: Alignment = .bottomTrailing,
        onPressingChange: @escaping (Bool) -> Void = { _ in },
        onInteraction: @escaping () -> Void = {}
    ) {
        self.model = model
        self.track = track
        self.expansionAlignment = expansionAlignment
        self.belowSpacing = 0
        self.onPressingChange = onPressingChange
        self.onInteraction = onInteraction
        self.belowAccessory = nil
    }
}

/// 按钮的显示形态，与开关状态分开，用来分段播放开启和关闭的过渡。
private struct SingAlongAppearance: Equatable {
    /// 0 为半透明玻璃，1 为满亮白色。
    var lit: Double
    /// 以按钮直径为单位的高度：1 为圆形，2 为胶囊。
    var heightUnits: CGFloat
    /// 亮条占胶囊高度的比例；稳定开启后改为跟随实时人声音量。
    var fill: Double
    var showsSparkles: Bool
    var isSettledOn: Bool

    static let off = SingAlongAppearance(lit: 0, heightUnits: 1, fill: 1, showsSparkles: true, isSettledOn: false)
    static let on = SingAlongAppearance(lit: 1, heightUnits: 2, fill: 0, showsSparkles: true, isSettledOn: true)
}

/// 话筒加两颗闪光，对应 Apple Music “唱歌”按钮的图标。
private struct SingAlongGlyph: View {
    let size: CGFloat
    var showsSparkles = true

    var body: some View {
        ZStack {
            Image(systemName: "music.mic")
                .font(.system(size: size, weight: .semibold))
            Group {
                Image(systemName: "sparkle")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .offset(x: -size * 0.58, y: -size * 0.12)
                Image(systemName: "sparkle")
                    .font(.system(size: size * 0.32, weight: .bold))
                    .offset(x: size * 0.5, y: size * 0.5)
            }
            .opacity(showsSparkles ? 1 : 0)
            .scaleEffect(showsSparkles ? 1 : 0.4)
        }
        .accessibilityHidden(true)
    }
}

/// 进度条下方替代音质标识的“唱歌”字样，调节时提亮。
struct NowPlayingSingAlongBadge: View {
    static let illuminationDuration: TimeInterval = 5.0

    let isAdjusting: Bool
    let activationDate: Date?
    @State private var finishedActivationDate: Date?
    @Environment(\.nowPlayingControlScale) private var controlScale
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.playerVisualsActive) private var visualsActive
    @ScaledMetric(relativeTo: .caption2) private var fontSize = 12
    @ScaledMetric(relativeTo: .caption2) private var lineHeight = 18

    static func remainingIlluminationDuration(
        from activationDate: Date?,
        reducesMotion: Bool,
        now: Date = Date()
    ) -> TimeInterval? {
        guard !reducesMotion, let activationDate else { return nil }
        let remaining = illuminationDuration - now.timeIntervalSince(activationDate)
        return remaining > 0 ? remaining : nil
    }

    static func shouldIlluminate(
        activationDate: Date?,
        reducesMotion: Bool,
        finishedActivationDate: Date?,
        now: Date = Date()
    ) -> Bool {
        guard let activationDate, finishedActivationDate != activationDate else { return false }
        return remainingIlluminationDuration(from: activationDate, reducesMotion: reducesMotion, now: now) != nil
    }

    var body: some View {
        let start = reducesMotion ? nil : activationDate
        let illuminating = Self.shouldIlluminate(
            activationDate: activationDate,
            reducesMotion: reducesMotion,
            finishedActivationDate: finishedActivationDate
        )
        Group {
            if let start, illuminating {
                TimelineView(.animation(paused: !visualsActive)) { context in
                    illuminatedLabel(elapsed: context.date.timeIntervalSince(start))
                }
            } else {
                label
            }
        }
            .task(id: start) {
                guard let start else { return }
                guard let remaining = Self.remainingIlluminationDuration(
                    from: start,
                    reducesMotion: reducesMotion
                ) else {
                    finishedActivationDate = start
                    return
                }
                try? await Task.sleep(for: .seconds(remaining))
                if !Task.isCancelled { finishedActivationDate = start }
            }
            .frame(minWidth: 64, minHeight: max(36, lineHeight * controlScale))
            .animation(reducesMotion ? nil : .easeInOut(duration: 0.2), value: isAdjusting)
            .accessibilityLabel(playerText("唱歌模式"))
            .accessibilityIdentifier("player.singAlongBadge")
    }

    private var title: Text {
        Text(playerText("唱歌"))
            .font(.system(size: fontSize * controlScale, weight: .semibold))
    }

    private var label: some View {
        title.nowPlayingPlusLighter(isAdjusting ? 0.92 : NowPlayingVisualHierarchy.audioQualityTextOpacity)
    }

    private func illuminatedLabel(elapsed: TimeInterval) -> some View {
        func ramp(_ start: Double, _ duration: Double) -> Double {
            let t = min(1, max(0, (elapsed - start) / duration))
            return t * t * (3 - 2 * t)
        }

        // 遮罩跟随文字宽度，扫过的笔画保持全亮，光晕先于字面退去。
        let edge = 1.6 * ramp(1.25, 0.9)
        return label
            .overlay {
                title.foregroundStyle(.white)
                    .mask {
                        LinearGradient(
                            colors: [.white, .clear],
                            startPoint: UnitPoint(x: edge - 0.6, y: 0.5),
                            endPoint: UnitPoint(x: edge, y: 0.5)
                        )
                    }
                    .shadow(color: .white.opacity(0.85 * (1 - ramp(3.8, 0.8))),
                            radius: 4 * controlScale)
                    .opacity(1 - ramp(4.35, 0.65))
                    .accessibilityHidden(true)
            }
            .opacity(ramp(0.35, 0.8))
    }
}

/// 用 UIKit 直接跟踪触摸：播放器里的系统手势会拦住 SwiftUI 拖动手势，这里与歌词选项按钮保持同一条触摸路径。
private struct SingAlongTouchSurface: UIViewRepresentable {
    struct Accessibility: Equatable {
        let label: String
        let value: String
        let hint: String
        let isAdjustable: Bool
    }

    let accessibility: Accessibility
    let onChange: (CGSize) -> Void
    let onEnd: (CGSize, Bool) -> Void
    let onActivate: () -> Void
    let onAdjust: (Double) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "player.lyrics.singAlong"
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onChange = onChange
        view.onEnd = onEnd
        view.onActivate = onActivate
        view.onAdjust = onAdjust
        view.accessibilityLabel = accessibility.label
        view.accessibilityValue = accessibility.value
        view.accessibilityHint = accessibility.hint
        view.accessibilityTraits = accessibility.isAdjustable ? [.button, .adjustable] : .button
    }

    final class TouchView: UIView, UIGestureRecognizerDelegate {
        var onChange: ((CGSize) -> Void)?
        var onEnd: ((CGSize, Bool) -> Void)?
        var onActivate: (() -> Void)?
        var onAdjust: ((Double) -> Void)?
        private var start: CGPoint?

        override init(frame: CGRect) {
            super.init(frame: frame)
            // 立即开始的按压识别，并让外层的下拉收起、横滑切歌等手势等它结束，拖动音量时不会被抢走。
            let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
            press.minimumPressDuration = 0
            press.allowableMovement = .greatestFiniteMagnitude
            press.delegate = self
            addGestureRecognizer(press)
        }

        required init?(coder: NSCoder) { nil }

        override func accessibilityActivate() -> Bool {
            onActivate?()
            return true
        }

        override func accessibilityIncrement() { onAdjust?(0.1) }
        override func accessibilityDecrement() { onAdjust?(-0.1) }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            let extraX = max(0, (NowPlayingSingAlongButton<EmptyView>.hitDiameter - bounds.width) / 2)
            let extraY = max(0, (NowPlayingSingAlongButton<EmptyView>.hitDiameter - bounds.height) / 2)
            return bounds.insetBy(dx: -extraX, dy: -extraY).contains(point)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        @objc private func handlePress(_ recognizer: UILongPressGestureRecognizer) {
            let point = recognizer.location(in: window)
            switch recognizer.state {
            case .began:
                start = point
                onChange?(.zero)
            case .changed:
                onChange?(translation(to: point))
            case .ended:
                let value = translation(to: point)
                start = nil
                onEnd?(value, false)
            case .cancelled, .failed:
                let value = translation(to: point)
                start = nil
                onEnd?(value, true)
            default:
                break
            }
        }

        private func translation(to point: CGPoint) -> CGSize {
            guard let start else { return .zero }
            return CGSize(width: point.x - start.x, height: point.y - start.y)
        }
    }
}
