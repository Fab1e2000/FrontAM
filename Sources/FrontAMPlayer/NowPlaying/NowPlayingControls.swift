// Direct source port from MeloX (GPL-3.0), b8bc60f.
import MelismaControls
import SwiftUI
import UIKit

struct NowPlayingHighlightTiming {
    let duration: TimeInterval
    let delay: TimeInterval
    let easesOutOnly: Bool

    var animation: Animation {
        (easesOutOnly ? Animation.easeOut(duration: duration) : .easeInOut(duration: duration)).delay(delay)
    }
}

struct NowPlayingHighlightFeedback {
    let press: NowPlayingHighlightTiming
    let release: NowPlayingHighlightTiming

    func timing(highlighted: Bool) -> NowPlayingHighlightTiming { highlighted ? press : release }
}

enum NowPlayingProgressFeedbackSpec {
    static let restBarHeight: CGFloat = 7
    static let pressedBarHeight: CGFloat = 50.0 / 3.0
    static let pressedHorizontalScale: CGFloat = 1064.0 / 1014.0
    static let pressedTimeVerticalOffset: CGFloat = 9.41 / 3.0
    static let pressSpring = Animation.spring(Spring(response: 0.38, dampingRatio: 0.73))
    static let releaseSpring = Animation.spring(Spring(response: 0.41, dampingRatio: 0.61))
    static let progressHighlight = NowPlayingHighlightFeedback(
        press: NowPlayingHighlightTiming(duration: 0.14, delay: 0, easesOutOnly: false),
        release: NowPlayingHighlightTiming(duration: 0.15, delay: 0.05, easesOutOnly: true)
    )
    static let volumeHighlight = NowPlayingHighlightFeedback(
        press: NowPlayingHighlightTiming(duration: 0.09, delay: 0, easesOutOnly: false),
        release: NowPlayingHighlightTiming(duration: 0.13, delay: 0.08, easesOutOnly: true)
    )
    static let volumeInertiaTimeConstant: TimeInterval = 0.082
    static let volumeInertiaStopVelocity: Float = 0.015
    static let volumeMinimumFlickVelocity: Float = 0.15
}

@MainActor @Observable
final class NowPlayingProgressInteraction {
    static let defaultCommitSeekTimeout: Duration = .milliseconds(1500)

    var isPressed = false
    var scrubbingProgress: TimeInterval?
    var committedSeekProgress: TimeInterval?
    var committedSeekDeadline: ContinuousClock.Instant?
    @ObservationIgnored private(set) var preSeekLiveProgress: TimeInterval?
    @ObservationIgnored private var committedSeekCaughtUp = false
    @ObservationIgnored private var committedSeekClearTask: Task<Void, Never>?

    static func hasLiveCaughtUp(
        live: TimeInterval,
        to committed: TimeInterval,
        preSeekLive: TimeInterval?
    ) -> Bool {
        guard let preSeekLive else {
            return abs(live - committed) <= 1.0
        }
        let jump = abs(committed - preSeekLive)
        let tolerance = min(1.0, max(0.08, jump * 0.45))
        return abs(live - committed) <= tolerance
    }

    func displayProgress(live: TimeInterval) -> TimeInterval {
        if let scrubbingProgress { return scrubbingProgress }
        if let committed = committedSeekProgress, let deadline = committedSeekDeadline {
            if ContinuousClock.now >= deadline {
                return live
            }
            if committedSeekCaughtUp
                || Self.hasLiveCaughtUp(live: live, to: committed, preSeekLive: preSeekLiveProgress) {
                committedSeekCaughtUp = true
                return live
            }
            return committed
        }
        return live
    }

    var isAwaitingCommittedSeek: Bool {
        guard let deadline = committedSeekDeadline, committedSeekProgress != nil else { return false }
        return !committedSeekCaughtUp && ContinuousClock.now < deadline
    }

    func isAwaitingCommittedSeek(live: TimeInterval) -> Bool {
        guard let committed = committedSeekProgress, let deadline = committedSeekDeadline else { return false }
        if ContinuousClock.now >= deadline { return false }
        if committedSeekCaughtUp
            || Self.hasLiveCaughtUp(live: live, to: committed, preSeekLive: preSeekLiveProgress) {
            committedSeekCaughtUp = true
            return false
        }
        return true
    }

    func commitSeek(
        to value: TimeInterval,
        preSeekLive: TimeInterval? = nil,
        timeout: Duration = NowPlayingProgressInteraction.defaultCommitSeekTimeout
    ) {
        committedSeekClearTask?.cancel()
        preSeekLiveProgress = preSeekLive
        committedSeekCaughtUp = false
        committedSeekProgress = value
        committedSeekDeadline = ContinuousClock.now.advanced(by: timeout)
        committedSeekClearTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard !Task.isCancelled else { return }
            self?.clearCommittedSeek()
        }
    }

    func clearCommittedSeek() {
        committedSeekClearTask?.cancel()
        committedSeekClearTask = nil
        preSeekLiveProgress = nil
        committedSeekCaughtUp = false
        committedSeekProgress = nil
        committedSeekDeadline = nil
    }

    func resetForTrackChange() {
        isPressed = false
        scrubbingProgress = nil
        clearCommittedSeek()
    }
}

