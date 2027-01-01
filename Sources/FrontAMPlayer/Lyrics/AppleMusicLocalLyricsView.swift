// Adapted from MeloX AppleMusicLyricsView (GPL-3.0), commit
import SwiftUI
import UIKit

struct AppleMusicLocalLyricsView: View {
    let lyrics: PlayerLyrics
    let activeID: Int?
    let bottomOverlayHeight: CGFloat
    let topOverlayHeight: CGFloat
    let isActive: Bool
    let isPageVisible: Bool
    var prewarmsLayout: Bool = false
    var isPlaying: Bool = true
    var isScrubbing: Bool = false
    var timelineAnchor: PlayerTimelineAnchor = .zero
    var progressInteraction: NowPlayingProgressInteraction? = nil
    @Binding var isInterfaceHidden: Bool
    let onSeek: (Double) -> Void
    var fixedFontSize: CGFloat? = nil
    var fontScale: CGFloat = 1
    var foreground: Color = .white
    var showsTranslation: Bool = false
    var onInterfaceInteraction: (() -> Void)? = nil
    var onUserInteractionChange: ((Bool) -> Void)? = nil

    @Environment(\.lyricOptions) private var options
    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .title) private var scaledFontSize = AppleMusicLyricsTypographyProfile.iOS26_6.primaryFontSize
    @ScaledMetric(relativeTo: .title) private var scaledTranslationFontSize = AppleMusicLyricsTypographyProfile.iOS26_6.translationFontSize
    @State private var rowGeometry: LyricsRowGeometry

    init(lyrics: PlayerLyrics, activeID: Int?, bottomOverlayHeight: CGFloat,
         isActive: Bool, isPageVisible: Bool? = nil, prewarmsLayout: Bool = false, isInterfaceHidden: Binding<Bool>, onSeek: @escaping (Double) -> Void,
         topOverlayHeight: CGFloat = 0, fixedFontSize: CGFloat? = nil,
         fontScale: CGFloat = 1,
         foreground: Color = .white, showsTranslation: Bool = false,
         isPlaying: Bool = true, isScrubbing: Bool = false,
         timelineAnchor: PlayerTimelineAnchor = .zero,
         progressInteraction: NowPlayingProgressInteraction? = nil,
         onInterfaceInteraction: (() -> Void)? = nil,
         onUserInteractionChange: ((Bool) -> Void)? = nil,
         rowGeometry: LyricsRowGeometry = LyricsRowGeometry()) {
        self.lyrics = lyrics
        self.activeID = activeID
        self.bottomOverlayHeight = bottomOverlayHeight
        self.topOverlayHeight = topOverlayHeight
        self.isActive = isActive
        self.isPageVisible = isPageVisible ?? isActive
        self.prewarmsLayout = prewarmsLayout
        self.isPlaying = isPlaying
        self.isScrubbing = isScrubbing
        self.timelineAnchor = timelineAnchor
        self.progressInteraction = progressInteraction
        _isInterfaceHidden = isInterfaceHidden
        self.onSeek = onSeek
        self.fixedFontSize = fixedFontSize
        self.fontScale = fontScale
        self.foreground = foreground
        self.showsTranslation = showsTranslation
        self.onInterfaceInteraction = onInterfaceInteraction
        self.onUserInteractionChange = onUserInteractionChange
        _rowGeometry = State(initialValue: rowGeometry)
    }

    private var resolvedFontSize: CGFloat {
        fixedFontSize ?? (scaledFontSize * fontScale)
    }

    private var translationFontSize: CGFloat {
        if let fixedFontSize {
            let profile = AppleMusicLyricsTypographyProfile.iOS26_6
            return fixedFontSize * profile.translationFontSize / profile.primaryFontSize
        }
        return scaledTranslationFontSize * fontScale
    }

    var body: some View {
        NativeLyricsScrollContent(
            lyrics: lyrics, activeID: activeID, bottomOverlayHeight: bottomOverlayHeight,
            topOverlayHeight: topOverlayHeight, hasSeparateControls: layout.hasSeparateControls,
            isActive: isActive, isPageVisible: isPageVisible,
            prewarmsLayout: prewarmsLayout,
            isPlaying: isPlaying,
            isScrubbing: isScrubbing,
            timelineAnchor: timelineAnchor,
            progressInteraction: progressInteraction,
            isInterfaceHidden: $isInterfaceHidden, onSeek: onSeek,
            fontSize: resolvedFontSize, translationFontSize: translationFontSize,
            showsTranslation: showsTranslation,
            pronunciation: options.activeLanguage,
            onInterfaceInteraction: onInterfaceInteraction,
            onUserInteractionChange: onUserInteractionChange,
            foreground: foreground,
            reducesMotion: reducesMotion, increasedContrast: contrast == .increased,
            rowGeometry: rowGeometry
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct NativeLyricsScrollContent: UIViewRepresentable {
    let lyrics: PlayerLyrics
    let activeID: Int?
    let bottomOverlayHeight: CGFloat
    let topOverlayHeight: CGFloat
    let hasSeparateControls: Bool
    let isActive: Bool
    let isPageVisible: Bool
    var prewarmsLayout: Bool = false
    var isPlaying: Bool = true
    var isScrubbing: Bool = false
    var timelineAnchor: PlayerTimelineAnchor = .zero
    var progressInteraction: NowPlayingProgressInteraction? = nil
    @Binding var isInterfaceHidden: Bool
    let onSeek: (Double) -> Void
    let fontSize: CGFloat
    let translationFontSize: CGFloat
    let showsTranslation: Bool
    var pronunciation: LyricLanguage? = nil
    let onInterfaceInteraction: (() -> Void)?
    let onUserInteractionChange: ((Bool) -> Void)?
    let foreground: Color
    let reducesMotion: Bool
    let increasedContrast: Bool
    let rowGeometry: LyricsRowGeometry

    func makeUIView(context: Context) -> NativeLyricsViewportView { NativeLyricsViewportView() }
    func updateUIView(_ view: NativeLyricsViewportView, context: Context) { view.lyricsView.update(self) }
    static func dismantleUIView(_ view: NativeLyricsViewportView, coordinator: ()) { view.lyricsView.stop() }
}

final class NativeLyricsViewportView: UIView {
    let lyricsView = NativeLyricsScrollView(frame: .zero, style: .plain)

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        addSubview(lyricsView)
    }
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0 else { return }
        let bleed = NativeLyricsScrollView.horizontalBleed
        let overscan = NativeLyricsScrollView.viewportOverscan
        let frame = CGRect(x: -bleed, y: -overscan,
                           width: width + 2 * bleed, height: height + 2 * overscan)
        if lyricsView.frame != frame { lyricsView.frame = frame }
    }
}

@objc(FrontAMLyricsScrollView)
final class NativeLyricsScrollView: UITableView, UITableViewDataSource, UITableViewDelegate {
    static let horizontalBleed: CGFloat = 24
    static let viewportOverscan: CGFloat = 160
    static let introInterludeLineID = -1

    let motion = AppleMusicLyricsMotionProfile.iOS26_6
    var input: NativeLyricsScrollContent?
    var sourceLines: [PlayerLyricLine] = []
    var renderedLines: [PlayerLyricLine] = []
    var lineIndices: [Int: Int] = [:]
    var interludeIntervals: [Int: LyricsInterludeInterval] = [:]
    var expandedInterludeRow: Int?
    var renderedFontSize: CGFloat = 0
    var renderedTranslationFontSize: CGFloat = 0
    struct TranslationOpacityMotion {
        var readingSpring: Spring?
        var readingStart: CGFloat?
        var readingOffsets: [ObjectIdentifier: CGFloat] = [:]
        var readingDisplacements: [ObjectIdentifier: CGFloat] = [:]
        let showsTranslation: Bool
        let startTime: CFTimeInterval
        let delay: TimeInterval
        let duration: TimeInterval
        let cells: NSHashTable<NativeLyricCell>
        var startOpacities: [ObjectIdentifier: Double]
    }

    // Height measurement uses the destination layout, but the first rendered frame must
    // keep the current visual progress, including when the user reverses a transition.
    private var readingProgress: CGFloat?
    private var pronunciation: LyricLanguage?
    private var pronunciationCache: [Int: [LyricPronunciation]] = [:]
    private var pronunciationPrewarmTask: Task<Void, Never>?
    private var pronunciationGeneration: UInt64 = 0

