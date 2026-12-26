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

    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .title) private var scaledFontSize = AppleMusicLyricsTypographyProfile.iOS26_6.primaryFontSize
    @ScaledMetric(relativeTo: .title) private var scaledTranslationFontSize = AppleMusicLyricsTypographyProfile.iOS26_6.translationFontSize
    @State private var rowGeometry: LyricsRowGeometry

    init(lyrics: PlayerLyrics, activeID: Int?, bottomOverlayHeight: CGFloat,
         isActive: Bool, isPageVisible: Bool? = nil, isInterfaceHidden: Binding<Bool>, onSeek: @escaping (Double) -> Void,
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
            isPlaying: isPlaying,
            isScrubbing: isScrubbing,
            timelineAnchor: timelineAnchor,
            progressInteraction: progressInteraction,
            isInterfaceHidden: $isInterfaceHidden, onSeek: onSeek,
            fontSize: resolvedFontSize, translationFontSize: translationFontSize,
            showsTranslation: showsTranslation,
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
    var isPlaying: Bool = true
    var isScrubbing: Bool = false
    var timelineAnchor: PlayerTimelineAnchor = .zero
    var progressInteraction: NowPlayingProgressInteraction? = nil
    @Binding var isInterfaceHidden: Bool
    let onSeek: (Double) -> Void
    let fontSize: CGFloat
    let translationFontSize: CGFloat
    let showsTranslation: Bool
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
    var renderedShowsTranslation = false
    var hasAppliedLyricsInput = false
    var renderedForeground = Color.white
    var translationAnimator: UIViewPropertyAnimator?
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
    var displayLink: CADisplayLink?
    var scrollMotion: ScrollMotion?
    let fadeGuide = UIView()
    var fadeAnimator: UIViewPropertyAnimator?
    var fadeTargetHeight: CGFloat?
    var suppressedPreSeekActiveID: Int??
    var pendingStartTransforms: [ObjectIdentifier: CGAffineTransform] = [:]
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
        resumeTask?.cancel()
        resumeTask = nil
    }

    func isInHiddenControlsZone(_ locationInTable: CGPoint) -> Bool {
        guard let input, visualHeight > 0, input.bottomOverlayHeight > 0 else { return false }
        let viewportY = locationInTable.y - contentOffset.y - Self.viewportOverscan
        // The landscape lyric viewport begins below the song header at 28% of the screen.
        let revealTop = input.hasSeparateControls ? visualHeight * NowPlayingColumns.lyricsMidpointFraction
            : max(visualHeight - input.bottomOverlayHeight, 1)
        guard input.hasSeparateControls || !browsing else { return false }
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
        let geometryChanged = previous?.topOverlayHeight != value.topOverlayHeight
            || previous?.bottomOverlayHeight != value.bottomOverlayHeight
            || previous?.hasSeparateControls != value.hasSeparateControls
        if previous?.hasSeparateControls != value.hasSeparateControls {
            topEdgeEffect.isHidden = value.hasSeparateControls
            bottomEdgeEffect.isHidden = value.hasSeparateControls
        }
        let translationChanged = hasAppliedLyricsInput && !replaced
            && renderedShowsTranslation != value.showsTranslation
        input = value
        onUserInteractionChange = value.onUserInteractionChange
        isScrollEnabled = value.isActive
        isUserInteractionEnabled = value.isActive
        if !value.isActive {
            if wasActive { stop() }
            wasActive = false
            if !value.isPageVisible { wasPageVisible = false }
            return
        }
        if replaced {
            stop()
            cancelAllAnimations()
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
        } else if translationChanged {
            revealTranslations(value.showsTranslation, animated: !value.reducesMotion && wasActive)
        }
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
        let exitedBrowsing = !unblurred && !scrubbingChanged && visibleRows.contains { $0.appearance.browsing }
        let appearanceAnimated = (changed || exitedBrowsing) && wasActive && !value.reducesMotion
        let currentVisualSize = CGSize(
            width: bounds.width,
            height: max(bounds.height - 2 * Self.viewportOverscan, 0)
        )
        let canAnimate = wasActive && !replaced && !value.reducesMotion
            && lastVisualSize != .zero && currentVisualSize == lastVisualSize
        if bounds.width > 0, bounds.height > 0 {
            updateMetricsIfNeeded()
            updateAppearances(activeIndex: next, animated: appearanceAnimated)
            if interfaceChanged || geometryChanged || replaced || needsFocus {
                updateFade(animated: interfaceChanged && wasActive && !value.reducesMotion)
            }
            if !browsing && (changed || needsFocus || geometryChanged) {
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
        wasActive = true
        wasPageVisible = value.isPageVisible
        setNeedsLayout()
    }

    static func displayLines(
        from source: [PlayerLyricLine],
        minimumInterludeDuration: TimeInterval = 4.0
    ) -> (lines: [PlayerLyricLine], indices: [Int: Int]) {
        let layout = displayLayout(from: source, minimumInterludeDuration: minimumInterludeDuration)
        return (layout.lines, layout.indices)
    }

    static func displayLayout(
        from source: [PlayerLyricLine],
        minimumInterludeDuration: TimeInterval = 4.0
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
                previousWasBlank = false
                continue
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
        isInterludeRow(row) && row != expandedInterludeRow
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

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        guard renderedLines.indices.contains(indexPath.row) else {
            return UITableView.automaticDimension
        }
        let row = indexPath.row
        if isInterludeRow(row) {
            return row == expandedInterludeRow ? expandedInterludeRowHeight : 0
        }
        return UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        guard renderedLines.indices.contains(indexPath.row) else { return estimatedHeight }
        let row = indexPath.row
        if isInterludeRow(row) {
            return row == expandedInterludeRow ? expandedInterludeRowHeight : 0
        }
        if let height = input?.rowGeometry.height(for: renderedLines[row].id) {
            return height + effectiveLineSpacing
        }
        return estimatedHeight
    }

    func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell,
                   forRowAt indexPath: IndexPath) {
        guard let cell = cell as? NativeLyricCell else { return }
        cancelAnimations(for: cell)
        if renderedLines.indices.contains(indexPath.row) {
            input?.rowGeometry.discardPosition(for: renderedLines[indexPath.row].id)
        }
    }

    func configure(_ cell: NativeLyricCell, at index: Int) {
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
            preservesMotion: translationAnimator != nil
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
        let viewportTop = cell.frame.minY - contentOffset.y - Self.viewportOverscan
        let fade = currentFade()
        let intersects = viewportTop + textHeight(of: cell) >= fade.topStart - NativeLyricCell.horizontalBleed
            && viewportTop <= fade.bottomEnd + NativeLyricCell.horizontalBleed
        cell.setContentHidden(!intersects)
        if intersects {
            cell.applyEdgeFade(
                fade.shifted(by: Self.viewportOverscan),
                viewportTop: viewportTop + Self.viewportOverscan,
                in: self, presentation: false
            )
        }
    }

    private func revealTranslations(_ showsTranslation: Bool, animated: Bool) {
        let anchor = translationAnchorRow()
        renderedShowsTranslation = showsTranslation
        holdsTranslationAnchor = anchor != nil

        guard animated else {
            let before = anchor.flatMap { rectForRow(at: IndexPath(row: $0, section: 0)).minY }
            UIView.performWithoutAnimation {
                for cell in visibleRows {
                    cell.updateShowsTranslation(showsTranslation, fadeIn: false)
                    cell.setNeedsLayout()
                    cell.layoutIfNeeded()
                }
                reloadData()
                layoutIfNeeded()
                holdTranslationAnchor(anchor, before: before)
            }
            return
        }

        // Capture every visible row's current visual screen Y before mutating layout.
        var oldScreenYByRow: [Int: CGFloat] = [:]
        var ghosts: [(row: Int, view: UIView)] = []
        for cell in visibleRows {
            guard let row = indexPath(for: cell)?.row else { continue }
            let presentationY = cell.layer.presentation()?.frame.minY ?? cell.frame.minY
            oldScreenYByRow[row] = presentationY - contentOffset.y
            if !showsTranslation, let ghost = cell.makeTranslationGhost(in: self) {
                addSubview(ghost)
                ghosts.append((row: row, view: ghost))
            }
        }
        let oldContentOffsetY = contentOffset.y
        let anchorOldScreenY = anchor.flatMap { oldScreenYByRow[$0] }
            ?? anchor.map { rectForRow(at: IndexPath(row: $0, section: 0)).minY - oldContentOffsetY }

        translationAnimator?.stopAnimation(false)

        // Commit the new row heights and anchor offset without animation so the active line
        // stays pinned at the exact same screen Y, then offset every other row back to its
        // previous screen Y using transforms.
        var deltaByRow: [Int: CGFloat] = [:]
        var updatedCells: [NativeLyricCell] = []
        UIView.performWithoutAnimation {
            for cell in visibleRows {
                cell.transform = .identity
                cell.updateShowsTranslation(showsTranslation, fadeIn: showsTranslation)
                cell.setNeedsLayout()
                cell.layoutIfNeeded()
            }
            // Recalculate table row heights synchronously with zero UITableView batch jitter.
            beginUpdates()
            endUpdates()
            layoutIfNeeded()

            if let anchor, let anchorOldScreenY {
                let anchorNewMinY = rectForRow(at: IndexPath(row: anchor, section: 0)).minY
                let targetOffsetY = anchorNewMinY - anchorOldScreenY
                if abs(targetOffsetY - contentOffset.y) > 0.25 {
                    contentOffset.y = targetOffsetY
                }
            }
            let offsetDelta = contentOffset.y - oldContentOffsetY

            // Re-pin any cell whose screen Y shifted (lines above/below the anchor).
            for cell in visibleRows {
                guard let row = indexPath(for: cell)?.row,
                      let oldScreenY = oldScreenYByRow[row] else { continue }
                let newScreenY = cell.frame.minY - contentOffset.y
                let startTy = oldScreenY - newScreenY
                deltaByRow[row] = startTy
                if abs(startTy) > 0.25 {
                    cell.transform = CGAffineTransform(translationX: 0, y: startTy)
                }
                updatedCells.append(cell)
            }
            // Shift each hide ghost by the same contentOffset delta so it stays pinned at its
            // exact pre-hide screen Y on frame 0 before sliding with its owning row.
            for item in ghosts {
                item.view.frame.origin.y += offsetDelta
            }
        }

        // Start fading in the newly revealed translations in lockstep with the row spring.
        if showsTranslation {
            for cell in updatedCells {
                cell.animateTranslationFadeIn(duration: 0.28)
            }
        } else if !ghosts.isEmpty {
            UIView.animate(
                withDuration: 0.16,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
            ) {
                for item in ghosts {
                    item.view.alpha = 0
                }
            } completion: { _ in
                for item in ghosts {
                    item.view.removeFromSuperview()
                }
            }
        }

        let spring = showsTranslation
            ? motion.supplementalTextShowSpring
            : motion.supplementalTextHideSpring
        let timing = UISpringTimingParameters(
            mass: CGFloat(spring.mass),
            stiffness: CGFloat(spring.stiffness),
            damping: CGFloat(spring.damping),
            initialVelocity: .zero
        )
        let animator = UIViewPropertyAnimator(duration: 0.5, timingParameters: timing)
        translationAnimator = animator
        animator.addAnimations { [weak self] in
            guard let self else { return }
            for cell in updatedCells {
                cell.transform = .identity
            }
            // Slide each fading ghost smoothly with its owning row if the row moves.
            for item in ghosts {
                if let startTy = deltaByRow[item.row], abs(startTy) > 0.25 {
                    item.view.transform = CGAffineTransform(translationX: 0, y: -startTy)
                }
            }
        }
        animator.addCompletion { [weak self] _ in
            guard let self, self.translationAnimator === animator else { return }
            self.translationAnimator = nil
            self.updateVisualGeometry(presentation: false)
        }
        animator.startAnimation()
    }

    private func translationAnchorRow() -> Int? {
        if !browsing, let anchor = layoutAnchorIndex(for: focusedIndex) { return anchor }
        return visibleRows.compactMap { indexPath(for: $0)?.row }.min()
    }

    private func holdTranslationAnchor(_ anchor: Int?, before: CGFloat?) {
        guard let anchor, let before else { return }
        let after = rectForRow(at: IndexPath(row: anchor, section: 0)).minY
        let delta = after - before
        guard abs(delta) > 0.5 else { return }
        contentOffset.y += delta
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