struct NowPlayingProgressControl: View {
    @Environment(\.nowPlayingTrackSwipeController) private var swipeController
    @Environment(PlayerState.self) private var player
    @Environment(PlayerActions.self) private var actions
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.nowPlayingControlScale) private var controlScale
    @ScaledMetric(relativeTo: .caption2) private var timeFontSize: CGFloat = 12.5

    @Environment(\.nowPlayingLayout) private var layout
    @Environment(NowPlayingProgressInteraction.self) private var sharedInteraction: NowPlayingProgressInteraction?
    @State private var localInteraction = NowPlayingProgressInteraction()
    let song: PlayerTrack

    private var effectiveTimeFontSize: CGFloat { timeFontSize * controlScale }

    private var interaction: NowPlayingProgressInteraction {
        sharedInteraction ?? localInteraction
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                progressSlider(allowsSpatialExpansion: false)
                timeLabels(allowsSpatialExpansion: false)
                progressStatus(allowsSpatialExpansion: false)
                    .frame(maxWidth: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            referenceLayout
        }
    }

    private var referenceLayout: some View {
        GeometryReader { proxy in
            let s = controlScale
            let timeOffset: CGFloat = ReferenceNowPlayingLayout.timeOffset * s * (layout.hasSeparateControls ? 1 : layout.verticalScale)
            let sliderWidth = layout.hasSeparateControls ? proxy.size.width : layout.referenceSpan
            let labelsWidth = layout.hasSeparateControls ? proxy.size.width : layout.width(337.5)
            ZStack {
            progressSlider(allowsSpatialExpansion: true)
            .frame(width: sliderWidth)
            .position(x: proxy.size.width / 2, y: 26 * s - timeOffset)

            timeLabels(allowsSpatialExpansion: true)
            .frame(width: labelsWidth, height: timeLineHeight)
            .overlay { progressStatus(allowsSpatialExpansion: true) }
            .position(x: proxy.size.width / 2, y: 26 * s + timeOffset + (timeLineHeight - 18 * s) / 2)
            }
        }
        .frame(height: timeLineHeight + 34 * controlScale)
    }

    private func progressSlider(allowsSpatialExpansion: Bool) -> some View {
        NowPlayingProgressSliderView(
            fallbackDuration: song.duration,
            interaction: interaction,
            allowsSpatialExpansion: allowsSpatialExpansion
        )
        .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .named(NowPlayingContentCoordinateSpace.name)).minY
        } action: { swipeController?.progressTopY = $0 }
    }

    private func timeLabels(allowsSpatialExpansion: Bool) -> some View {
        NowPlayingTimeLabels(
            fontSize: effectiveTimeFontSize,
            interaction: interaction,
            allowsSpatialExpansion: allowsSpatialExpansion
        )
    }

    private var timeLineHeight: CGFloat { max(18 * controlScale, effectiveTimeFontSize * 1.3) }

    private func progressStatus(allowsSpatialExpansion: Bool) -> some View {
        NowPlayingProgressStatusView(
            interaction: interaction,
            allowsSpatialExpansion: allowsSpatialExpansion
        ) {
            Group {
                if player.issue != nil {
                    Image(systemName: "exclamationmark.circle")
                        .nowPlayingPlusLighter(NowPlayingVisualHierarchy.audioQualityTextOpacity)
                } else if actions.singAlong.isActive(for: song) {
                    NowPlayingSingAlongBadge(
                        isAdjusting: actions.singAlong.isAdjusting,
                        activationDate: actions.singAlong.activationDate
                    )
                        .transition(.opacity)
                } else {
                    NowPlayingAudioQualityControl(
                        quality: actions.audioQuality(for: song),
                        openAudioQualitySettings: actions.canOpenAudioQualitySettings
                            ? { actions.openAudioQualitySettings() } : nil
                    )
                    .accessibilityIdentifier("player.audioQuality")
                    .transition(.opacity)
                }
            }
            .font(.system(size: effectiveTimeFontSize, weight: .medium).monospacedDigit())
            .animation(.easeInOut(duration: 0.25), value: actions.singAlong.isActive(for: song))
        }
    }

}

struct NowPlayingCapsuleTrack: View {
    let fraction: CGFloat
    let baseWidth: CGFloat
    let isPressed: Bool
    let allowsSpatialExpansion: Bool
    let highlightFeedback: NowPlayingHighlightFeedback
    var filledOpacity: Double = NowPlayingVisualHierarchy.progressFilledOpacity
    var filledActiveOpacity: Double = NowPlayingVisualHierarchy.progressFilledActiveOpacity
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.nowPlayingControlScale) private var controlScale

    var body: some View {
        let expandsSpatially = isPressed && allowsSpatialExpansion && !accessibilityReduceMotion
        let spatialAnimation: Animation? = accessibilityReduceMotion
            ? nil
            : (isPressed ? NowPlayingProgressFeedbackSpec.pressSpring : NowPlayingProgressFeedbackSpec.releaseSpring)
        let highlightAnimation: Animation? = accessibilityReduceMotion
            ? nil
            : highlightFeedback.timing(highlighted: isPressed).animation
        let currentHeight = (expandsSpatially
            ? NowPlayingProgressFeedbackSpec.pressedBarHeight
            : NowPlayingProgressFeedbackSpec.restBarHeight) * controlScale
        let clampedFraction = min(max(fraction, 0), 1)
        let deltaOpacity = max(0, (isPressed ? filledActiveOpacity : filledOpacity) - NowPlayingVisualHierarchy.trackUnfilledOpacity)

        ZStack(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(.white.opacity(NowPlayingVisualHierarchy.trackUnfilledOpacity))
                .blendMode(.plusLighter)

            Capsule(style: .continuous)
                .fill(.white)
                .animation(spatialAnimation, value: isPressed)
                .opacity(deltaOpacity)
                .animation(highlightAnimation, value: isPressed)
                .mask(alignment: .leading) {
                    Rectangle()
                        .frame(width: baseWidth * clampedFraction)
                }
                .blendMode(.plusLighter)
        }
        .frame(width: baseWidth, height: currentHeight)
        .animation(spatialAnimation, value: isPressed)
        .scaleEffect(x: expandsSpatially ? NowPlayingProgressFeedbackSpec.pressedHorizontalScale : 1, y: 1)
        .animation(spatialAnimation, value: isPressed)
    }
}

private struct NowPlayingProgressSliderView: View {
    let fallbackDuration: TimeInterval
    let interaction: NowPlayingProgressInteraction
    let allowsSpatialExpansion: Bool
    @Environment(PlayerState.self) private var player
    @Environment(\.playerVisualsActive) private var visualsActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let anchor = player.presentedProgressTimeline
        let maximum = anchor.duration > 0 ? anchor.duration : max(player.presentedArtworkTrack?.duration ?? fallbackDuration, 1)
        let animatesLive = anchor.rate > 0 && visualsActive && interaction.scrubbingProgress == nil

