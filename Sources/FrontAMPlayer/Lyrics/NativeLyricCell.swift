import SwiftUI
import UIKit

nonisolated struct LyricsInterludeInterval: Equatable, Sendable {
    let start: TimeInterval
    let end: TimeInterval

    var duration: TimeInterval {
        max(0, end - start)
    }
}

nonisolated struct LyricsInterludeFrame: Equatable, Sendable {
    let scale: Double
    let groupOpacity: Double
    let dot1Opacity: Double
    let dot2Opacity: Double
    let dot3Opacity: Double

    func dotOpacity(at index: Int) -> Double {
        switch index {
        case 0: dot1Opacity
        case 1: dot2Opacity
        default: dot3Opacity
        }
    }
}

nonisolated enum LyricsInterludeTimeline {
    static let baseDotOpacity: Double = 0.30
    static let increasedContrastBaseDotOpacity: Double = 0.45
    static let litDotOpacity: Double = 1.0
    static let maxEntranceDuration: TimeInterval = 1.20
    static let entranceDurationFraction: Double = 0.22
    static let maxAnticipationDuration: TimeInterval = 0.55
    static let maxShrinkDuration: TimeInterval = 0.45
    static let exitDurationFraction: Double = 0.28
    static let exitLeadClearance: TimeInterval = 0.04
    static let breathingPeriod: TimeInterval = 4.50
    static let breathingAmplitude: Double = 0.09
    static let anticipationPeakScale: Double = 1.25

    static func dotDiameter(forFontSize fontSize: CGFloat) -> CGFloat {
        max(9, fontSize * (12.5 / 34.0))
    }

    static func dotSpacing(forFontSize fontSize: CGFloat) -> CGFloat {
        max(6, fontSize * (8.0 / 34.0))
    }

    static func evaluate(
        at time: TimeInterval,
        interval: LyricsInterludeInterval,
        reducesMotion: Bool = false,
        increasedContrast: Bool = false
    ) -> LyricsInterludeFrame {
        let baseOpacity = increasedContrast ? increasedContrastBaseDotOpacity : baseDotOpacity
        let total = interval.duration
        guard total > 0.01 else {
            return LyricsInterludeFrame(
                scale: 1,
                groupOpacity: 1,
                dot1Opacity: baseOpacity,
                dot2Opacity: baseOpacity,
                dot3Opacity: baseOpacity
            )
        }

        let clearance = min(exitLeadClearance, total * 0.05)
        let effectiveDuration = max(0.01, total - clearance)
        let elapsed = time - interval.start

        if elapsed <= 0 {
            return LyricsInterludeFrame(
                scale: reducesMotion ? 1 : 0,
                groupOpacity: 0,
                dot1Opacity: baseOpacity,
                dot2Opacity: baseOpacity,
                dot3Opacity: baseOpacity
            )
        }

        if elapsed >= effectiveDuration {
            return LyricsInterludeFrame(
                scale: reducesMotion ? 1 : 0,
                groupOpacity: 0,
                dot1Opacity: litDotOpacity,
                dot2Opacity: litDotOpacity,
                dot3Opacity: litDotOpacity
            )
        }

        let entranceDuration = min(maxEntranceDuration, effectiveDuration * entranceDurationFraction)
        let maxExitDuration = maxAnticipationDuration + maxShrinkDuration
        let exitBudget = min(maxExitDuration, effectiveDuration * exitDurationFraction)
        let shrinkDuration = exitBudget * (maxShrinkDuration / maxExitDuration)
        let anticipationDuration = exitBudget - shrinkDuration
        let exitStart = max(entranceDuration, effectiveDuration - exitBudget)
        let shrinkStart = effectiveDuration - shrinkDuration

        let progressSpan = max(exitStart - entranceDuration, 0.001)
        let progress = clamp01((elapsed - entranceDuration) / progressSpan)
        let dot1 = baseOpacity + (litDotOpacity - baseOpacity) * clamp01(progress * 3.0)
        let dot2 = baseOpacity + (litDotOpacity - baseOpacity) * clamp01(progress * 3.0 - 1.0)
        let dot3 = baseOpacity + (litDotOpacity - baseOpacity) * clamp01(progress * 3.0 - 2.0)

        let entranceFraction = entranceDuration > 0 ? clamp01(elapsed / entranceDuration) : 1
        let entranceOpacity = smoothstep(entranceFraction)

        if reducesMotion {
            let groupOpacity: Double
            if elapsed < entranceDuration {
                groupOpacity = entranceOpacity
            } else if elapsed >= shrinkStart {
                let p = shrinkDuration > 0 ? clamp01((elapsed - shrinkStart) / shrinkDuration) : 1
                groupOpacity = 1.0 - smoothstep(p)
            } else {
                groupOpacity = 1.0
            }
            return LyricsInterludeFrame(
                scale: 1.0,
                groupOpacity: groupOpacity,
                dot1Opacity: dot1,
                dot2Opacity: dot2,
                dot3Opacity: dot3
            )
        }

        let scale: Double
        let groupOpacity: Double

        if elapsed < exitStart {
            let entranceScale = elapsed < entranceDuration
                ? 1.0 - pow(1.0 - entranceFraction, 3.0)
                : 1.0
            scale = entranceScale * breathingScale(at: elapsed)
            groupOpacity = elapsed < entranceDuration ? entranceOpacity : 1.0
        } else if elapsed < shrinkStart {
            let q = anticipationDuration > 0 ? clamp01((elapsed - exitStart) / anticipationDuration) : 1
            let startScale = breathingScale(at: exitStart)
            let startTangent = breathingVelocity(at: exitStart) * anticipationDuration
            scale = hermite(q, p0: startScale, m0: startTangent, p1: anticipationPeakScale, m1: 0)
            groupOpacity = 1.0
        } else {
            let p = shrinkDuration > 0 ? clamp01((elapsed - shrinkStart) / shrinkDuration) : 1
            scale = anticipationPeakScale * (1.0 - p * p)
            let fadeP = clamp01((p - 0.25) / 0.75)
            groupOpacity = 1.0 - smoothstep(fadeP)
        }

        return LyricsInterludeFrame(
            scale: max(0, scale),
            groupOpacity: clamp01(groupOpacity),
            dot1Opacity: dot1,
            dot2Opacity: dot2,
            dot3Opacity: dot3
        )
    }

    static func breathingScale(at elapsed: TimeInterval) -> Double {
        1.0 + breathingAmplitude * sin(2.0 * .pi * elapsed / breathingPeriod)
    }

    private static func breathingVelocity(at elapsed: TimeInterval) -> Double {
        breathingAmplitude * (2.0 * .pi / breathingPeriod)
            * cos(2.0 * .pi * elapsed / breathingPeriod)
    }

    private static func clamp01(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private static func smoothstep(_ x: Double) -> Double {
        let t = clamp01(x)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func hermite(_ t: Double, p0: Double, m0: Double, p1: Double, m1: Double) -> Double {
        let t2 = t * t
        let t3 = t2 * t
        let h00 = 2 * t3 - 3 * t2 + 1
        let h10 = t3 - 2 * t2 + t
        let h01 = -2 * t3 + 3 * t2
        let h11 = t3 - t2
        return h00 * p0 + h10 * m0 + h01 * p1 + h11 * m1
    }
}

struct TimedLineExitTransition: Equatable {
    let startedAt: TimeInterval
    let duration: TimeInterval
    let fromTime: TimeInterval
    let toTime: TimeInterval

    func progress(at uptime: TimeInterval) -> Double {
        guard duration > 0 else { return 1 }
        return TimedLyricsRenderer.smoothstep((uptime - startedAt) / duration)
    }

    func sweepTime(at uptime: TimeInterval) -> TimeInterval {
        let p = progress(at: uptime)
        return fromTime + (toTime - fromTime) * p
    }
}

@Observable final class LyricsRowAppearance {
    @ObservationIgnored private(set) var rawFocused = false
    @ObservationIgnored private(set) var rawDistanceBlurRadius: Double = 0
    @ObservationIgnored private(set) var rawBrowsing = false
    @ObservationIgnored private(set) var rawReducesMotion = false
    @ObservationIgnored private(set) var rawIncreasedContrast = false
    @ObservationIgnored private(set) var rawShowsTranslation = false
    @ObservationIgnored private(set) var rawIsFadingOutTranslation = false
    @ObservationIgnored private(set) var rawTranslationOpacityMultiplier: Double = 1
    @ObservationIgnored private(set) var rawIsPageActive = true
    @ObservationIgnored private(set) var rawTimelineAnchor: PlayerTimelineAnchor = .zero
    @ObservationIgnored private(set) var rawInterludeInterval: LyricsInterludeInterval?

    var focused = false {
        didSet {
            rawFocused = focused
            notifyLayerStructureIfNeeded()
        }
    }
    var exitTransition: TimedLineExitTransition?
    var distanceBlurRadius: Double = 0 {
        didSet {
            rawDistanceBlurRadius = distanceBlurRadius
            notifyLayerStructureIfNeeded()
        }
    }
    var browsing = false {
        didSet {
            rawBrowsing = browsing
            notifyLayerStructureIfNeeded()
        }
    }
    var reducesMotion = false {
        didSet {
            rawReducesMotion = reducesMotion
            notifyLayerStructureIfNeeded()
        }
    }
    var increasedContrast = false {
        didSet {
            rawIncreasedContrast = increasedContrast
            notifyLayerStructureIfNeeded()
        }
    }
    @ObservationIgnored private(set) var rawReadingProgress: CGFloat = 0
    var readingsVisuallyHidden = true
    var readingProgress: CGFloat = 0 {
        didSet {
            rawReadingProgress = readingProgress
            let hidden = ReadingRows.opacity(at: readingProgress) == 0
            if readingsVisuallyHidden != hidden {
                readingsVisuallyHidden = hidden
            }
        }
    }
    @ObservationIgnored private(set) var rawReadingOffset: CGFloat = 0
    var readingOffset: CGFloat = 0 { didSet { rawReadingOffset = readingOffset } }
    var readings: [LyricPronunciation] = []
    @ObservationIgnored private(set) var rawShowsReadings = false
    var showsReadings = false { didSet { rawShowsReadings = showsReadings } }
    var showsTranslation = false {
        didSet {
            rawShowsTranslation = showsTranslation
            notifyLayerStructureIfNeeded()
        }
    }
    var isFadingOutTranslation = false {
        didSet {
            rawIsFadingOutTranslation = isFadingOutTranslation
            notifyLayerStructureIfNeeded()
        }
    }
    var translationOpacityMultiplier: Double = 1 { didSet { rawTranslationOpacityMultiplier = translationOpacityMultiplier } }
    var isPageActive = true { didSet { rawIsPageActive = isPageActive } }
    var timelineAnchor: PlayerTimelineAnchor = .zero { didSet { rawTimelineAnchor = timelineAnchor } }
    var interludeInterval: LyricsInterludeInterval? { didSet { rawInterludeInterval = interludeInterval } }
    @ObservationIgnored var animated = false
    @ObservationIgnored var progressInteraction: NowPlayingProgressInteraction?
    @ObservationIgnored var onTap: (() -> Void)?
    @ObservationIgnored var onPressStateChange: ((Bool) -> Void)?
    @ObservationIgnored var onLayerStructureChange: (() -> Void)?

    @ObservationIgnored private var lastLayerStructureSignature = LayerStructureSignature()

    private struct LayerStructureSignature: Equatable {
        var hasBlur = false
        var showsTranslation = false
        var isFadingOutTranslation = false
    }

    func handlePressStateChange(_ isPressed: Bool) {
        onPressStateChange?(isPressed)
        onLayerStructureChange?()
    }

    private func notifyLayerStructureIfNeeded() {
        let effectiveBlur = (!rawFocused && !rawBrowsing && !rawReducesMotion && !rawIncreasedContrast && rawInterludeInterval == nil)
            ? rawDistanceBlurRadius : 0
        let next = LayerStructureSignature(
            hasBlur: effectiveBlur > 0.001,
            showsTranslation: rawShowsTranslation,
            isFadingOutTranslation: rawIsFadingOutTranslation
        )
        guard next != lastLayerStructureSignature else { return }
        lastLayerStructureSignature = next
        onLayerStructureChange?()
    }
}

private struct LyricsInterludeDots: View {
    let appearance: LyricsRowAppearance
    let foreground: Color
    let fontSize: CGFloat

    var body: some View {
        let dotSize = LyricsInterludeTimeline.dotDiameter(forFontSize: fontSize)
        let dotSpacing = LyricsInterludeTimeline.dotSpacing(forFontSize: fontSize)
        let rowHeight = LyricsFontMetrics.boldLineHeight(size: max(fontSize, 1))
        let interaction = appearance.progressInteraction
        let scrubbingTime = interaction?.scrubbingProgress
        let anchor = appearance.timelineAnchor
        let awaitingCommit = interaction?.isAwaitingCommittedSeek(live: anchor.elapsed()) == true
        let animatesLive = appearance.focused
            && appearance.isPageActive
            && appearance.interludeInterval != nil
            && anchor.rate > 0
            && scrubbingTime == nil
            && !awaitingCommit

        Group {
            if let interval = appearance.interludeInterval, appearance.focused {
                if animatesLive {
                    let updateInterval: TimeInterval = appearance.reducesMotion ? 0.25 : 1.0 / 30.0
                    TimelineView(.animation(minimumInterval: updateInterval)) { _ in
                        let headstart = AppleMusicLyricsMotionProfile.iOS26_6.animationHeadstart
                        let frame = LyricsInterludeTimeline.evaluate(
                            at: anchor.elapsed() + headstart,
                            interval: interval,
                            reducesMotion: appearance.reducesMotion,
                            increasedContrast: appearance.increasedContrast
                        )
                        dotsRow(frame: frame, dotSize: dotSize, dotSpacing: dotSpacing)
                            .animation(appearance.reducesMotion ? .linear(duration: updateInterval) : nil, value: frame)
                    }
                } else {
                    let staticTime: TimeInterval = if let scrubbingTime {
                        scrubbingTime
                    } else if awaitingCommit, let interaction {
                        interaction.displayProgress(live: anchor.elapsed())
                    } else {
                        anchor.elapsed()
                    }
                    let frame = LyricsInterludeTimeline.evaluate(
                        at: staticTime,
                        interval: interval,
                        reducesMotion: appearance.reducesMotion,
                        increasedContrast: appearance.increasedContrast
                    )
                    dotsRow(frame: frame, dotSize: dotSize, dotSpacing: dotSpacing)
                }
            } else {
                Color.clear
                    .frame(width: 3 * dotSize + 2 * dotSpacing, height: dotSize)
            }
        }
        .frame(height: rowHeight, alignment: .center)
        .accessibilityLabel(playerText("间奏"))
    }

    private func dotsRow(frame: LyricsInterludeFrame, dotSize: CGFloat, dotSpacing: CGFloat) -> some View {
        HStack(spacing: dotSpacing) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(foreground.opacity(frame.dotOpacity(at: index) * frame.groupOpacity))
                    .frame(width: dotSize, height: dotSize)
            }
        }
        .scaleEffect(frame.scale, anchor: .center)
    }
}