    private func readings(at index: Int, line: PlayerLyricLine) -> [LyricPronunciation] {
        guard let language = input?.lyrics.pronunciationLanguage else { return [] }
        if let cached = pronunciationCache[index] { return cached }
        let tokens = LyricPronunciation.tokens(for: line, language: language)
        pronunciationCache[index] = tokens
        return tokens
    }

    private var readingHeightCache: [Int: (compact: CGFloat, expanded: CGFloat)] = [:]
    private var readingHeightCacheKey: (fontSize: CGFloat, width: CGFloat) = (0, 0)

    private func schedulePronunciationPrewarmIfNeeded() {
        guard pronunciationPrewarmTask == nil,
              let language = input?.lyrics.pronunciationLanguage,
              !renderedLines.isEmpty else { return }
        let missingLines: [(Int, PlayerLyricLine)] = renderedLines.enumerated().compactMap { index, line in
            guard pronunciationCache[index] == nil else { return nil }
            guard line.hasOriginalText else {
                pronunciationCache[index] = []
                return nil
            }
            return (index, line)
        }
        guard !missingLines.isEmpty else { return }
        let generation = pronunciationGeneration
        let computeTask = Task.detached(priority: .utility) { () -> [Int: [LyricPronunciation]] in
            var computed: [Int: [LyricPronunciation]] = [:]
            computed.reserveCapacity(missingLines.count)
            for (index, line) in missingLines {
                if Task.isCancelled { return [:] }
                computed[index] = LyricPronunciation.tokens(for: line, language: language)
            }
            return computed
        }
        pronunciationPrewarmTask = Task { @MainActor [weak self] in
            let computed = await withTaskCancellationHandler {
                await computeTask.value
            } onCancel: {
                computeTask.cancel()
            }
            guard let self, self.pronunciationGeneration == generation else { return }
            self.pronunciationPrewarmTask = nil
            guard !Task.isCancelled else { return }
            for (index, tokens) in computed where self.pronunciationCache[index] == nil {
                self.pronunciationCache[index] = tokens
            }
        }
    }

    var renderedShowsTranslation = false
    var hasAppliedLyricsInput = false
    var renderedForeground = Color.white
    var translationOpacityMotion: TranslationOpacityMotion?
    var isReconfiguringTranslations = false
    var isRunningTranslationSpring = false
    var holdsTranslationAnchor = false
    var onUserInteractionChange: ((Bool) -> Void)?
    var lastVisualSize = CGSize.zero
    var visualHeight: CGFloat = 0
    var estimatedHeight: CGFloat = 56
    var focusedIndex: Int?
    var hasAlignedLayout = false
    var needsFocus = true
    var wasActive = false
    var wasPageVisible = false
    var positioning = false
    var deferringFocusAppearance = false
    let pendingAnimatedFocusCells = NSHashTable<NativeLyricCell>.weakObjects()
    var refreshing = false
    var browsing = false
    var reportsUserInteraction = false
    var resumeTask: Task<Void, Never>?
    var visibility = LyricsScrollInterfaceVisibilityTracker()
    var previousOffset: CGFloat = 0
    var animators: [UUID: RowAnimation] = [:]
    var cachedTranslationMetricsSize: CGFloat = -1
    var cachedTranslationLineHeight: CGFloat = 0
    var displayLink: CADisplayLink?
    var scrollMotion: ScrollMotion?
    let fadeGuide = UIView()
    var fadeAnimator: UIViewPropertyAnimator?
    var fadeTargetHeight: CGFloat?
    var suppressedPreSeekActiveID: Int??
    var pendingStartTransforms: [ObjectIdentifier: CGAffineTransform] = [:]
    var pendingTransformsTimestamp: CFTimeInterval = 0
    var fadePendingStartHeight: CGFloat?
    var pendingTransformCommitObserver: CFRunLoopObserver?
    private var backgroundTapDelegate: BackgroundTapDelegate?