        GeometryReader { proxy in
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animatesLive)) { _ in
                    let displayProgress = interaction.displayProgress(live: anchor.elapsed())
                    let fraction = maximum > 0 ? CGFloat(displayProgress / maximum) : 0
                    let displayed = player.visualHandoff.flatMap { handoff -> CGFloat? in
                        guard !reduceMotion, !interaction.isPressed, interaction.scrubbingProgress == nil else { return nil }
                        return CGFloat(handoff.progressFraction(toward: Double(fraction), at: ProcessInfo.processInfo.systemUptime))
                    } ?? fraction
                    NowPlayingCapsuleTrack(
                        fraction: displayed,
                        baseWidth: proxy.size.width,
                        isPressed: interaction.isPressed,
                        allowsSpatialExpansion: allowsSpatialExpansion,
                        highlightFeedback: NowPlayingProgressFeedbackSpec.progressHighlight
                    )
                }
                NowPlayingProgressSlider(maximum: maximum, interaction: interaction)
                    .frame(width: proxy.size.width, height: 43)
            }
            .frame(width: proxy.size.width, height: 43)
        }
        .frame(height: 43)
    }
}

private struct NowPlayingProgressStatusView<Content: View>: View {
    let interaction: NowPlayingProgressInteraction
    let allowsSpatialExpansion: Bool
    let content: Content
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    init(
        interaction: NowPlayingProgressInteraction,
        allowsSpatialExpansion: Bool,
        @ViewBuilder content: () -> Content
    ) {
        self.interaction = interaction
        self.allowsSpatialExpansion = allowsSpatialExpansion
        self.content = content()
    }

    var body: some View {
        let isPressed = interaction.isPressed
        let expandsSpatially = isPressed && allowsSpatialExpansion && !accessibilityReduceMotion
        let spatialAnimation: Animation? = accessibilityReduceMotion
            ? nil
            : (isPressed ? NowPlayingProgressFeedbackSpec.pressSpring : NowPlayingProgressFeedbackSpec.releaseSpring)

        content
            .scaleEffect(expandsSpatially ? NowPlayingProgressFeedbackSpec.pressedHorizontalScale : 1)
            .animation(spatialAnimation, value: isPressed)
    }
}

private struct NowPlayingProgressSlider: UIViewRepresentable {
    let maximum: TimeInterval
    let interaction: NowPlayingProgressInteraction
    @Environment(PlayerState.self) private var player

    func makeCoordinator() -> Coordinator { Coordinator(player: player, interaction: interaction) }

    func makeUIView(context: Context) -> NowPlayingScrubbingSlider {
        let slider = NowPlayingScrubbingSlider()
        slider.onHighlightChanged = { [interaction] highlighted in
            interaction.isPressed = highlighted
        }
        slider.currentAccessibilityProgress = { [weak coordinator = context.coordinator] in
            coordinator?.accessibilityProgress()
        }
        slider.addTarget(context.coordinator, action: #selector(Coordinator.begin(_:)), for: .touchDown)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.end(_:)),
                         for: [.touchUpInside, .touchUpOutside])
        slider.addTarget(context.coordinator, action: #selector(Coordinator.cancel(_:)), for: .touchCancel)
        slider.accessibilityLabel = "播放进度"
        return slider
    }

    func updateUIView(_ slider: NowPlayingScrubbingSlider, context: Context) {
        context.coordinator.player = player
        context.coordinator.interaction = interaction
        slider.onHighlightChanged = { [interaction] highlighted in
            interaction.isPressed = highlighted
        }
        slider.maximumValue = Float(maximum)
        let trackToken = player.presentedProgressTrackToken
        if context.coordinator.lastTrackToken != trackToken {
            let shouldReset = context.coordinator.lastTrackToken.shouldResetInteraction(transitioningTo: trackToken)
            context.coordinator.lastTrackToken = trackToken
            if shouldReset {
                context.coordinator.resetForTrackChange(slider: slider)
            }
        }
        let liveProgress = player.presentedProgressTimeline.elapsed()
        if !slider.isTracking && !context.coordinator.isEditing {
            let displayProgress = context.coordinator.resolvedExternalProgress(from: liveProgress)
            slider.value = Float(min(displayProgress, maximum))
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NowPlayingScrubbingSlider, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 338, height: 43)
    }

    @MainActor final class Coordinator: NSObject {
        var player: PlayerState
        var interaction: NowPlayingProgressInteraction
        var lastTrackToken: PresentedProgressTrackToken
        private let scrub = NowPlayingProgressScrub()
        private var hasDraggedValue = false
        private var pendingSeekTarget: Double?
        private var pendingSeekPreLive: Double?
        private var pendingSeekDeadline: ContinuousClock.Instant?
        var isEditing: Bool { scrub.isEditing }

        init(player: PlayerState, interaction: NowPlayingProgressInteraction) {
            self.player = player
            self.interaction = interaction
            self.lastTrackToken = player.presentedProgressTrackToken
        }

        func resetForTrackChange(slider: NowPlayingScrubbingSlider) {
            hasDraggedValue = false
            pendingSeekTarget = nil
            pendingSeekPreLive = nil
            pendingSeekDeadline = nil
            scrub.setEditing(false)
            interaction.resetForTrackChange()
            slider.cancelTracking(with: nil)
        }

        func resolvedExternalProgress(from liveProgress: Double) -> Double {
            guard let target = pendingSeekTarget, let deadline = pendingSeekDeadline else {
                return liveProgress
            }
            if NowPlayingProgressInteraction.hasLiveCaughtUp(
                live: liveProgress,
                to: target,
                preSeekLive: pendingSeekPreLive
            ) || ContinuousClock.now >= deadline {
                pendingSeekTarget = nil
                pendingSeekPreLive = nil
                pendingSeekDeadline = nil
                return liveProgress
            }
            return target
        }

        @objc func begin(_ slider: NowPlayingScrubbingSlider) {
            scrub.setEditing(true)
            hasDraggedValue = false
            if let target = pendingSeekTarget, let deadline = pendingSeekDeadline, ContinuousClock.now < deadline {
                slider.syncDragBaseline(to: Float(target))
            } else if player.presentedProgressTimeline.rate > 0 {
                slider.syncDragBaseline(to: Float(min(player.presentedProgressTimeline.elapsed(), Double(slider.maximumValue))))
            }
        }

        @objc func end(_ slider: NowPlayingScrubbingSlider) {
            if hasDraggedValue {
                commitSeek(Double(slider.value))
            }
            hasDraggedValue = false
            scrub.setEditing(false)
            interaction.scrubbingProgress = nil
        }

        @objc func cancel(_ slider: NowPlayingScrubbingSlider) {
            hasDraggedValue = false
            scrub.setEditing(false)
            interaction.scrubbingProgress = nil
            interaction.isPressed = false
            let liveProgress = player.presentedProgressTimeline.elapsed()
            slider.value = Float(min(liveProgress, Double(slider.maximumValue)))
        }

        @objc func changed(_ slider: NowPlayingScrubbingSlider) {
            if slider.isTracking {
                let value = Double(slider.value)
                scrub.setEditing(true)
                hasDraggedValue = true
                pendingSeekTarget = nil
                pendingSeekPreLive = nil
                pendingSeekDeadline = nil
                interaction.clearCommittedSeek()
                interaction.scrubbingProgress = value
            } else {
                scrub.setEditing(true)
                if slider.isAdjustingAccessibility {
                    commitSeek(Double(slider.value))
                } else {
                    scrub.propose(Double(slider.value)) { player.seekPresentedProgress(to: $0) }
                }
                scrub.setEditing(false)
                interaction.scrubbingProgress = nil
            }
        }

        func accessibilityProgress() -> TimeInterval {
            let live = player.presentedProgressTimeline.elapsed()
            guard !lastTrackToken.shouldResetInteraction(transitioningTo: player.presentedProgressTrackToken) else { return live }
            if let scrubbingProgress = interaction.scrubbingProgress { return scrubbingProgress }
            return resolvedExternalProgress(from: live)
        }

        private func commitSeek(_ value: Double) {
            let timeout = NowPlayingProgressInteraction.defaultCommitSeekTimeout
            let preSeekLive = player.presentedProgressTimeline.elapsed()
            let deadline = ContinuousClock.now.advanced(by: timeout)
            pendingSeekTarget = value
            pendingSeekPreLive = preSeekLive
            pendingSeekDeadline = deadline
            interaction.commitSeek(to: value, preSeekLive: preSeekLive, timeout: timeout)
            scrub.propose(value) { player.seekPresentedProgress(to: $0) }
        }
    }
}

final class NowPlayingScrubbingSlider: UIControl {
    static let clearTrackImage = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
    var onHighlightChanged: ((Bool) -> Void)?
    var currentAccessibilityProgress: (() -> TimeInterval?)?
    private(set) var isTrackHighlighted = false
    private(set) var isAdjustingAccessibility = false