@MainActor @Observable
private final class TimedTokenSlot {
    var renderer: TimedLyricsRenderer
    @ObservationIgnored var syncedKey: TimedTokenClock.SyncKey?

    init(_ renderer: TimedLyricsRenderer, syncedKey: TimedTokenClock.SyncKey?) {
        self.renderer = renderer
        self.syncedKey = syncedKey
    }
}

private struct TimedTokenView: View {
    let text: Text
    let words: [PlayerLyricWord]
    let fontSize: CGFloat
    let isReading: Bool
    let slot: TimedTokenSlot
    let expectedKey: TimedTokenClock.SyncKey
    let resolveCurrent: () -> TimedLyricsRenderer

    var body: some View {
        let tracked = slot.renderer
        let matchesSlot = slot.syncedKey == expectedKey
            && tracked.words == words
            && tracked.fontSize == fontSize
            && tracked.allowsEmphasis == !isReading
        let active = matchesSlot ? tracked : resolveCurrent()
        text.textRenderer(active)
    }
}

@MainActor
private final class TimedTokenClock {
    struct SyncKey: Equatable {
        let lineID: Int
        let lineText: String
        let focused: Bool
        let isPageActive: Bool
        let anchor: PlayerTimelineAnchor
        let scrubbingProgress: TimeInterval?
        let committedSeekProgress: TimeInterval?
        let exitTransition: TimedLineExitTransition?
        let inactiveOpacity: Double
        let reducesMotion: Bool
        let increasedContrast: Bool
        let fontSize: CGFloat
        let readingsHidden: Bool
        let tokenCount: Int
    }