    private final class BackgroundTapDelegate: NSObject, UIGestureRecognizerDelegate {
        weak var owner: NativeLyricsScrollView?
        init(owner: NativeLyricsScrollView) { self.owner = owner }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let owner, let input = owner.input, input.isActive, input.isInterfaceHidden else {
                return false
            }
            let location = touch.location(in: owner)
            if owner.isInHiddenControlsZone(location) {
                return true
            }
            guard let indexPath = owner.indexPathForRow(at: location) else { return true }
            return owner.isInterludeRow(indexPath.row)
        }
    }

    struct RowAnimation {
        weak var cell: NativeLyricCell?
        let animator: UIViewPropertyAnimator
        let spring: Spring
        let startTy: CGFloat
        let initialVelocity: CGFloat
        let startTime: CFTimeInterval
        let delay: TimeInterval
    }

    struct InFlightRowSnapshot {
        let destScreenY: CGFloat
        let spring: Spring
        let tyAtCapture: CGFloat
        let velocityAtCapture: CGFloat
        let captureTime: CFTimeInterval
        let remainingDelayAtCapture: TimeInterval

        func state(at now: CFTimeInterval) -> (screenY: CGFloat, velocity: CGFloat) {
            let dt = max(0, now - captureTime)
            if dt <= remainingDelayAtCapture {
                return (
                    destScreenY + tyAtCapture,
                    remainingDelayAtCapture > 0 ? 0 : velocityAtCapture
                )
            }
            let activeDt = dt - remainingDelayAtCapture
            let ty = spring.value(
                fromValue: tyAtCapture,
                toValue: 0,
                initialVelocity: velocityAtCapture,
                time: activeDt
            )
            let vy = spring.velocity(
                fromValue: tyAtCapture,
                toValue: 0,
                initialVelocity: velocityAtCapture,
                time: activeDt
            )
            return (destScreenY + ty, vy)
        }
    }

    struct ScrollMotion {
        var row: Int
        let spring: Spring
        var timestamp: CFTimeInterval
        var velocity: CGFloat = 0
        var offsetRemainder: CGFloat = 0
    }

    override init(frame: CGRect, style: UITableView.Style) {
        super.init(frame: frame, style: style)
        dataSource = self
        delegate = self
        backgroundColor = .clear
        clipsToBounds = false
        showsVerticalScrollIndicator = false
        alwaysBounceVertical = true
        contentInsetAdjustmentBehavior = .never
        separatorStyle = .none
        sectionHeaderHeight = 0
        sectionFooterHeight = 0
        rowHeight = UITableView.automaticDimension
        estimatedRowHeight = 56
        topEdgeEffect.isHidden = true
        bottomEdgeEffect.isHidden = true
        register(NativeLyricCell.self, forCellReuseIdentifier: NativeLyricCell.reuseIdentifier)
        fadeGuide.isUserInteractionEnabled = false
        fadeGuide.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        addSubview(fadeGuide)
        let tapDelegate = BackgroundTapDelegate(owner: self)
        backgroundTapDelegate = tapDelegate
        let backgroundTap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap))
        backgroundTap.cancelsTouchesInView = true
        backgroundTap.delegate = tapDelegate
        addGestureRecognizer(backgroundTap)
    }
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        displayLink?.invalidate()
        displayLink = nil
        cancelPendingTransformCommitObserver()
        translationOpacityMotion = nil
        pronunciationPrewarmTask?.cancel()
        pronunciationPrewarmTask = nil
        resumeTask?.cancel()
        resumeTask = nil
    }

    func cancelTranslationOpacityMotion() {
        readingProgress = nil
        guard let motion = translationOpacityMotion else { return }
        translationOpacityMotion = nil
        let resetsTransform = !motion.readingDisplacements.isEmpty
        if resetsTransform && animators.isEmpty {
            isRunningTranslationSpring = false
        }
        for cell in motion.cells.allObjects {
            if resetsTransform { cell.transform = .identity }
            cell.finishTranslationFade()
        }
        for cell in subviews.compactMap({ $0 as? NativeLyricCell }) {
            if resetsTransform { cell.transform = .identity }
            cell.finishTranslationFade()
        }
    }

    func isInHiddenControlsZone(_ locationInTable: CGPoint) -> Bool {
        guard let input, visualHeight > 0, input.bottomOverlayHeight > 0 else { return false }
        let viewportY = locationInTable.y - contentOffset.y - Self.viewportOverscan
        // Phone landscape lyrics start below the song header with a slim 50pt bottom bar;
        // iPhone portrait and iPad portrait reserve the full bottom controls height.
        let usesLandscapeMidpointZone = input.hasSeparateControls && input.bottomOverlayHeight < 120
        let revealTop = usesLandscapeMidpointZone
            ? visualHeight * NowPlayingColumns.lyricsMidpointFraction
            : max(visualHeight - input.bottomOverlayHeight, 1)
        guard usesLandscapeMidpointZone || !browsing else { return false }
        return viewportY >= revealTop && viewportY <= visualHeight
    }

    @objc private func handleBackgroundTap() {
        guard let input, input.isActive, input.isInterfaceHidden else { return }
        input.onInterfaceInteraction?()
    }

    var visibleRows: [NativeLyricCell] {
        visibleCells.compactMap { $0 as? NativeLyricCell }
    }

    func update(_ value: NativeLyricsScrollContent) {
        let previous = input
        let replaced = sourceLines != value.lyrics.lines
            || renderedFontSize != value.fontSize
            || renderedTranslationFontSize != value.translationFontSize
            || renderedForeground != value.foreground
        let interfaceChanged = previous?.isInterfaceHidden != value.isInterfaceHidden
        let scrubbingChanged = previous?.isScrubbing != value.isScrubbing
        let layoutModeChanged = previous != nil && previous?.hasSeparateControls != value.hasSeparateControls
        let geometryChanged = previous?.topOverlayHeight != value.topOverlayHeight
            || previous?.bottomOverlayHeight != value.bottomOverlayHeight
            || previous?.hasSeparateControls != value.hasSeparateControls
        let translationChanged = hasAppliedLyricsInput && !replaced
            && (renderedShowsTranslation != value.showsTranslation || pronunciation != value.pronunciation)
        input = value
        onUserInteractionChange = value.onUserInteractionChange
        isScrollEnabled = value.isActive
        isUserInteractionEnabled = value.isActive
        if !value.isActive {
            pronunciationPrewarmTask?.cancel()
            pronunciationPrewarmTask = nil
            if wasActive { stop() }
            wasActive = false
            if !value.isPageVisible { wasPageVisible = false }
            if value.prewarmsLayout, replaced, bounds.width > 0, bounds.height > 0 {
                pronunciationGeneration &+= 1
                stop()
                cancelAllAnimations()
                pronunciationCache.removeAll()
                readingHeightCache.removeAll()
                pronunciation = value.pronunciation
                sourceLines = value.lyrics.lines
                let display = Self.displayLayout(from: sourceLines)
                renderedLines = display.lines
                renderedFontSize = value.fontSize
                renderedTranslationFontSize = value.translationFontSize
                renderedShowsTranslation = value.showsTranslation
                renderedForeground = value.foreground
                lineIndices = display.indices
                interludeIntervals = display.interludeIntervals
                let initialRow = activeRowIndex(for: value.activeID, updatingSuppression: false)
                expandedInterludeRow = desiredExpandedInterludeRow(for: initialRow)
                lastVisualSize = .zero
                focusedIndex = nil
                hasAlignedLayout = false
                holdsTranslationAnchor = false
                browsing = false
                needsFocus = true
                value.rowGeometry.reset()
                reloadData()
                updateMetricsIfNeeded()
                updateAppearances(activeIndex: initialRow, animated: false)
                updateFade(animated: false)
                UIView.performWithoutAnimation {
                    align(to: initialRow, cascade: false)
                }
                hasAppliedLyricsInput = true
            }
            return
        }
        if replaced {
            pronunciationPrewarmTask?.cancel()
            pronunciationPrewarmTask = nil
            pronunciationGeneration &+= 1
            stop()
            cancelAllAnimations()
            pronunciationCache.removeAll()
            readingHeightCache.removeAll()
            pronunciation = value.pronunciation
            sourceLines = value.lyrics.lines
            let display = Self.displayLayout(from: sourceLines)
            renderedLines = display.lines
            renderedFontSize = value.fontSize
            renderedTranslationFontSize = value.translationFontSize
            renderedShowsTranslation = value.showsTranslation
            renderedForeground = value.foreground
            lineIndices = display.indices
            interludeIntervals = display.interludeIntervals
            expandedInterludeRow = desiredExpandedInterludeRow(for: resolvedRowIndex(for: value.activeID))
            lastVisualSize = .zero
            focusedIndex = nil
            hasAlignedLayout = false
            holdsTranslationAnchor = false
            browsing = false
            needsFocus = true
            value.rowGeometry.reset()
            reloadData()
        }
        schedulePronunciationPrewarmIfNeeded()
        hasAppliedLyricsInput = true
        if value.reducesMotion && previous?.reducesMotion != true { needsFocus = true }
        if !wasPageVisible || !wasActive || replaced { suppressedPreSeekActiveID = nil }
        if !wasPageVisible || (!wasActive && value.isPlaying) {
            browsing = false
            needsFocus = true
        }
        if value.isScrubbing {
            browsing = false
            resumeTask?.cancel()
            if let scrollMotion, scrollMotion.spring != Self.scrubbingSpring {
                self.scrollMotion = nil
                stopDisplayLinkIfIdle()
            }
        }
        let next = activeRowIndex(for: value.activeID, updatingSuppression: true)
        if previous?.isPlaying == false, value.isPlaying, browsing,
           !reportsUserInteraction, !isTracking, !isDragging, !isDecelerating,
           let anchor = layoutAnchorIndex(for: next), isRowVisibleInViewport(anchor) {
            suppressedPreSeekActiveID = nil
            browsing = false
            needsFocus = true
        }
        let changed = next != focusedIndex
        let unblurred = browsing || value.isScrubbing
        let exitedBrowsing = !unblurred && !scrubbingChanged && visibleRows.contains { $0.appearance.rawBrowsing }
        let needsAlignment = !browsing && (changed || needsFocus || geometryChanged)
        let lineInMotion = scrollMotion != nil || (!animators.isEmpty && !isRunningTranslationSpring)
        let finishLine = translationChanged && (needsAlignment || (!browsing && lineInMotion))
        if finishLine {
            scrollMotion = nil
            pendingAnimatedFocusCells.removeAllObjects()
            cancelAllAnimations()
            stopDisplayLinkIfIdle()
        }
        let appearanceAnimated = !finishLine && (changed || exitedBrowsing) && wasActive && !value.reducesMotion
        let currentVisualSize = CGSize(
            width: bounds.width,
            height: max(bounds.height - 2 * Self.viewportOverscan, 0)
        )
        let awaitingRotationLayout = layoutModeChanged && lastVisualSize != .zero && currentVisualSize == lastVisualSize
        let canAnimate = wasActive && !replaced && !value.reducesMotion
            && lastVisualSize != .zero && currentVisualSize == lastVisualSize
        if bounds.width > 0, bounds.height > 0, !awaitingRotationLayout {
            updateMetricsIfNeeded()
            updateAppearances(activeIndex: next, animated: appearanceAnimated)
            if interfaceChanged || geometryChanged || replaced || needsFocus {
                updateFade(animated: interfaceChanged && wasActive && !value.reducesMotion)
            }
            if finishLine || layoutModeChanged {
                UIView.performWithoutAnimation {
                    align(to: next, cascade: false)
                }
            } else if needsAlignment {
                if value.isScrubbing || scrollMotion != nil {
                    followScrollTarget(to: next, animated: !value.reducesMotion)
                } else {
                    let animates = canAnimate && (hasAlignedLayout || geometryChanged)
                    align(to: next, cascade: animates, animated: animates, spring: motion.lineChangeSpring,
                          appearanceAnimated: appearanceAnimated)
                }
            } else if scrubbingChanged && !value.isScrubbing, let anchor = layoutAnchorIndex(for: next) {
                scrollMotion?.row = anchor
            }
        }
        if translationChanged {
            revealTranslations(value.showsTranslation, animated: !value.reducesMotion && wasActive,
                               refocus: finishLine)
        }
        wasActive = true
        wasPageVisible = value.isPageVisible
        setNeedsLayout()
    }

    static let minimumSungDurationBeforeInterlude: TimeInterval = 0.5

    static func displayLines(
        from source: [PlayerLyricLine],
        minimumInterludeDuration: TimeInterval = 4.0,
        minimumPrecedingSungDuration: TimeInterval = minimumSungDurationBeforeInterlude
    ) -> (lines: [PlayerLyricLine], indices: [Int: Int]) {
        let layout = displayLayout(
            from: source,
            minimumInterludeDuration: minimumInterludeDuration,
            minimumPrecedingSungDuration: minimumPrecedingSungDuration
        )
        return (layout.lines, layout.indices)
    }

    static func displayLayout(
        from source: [PlayerLyricLine],
        minimumInterludeDuration: TimeInterval = 4.0,
        minimumPrecedingSungDuration: TimeInterval = minimumSungDurationBeforeInterlude
    ) -> (lines: [PlayerLyricLine], indices: [Int: Int], interludeIntervals: [Int: LyricsInterludeInterval]) {
        let creditIndices = LyricsCreditFilter.creditLineIndices(in: source)
        let firstSungOffset = source.indices.first { !creditIndices.contains($0) && source[$0].hasText }

        var rendered: [PlayerLyricLine] = []
        rendered.reserveCapacity(source.count + 1)
        var indices: [Int: Int] = [:]
        indices.reserveCapacity(source.count + 1)
        var intervals: [Int: LyricsInterludeInterval] = [:]

        if let firstSungOffset, source[firstSungOffset].time > minimumInterludeDuration {
            rendered.append(PlayerLyricLine(id: Self.introInterludeLineID, time: 0, text: ""))
            indices[Self.introInterludeLineID] = 0
            intervals[Self.introInterludeLineID] = LyricsInterludeInterval(
                start: 0, end: source[firstSungOffset].time
            )
        }

        var lastSungLine: PlayerLyricLine?
        var previousWasBlank = false
        for (i, line) in source.enumerated() {
            if let firstSungOffset, i < firstSungOffset {
                if !rendered.isEmpty, indices[line.id] == nil {
                    indices[line.id] = 0
                }
                continue
            }

            if creditIndices.contains(i) {
                if !rendered.isEmpty, indices[line.id] == nil {
                    indices[line.id] = rendered.count - 1
                }
                continue
            }

            if line.hasText {
                let targetIndex = rendered.count
                rendered.append(line)
                if indices[line.id] == nil { indices[line.id] = targetIndex }
                lastSungLine = line
                previousWasBlank = false
                continue
            }

            if let lastSungLine {
                let earliestSungEnd: TimeInterval
                if let maxWordEnd = lastSungLine.words.map(\.end).max(), maxWordEnd > lastSungLine.time {
                    earliestSungEnd = maxWordEnd - 0.05
                } else {
                    earliestSungEnd = lastSungLine.time + minimumPrecedingSungDuration
                }
                if line.time < earliestSungEnd {
                    if !rendered.isEmpty, indices[line.id] == nil {
                        indices[line.id] = rendered.count - 1
                    }
                    continue
                }
            }

            if !previousWasBlank,
               let nextNonBlank = source[(i + 1)...].enumerated().first(where: { offset, candidate in
                   !creditIndices.contains(i + 1 + offset) && candidate.hasText
               })?.element,
               nextNonBlank.time - line.time > minimumInterludeDuration {
                let targetIndex = rendered.count
                rendered.append(line)
                if indices[line.id] == nil { indices[line.id] = targetIndex }
                intervals[line.id] = LyricsInterludeInterval(start: line.time, end: nextNonBlank.time)
            } else if !rendered.isEmpty, indices[line.id] == nil {
                indices[line.id] = rendered.count - 1
            }
            previousWasBlank = true
        }
        return (rendered, indices, intervals)
    }

    func isInterludeRow(_ row: Int) -> Bool {
        guard renderedLines.indices.contains(row) else { return false }
        return interludeIntervals[renderedLines[row].id] != nil
    }

    func isCollapsedInterludeRow(_ row: Int) -> Bool {
        if isInterludeRow(row) {
            return row != expandedInterludeRow
        }
        guard renderedLines.indices.contains(row) else { return false }
        return !renderedShowsTranslation && !renderedLines[row].hasOriginalText
    }

    var effectiveLineSpacing: CGFloat {
        let base = CGFloat(AppleMusicLyricsTypographyProfile.iOS26_6.primaryFontSize)
        let fontSize = input?.fontSize ?? base
        let scale = max(1, fontSize / base)
        return (CGFloat(motion.lineSpacing) * scale).rounded()
    }

    var expandedInterludeRowHeight: CGFloat {
        let fontSize = renderedFontSize > 0
            ? renderedFontSize
            : (input?.fontSize ?? CGFloat(AppleMusicLyricsTypographyProfile.iOS26_6.primaryFontSize))
        return LyricsFontMetrics.boldLineHeight(size: max(fontSize, 1)) + effectiveLineSpacing
    }

    func desiredExpandedInterludeRow(for activeIndex: Int?) -> Int? {
        guard let activeIndex, isInterludeRow(activeIndex) else { return nil }
        return activeIndex
    }

    func layoutAnchorIndex(for activeIndex: Int?) -> Int? {
        if let activeIndex, renderedLines.indices.contains(activeIndex) { return activeIndex }
        return renderedLines.isEmpty ? nil : 0
    }

    func visualRowOffset(from anchor: Int, to row: Int) -> Int {
        guard !interludeIntervals.isEmpty, anchor != row else { return row - anchor }
        let step = row > anchor ? 1 : -1
        var count = 0
        var cursor = anchor
        while cursor != row {
            cursor += step
            if !isCollapsedInterludeRow(cursor) {
                count += step
            }
        }
        return count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        renderedLines.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: NativeLyricCell.reuseIdentifier, for: indexPath
        ) as! NativeLyricCell
        configure(cell, at: indexPath.row)
        return cell
    }

    func estimatedTranslationExtraHeight(for line: PlayerLyricLine) -> CGFloat {
        guard !line.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return 0 }
        let typography = AppleMusicLyricsTypographyProfile.iOS26_6
        let primarySize = max(renderedFontSize > 0 ? renderedFontSize : (input?.fontSize ?? CGFloat(typography.primaryFontSize)), 1)
        let translationSize = max(renderedTranslationFontSize > 0 ? renderedTranslationFontSize : (input?.translationFontSize ?? CGFloat(typography.translationFontSize)), 1)
        let topSpacing = (CGFloat(typography.translationTopSpacing) * max(1, primarySize / CGFloat(typography.primaryFontSize))).rounded()
        if abs(cachedTranslationMetricsSize - translationSize) > 0.01 {
            cachedTranslationMetricsSize = translationSize
            cachedTranslationLineHeight = UIFont.systemFont(ofSize: translationSize, weight: .medium).lineHeight.rounded(.up)
        }
        return (line.hasOriginalText ? topSpacing : 0) + cachedTranslationLineHeight
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        guard renderedLines.indices.contains(indexPath.row) else {
            return UITableView.automaticDimension
        }
        let row = indexPath.row
        if isCollapsedInterludeRow(row) {
            return 0
        }
        if isInterludeRow(row) {
            return expandedInterludeRowHeight
        }
        return UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        guard renderedLines.indices.contains(indexPath.row) else { return estimatedHeight }
        let row = indexPath.row
        if isCollapsedInterludeRow(row) {
            return 0
        }
        if isInterludeRow(row) {
            return expandedInterludeRowHeight
        }
        let line = renderedLines[row]
        if let height = input?.rowGeometry.height(for: line.id) {
            return height + effectiveLineSpacing
        }
        let readingHeight = pronunciation == nil ? 0 : renderedFontSize * 0.91
        return estimatedHeight + readingHeight + (renderedShowsTranslation ? estimatedTranslationExtraHeight(for: line) : 0)
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell,
                   forRowAt indexPath: IndexPath) {
        guard let cell = cell as? NativeLyricCell, let input else { return }
        if cell.appearance.rawIsPageActive != input.isActive {
            cell.appearance.isPageActive = input.isActive
        }
        reconcileSupplementalState(for: cell, at: indexPath.row)
    }

    func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell,
                   forRowAt indexPath: IndexPath) {
        guard let cell = cell as? NativeLyricCell else { return }
        cell.appearance.isPageActive = false
        cell.appearance.exitTransition = nil
        cancelAnimations(for: cell)
        cell.finishTranslationFade()
        if renderedLines.indices.contains(indexPath.row) {
            input?.rowGeometry.discardPosition(for: renderedLines[indexPath.row].id)
        }
    }

    func configure(_ cell: NativeLyricCell, at index: Int, preservesMotion: Bool? = nil) {
        guard let input, renderedLines.indices.contains(index) else { return }
        if isCollapsedInterludeRow(index) {
            pendingAnimatedFocusCells.remove(cell)
            cell.configureCollapsed()
            return
        }
        let line = renderedLines[index]
        let interludeInterval = interludeIntervals[line.id]
        let isInterlude = interludeInterval != nil
        let shouldDeferFocus = !isInterlude
            && (deferringFocusAppearance || (scrollMotion != nil && !input.reducesMotion))
            && index == focusedIndex
        let focused = !shouldDeferFocus && index == focusedIndex
        if shouldDeferFocus {
            pendingAnimatedFocusCells.add(cell)
        } else {
            pendingAnimatedFocusCells.remove(cell)
        }
        let initialBlurRadius: Double = if !focused, !isInterlude,
                                           let blurAnchor = layoutAnchorIndex(for: focusedIndex) {
            motion.blurRadius(rowOffset: visualRowOffset(from: blurAnchor, to: index))
        } else {
            0
        }
        cell.configure(
            line: line, fontSize: renderedFontSize, translationFontSize: renderedTranslationFontSize,
            showsTranslation: renderedShowsTranslation, foreground: renderedForeground,
            spacing: effectiveLineSpacing, focused: focused,
            browsing: browsing || input.isScrubbing, reducesMotion: input.reducesMotion,
            increasedContrast: input.increasedContrast,
            isPageActive: input.isActive,
            timelineAnchor: input.timelineAnchor,
            interludeInterval: interludeInterval,
            progressInteraction: input.progressInteraction,
            initialBlurRadius: initialBlurRadius,
            preservesMotion: preservesMotion ?? isReconfiguringTranslations, tokens: readings(at: index, line: line),
            showsReadings: pronunciation != nil, initialReadingProgress: readingProgress
        )
        cell.appearance.onTap = { [weak self, weak cell] in
            guard let self, let cell, let indexPath = self.indexPath(for: cell) else { return }
            if let input = self.input, input.isInterfaceHidden,
               self.isInHiddenControlsZone(CGPoint(x: cell.bounds.midX, y: cell.center.y)) {
                input.onInterfaceInteraction?()
                return
            }
            self.seek(indexPath.row)
        }
        cell.appearance.onPressStateChange = { [weak self, weak cell] _ in
            cell?.invalidateFadeTargets()
            self?.setNeedsLayout()
            DispatchQueue.main.async { [weak self, weak cell] in
                cell?.invalidateFadeTargets()
                self?.refreshVisualGeometry()
            }
        }
        cell.onPrepareForReuse = { [weak self, weak cell] in
            if let cell { self?.pendingAnimatedFocusCells.remove(cell) }
            self?.cancelAnimations(for: cell)
        }
        if !isReconfiguringTranslations {
            cell.setContentHidden(false)
        }
        setNeedsLayout()
    }

    private func residentIndexPathsForReconfigure() -> [IndexPath] {
        var paths = Set(indexPathsForVisibleRows ?? [])
        for cell in subviews.compactMap({ $0 as? NativeLyricCell }) {
            if let path = indexPath(for: cell), renderedLines.indices.contains(path.row) {
                paths.insert(path)
            }
        }
        return paths.sorted()
    }

    private func staleVisibleSupplementalIndexPaths() -> [IndexPath] {
        let expectedReadings = pronunciation != nil
        var stale: [IndexPath] = []
        for cell in visibleRows {
            guard let path = indexPath(for: cell),
                  renderedLines.indices.contains(path.row),
                  !isCollapsedInterludeRow(path.row) else { continue }
            if cell.appearance.rawShowsReadings != expectedReadings
                || cell.appearance.rawShowsTranslation != renderedShowsTranslation {
                stale.append(path)
            }
        }
        return stale
    }

    /// Reconciles UIKit-prepared or offscreen cells whose supplemental flags or reading progress
    /// went stale across a pronunciation or translation toggle.
    func reconcileSupplementalState(for cell: NativeLyricCell, at row: Int) {
        guard renderedLines.indices.contains(row), !isCollapsedInterludeRow(row) else { return }
        let expectedReadings = pronunciation != nil
        if cell.appearance.rawShowsReadings != expectedReadings
            || cell.appearance.rawShowsTranslation != renderedShowsTranslation {
            configure(cell, at: row, preservesMotion: true)
            cell.invalidateIntrinsicContentSize()
            if translationOpacityMotion != nil {
                syncReadingMotion(for: cell)
            } else if !isReconfiguringTranslations, readingProgress == nil {
                cell.finishTranslationFade()
            }
            return
        }
        if translationOpacityMotion != nil {
            syncReadingMotion(for: cell)
            return
        }
        guard !isReconfiguringTranslations, readingProgress == nil else { return }
        let targetProgress: CGFloat = expectedReadings ? 1 : 0
        if abs(cell.appearance.rawReadingProgress - targetProgress) > 0.001
            || abs(cell.appearance.rawReadingOffset) > 0.001
            || cell.appearance.rawTranslationOpacityMultiplier < 0.999
            || cell.hasFadingOutTranslationOverflow {
            cell.finishTranslationFade()
        }
    }

    private func reconcileStaleResidentCellsAfterReconfigure(
        anchor: Int?,
        targetScreenY: CGFloat?,
        convergesToFocus: Bool
    ) {
        let staleVisible = staleVisibleSupplementalIndexPaths()
        if !staleVisible.isEmpty {
            reconfigureRows(at: staleVisible)
            alignTableOffset(
                toAnchor: anchor,
                targetScreenY: targetScreenY,
                convergesToFocus: convergesToFocus
            )
        }
        let expectedReadings = pronunciation != nil
        for cell in subviews.compactMap({ $0 as? NativeLyricCell }) {
            guard let path = indexPath(for: cell),
                  renderedLines.indices.contains(path.row),
                  !isCollapsedInterludeRow(path.row) else { continue }
            if cell.appearance.rawShowsReadings != expectedReadings
                || cell.appearance.rawShowsTranslation != renderedShowsTranslation {
                configure(cell, at: path.row, preservesMotion: true)
                cell.invalidateIntrinsicContentSize()
            }
        }
    }

    private func revealTranslations(_ showsTranslation: Bool, animated: Bool, refocus: Bool) {
        if isRunningTranslationSpring { freezeRows() }
        var oldScreenYByRow: [Int: CGFloat] = [:]
        var oldHeightByRow: [Int: CGFloat] = [:]
        let changesReadings = pronunciation != input?.pronunciation
        var oldReadingOffsetByRow: [Int: CGFloat] = [:]
        let readingStart = readingProgress ?? (pronunciation == nil ? 0 : 1)
        var oldTranslationOpacityByRow: [Int: Double] = [:]
        var wasContentHiddenByRow: [Int: Bool] = [:]
        let preToggleCells = subviews.compactMap { $0 as? NativeLyricCell }
        for cell in preToggleCells {
            guard let row = indexPath(for: cell)?.row, !isCollapsedInterludeRow(row) else { continue }
            oldScreenYByRow[row] = modelTop(of: cell) + cell.transform.ty - contentOffset.y
            oldHeightByRow[row] = cell.bounds.height
            wasContentHiddenByRow[row] = cell.isContentHidden
            if changesReadings {
                oldReadingOffsetByRow[row] = cell.appearance.rawReadingOffset
            }
            if cell.appearance.rawShowsTranslation || cell.appearance.rawIsFadingOutTranslation {
                oldTranslationOpacityByRow[row] = cell.appearance.rawTranslationOpacityMultiplier
            } else {
                oldTranslationOpacityByRow[row] = 0
            }
        }
        if let geometry = input?.rowGeometry {
            let spacing = effectiveLineSpacing
            for row in renderedLines.indices where oldHeightByRow[row] == nil && !isCollapsedInterludeRow(row) {
                if let cachedHeight = geometry.height(for: renderedLines[row].id) {
                    oldHeightByRow[row] = cachedHeight + spacing
                }
            }
        }
        if changesReadings, animated, translationOpacityMotion?.readingSpring != nil {
            // Hand off directly without snapping every visible row to the previous target.
            translationOpacityMotion = nil
        } else {
            cancelTranslationOpacityMotion()
        }
        readingProgress = nil

        let anchor = translationAnchorRow()
        let wasShowingTranslation = renderedShowsTranslation
        let wasShowingPronunciation = pronunciation != nil

        let anchorOldScreenY = anchor.map { row in
            oldScreenYByRow[row] ?? rectForRow(at: IndexPath(row: row, section: 0)).minY - contentOffset.y
        }

        let convergesAnchorToFocus = !browsing
            && anchor != nil
            && (refocus || !(input?.hasSeparateControls ?? false))

        pronunciation = input?.pronunciation
        let revealing = changesReadings ? pronunciation != nil : showsTranslation
        renderedShowsTranslation = showsTranslation
        holdsTranslationAnchor = !convergesAnchorToFocus && anchor != nil

        guard animated, bounds.width > 0, bounds.height > 0 else {
            positioning = true
            UIView.performWithoutAnimation {
                for cell in subviews.compactMap({ $0 as? NativeLyricCell }) where cell.transform != .identity {
                    cell.transform = .identity
                }
                input?.rowGeometry.reset()
                let reconfigurePaths = residentIndexPathsForReconfigure()
                if !renderedLines.isEmpty, !reconfigurePaths.isEmpty {
                    reconfigureRows(at: reconfigurePaths)
                } else {
                    reloadData()
                }
                alignTableOffset(
                    toAnchor: anchor,
                    targetScreenY: anchorOldScreenY,
                    convergesToFocus: convergesAnchorToFocus
                )
                reconcileStaleResidentCellsAfterReconfigure(
                    anchor: anchor,
                    targetScreenY: anchorOldScreenY,
                    convergesToFocus: convergesAnchorToFocus
                )
            }
            positioning = false
            refreshVisualGeometry()
            stopDisplayLinkIfIdle()
            return
        }

        var displacedCells: [NativeLyricCell] = []
        let fadeCells = NSHashTable<NativeLyricCell>.weakObjects()
        var readingOffsets: [ObjectIdentifier: CGFloat] = [:]
        var readingDisplacements: [ObjectIdentifier: CGFloat] = [:]
        var fadeStartOpacities: [ObjectIdentifier: Double] = [:]
        positioning = true
        if changesReadings { readingProgress = readingStart }
        isReconfiguringTranslations = true
        UIView.performWithoutAnimation {
            for cell in subviews.compactMap({ $0 as? NativeLyricCell }) where cell.transform != .identity {
                cell.transform = .identity
            }
            input?.rowGeometry.reset()
            let reconfigurePaths = residentIndexPathsForReconfigure()
            if !renderedLines.isEmpty, !reconfigurePaths.isEmpty {
                reconfigureRows(at: reconfigurePaths)
            } else {
                reloadData()
            }
            alignTableOffset(
                toAnchor: anchor,
                targetScreenY: anchorOldScreenY,
                convergesToFocus: convergesAnchorToFocus
            )
            reconcileStaleResidentCellsAfterReconfigure(
                anchor: anchor,
                targetScreenY: anchorOldScreenY,
                convergesToFocus: convergesAnchorToFocus
            )
            isReconfiguringTranslations = false

            let sortedVisible: [(row: Int, cell: NativeLyricCell)] = visibleRows
                .compactMap { cell in
                    guard let row = indexPath(for: cell)?.row, !isCollapsedInterludeRow(row) else {
                        cell.transform = .identity
                        return nil
                    }
                    return (row, cell)
                }
                .sorted { $0.row < $1.row }

            let minOldRow = oldScreenYByRow.keys.min()
            let maxOldRow = oldScreenYByRow.keys.max()

            var extrapolatedOldScreenY = oldScreenYByRow
            if let maxOldRow,
               let maxVisibleRow = sortedVisible.last?.row,
               maxVisibleRow > maxOldRow,
               let baseOldY = oldScreenYByRow[maxOldRow] {
                var cursorY = baseOldY + (oldHeightByRow[maxOldRow]
                    ?? estimatedPreToggleRowHeight(
                        forRow: maxOldRow,
                        currentCell: displayedCell(forRow: maxOldRow),
                        wasShowingTranslation: wasShowingTranslation,
                        wasShowingPronunciation: wasShowingPronunciation
                    ))
                for row in (maxOldRow + 1)...maxVisibleRow {
                    extrapolatedOldScreenY[row] = cursorY
                    cursorY += oldHeightByRow[row] ?? estimatedPreToggleRowHeight(
                        forRow: row,
                        currentCell: displayedCell(forRow: row),
                        wasShowingTranslation: wasShowingTranslation,
                        wasShowingPronunciation: wasShowingPronunciation
                    )
                }
            }
            if let minOldRow,
               let minVisibleRow = sortedVisible.first?.row,
               minVisibleRow < minOldRow,
               let baseOldY = oldScreenYByRow[minOldRow] {
                var cursorY = baseOldY
                for row in stride(from: minOldRow - 1, through: minVisibleRow, by: -1) {
                    cursorY -= oldHeightByRow[row] ?? estimatedPreToggleRowHeight(
                        forRow: row,
                        currentCell: displayedCell(forRow: row),
                        wasShowingTranslation: wasShowingTranslation,
                        wasShowingPronunciation: wasShowingPronunciation
                    )
                    extrapolatedOldScreenY[row] = cursorY
                }
            }

            for (row, cell) in sortedVisible {
                let wasHiddenBeforeToggle = wasContentHiddenByRow[row] == true
                let hasLineTranslation = renderedLines.indices.contains(row)
                    && !renderedLines[row].translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if changesReadings, renderedLines.indices.contains(row) {
                    let tokens = readings(at: row, line: renderedLines[row])
                    if !tokens.isEmpty {
                        let preToggleHeight = oldHeightByRow[row] ?? estimatedPreToggleRowHeight(
                            forRow: row,
                            currentCell: cell,
                            wasShowingTranslation: wasShowingTranslation,
                            wasShowingPronunciation: wasShowingPronunciation
                        )
                        let offset = preToggleHeight - cell.bounds.height
                            + (oldReadingOffsetByRow[row] ?? 0)
                        cell.beginReadingTransition(from: readingStart, offset: offset)
                        readingOffsets[ObjectIdentifier(cell)] = offset
                        fadeCells.add(cell)
                    }
                } else if !changesReadings, hasLineTranslation {
                    if showsTranslation {
                        let startOpacity = wasHiddenBeforeToggle
                            ? 0
                            : min(max(oldTranslationOpacityByRow[row] ?? 0, 0), 1)
                        if startOpacity < 0.999 {
                            cell.beginTranslationFadeIn(initialOpacity: startOpacity)
                            fadeCells.add(cell)
                            fadeStartOpacities[ObjectIdentifier(cell)] = startOpacity
                        }
                    } else if !wasHiddenBeforeToggle,
                              let prevOpacity = oldTranslationOpacityByRow[row], prevOpacity > 0.01 {
                        let startOpacity = min(max(prevOpacity, 0), 1)
                        cell.beginTranslationFadeOut(initialOpacity: startOpacity)
                        fadeCells.add(cell)
                        fadeStartOpacities[ObjectIdentifier(cell)] = startOpacity
                    }
                }

                guard let oldScreenY = extrapolatedOldScreenY[row] else {
                    cell.transform = .identity
                    continue
                }
                let newScreenY = modelTop(of: cell) - contentOffset.y
                let startTy = oldScreenY - newScreenY
                if abs(startTy) >= 0.5 {
                    cell.transform = CGAffineTransform(translationX: 0, y: startTy)
                    if changesReadings {
                        readingDisplacements[ObjectIdentifier(cell)] = startTy
                        fadeCells.add(cell)
                    } else {
                        displacedCells.append(cell)
                    }
                } else {
                    cell.transform = .identity
                }
            }
        }
        positioning = false

        let spring = revealing
            ? motion.supplementalTextShowSpring
            : motion.supplementalTextHideSpring
        let analyticalSpring = Spring(
            mass: Double(spring.mass),
            stiffness: Double(spring.stiffness),
            damping: Double(spring.damping)
        )
        let startTime = CACurrentMediaTime()
        isRunningTranslationSpring = !displacedCells.isEmpty || !readingDisplacements.isEmpty
        if !displacedCells.isEmpty { pendingTransformsTimestamp = startTime }
        let timing = UISpringTimingParameters(mass: spring.mass, stiffness: spring.stiffness,
                                              damping: spring.damping, initialVelocity: .zero)
        for cell in displacedCells {
            let cellKey = ObjectIdentifier(cell)
            pendingStartTransforms[cellKey] = cell.transform
            let animator = UIViewPropertyAnimator(duration: 0.5, timingParameters: timing)
            let id = UUID()
            animators[id] = RowAnimation(
                cell: cell,
                animator: animator,
                spring: analyticalSpring,
                startTy: cell.transform.ty,
                initialVelocity: 0,
                startTime: startTime,
                delay: 0
            )
            cell.isMoving = true
            animator.addAnimations { [weak cell] in
                cell?.transform = .identity
            }
            animator.addCompletion { [weak self, weak cell] _ in
                cell?.isMoving = false
                self?.animators.removeValue(forKey: id)
                if self?.animators.isEmpty == true {
                    self?.isRunningTranslationSpring = false
                }
                self?.refreshVisualGeometry()
                self?.stopDisplayLinkIfIdle()
                self?.settleFocusAfterAnimationIfNeeded()
            }
            animator.startAnimation()
        }
        if changesReadings || !fadeStartOpacities.isEmpty {
            translationOpacityMotion = TranslationOpacityMotion(
                readingSpring: changesReadings ? analyticalSpring : nil,
                readingStart: readingProgress,
                readingOffsets: readingOffsets,
                readingDisplacements: readingDisplacements,
                showsTranslation: revealing,
                startTime: startTime,
                delay: revealing ? 0.028 : 0,
                duration: revealing ? 0.22 : 0.15,
                cells: fadeCells,
                startOpacities: fadeStartOpacities
            )
            startDisplayLink()
        }
        if !displacedCells.isEmpty {
            schedulePendingTransformClear()
            startDisplayLink()
        }
        updateVisualGeometry(presentation: !animators.isEmpty)
    }

    private func alignTableOffset(
        toAnchor anchor: Int?,
        targetScreenY: CGFloat?,
        convergesToFocus: Bool
    ) {
        guard let anchor, renderedLines.indices.contains(anchor) else {
            layoutIfNeeded()
            return
        }
        if convergesToFocus {
            let activeID = renderedLines[anchor].id
            var focus = focusTop(forActiveID: activeID)
            var topInset = max(focus, motion.firstLineStartOffset) + Self.viewportOverscan
            contentInset.top = topInset
            let estimatedMinY = rectForRow(at: IndexPath(row: anchor, section: 0)).minY
            let initialOffset = clampedOffset(estimatedMinY - focus - Self.viewportOverscan, topInset: topInset)
            setContentOffset(CGPoint(x: 0, y: initialOffset), animated: false)
            layoutIfNeeded()
            for _ in 0..<4 {
                guard let cell = displayedCell(forRow: anchor) else { break }
                let measuredFocus = focusTop(forActiveID: activeID, rowHeight: textHeight(of: cell))
                let measuredTopInset = max(measuredFocus, motion.firstLineStartOffset) + Self.viewportOverscan
                let desired = modelTop(of: cell) - measuredFocus - Self.viewportOverscan
                let clamped = clampedOffset(desired, topInset: measuredTopInset)
                let insetDelta = abs(measuredTopInset - contentInset.top)
                let offsetDelta = abs(clamped - contentOffset.y)
                focus = measuredFocus
                topInset = measuredTopInset
                guard insetDelta > 0.5 || offsetDelta > 0.5 else { break }
                contentInset.top = topInset
                setContentOffset(CGPoint(x: 0, y: clamped), animated: false)
                layoutIfNeeded()
            }
            input?.rowGeometry.focus(on: activeID)
            return
        }

        let topInset = contentInset.top
        if let targetScreenY {
            let estimatedMinY = rectForRow(at: IndexPath(row: anchor, section: 0)).minY
            let initialOffset = clampedOffset(estimatedMinY - targetScreenY, topInset: topInset)
            setContentOffset(CGPoint(x: 0, y: initialOffset), animated: false)
        }
        layoutIfNeeded()
        if let targetScreenY {
            let measuredMinY = displayedCell(forRow: anchor).map(modelTop(of:))
                ?? rectForRow(at: IndexPath(row: anchor, section: 0)).minY
            let refinedOffset = clampedOffset(measuredMinY - targetScreenY, topInset: topInset)
            if abs(refinedOffset - contentOffset.y) > 0.25 {
                setContentOffset(CGPoint(x: 0, y: refinedOffset), animated: false)
                layoutIfNeeded()
            }
        }
    }

    private func estimatedReadingLayoutHeights(forRow row: Int) -> (compact: CGFloat, expanded: CGFloat)? {
        guard renderedLines.indices.contains(row) else { return nil }
        let tokens = readings(at: row, line: renderedLines[row])
        guard tokens.contains(where: { !$0.reading.isEmpty }) else { return nil }
        let typography = AppleMusicLyricsTypographyProfile.iOS26_6
        let fontSize = max(
            renderedFontSize > 0 ? renderedFontSize : (input?.fontSize ?? CGFloat(typography.primaryFontSize)),
            1
        )
        let availableWidth = max(bounds.width - 2 * Self.horizontalBleed, 1)
        let cacheKey = (fontSize: fontSize, width: availableWidth)
        if abs(readingHeightCacheKey.fontSize - cacheKey.fontSize) > 0.25
            || abs(readingHeightCacheKey.width - cacheKey.width) > 0.5 {
            readingHeightCache.removeAll(keepingCapacity: true)
            readingHeightCacheKey = cacheKey
        }
        let lineID = renderedLines[row].id
        if let cached = readingHeightCache[lineID] {
            return cached
        }
        let originalFont = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        let readingSize = fontSize * 0.62
        let readingFont = UIFont.systemFont(ofSize: readingSize, weight: .semibold)
        let originalAttrs: [NSAttributedString.Key: Any] = [.font: originalFont]
        let readingAttrs: [NSAttributedString.Key: Any] = [.font: readingFont]
        let trailingPad = fontSize * 0.13
        let originalLineHeight = originalFont.lineHeight.rounded(.up)
        let readingLineHeight = readingFont.lineHeight.rounded(.up)
        let words: [ReadingRows.Word] = tokens.map { token in
            let origWidth = (token.original as NSString).size(withAttributes: originalAttrs).width.rounded(.up)
            let origSize = CGSize(width: min(origWidth, availableWidth), height: originalLineHeight)
            guard !token.reading.isEmpty else {
                return ReadingRows.Word(original: origSize, reading: .zero)
            }
            let readWidth = ((token.reading as NSString).size(withAttributes: readingAttrs).width + trailingPad).rounded(.up)
            let readSize = CGSize(width: min(readWidth, availableWidth), height: readingLineHeight)
            return ReadingRows.Word(original: origSize, reading: readSize)
        }
        let rows = ReadingRows(
            words: words,
            width: availableWidth,
            gap: fontSize * 0.04,
            spacing: fontSize * 0.12
        )
        let result = (rows.compactHeight, rows.expandedHeight)
        readingHeightCache[lineID] = result
        return result
    }

    private func estimatedPreToggleRowHeight(
        forRow row: Int,
        currentCell: NativeLyricCell?,
        wasShowingTranslation: Bool,
        wasShowingPronunciation: Bool
    ) -> CGFloat {
        guard renderedLines.indices.contains(row) else { return estimatedHeight }
        if isInterludeRow(row) {
            return row == expandedInterludeRow ? expandedInterludeRowHeight : 0
        }
        let line = renderedLines[row]
        if !wasShowingTranslation && !line.hasOriginalText {
            return 0
        }
        let extra = estimatedTranslationExtraHeight(for: line)
        let showsPronunciationNow = pronunciation != nil
        let readingHeights = (wasShowingPronunciation != showsPronunciationNow || wasShowingPronunciation)
            ? estimatedReadingLayoutHeights(forRow: row)
            : nil
        if let currentCell, currentCell.bounds.height > 1 {
            var height = currentCell.bounds.height
            if wasShowingTranslation && !renderedShowsTranslation {
                height += extra
            } else if !wasShowingTranslation && renderedShowsTranslation {
                height = max(estimatedHeight, height - extra)
            }
            if let readingHeights, wasShowingPronunciation != showsPronunciationNow {
                let delta = max(0, readingHeights.expanded - readingHeights.compact)
                if wasShowingPronunciation && !showsPronunciationNow {
                    height += delta
                } else {
                    height = max(estimatedHeight, height - delta)
                }
            }
            return height
        }
        if let readingHeights {
            let baseText = wasShowingPronunciation ? readingHeights.expanded : readingHeights.compact
            return baseText + effectiveLineSpacing + (wasShowingTranslation ? extra : 0)
        }
        return estimatedHeight
            + (wasShowingPronunciation ? max(renderedFontSize, 1) * 0.91 : 0)
            + (wasShowingTranslation ? extra : 0)
    }

    func applyLayerInitialVelocity(_ unitVy: CGFloat, to layer: CALayer) {
        guard abs(unitVy) > 0.1, let keys = layer.animationKeys() else { return }
        for key in keys where key.contains("transform") {
            if let springAnim = layer.animation(forKey: key) as? CASpringAnimation,
               let copy = springAnim.mutableCopy() as? CASpringAnimation {
                copy.initialVelocity = unitVy
                layer.add(copy, forKey: key)
            }
        }
    }

    func syncReadingMotion(for cell: NativeLyricCell, now: CFTimeInterval = CACurrentMediaTime()) {
        guard let fade = translationOpacityMotion else { return }
        let key = ObjectIdentifier(cell)
        let target: Double = fade.showsTranslation ? 1 : 0
        if let start = fade.readingStart {
            let remaining: CGFloat = fade.readingSpring?.value(
                fromValue: CGFloat(1), toValue: 0, initialVelocity: 0, time: max(0, now - fade.startTime)
            ) ?? 0
            let progress = CGFloat(target) + (start - CGFloat(target)) * remaining
            let nextOffset = (fade.readingOffsets[key] ?? 0) * remaining
            if abs(cell.appearance.rawReadingOffset - nextOffset) > 0.001 {
                cell.appearance.readingOffset = nextOffset
            }
            if abs(cell.appearance.rawReadingProgress - progress) > 0.001 {
                cell.appearance.readingProgress = progress
            }
        } else if let start = fade.startOpacities[key] {
            let elapsed = now - fade.startTime - fade.delay
            let rawProgress = min(max(elapsed / max(fade.duration, 0.001), 0), 1)
            let eased: Double = fade.showsTranslation
                ? (1 - (1 - rawProgress) * (1 - rawProgress))
                : (rawProgress * (2 - rawProgress))
            cell.setTranslationFadeProgress(start + (target - start) * eased)
        }
    }

    func stepTranslationOpacityMotion(now: CFTimeInterval) {
        guard let fade = translationOpacityMotion else { return }
        let elapsed = now - fade.startTime - fade.delay
        let remaining: CGFloat = fade.readingSpring?.value(
            fromValue: CGFloat(1), toValue: 0, initialVelocity: 0, time: max(0, now - fade.startTime)
        ) ?? 0
        let rawProgress = min(max(elapsed / max(fade.duration, 0.001), 0), 1)
        let eased: Double = fade.showsTranslation
            ? (1 - (1 - rawProgress) * (1 - rawProgress))
            : (rawProgress * (2 - rawProgress))
        let target: Double = fade.showsTranslation ? 1 : 0
        let isMotionSettled: Bool
        if let start = fade.readingStart {
            let progress = CGFloat(target) + (start - CGFloat(target)) * remaining
            readingProgress = progress
            for cell in visibleRows {
                let key = ObjectIdentifier(cell)
                if let startTy = fade.readingDisplacements[key] {
                    let ty = startTy * remaining
                    cell.transform = abs(ty) >= 0.05 ? CGAffineTransform(translationX: 0, y: ty) : .identity
                }
                guard !cell.isContentHidden else { continue }
                let nextOffset = (fade.readingOffsets[key] ?? 0) * remaining
                if abs(cell.appearance.rawReadingOffset - nextOffset) > 0.001 {
                    cell.appearance.readingOffset = nextOffset
                }
                if abs(cell.appearance.rawReadingProgress - progress) > 0.001 {
                    cell.appearance.readingProgress = progress
                }
            }
            var maxAmplitude: CGFloat = max(renderedFontSize * 0.91, 24)
            for displacement in fade.readingDisplacements.values {
                maxAmplitude = max(maxAmplitude, abs(displacement))
            }
            for offset in fade.readingOffsets.values {
                maxAmplitude = max(maxAmplitude, abs(offset))
            }
            let maxRemainingPoints = maxAmplitude * abs(remaining)
            let opacityAtTarget = fade.showsTranslation ? (progress >= 0.98) : (progress <= 0.72)
            isMotionSettled = (maxRemainingPoints < 0.35 && opacityAtTarget) || abs(remaining) < 0.002
        } else {
            for cell in fade.cells.allObjects {
                guard !cell.isContentHidden,
                      let start = fade.startOpacities[ObjectIdentifier(cell)] else { continue }
                cell.setTranslationFadeProgress(start + (target - start) * eased)
            }
            isMotionSettled = abs(remaining) < 0.002
        }
        if rawProgress >= 1 && isMotionSettled {
            let hadReadingDisplacements = !fade.readingDisplacements.isEmpty
            cancelTranslationOpacityMotion()
            refreshVisualGeometry()
            stopDisplayLinkIfIdle()
            if hadReadingDisplacements {
                settleFocusAfterAnimationIfNeeded()
            }
        }
    }

    private func translationAnchorRow() -> Int? {
        if !browsing, let anchor = layoutAnchorIndex(for: focusedIndex) { return anchor }
        if let focused = layoutAnchorIndex(for: focusedIndex), isRowVisibleInViewport(focused) {
            return focused
        }
        let readableTop = (input?.topOverlayHeight ?? 0) + Self.viewportOverscan
        let candidates: [(row: Int, minY: CGFloat)] = visibleRows.compactMap { cell in
            guard let row = indexPath(for: cell)?.row, !isCollapsedInterludeRow(row) else { return nil }
            let screenY = modelTop(of: cell) + cell.transform.ty - contentOffset.y
            return (row, screenY)
        }
        if let firstReadable = candidates
            .filter({ $0.minY >= readableTop - 8 })
            .min(by: { $0.row < $1.row }) {
            return firstReadable.row
        }
        return candidates.map(\.row).min()
    }

    override func layoutSubviews() {
        let residentCells = subviews.compactMap { $0 as? NativeLyricCell }
        let rowTransforms = residentCells.map(\.transform)
        UIView.performWithoutAnimation {
            for cell in residentCells where cell.transform != .identity {
                cell.transform = .identity
            }
        }
        super.layoutSubviews()
        UIView.performWithoutAnimation {
            for (cell, transform) in zip(residentCells, rowTransforms)
            where cell.transform != transform {
                cell.transform = transform
            }
        }
        guard let input, input.isActive, !positioning else { return }
        let visualSize = CGSize(width: bounds.width,
                                height: max(bounds.height - 2 * Self.viewportOverscan, 0))
        if visualSize != lastVisualSize {
            let firstLayout = lastVisualSize == .zero
            UIView.performWithoutAnimation {
                freezeRows()
                positioning = true
                lastVisualSize = visualSize
                updateMetrics()
                if !firstLayout { reloadData() }
                layoutIfNeeded()
                positioning = false
                let activeIndex = activeRowIndex(for: input.activeID, updatingSuppression: false)
                updateAppearances(activeIndex: activeIndex, animated: false)
                updateFade(animated: false)
                if !browsing { align(to: activeIndex, cascade: false) }
            }
        } else if needsFocus && !browsing {
            align(to: activeRowIndex(for: input.activeID, updatingSuppression: false), cascade: false)
        }
        refreshVisualGeometry()
        correctSettledFocusIfNeeded()
    }

    func updateMetricsIfNeeded() {
        let visualSize = CGSize(width: bounds.width,
                                height: max(bounds.height - 2 * Self.viewportOverscan, 0))
        guard lastVisualSize == .zero else { return }
        lastVisualSize = visualSize
        updateMetrics()
    }

    func updateMetrics() {
        visualHeight = max(bounds.height - 2 * Self.viewportOverscan, 0)
        let footerHeight = max(visualHeight + Self.viewportOverscan, 1)
        if let footer = tableFooterView, abs(footer.frame.height - footerHeight) < 0.5 {
            if abs(footer.frame.width - max(bounds.width, 1)) > 0.5 {
                footer.frame.size.width = max(bounds.width, 1)
            }
        } else {
            let footer = UIView(frame: CGRect(x: 0, y: 0, width: max(bounds.width, 1), height: footerHeight))
            footer.backgroundColor = .clear
            tableFooterView = footer
        }
        let lineHeight = LyricsFontMetrics.boldLineHeight(size: max(renderedFontSize, 1))
        let estimate = max(lineHeight + effectiveLineSpacing, 1)
        if abs(estimatedHeight - estimate) > 0.5 {
            estimatedHeight = estimate
            estimatedRowHeight = estimate
        }
        if fadeGuide.superview == nil { addSubview(fadeGuide) }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if let input, input.isActive, input.isInterfaceHidden,
           isInHiddenControlsZone(point) {
            return self
        }
        return hit
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let input else { return false }
        let bottom = fadeBottom
        let visualTop = bounds.minY + Self.viewportOverscan
        return super.point(inside: point, with: event)
            && point.y >= visualTop + input.topOverlayHeight
            && point.y <= visualTop + bottom
    }
}