    var value: Float = 0 {
        didSet {
            let clamped = min(max(value, 0), max(maximumValue, 0))
            if value != clamped { value = clamped }
        }
    }
    var maximumValue: Float = 1 {
        didSet {
            if maximumValue < 0 { maximumValue = 0 }
            if value > maximumValue { value = maximumValue }
        }
    }

    private var dragStartX: CGFloat = 0
    private var dragStartValue: Float = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
    }

    required init?(coder: NSCoder) { nil }

    func setValue(_ newValue: Float, animated: Bool) {
        value = newValue
    }

    func syncDragBaseline(to baseline: Float) {
        value = baseline
        dragStartValue = value
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        dragStartX = touch.location(in: self).x
        dragStartValue = value
        updateTrackHighlight(true)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let width = max(bounds.width, 1)
        let deltaX = touch.location(in: self).x - dragStartX
        let deltaValue = Float(deltaX / width) * maximumValue
        let nextValue = min(max(dragStartValue + deltaValue, 0), maximumValue)
        if abs(nextValue - value) > 0.0001 {
            value = nextValue
            sendActions(for: .valueChanged)
        }
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if let touch {
            let width = max(bounds.width, 1)
            let deltaX = touch.location(in: self).x - dragStartX
            let deltaValue = Float(deltaX / width) * maximumValue
            let nextValue = min(max(dragStartValue + deltaValue, 0), maximumValue)
            if abs(nextValue - value) > 0.0001 {
                value = nextValue
                sendActions(for: .valueChanged)
            }
        }
        updateTrackHighlight(false)
        super.endTracking(touch, with: event)
    }

    override func cancelTracking(with event: UIEvent?) {
        updateTrackHighlight(false)
        super.cancelTracking(with: event)
    }

    override var accessibilityValue: String? {
        get { "\(formatPlaybackTime(accessibilityProgress))，共 \(formatPlaybackTime(Double(maximumValue)))" }
        set { super.accessibilityValue = newValue }
    }

    private var accessibilityProgress: TimeInterval { currentAccessibilityProgress?() ?? Double(value) }

    override func accessibilityIncrement() {
        let step = max(maximumValue * 0.05, 5)
        adjustAccessibilityValue(by: step)
    }

    override func accessibilityDecrement() {
        let step = max(maximumValue * 0.05, 5)
        adjustAccessibilityValue(by: -step)
    }

    private func adjustAccessibilityValue(by delta: Float) {
        isAdjustingAccessibility = true
        defer { isAdjustingAccessibility = false }
        value = min(max(Float(accessibilityProgress) + delta, 0), maximumValue)
        sendActions(for: .valueChanged)
    }

    func setTrackHighlightedForTesting(_ highlighted: Bool) {
        updateTrackHighlight(highlighted)
    }