    private struct Target {
        let words: [PlayerLyricWord]
        let fontSize: CGFloat
        let isReading: Bool
    }

    @MainActor
    private final class DisplayLinkProxy: NSObject {
        weak var owner: TimedTokenClock?

        @objc func step() {
            owner?.tick()
        }
    }

    private static let autoPauseTail: TimeInterval = 1.35

    private var slots: [TimedTokenSlot] = []
    private var targets: [Target] = []
    private var lineMaxEnd: TimeInterval?
    private var config: SyncKey?
    private weak var interaction: NowPlayingProgressInteraction?
    nonisolated(unsafe) private var displayLink: CADisplayLink?

    deinit {
        displayLink?.invalidate()
    }

    func prepare(tokens: [LyricPronunciation], config: SyncKey, interaction: NowPlayingProgressInteraction?) {
        self.config = config
        self.interaction = interaction
        let readingSize = config.fontSize * 0.62
        let requiredCount = tokens.count * 2
        var maxEnd: TimeInterval?
        targets.removeAll(keepingCapacity: true)
        if targets.capacity < requiredCount {
            targets.reserveCapacity(requiredCount)
        }
        for token in tokens {
            for word in token.words {
                maxEnd = max(maxEnd ?? word.end, word.end)
            }
            for word in token.readingWords {
                maxEnd = max(maxEnd ?? word.end, word.end)
            }
            targets.append(Target(words: token.words, fontSize: config.fontSize, isReading: false))
            targets.append(Target(words: token.readingWords, fontSize: readingSize, isReading: true))
        }
        lineMaxEnd = maxEnd

        if slots.count < requiredCount {
            slots.reserveCapacity(requiredCount)
            let frame = currentFrame(for: config, interaction: interaction)
            for index in slots.count..<requiredCount {
                let target = targets[index]
                slots.append(TimedTokenSlot(
                    Self.buildRenderer(
                        words: target.words,
                        fontSize: target.fontSize,
                        isReading: target.isReading,
                        config: config,
                        frame: frame
                    ),
                    syncedKey: config
                ))
            }
        }
    }

    func slot(
        at index: Int,
        makeInitial: () -> TimedLyricsRenderer,
        syncedKey: SyncKey
    ) -> TimedTokenSlot {
        guard index >= 0 else {
            return TimedTokenSlot(makeInitial(), syncedKey: syncedKey)
        }
        if index >= slots.count {
            slots.reserveCapacity(index + 1)
            while slots.count < index {
                let placeholder = TimedLyricsRenderer(
                    words: [],
                    time: 0,
                    fontSize: syncedKey.fontSize,
                    reducesMotion: syncedKey.reducesMotion,
                    increasedContrast: syncedKey.increasedContrast
                )
                slots.append(TimedTokenSlot(placeholder, syncedKey: nil))
            }
            slots.append(TimedTokenSlot(makeInitial(), syncedKey: syncedKey))
        }
        return slots[index]
    }

    func makeRenderer(
        words: [PlayerLyricWord],
        fontSize: CGFloat,
        isReading: Bool,
        config: SyncKey
    ) -> TimedLyricsRenderer {
        let frame = currentFrame(for: config, interaction: interaction)
        return Self.buildRenderer(
            words: words,
            fontSize: fontSize,
            isReading: isReading,
            config: config,
            frame: frame
        )
    }