    private func updateTrackHighlight(_ highlighted: Bool) {
        guard isTrackHighlighted != highlighted else { return }
        isTrackHighlighted = highlighted
        onHighlightChanged?(highlighted)
    }
}

private struct NowPlayingTimeLabels: View {
    let fontSize: CGFloat
    let interaction: NowPlayingProgressInteraction
    let allowsSpatialExpansion: Bool
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.playerVisualsActive) private var visualsActive
    @Environment(PlayerState.self) private var player

    var body: some View {
        let anchor = player.presentedProgressTimeline
        let animatesLive = anchor.rate > 0 && visualsActive && interaction.scrubbingProgress == nil

        TimelineView(.animation(minimumInterval: 0.5, paused: !animatesLive)) { _ in
            labelsBody(liveProgress: anchor.elapsed(), totalDuration: anchor.duration > 0 ? anchor.duration : player.duration)
        }
    }

    private func labelsBody(liveProgress: TimeInterval, totalDuration: TimeInterval) -> some View {
        let isPressed = interaction.isPressed
        let expandsSpatially = isPressed && allowsSpatialExpansion && !accessibilityReduceMotion
        let spatialAnimation: Animation? = accessibilityReduceMotion
            ? nil
            : (isPressed ? NowPlayingProgressFeedbackSpec.pressSpring : NowPlayingProgressFeedbackSpec.releaseSpring)
        let currentProgress = interaction.displayProgress(live: liveProgress)
        let elapsedText = formatPlaybackTime(currentProgress)
        let remainingText = "−\(formatPlaybackTime(max(totalDuration - currentProgress, 0)))"

        return HStack {
            Text(elapsedText)
            Spacer()
            Text(remainingText)
        }
        .font(.system(size: fontSize, weight: .medium).monospacedDigit())
        .nowPlayingPlusLighter(
            isPressed ? NowPlayingVisualHierarchy.timeLabelActiveOpacity : NowPlayingVisualHierarchy.timeLabelOpacity
        )
        .animation(
            accessibilityReduceMotion
                ? nil : NowPlayingProgressFeedbackSpec.progressHighlight.timing(highlighted: isPressed).animation,
            value: isPressed
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scaleEffect(expandsSpatially ? NowPlayingProgressFeedbackSpec.pressedHorizontalScale : 1)
        .offset(y: expandsSpatially ? NowPlayingProgressFeedbackSpec.pressedTimeVerticalOffset * layout.verticalScale : 0)
        .animation(spatialAnimation, value: isPressed)
    }
}

private func formatPlaybackTime(_ value: TimeInterval) -> String {
    guard value.isFinite else { return "0:00" }
    let seconds = max(0, Int(value))
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
}

@MainActor final class NowPlayingProgressScrub {
    private(set) var isEditing = false

    func setEditing(_ editing: Bool) {
        isEditing = editing
    }

    func propose(_ value: Double, seek: (Double) -> Void) {
        guard isEditing, value.isFinite else { return }
        seek(value)
    }
}

struct NowPlayingTransportControls: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerState.self) private var player
    @Environment(\.nowPlayingLayout) private var layout
    var isHidden: Bool = false

    private var controlConfiguration: ControlConfiguration {
        var motion = ControlMotionConfiguration.standard
        motion.actionCommitDelay = 0
        return ControlConfiguration(
            metrics: ControlMetrics(
                hitSize: 62,
                playSymbolSize: 38,
                skipSymbolSize: 68,
                hitSlop: 8
            ),
            style: ControlStyle(
                tintColor: .white(),
                disabledOpacity: 0.35,
                hapticFeedback: .none,
                showsPressHighlight: false
            ),
            motion: motion,
            accessibilityLabels: ControlAccessibilityLabels(
                play: playerText("播放"),
                pause: playerText("暂停"),
                previous: playerText("上一首"),
                next: playerText("下一首")
            )
        )
    }

    var body: some View {
        let configuration = controlConfiguration
        GeometryReader { proxy in
            let centers = layout.transportCenters(width: proxy.size.width)
            ZStack {
                NowPlayingMelismaSkipButton(
                    direction: .previous,
                    isEnabled: true,
                    isAccessibilityHidden: isHidden,
                    configuration: configuration,
                    reducesMotion: accessibilityReduceMotion
                ) {
                    player.previous()
                }
                .position(x: centers.previous, y: 41)

                NowPlayingMelismaPlayPauseButton(
                    isPlaying: player.isPlaying,
                    isEnabled: true,
                    isAccessibilityHidden: isHidden,
                    configuration: configuration,
                    reducesMotion: accessibilityReduceMotion
                ) {
                    player.togglePlayback()
                }
                .position(x: centers.play, y: 41)

                NowPlayingMelismaSkipButton(
                    direction: .next,
                    isEnabled: player.canPlayNext,
                    isAccessibilityHidden: isHidden,
                    configuration: configuration,
                    reducesMotion: accessibilityReduceMotion
                ) {
                    player.next()
                }
                .position(x: centers.next, y: 41)
            }
        }
        .frame(height: 82)
    }
}

struct NowPlayingPadTransportControls: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.nowPlayingControlScale) private var controlScale
    @Environment(PlayerState.self) private var player

    private func transportConfiguration(hitSize: CGFloat, scale s: CGFloat) -> ControlConfiguration {
        var motion = ControlMotionConfiguration.standard
        motion.actionCommitDelay = 0
        return ControlConfiguration(
            metrics: ControlMetrics(
                hitSize: hitSize,
                playSymbolSize: 36 * s,
                skipSymbolSize: 66 * s,
                hitSlop: 8
            ),
            style: ControlStyle(
                tintColor: .white(),
                disabledOpacity: 0.35,
                hapticFeedback: .none,
                showsPressHighlight: false
            ),
            motion: motion,
            accessibilityLabels: ControlAccessibilityLabels(
                play: playerText("播放"),
                pause: playerText("暂停"),
                previous: playerText("上一首"),
                next: playerText("下一首")
            )
        )
    }

    var body: some View {
        let s = controlScale
        let skipConfiguration = transportConfiguration(hitSize: 52 * s, scale: s)
        let playPauseConfiguration = transportConfiguration(hitSize: 56 * s, scale: s)

        GeometryReader { proxy in
            let w = min(proxy.size.width, 412 * s)
            let centerX = proxy.size.width / 2
            let centerY = proxy.size.height / 2
            // Inner skip-to-play distance is ~1.4x outer mode-to-skip distance, matching Apple Music iPad hierarchy.
            let innerOffset = (w * 0.26).rounded()
            let outerOffset = (w * 0.445).rounded()
            ZStack {
                modeButton(
                    systemImage: "shuffle",
                    isSelected: player.isShuffled,
                    accessibilityLabel: playerText("随机播放")
                ) {
                    player.toggleShuffle()
                }
                .position(x: centerX - outerOffset, y: centerY)

                NowPlayingMelismaSkipButton(
                    direction: .previous,
                    isEnabled: true,
                    configuration: skipConfiguration,
                    reducesMotion: accessibilityReduceMotion
                ) {
                    player.previous()
                }
                .position(x: centerX - innerOffset, y: centerY)

                NowPlayingMelismaPlayPauseButton(
                    isPlaying: player.isPlaying,
                    isEnabled: true,
                    configuration: playPauseConfiguration,
                    reducesMotion: accessibilityReduceMotion
                ) {
                    player.togglePlayback()
                }
                .position(x: centerX, y: centerY)

                NowPlayingMelismaSkipButton(
                    direction: .next,
                    isEnabled: player.canPlayNext,
                    configuration: skipConfiguration,
                    reducesMotion: accessibilityReduceMotion
                ) {
                    player.next()
                }
                .position(x: centerX + innerOffset, y: centerY)

                modeButton(
                    systemImage: player.repeatMode.systemImage,
                    isSelected: player.repeatMode != .off,
                    accessibilityLabel: player.repeatMode.accessibilityTitle
                ) {
                    player.cycleRepeatMode()
                }
                .position(x: centerX + outerOffset, y: centerY)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 56 * s)
    }

    private func modeButton(
        systemImage: String,
        isSelected: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        let s = controlScale
        return Button(action: action) {
            Group {
                if isSelected {
                    Image(systemName: systemImage)
                        .font(.system(size: 16 * s, weight: .semibold))
                        .nowPlayingPrimary()
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 16 * s, weight: .semibold))
                        .nowPlayingPlusLighter(NowPlayingVisualHierarchy.bottomButtonUnselectedOpacity)
                }
            }
            .contentTransition(.symbolEffect(.replace.downUp.wholeSymbol))
            .frame(width: 44 * s, height: 40 * s)
            .contentShape(.rect)
            .animation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.15), value: isSelected)
        }
        .buttonStyle(
            NowPlayingTransportButtonStyle(
                reducesMotion: accessibilityReduceMotion,
                springsBack: true,
                diameter: 42 * s
            )
        )
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private enum NowPlayingMelismaHighlightSpec {
    static let opacityKey = "nowPlaying.highlight.opacity"
    static let scaleKey = "nowPlaying.highlight.scale"
    static let highlightAlpha: CGFloat = 0.10
    static let pressedScale: Double = 0.94
    static let appearDuration: TimeInterval = 0.03
    static let quickTapPeakThreshold: TimeInterval = 0.06
    static let expandDuration: TimeInterval = 0.16
    static let fadeDuration: TimeInterval = 0.34
    static let cancelFadeDuration: TimeInterval = 0.22
}

/// Hosts a MelismaControls button over a dedicated circular press-highlight layer
/// that always reaches full peak opacity even on single-frame quick taps or right after cold start.
@MainActor
private final class NowPlayingMelismaHighlightContainer<ButtonView: UIView>: UIView, UIGestureRecognizerDelegate {
    private typealias Spec = NowPlayingMelismaHighlightSpec

    let button: ButtonView
    private let highlightLayer = CALayer()
    private lazy var pressRecognizer: UILongPressGestureRecognizer = {
        let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        recognizer.minimumPressDuration = 0
        recognizer.allowableMovement = .greatestFiniteMagnitude
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        return recognizer
    }()

    var hitSlop: CGFloat = 8
    var isControlEnabled: Bool = true {
        didSet {
            if !isControlEnabled, isHighlightActive {
                isHighlightActive = false
                cancelHighlight()
            }
        }
    }
    var reducesMotion: Bool = false

    private var isHighlightActive = false
    private var pressBeganTime: CFTimeInterval = 0

    init(button: ButtonView, hitSize: CGFloat) {
        self.button = button
        super.init(frame: CGRect(x: 0, y: 0, width: hitSize, height: hitSize))
        isOpaque = false
        backgroundColor = .clear
        layer.masksToBounds = false

        highlightLayer.opacity = 0
        highlightLayer.backgroundColor = UIColor.white.withAlphaComponent(Spec.highlightAlpha).cgColor
        layer.addSublayer(highlightLayer)

        addSubview(button)
        addGestureRecognizer(pressRecognizer)
        layoutHighlightAndButton()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        button.intrinsicContentSize
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutHighlightAndButton()
    }

    func resetHighlight() {
        isHighlightActive = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlightLayer.removeAllAnimations()
        highlightLayer.opacity = 0
        highlightLayer.transform = CATransform3DIdentity
        CATransaction.commit()
    }

    private func layoutHighlightAndButton() {
        button.frame = bounds
        let diameter = min(bounds.width, bounds.height)
        guard diameter > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlightLayer.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        highlightLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        highlightLayer.cornerRadius = diameter / 2
        CATransaction.commit()
    }