    private func hasSettledPastLineEnd(
        frame: (time: TimeInterval, exitProgress: Double, isExiting: Bool),
        config: SyncKey
    ) -> Bool {
        guard !frame.isExiting, let lineMaxEnd else { return false }
        guard interaction?.isAwaitingCommittedSeek(live: config.anchor.elapsed()) != true else { return false }
        return frame.time > lineMaxEnd + Self.autoPauseTail
    }

    func setRunning(_ running: Bool) {
        if running {
            if let config {
                let frame = currentFrame(for: config, interaction: interaction)
                if hasSettledPastLineEnd(frame: frame, config: config) {
                    stop()
                    return
                }
            }
            guard displayLink == nil else { return }
            let proxy = DisplayLinkProxy()
            proxy.owner = self
            let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.step))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            stop()
        }
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    func syncNow() {
        tick(forceHiddenSync: true)
    }

    func tick(forceHiddenSync: Bool = false) {
        guard let config else { return }
        let frame = currentFrame(for: config, interaction: interaction)
        let activeCount = min(targets.count, slots.count)
        for index in 0..<activeCount {
            let target = targets[index]
            slots[index].syncedKey = config
            if target.isReading && (target.words.isEmpty || (!forceHiddenSync && config.readingsHidden)) {
                continue
            }
            let next = Self.buildRenderer(
                words: target.words,
                fontSize: target.fontSize,
                isReading: target.isReading,
                config: config,
                frame: frame
            )
            if slots[index].renderer != next {
                slots[index].renderer = next
            }
        }
        if hasSettledPastLineEnd(frame: frame, config: config) {
            stop()
        }
    }

    private func currentFrame(
        for config: SyncKey,
        interaction: NowPlayingProgressInteraction?
    ) -> (time: TimeInterval, exitProgress: Double, isExiting: Bool) {
        if let activeExit = config.focused ? nil : config.exitTransition {
            let uptime = ProcessInfo.processInfo.systemUptime
            return (activeExit.sweepTime(at: uptime), activeExit.progress(at: uptime), true)
        }
        let live = config.anchor.elapsed()
        let currentTime = interaction?.displayProgress(live: live) ?? live
        return (currentTime, 0, false)
    }

    private static func buildRenderer(
        words: [PlayerLyricWord],
        fontSize: CGFloat,
        isReading: Bool,
        config: SyncKey,
        frame: (time: TimeInterval, exitProgress: Double, isExiting: Bool)
    ) -> TimedLyricsRenderer {
        TimedLyricsRenderer(
            words: words,
            time: frame.time,
            fontSize: fontSize,
            reducesMotion: config.reducesMotion,
            increasedContrast: config.increasedContrast,
            inactiveOpacity: (frame.isExiting || !config.focused) ? config.inactiveOpacity : nil,
            exitProgress: frame.exitProgress,
            isExiting: frame.isExiting,
            allowsEmphasis: !isReading
        ).forToken(hidden: isReading && config.readingsHidden)
    }
}

private struct LiveTimedPronouncedLyricsText: View {
    let readings: [LyricPronunciation]
    let fontSize: CGFloat
    let showsReadings: Bool
    let appearance: LyricsRowAppearance
    let syncKey: TimedTokenClock.SyncKey
    let tokenClock: TimedTokenClock

    var body: some View {
        PronouncedLyricsText(
            tokens: readings,
            fontSize: fontSize,
            expanded: showsReadings,
            progress: appearance.readingProgress
        ) { slotIndex, text, words, tokenFontSize, _ in
            let isReading = !slotIndex.isMultiple(of: 2)
            let resolveCurrent = {
                tokenClock.makeRenderer(
                    words: words,
                    fontSize: tokenFontSize,
                    isReading: isReading,
                    config: syncKey
                )
            }
            return TimedTokenView(
                text: text,
                words: words,
                fontSize: tokenFontSize,
                isReading: isReading,
                slot: tokenClock.slot(
                    at: slotIndex,
                    makeInitial: resolveCurrent,
                    syncedKey: syncKey
                ),
                expectedKey: syncKey,
                resolveCurrent: resolveCurrent
            )
        }
    }
}

private struct UntimedPronouncedLyricsText: View {
    let readings: [LyricPronunciation]
    let fontSize: CGFloat
    let showsReadings: Bool
    let appearance: LyricsRowAppearance

    var body: some View {
        PronouncedLyricsText(
            tokens: readings,
            fontSize: fontSize,
            expanded: showsReadings,
            progress: appearance.readingProgress
        ) { _, text, _, _, _ in
            text
        }
    }
}

private struct LyricsTranslationText: View {
    let text: String
    let fontSize: CGFloat
    let baseOpacity: Double
    let topPadding: CGFloat
    let appearance: LyricsRowAppearance

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .medium))
            .opacity(baseOpacity * appearance.translationOpacityMultiplier)
            .padding(.top, topPadding)
            .offset(y: appearance.readingOffset)
            .accessibilityIdentifier("lyric.translation")
    }
}