    @objc private func handlePress(_ recognizer: UILongPressGestureRecognizer) {
        let point = recognizer.location(in: self)
        let slopBounds = bounds.insetBy(dx: -hitSlop, dy: -hitSlop)

        switch recognizer.state {
        case .began:
            guard isControlEnabled, bounds.contains(point) else { return }
            isHighlightActive = true
            pressBeganTime = CACurrentMediaTime()
            animateHighlightPress()

        case .changed:
            guard isHighlightActive else { return }
            if !slopBounds.contains(point) {
                isHighlightActive = false
                cancelHighlight()
            }

        case .ended:
            guard isHighlightActive else { return }
            isHighlightActive = false
            if isControlEnabled, slopBounds.contains(point) {
                animateHighlightRelease()
            } else {
                cancelHighlight()
            }

        case .cancelled, .failed:
            guard isHighlightActive else { return }
            isHighlightActive = false
            cancelHighlight()

        default:
            break
        }
    }

    private func presentedOpacity() -> Float {
        highlightLayer.presentation()?.opacity ?? highlightLayer.opacity
    }

    private func presentedScale() -> Double {
        let source = highlightLayer.presentation() ?? highlightLayer
        if let value = source.value(forKeyPath: "transform.scale") as? NSNumber {
            let scale = value.doubleValue
            if scale.isFinite { return scale }
        }
        return 1
    }

    private func animateHighlightPress() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlightLayer.removeAnimation(forKey: Spec.opacityKey)
        highlightLayer.removeAnimation(forKey: Spec.scaleKey)

        if reducesMotion {
            highlightLayer.opacity = 1
            highlightLayer.transform = CATransform3DIdentity
            CATransaction.commit()
            return
        }

        let currentOpacity = presentedOpacity()
        let currentScale = presentedScale()

        highlightLayer.opacity = 1
        highlightLayer.transform = CATransform3DMakeScale(Spec.pressedScale, Spec.pressedScale, 1)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = currentOpacity
        opacityAnim.toValue = Float(1)
        opacityAnim.duration = Spec.appearDuration
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacityAnim.isRemovedOnCompletion = true
        highlightLayer.add(opacityAnim, forKey: Spec.opacityKey)

        let scaleAnim = CABasicAnimation(keyPath: "transform.scale")
        scaleAnim.fromValue = currentScale
        scaleAnim.toValue = Spec.pressedScale
        scaleAnim.duration = Spec.expandDuration
        scaleAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        scaleAnim.isRemovedOnCompletion = true
        highlightLayer.add(scaleAnim, forKey: Spec.scaleKey)

        CATransaction.commit()
    }

    private func animateHighlightRelease() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if reducesMotion {
            highlightLayer.removeAnimation(forKey: Spec.opacityKey)
            highlightLayer.removeAnimation(forKey: Spec.scaleKey)
            highlightLayer.opacity = 0
            highlightLayer.transform = CATransform3DIdentity
            CATransaction.commit()
            return
        }

        let currentOpacity = presentedOpacity()
        let currentScale = presentedScale()
        let elapsed = CACurrentMediaTime() - pressBeganTime

        highlightLayer.removeAnimation(forKey: Spec.opacityKey)
        highlightLayer.removeAnimation(forKey: Spec.scaleKey)
        highlightLayer.opacity = 0
        highlightLayer.transform = CATransform3DIdentity

        if elapsed < Spec.quickTapPeakThreshold || currentOpacity < 0.85 {
            let totalDuration = Spec.appearDuration + Spec.fadeDuration
            let peakTime = Spec.appearDuration / totalDuration
            let keyframe = CAKeyframeAnimation(keyPath: "opacity")
            keyframe.values = [currentOpacity, Float(1), Float(0)]
            keyframe.keyTimes = [0, NSNumber(value: peakTime), 1]
            keyframe.timingFunctions = [
                CAMediaTimingFunction(name: .easeOut),
                CAMediaTimingFunction(name: .easeOut)
            ]
            keyframe.duration = totalDuration
            keyframe.isRemovedOnCompletion = true
            highlightLayer.add(keyframe, forKey: Spec.opacityKey)
        } else {
            let fadeAnim = CABasicAnimation(keyPath: "opacity")
            fadeAnim.fromValue = currentOpacity
            fadeAnim.toValue = Float(0)
            fadeAnim.duration = Spec.fadeDuration
            fadeAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fadeAnim.isRemovedOnCompletion = true
            highlightLayer.add(fadeAnim, forKey: Spec.opacityKey)
        }

        let scaleAnim = CABasicAnimation(keyPath: "transform.scale")
        scaleAnim.fromValue = min(currentScale, Spec.pressedScale)
        scaleAnim.toValue = 1.0
        scaleAnim.duration = Spec.expandDuration
        scaleAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        scaleAnim.isRemovedOnCompletion = true
        highlightLayer.add(scaleAnim, forKey: Spec.scaleKey)

        CATransaction.commit()
    }

    private func cancelHighlight() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if reducesMotion {
            highlightLayer.removeAnimation(forKey: Spec.opacityKey)
            highlightLayer.removeAnimation(forKey: Spec.scaleKey)
            highlightLayer.opacity = 0
            highlightLayer.transform = CATransform3DIdentity
            CATransaction.commit()
            return
        }

        let currentOpacity = presentedOpacity()
        let currentScale = presentedScale()

        highlightLayer.removeAnimation(forKey: Spec.opacityKey)
        highlightLayer.removeAnimation(forKey: Spec.scaleKey)
        highlightLayer.opacity = 0
        highlightLayer.transform = CATransform3DIdentity

        if currentOpacity > 0.001 {
            let fadeAnim = CABasicAnimation(keyPath: "opacity")
            fadeAnim.fromValue = currentOpacity
            fadeAnim.toValue = Float(0)
            fadeAnim.duration = Spec.cancelFadeDuration
            fadeAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fadeAnim.isRemovedOnCompletion = true
            highlightLayer.add(fadeAnim, forKey: Spec.opacityKey)
        }

        if abs(currentScale - 1.0) > 0.001 {
            let scaleAnim = CABasicAnimation(keyPath: "transform.scale")
            scaleAnim.fromValue = currentScale
            scaleAnim.toValue = 1.0
            scaleAnim.duration = Spec.expandDuration
            scaleAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            scaleAnim.isRemovedOnCompletion = true
            highlightLayer.add(scaleAnim, forKey: Spec.scaleKey)
        }

        CATransaction.commit()
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

private struct NowPlayingMelismaPlayPauseButton: View {
    let isPlaying: Bool
    let isEnabled: Bool
    var isAccessibilityHidden: Bool = false
    let configuration: ControlConfiguration
    let reducesMotion: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var environmentIsEnabled

    var body: some View {
        let side = configuration.metrics.hitSize
        NowPlayingMelismaPlayPauseRepresentable(
            isPlaying: isPlaying,
            isEnabled: isEnabled && environmentIsEnabled,
            isAccessibilityHidden: isAccessibilityHidden,
            configuration: configuration,
            reducesMotion: reducesMotion,
            action: action
        )
        .frame(width: side, height: side)
    }
}

private struct NowPlayingMelismaPlayPauseRepresentable: UIViewRepresentable {
    let isPlaying: Bool
    let isEnabled: Bool
    let isAccessibilityHidden: Bool
    let configuration: ControlConfiguration
    let reducesMotion: Bool
    let action: () -> Void

    final class Coordinator {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> NowPlayingMelismaHighlightContainer<PlayPauseButtonView> {
        let coordinator = context.coordinator
        let button = PlayPauseButtonView(
            isPlaying: isPlaying,
            isEnabled: isEnabled,
            configuration: configuration,
            onToggle: { [weak coordinator] in coordinator?.action() }
        )
        let container = NowPlayingMelismaHighlightContainer(button: button, hitSize: configuration.metrics.hitSize)
        container.hitSlop = configuration.metrics.hitSlop
        container.isControlEnabled = isEnabled
        container.reducesMotion = reducesMotion
        container.accessibilityElementsHidden = isAccessibilityHidden
        container.button.isAccessibilityElement = !isAccessibilityHidden
        container.button.accessibilityElementsHidden = isAccessibilityHidden
        container.isUserInteractionEnabled = !isAccessibilityHidden
        return container
    }

    func updateUIView(_ container: NowPlayingMelismaHighlightContainer<PlayPauseButtonView>, context: Context) {
        context.coordinator.action = action
        container.hitSlop = configuration.metrics.hitSlop
        container.isControlEnabled = isEnabled
        container.reducesMotion = reducesMotion
        container.accessibilityElementsHidden = isAccessibilityHidden
        container.button.isAccessibilityElement = !isAccessibilityHidden
        container.button.accessibilityElementsHidden = isAccessibilityHidden
        container.isUserInteractionEnabled = !isAccessibilityHidden

        if container.button.configuration != configuration {
            container.button.configuration = configuration
        }
        if container.button.isEnabled != isEnabled {
            container.button.isEnabled = isEnabled
        }
        if container.button.isPlaying != isPlaying {
            let animate = configuration.motion.animatesExternalStateChanges && !context.transaction.disablesAnimations
            container.button.setPlaying(isPlaying, animated: animate)
        }
    }

    static func dismantleUIView(_ container: NowPlayingMelismaHighlightContainer<PlayPauseButtonView>, coordinator: Coordinator) {
        container.button.onToggle = nil
        container.resetHighlight()
    }
}

private struct NowPlayingMelismaSkipButton: View {
    let direction: SkipDirection
    let isEnabled: Bool
    var isAccessibilityHidden: Bool = false
    let configuration: ControlConfiguration
    let reducesMotion: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var environmentIsEnabled

    var body: some View {
        let side = configuration.metrics.hitSize
        NowPlayingMelismaSkipRepresentable(
            direction: direction,
            isEnabled: isEnabled && environmentIsEnabled,
            isAccessibilityHidden: isAccessibilityHidden,
            configuration: configuration,
            reducesMotion: reducesMotion,
            action: action
        )
        .frame(width: side, height: side)
    }
}

private struct NowPlayingMelismaSkipRepresentable: UIViewRepresentable {
    let direction: SkipDirection
    let isEnabled: Bool
    let isAccessibilityHidden: Bool
    let configuration: ControlConfiguration
    let reducesMotion: Bool
    let action: () -> Void

    final class Coordinator {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> NowPlayingMelismaHighlightContainer<SkipButtonView> {
        let coordinator = context.coordinator
        let button = SkipButtonView(
            direction: direction,
            isEnabled: isEnabled,
            configuration: configuration,
            onTrigger: { [weak coordinator] in coordinator?.action() }
        )
        let container = NowPlayingMelismaHighlightContainer(button: button, hitSize: configuration.metrics.hitSize)
        container.hitSlop = configuration.metrics.hitSlop
        container.isControlEnabled = isEnabled
        container.reducesMotion = reducesMotion
        container.accessibilityElementsHidden = isAccessibilityHidden
        container.button.isAccessibilityElement = !isAccessibilityHidden
        container.button.accessibilityElementsHidden = isAccessibilityHidden
        container.isUserInteractionEnabled = !isAccessibilityHidden
        return container
    }

    func updateUIView(_ container: NowPlayingMelismaHighlightContainer<SkipButtonView>, context: Context) {
        context.coordinator.action = action
        container.hitSlop = configuration.metrics.hitSlop
        container.isControlEnabled = isEnabled
        container.reducesMotion = reducesMotion
        container.accessibilityElementsHidden = isAccessibilityHidden
        container.button.isAccessibilityElement = !isAccessibilityHidden
        container.button.accessibilityElementsHidden = isAccessibilityHidden
        container.isUserInteractionEnabled = !isAccessibilityHidden

        if container.button.direction != direction {
            container.button.direction = direction
        }
        if container.button.configuration != configuration {
            container.button.configuration = configuration
        }
        if container.button.isEnabled != isEnabled {
            container.button.isEnabled = isEnabled
        }
    }

    static func dismantleUIView(_ container: NowPlayingMelismaHighlightContainer<SkipButtonView>, coordinator: Coordinator) {
        container.button.onTrigger = nil
        container.resetHighlight()
    }
}