private struct LyricsFadingTranslationOverlay: View {
    let text: String
    let fontSize: CGFloat
    let baseOpacity: Double
    let topPadding: CGFloat
    let appearance: LyricsRowAppearance

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: 0)
            .overlay(alignment: .topLeading) {
                Text(text)
                    .font(.system(size: fontSize, weight: .medium))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(baseOpacity * appearance.translationOpacityMultiplier)
                    .padding(.top, topPadding)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct StationaryTimedOpacityModifier: ViewModifier {
    let isStationaryUnfocused: Bool
    let stationaryOpacity: Double
    let animation: Animation?

    func body(content: Content) -> some View {
        content
            .opacity(isStationaryUnfocused ? stationaryOpacity : 1)
            .animation(isStationaryUnfocused ? animation : nil, value: stationaryOpacity)
            .transaction(value: isStationaryUnfocused) { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
    }
}

private struct TimedLyricsLineText: View {
    let line: PlayerLyricLine
    let fontSize: CGFloat
    let foreground: Color
    let inactiveOpacity: Double
    let appearance: LyricsRowAppearance
    @State private var tokenClock = TimedTokenClock()

    var body: some View {
        let original = Text(verbatim: line.text).font(.system(size: fontSize, weight: .bold))
        let focused = appearance.focused
        let activeExit = focused ? nil : appearance.exitTransition
        let anchor = (focused || activeExit != nil) ? appearance.timelineAnchor : .zero
        let interaction = appearance.progressInteraction
        let scrubbingProgress = (focused || activeExit != nil) ? interaction?.scrubbingProgress : nil
        let committedSeekProgress = (focused || activeExit != nil) ? interaction?.committedSeekProgress : nil
        let paused = !appearance.isPageActive
            || (activeExit == nil && (!focused || anchor.rate <= 0 || scrubbingProgress != nil))
        let readings = appearance.readings

        Group {
            if readings.isEmpty {
                let _ = tokenClock.stop()
                TimelineView(.animation(paused: paused)) { _ in
                    let live = anchor.elapsed()
                    let currentTime = interaction?.displayProgress(live: live) ?? live
                    let uptime = activeExit != nil ? ProcessInfo.processInfo.systemUptime : 0
                    let renderTime = activeExit?.sweepTime(at: uptime) ?? currentTime
                    let exitProgress = activeExit?.progress(at: uptime) ?? 0
                    original.textRenderer(TimedLyricsRenderer(
                        words: line.words, time: renderTime, fontSize: fontSize,
                        reducesMotion: appearance.reducesMotion,
                        increasedContrast: appearance.increasedContrast,
                        inactiveOpacity: (activeExit != nil || !focused) ? inactiveOpacity : nil,
                        exitProgress: exitProgress, isExiting: activeExit != nil
                    ))
                }
            } else {
                let readingsHidden = appearance.readingsVisuallyHidden
                let syncKey = TimedTokenClock.SyncKey(
                    lineID: line.id,
                    lineText: line.text,
                    focused: focused,
                    isPageActive: appearance.isPageActive,
                    anchor: anchor,
                    scrubbingProgress: scrubbingProgress,
                    committedSeekProgress: committedSeekProgress,
                    exitTransition: activeExit,
                    inactiveOpacity: inactiveOpacity,
                    reducesMotion: appearance.reducesMotion,
                    increasedContrast: appearance.increasedContrast,
                    fontSize: fontSize,
                    readingsHidden: readingsHidden,
                    tokenCount: readings.count
                )
                let _ = tokenClock.prepare(tokens: readings, config: syncKey, interaction: interaction)
                LiveTimedPronouncedLyricsText(
                    readings: readings,
                    fontSize: fontSize,
                    showsReadings: appearance.showsReadings,
                    appearance: appearance,
                    syncKey: syncKey,
                    tokenClock: tokenClock
                )
                .onAppear {
                    tokenClock.syncNow()
                    tokenClock.setRunning(!paused)
                }
                .onChange(of: syncKey) { _, _ in
                    tokenClock.syncNow()
                    tokenClock.setRunning(!paused)
                }
                .onDisappear {
                    tokenClock.stop()
                }
            }
        }
        .foregroundStyle(foreground)
        .transaction { $0.animation = nil }
        .task(id: activeExit?.startedAt) {
            guard let transition = activeExit else { return }
            let delay = max(0, transition.duration + 0.02)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, appearance.exitTransition?.startedAt == transition.startedAt else { return }
            appearance.exitTransition = nil
        }
    }
}

struct LocalLyricsRow: View {
    let line: PlayerLyricLine
    let fontSize: CGFloat
    let translationFontSize: CGFloat
    let foreground: Color
    let appearance: LyricsRowAppearance
    let onTap: () -> Void
    private let motion = AppleMusicLyricsMotionProfile.iOS26_6
    private let typography = AppleMusicLyricsTypographyProfile.iOS26_6

    var body: some View {
        let isInterlude = !line.hasText
        let radius = isInterlude || appearance.browsing || appearance.reducesMotion || appearance.increasedContrast
            ? 0 : appearance.distanceBlurRadius
        let nonFocusedOpacity = appearance.browsing
            ? NowPlayingVisualHierarchy.lyricBrowsingOpacity
            : (appearance.increasedContrast
                ? motion.increasedContrastDeselectedTextOpacity
                : NowPlayingVisualHierarchy.lyricInactiveBlurredOpacity)
        let opacity = isInterlude ? 1 : (appearance.focused ? 1 : nonFocusedOpacity)
        let animation: Animation? = appearance.animated && !appearance.reducesMotion ? .timingCurve(
            motion.focusBlurTransitionControlPoint1X, motion.focusBlurTransitionControlPoint1Y,
            motion.focusBlurTransitionControlPoint2X, motion.focusBlurTransitionControlPoint2Y,
            duration: motion.focusBlurTransitionDuration) : nil
        let backgroundHorizontalOutset = min(14, fontSize * 0.42)
        let backgroundVerticalOutset = min(14, fontSize * 0.42)
        let backgroundCornerRadius = min(16, fontSize * 0.47)
        let trimmedTranslation = line.translation.trimmingCharacters(in: .whitespacesAndNewlines)
        let showsTranslationInLayout = appearance.showsTranslation && !trimmedTranslation.isEmpty
        let showsFadingTranslationOverlay = !appearance.showsTranslation
            && appearance.isFadingOutTranslation
            && !trimmedTranslation.isEmpty
        let translationOpacity = appearance.focused
            ? typography.translationOpacity
            : min(0.85, typography.translationOpacity * 1.45)
        let translationTopSpacing = (typography.translationTopSpacing * max(1, fontSize / typography.primaryFontSize)).rounded()

        if isInterlude {
            LyricsInterludeDots(
                appearance: appearance,
                foreground: foreground,
                fontSize: fontSize
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .blendMode(foreground == .white ? .plusLighter : .normal)
            .accessibilityAddTraits(appearance.focused ? .isSelected : [])
        } else {
            LyricPressInteraction(
                isSelected: false,
                allowsLongPress: false,
                scaleAnchor: .center,
                onTap: onTap,
                onLongPress: {},
                onPressStateChange: { appearance.handlePressStateChange($0) }
            ) { progress in
                VStack(alignment: .leading, spacing: 0) {
                    if line.hasOriginalText {
                        if !line.words.isEmpty {
                            let isStationaryUnfocused = !appearance.focused && appearance.exitTransition == nil
                            // Keep the same text layer across focus changes. Cross-fading
                            // an unmasked Text would briefly light the unsung tail.
                            TimedLyricsLineText(
                                line: line,
                                fontSize: fontSize,
                                foreground: foreground,
                                inactiveOpacity: isStationaryUnfocused ? 1 : nonFocusedOpacity,
                                appearance: appearance
                            )
                            .modifier(StationaryTimedOpacityModifier(
                                isStationaryUnfocused: isStationaryUnfocused,
                                stationaryOpacity: nonFocusedOpacity,
                                animation: animation
                            ))
                        } else if !appearance.readings.isEmpty {
                            UntimedPronouncedLyricsText(
                                readings: appearance.readings,
                                fontSize: fontSize,
                                showsReadings: appearance.showsReadings,
                                appearance: appearance
                            )
                        } else {
                            Text(verbatim: line.text).font(.system(size: fontSize, weight: .bold))
                        }
                    }
                    if showsTranslationInLayout {
                        LyricsTranslationText(
                            text: trimmedTranslation,
                            fontSize: translationFontSize,
                            baseOpacity: translationOpacity,
                            topPadding: line.hasOriginalText ? translationTopSpacing : 0,
                            appearance: appearance
                        )
                    } else if showsFadingTranslationOverlay {
                        LyricsFadingTranslationOverlay(
                            text: trimmedTranslation,
                            fontSize: translationFontSize,
                            baseOpacity: translationOpacity,
                            topPadding: line.hasOriginalText ? translationTopSpacing : 0,
                            appearance: appearance
                        )
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(foreground.opacity(opacity))
                .compositingGroup()
                .modifier(LyricsFocusBlur(radius: radius, amount: appearance.focused ? 0 : 1))
                .blendMode(foreground == .white ? .plusLighter : .normal)
                .background {
                    RoundedRectangle(cornerRadius: backgroundCornerRadius, style: .continuous)
                        .fill(foreground.opacity(progress * 0.12))
                        .blendMode(foreground == .white ? .plusLighter : .normal)
                        .padding(.horizontal, -backgroundHorizontalOutset)
                        .padding(.vertical, -backgroundVerticalOutset)
                }
                .onChange(of: progress > 0.001) { _, _ in
                    appearance.onLayerStructureChange?()
                }
            }
            .scaleEffect(appearance.focused ? 1 : motion.deselectedScale, anchor: .topLeading)
            .animation(
                appearance.animated && !appearance.reducesMotion
                    ? .timingCurve(0.22, 1, 0.36, 1, duration: 0.25) : nil,
                value: appearance.focused
            )
            .animation(animation, value: opacity)
            .animation(animation, value: radius)
            .accessibilityAddTraits(appearance.focused ? .isSelected : [])
        }
    }
}

nonisolated private struct LyricsFocusBlur: ViewModifier, Animatable {
    var radius: Double
    var amount: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(radius, amount) }
        set {
            radius = newValue.first
            amount = newValue.second
        }
    }

    func body(content: Content) -> some View {
        content.blur(radius: radius * amount)
    }
}

private final class UnclippedLyricCellLayer: CALayer {
    override var masksToBounds: Bool {
        get { super.masksToBounds }
        set { super.masksToBounds = false }
    }
}

final class NativeLyricCell: UITableViewCell {
    override class var layerClass: AnyClass { UnclippedLyricCellLayer.self }
    static let reuseIdentifier = "NativeLyricCell"
    static let horizontalBleed = NativeLyricsScrollView.horizontalBleed
    let appearance = LyricsRowAppearance()
    var onPrepareForReuse: (() -> Void)?
    var isMoving = false
    private let cachedFadeTargets = NSPointerArray.weakObjects()
    private var needsFadeTargetDiscovery = true
    private var hasActiveEdgeMask = false
    private var contentShouldBeHidden = false
    private var lastLayoutHeight: CGFloat = -1
    private struct HostedRowKey: Equatable {
        let line: PlayerLyricLine
        let fontSize: CGFloat
        let translationFontSize: CGFloat
        let spacing: CGFloat
        let hasInterlude: Bool
    }
    private var hostedRowKey: HostedRowKey?

    override var clipsToBounds: Bool {
        get { super.clipsToBounds }
        set { super.clipsToBounds = false }
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        super.clipsToBounds = false
        layer.masksToBounds = false
        contentView.clipsToBounds = false
        selectionStyle = .none
        isAccessibilityElement = false
        appearance.onLayerStructureChange = { [weak self] in
            self?.needsFadeTargetDiscovery = true
        }
    }
    required init?(coder: NSCoder) { nil }

    isolated deinit {}

    var contentHost: UIView? {
        subviews.first { $0 is any UIContentView }
            ?? subviews.first { $0 !== contentView }
            ?? contentView.subviews.first
    }

    func configure(line: PlayerLyricLine, fontSize: CGFloat, translationFontSize: CGFloat,
                   showsTranslation: Bool, foreground: Color, spacing: CGFloat,
                   focused: Bool, browsing: Bool, reducesMotion: Bool, increasedContrast: Bool,
                   isPageActive: Bool = true,
                   timelineAnchor: PlayerTimelineAnchor = .zero,
                   interludeInterval: LyricsInterludeInterval? = nil,
                   progressInteraction: NowPlayingProgressInteraction? = nil,
                   initialBlurRadius: Double = 0,
                   preservesMotion: Bool = false, tokens: [LyricPronunciation] = [],
                   showsReadings: Bool = false, initialReadingProgress: CGFloat? = nil) {
        let layoutToggled = appearance.rawShowsTranslation != showsTranslation
            || appearance.rawShowsReadings != showsReadings
        appearance.readings = tokens
        appearance.showsReadings = showsReadings
        appearance.readingProgress = initialReadingProgress ?? (showsReadings ? 1 : 0)
        appearance.readingOffset = 0
        if !preservesMotion {
            appearance.animated = false
            appearance.exitTransition = nil
            appearance.distanceBlurRadius = initialBlurRadius
        } else if focused || browsing || reducesMotion || !isPageActive {
            appearance.exitTransition = nil
        }
        appearance.focused = focused
        appearance.browsing = browsing
        appearance.reducesMotion = reducesMotion
        appearance.increasedContrast = increasedContrast
        appearance.showsTranslation = showsTranslation
        appearance.isFadingOutTranslation = false
        appearance.translationOpacityMultiplier = 1
        appearance.isPageActive = isPageActive
        appearance.timelineAnchor = timelineAnchor
        appearance.interludeInterval = interludeInterval
        appearance.progressInteraction = progressInteraction
        hasFadingOutTranslationOverflow = false
        isHidden = false
        isUserInteractionEnabled = interludeInterval == nil
        accessibilityElementsHidden = false
        needsFadeTargetDiscovery = true
        lastLayoutHeight = -1
        let nextKey = HostedRowKey(
            line: line,
            fontSize: fontSize,
            translationFontSize: translationFontSize,
            spacing: spacing,
            hasInterlude: interludeInterval != nil
        )
        if preservesMotion, hostedRowKey == nextKey, contentConfiguration != nil {
            contentHost?.invalidateIntrinsicContentSize()
            contentHost?.setNeedsLayout()
            if layoutToggled {
                contentHost?.layoutIfNeeded()
            }
            setNeedsLayout()
            return
        }
        hostedRowKey = nextKey
        let appearance = self.appearance
        contentConfiguration = UIHostingConfiguration {
            LocalLyricsRow(
                line: line, fontSize: fontSize, translationFontSize: translationFontSize,
                foreground: foreground,
                appearance: appearance
            ) {
                appearance.onTap?()
            }
            .padding(.horizontal, Self.horizontalBleed)
            .padding(.bottom, spacing)
        }
        .margins(.all, 0)
        .minSize(width: 0, height: 0)
    }

    func configureCollapsed() {
        appearance.animated = false
        appearance.focused = false
        appearance.isPageActive = false
        appearance.exitTransition = nil
        appearance.interludeInterval = nil
        appearance.progressInteraction = nil
        appearance.onTap = nil
        appearance.onPressStateChange = nil
        hostedRowKey = nil
        contentConfiguration = nil
        clearAllEdgeMasks()
        hasActiveEdgeMask = false
        cachedFadeTargets.count = 0
        needsFadeTargetDiscovery = true
        lastLayoutHeight = 0
        hasFadingOutTranslationOverflow = false
        isHidden = true
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        setContentHidden(true)
    }

    func beginTranslationFadeIn(initialOpacity: Double) {
        guard appearance.rawShowsTranslation else { return }
        hasFadingOutTranslationOverflow = false
        appearance.isFadingOutTranslation = false
        appearance.translationOpacityMultiplier = initialOpacity
        needsFadeTargetDiscovery = true
    }

    func beginTranslationFadeOut(initialOpacity: Double) {
        guard !appearance.rawShowsTranslation else { return }
        hasFadingOutTranslationOverflow = true
        appearance.isFadingOutTranslation = true
        appearance.translationOpacityMultiplier = initialOpacity
        needsFadeTargetDiscovery = true
    }

    func setTranslationFadeProgress(_ opacity: Double) {
        if abs(appearance.rawTranslationOpacityMultiplier - opacity) > 0.002 {
            appearance.translationOpacityMultiplier = opacity
        }
    }

    @ObservationIgnored var hasFadingOutTranslationOverflow = false

    var fadingTranslationOverflowHeight: CGFloat {
        hasFadingOutTranslationOverflow ? max(96, appearance.rawReadingOffset) : 0
    }

    func beginReadingTransition(from progress: CGFloat, offset: CGFloat) {
        appearance.readingProgress = progress
        appearance.readingOffset = offset
        hasFadingOutTranslationOverflow = !appearance.rawShowsReadings
        needsFadeTargetDiscovery = true
    }

    func finishTranslationFade() {
        if appearance.rawReadingOffset != 0 { appearance.readingOffset = 0 }
        let target: CGFloat = appearance.rawShowsReadings ? 1 : 0
        if appearance.rawReadingProgress != target { appearance.readingProgress = target }
        hasFadingOutTranslationOverflow = false
        if appearance.rawIsFadingOutTranslation {
            appearance.isFadingOutTranslation = false
        }
        if appearance.rawTranslationOpacityMultiplier != 1 {
            appearance.translationOpacityMultiplier = 1
        }
        needsFadeTargetDiscovery = true
    }

    override func prepareForReuse() {
        onPrepareForReuse?()
        appearance.readings = []
        appearance.showsReadings = false
        appearance.readingProgress = 0
        appearance.readingOffset = 0
        isMoving = false
        hasFadingOutTranslationOverflow = false
        hostedRowKey = nil
        transform = .identity
        isHidden = false
        isUserInteractionEnabled = true
        accessibilityElementsHidden = false
        appearance.animated = false
        appearance.focused = false
        appearance.exitTransition = nil
        appearance.browsing = false
        appearance.reducesMotion = false
        appearance.increasedContrast = false
        appearance.showsTranslation = false
        appearance.isFadingOutTranslation = false
        appearance.translationOpacityMultiplier = 1
        appearance.isPageActive = false
        appearance.timelineAnchor = .zero
        appearance.interludeInterval = nil
        appearance.progressInteraction = nil
        appearance.distanceBlurRadius = 0
        appearance.onTap = nil
        appearance.onPressStateChange = nil
        clearAllEdgeMasks()
        hasActiveEdgeMask = false
        cachedFadeTargets.count = 0
        needsFadeTargetDiscovery = true
        setContentHidden(false)
        super.prepareForReuse()
    }

    func setContentHidden(_ hidden: Bool) {
        contentShouldBeHidden = hidden
        contentHost?.isHidden = hidden
    }

    var isContentHidden: Bool {
        contentShouldBeHidden
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if super.clipsToBounds { super.clipsToBounds = false }
        if layer.masksToBounds { layer.masksToBounds = false }
        if contentView.clipsToBounds { contentView.clipsToBounds = false }
        if contentHost?.clipsToBounds == true { contentHost?.clipsToBounds = false }
        contentHost?.isHidden = contentShouldBeHidden
        needsFadeTargetDiscovery = true
        if abs(bounds.height - lastLayoutHeight) > 0.5 {
            lastLayoutHeight = bounds.height
            (superview as? NativeLyricsScrollView)?.setNeedsLayout()
        }
    }

    func invalidateFadeTargets() {
        needsFadeTargetDiscovery = true
    }

    func applyEdgeFade(_ fade: LyricsViewportFade, viewportTop: CGFloat, in scroll: UIScrollView,
                       presentation: Bool, pendingOffsetY: CGFloat? = nil) {
        guard let host = contentHost else {
            if layer.mask is LyricsEdgeMaskLayer {
                clearAllEdgeMasks()
                hasActiveEdgeMask = false
            }
            return
        }
        let effectiveHeight = bounds.height + fadingTranslationOverflowHeight
        let topBleed: CGFloat = 16
        if !presentation, pendingOffsetY == nil,
           viewportTop - topBleed >= fade.topEnd, viewportTop + effectiveHeight <= fade.bottomStart {
            guard hasActiveEdgeMask || layer.mask is LyricsEdgeMaskLayer else { return }
            clearAllEdgeMasks()
            hasActiveEdgeMask = false
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if layer.mask is LyricsEdgeMaskLayer {
            layer.mask = nil
        }
        let rawTargets = cachedFadeTargets.allObjects.compactMap { $0 as? CALayer }
        let hasStaleTarget = rawTargets.count != cachedFadeTargets.count
            || rawTargets.contains { $0.superlayer == nil || !Self.isLayer($0, descendantOf: host.layer) }
        var targets = hasStaleTarget ? [] : rawTargets
        if needsFadeTargetDiscovery || targets.isEmpty {
            targets.removeAll(keepingCapacity: true)
            collectTargets(in: host.layer, targets: &targets)
            cachedFadeTargets.count = 0
            for target in targets {
                cachedFadeTargets.addPointer(Unmanaged.passUnretained(target).toOpaque())
            }
            needsFadeTargetDiscovery = false
        }
        hasActiveEdgeMask = !targets.isEmpty
        let usesLivePresentation = presentation && pendingOffsetY == nil
        let missingModelOffset = (pendingOffsetY ?? 0) - transform.ty
        let liveTy = usesLivePresentation
            ? ((layer.presentation()?.frame.minY ?? frame.minY) - frame.minY)
            : 0
        for target in targets {
            let mask = (target.mask as? LyricsEdgeMaskLayer) ?? LyricsEdgeMaskLayer()
            let destination = (usesLivePresentation ? target.presentation() : nil) ?? target
            let source = destination === target ? scroll.layer : (scroll.layer.presentation() ?? scroll.layer)
            var rect = CGRect(x: source.bounds.minX - 64, y: source.bounds.minY + fade.topStart,
                              width: scroll.bounds.width + 128, height: max(fade.bottomEnd - fade.topStart, 1))
            if pendingOffsetY != nil, destination === target, abs(missingModelOffset) > 0.25 {
                rect.origin.y -= missingModelOffset
            } else if usesLivePresentation, destination === target, abs(liveTy) > 0.25 {
                rect.origin.y -= liveTy
            }
            mask.frame = destination.convert(rect, from: source)
            let flipped = destination.convert(CGPoint(x: 0, y: rect.minY), from: source).y
                > destination.convert(CGPoint(x: 0, y: rect.maxY), from: source).y
            mask.startPoint = CGPoint(x: 0.5, y: flipped ? 1 : 0)
            mask.endPoint = CGPoint(x: 0.5, y: flipped ? 0 : 1)
            mask.setStops(fade)
            if target.mask !== mask { target.mask = mask }
        }
    }

    private static func isLayer(_ candidate: CALayer, descendantOf root: CALayer) -> Bool {
        var current: CALayer? = candidate
        while let node = current {
            if node === root { return true }
            current = node.superlayer
        }
        return false
    }

    private func clearAllEdgeMasks() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeEdgeMask(in: layer)
        CATransaction.commit()
    }

    private func removeEdgeMask(in layer: CALayer) {
        if layer.mask is LyricsEdgeMaskLayer { layer.mask = nil }
        for child in layer.sublayers ?? [] { removeEdgeMask(in: child) }
    }

    @discardableResult private func collectTargets(in layer: CALayer, targets: inout [CALayer]) -> Bool {
        let hasFilter = layer.compositingFilter != nil
        let customMask = layer.mask != nil && !(layer.mask is LyricsEdgeMaskLayer)
        if hasFilter && !customMask {
            if needsFadeTargetDiscovery {
                for child in layer.sublayers ?? [] { removeEdgeMask(in: child) }
            }
            targets.append(layer)
            return true
        }
        let start = targets.count
        var childHasFilter = false
        for child in layer.sublayers ?? [] {
            let filtered = collectTargets(in: child, targets: &targets)
            childHasFilter = childHasFilter || filtered
        }
        if !childHasFilter && !customMask {
            for child in targets[start...] where child.mask is LyricsEdgeMaskLayer { child.mask = nil }
            targets.removeSubrange(start...)
            targets.append(layer)
        } else if layer.mask is LyricsEdgeMaskLayer { layer.mask = nil }
        return childHasFilter
    }
}

final class LyricsEdgeMaskLayer: CAGradientLayer {
    override init() {
        super.init()
        colors = [UIColor.clear, .black.withAlphaComponent(0.35), .black.withAlphaComponent(0.8),
                  .black, .black, .black.withAlphaComponent(0.8), .black.withAlphaComponent(0.35), .clear].map(\.cgColor)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { super.init(coder: coder) }

    func setStops(_ fade: LyricsViewportFade) {
        let height = max(fade.bottomEnd - fade.topStart, 1)
        let top = min(max((fade.topEnd - fade.topStart) / height, 0), 1)
        let bottom = min(max((fade.bottomStart - fade.topStart) / height, top), 1)
        let stops: [NSNumber] = [0, NSNumber(value: Double(top * 0.3)), NSNumber(value: Double(top * 0.65)),
                     NSNumber(value: Double(top)), NSNumber(value: Double(bottom)),
                     NSNumber(value: Double(bottom + (1 - bottom) * 0.35)),
                     NSNumber(value: Double(bottom + (1 - bottom) * 0.7)), 1]
        if locations != stops { locations = stops }
    }
}

nonisolated struct LyricsViewportFade: Equatable, Sendable {
    static let topFadeHeight: CGFloat = 52
    static let shownBottomFadeHeight: CGFloat = 185
    static let hiddenBottomFadeHeight: CGFloat = 200
    static let plainTopFadeHeight: CGFloat = 18
    static let plainShownBottomFadeHeight: CGFloat = 128
    static let plainHiddenBottomFadeHeight: CGFloat = 143
    private static let minimumShownBottomFadeHeight: CGFloat = 56

    var topStart: CGFloat = 0
    var topEnd: CGFloat = 0
    var bottomStart: CGFloat = .greatestFiniteMagnitude
    var bottomEnd: CGFloat = .greatestFiniteMagnitude

    init(
        height: CGFloat,
        referenceHeight: CGFloat,
        shownReferenceHeight: CGFloat? = nil,
        topOverlayHeight: CGFloat,
        isInterfaceHidden: Bool,
        topFadeHeight: CGFloat = Self.topFadeHeight,
        shownBottomFadeHeight: CGFloat = Self.shownBottomFadeHeight,
        hiddenBottomFadeHeight: CGFloat = Self.hiddenBottomFadeHeight
    ) {
        bottomEnd = isInterfaceHidden ? height : referenceHeight
        topStart = min(topOverlayHeight, bottomEnd)
        topEnd = min(topStart + topFadeHeight, bottomEnd)
        let shownBottom = shownReferenceHeight ?? referenceHeight
        let overlayShownFade = min(
            shownBottomFadeHeight,
            max(Self.minimumShownBottomFadeHeight, max(shownBottom - topEnd, 0) * 0.48)
        )
        let overlayHiddenFade = min(
            hiddenBottomFadeHeight,
            max(Self.minimumShownBottomFadeHeight, max(height - topEnd, 0) * 0.48)
        )
        let span = height - shownBottom
        let hiddenFraction: CGFloat = span > 0.5
            ? min(max((bottomEnd - shownBottom) / span, 0), 1)
            : 1
        let bottomFade = overlayShownFade
            + (overlayHiddenFade - overlayShownFade) * hiddenFraction
        bottomStart = max(topEnd, bottomEnd - bottomFade)
    }

    func shifted(by offset: CGFloat) -> LyricsViewportFade {
        var shifted = self
        shifted.topStart += offset
        shifted.topEnd += offset
        shifted.bottomStart += offset
        shifted.bottomEnd += offset
        return shifted
    }
}
