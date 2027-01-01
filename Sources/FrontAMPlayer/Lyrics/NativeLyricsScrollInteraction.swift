// Adapted from MeloX AppleMusicLyricsView (GPL-3.0), commit
import SwiftUI
import UIKit

extension NativeLyricsScrollView {
    func currentFade() -> LyricsViewportFade {
        let bottom = fadeBottom
        let shownBottom = max(visualHeight - (input?.bottomOverlayHeight ?? 0), 1)
        return LyricsViewportFade(
            height: visualHeight,
            referenceHeight: bottom,
            shownReferenceHeight: shownBottom,
            topOverlayHeight: input?.topOverlayHeight ?? 0,
            isInterfaceHidden: false
        )
    }

    func updateFade(animated: Bool, interfaceHidden: Bool? = nil) {
        guard let input else { return }
        let hidden = interfaceHidden ?? input.isInterfaceHidden
        let height = hidden ? visualHeight
            : max(visualHeight - input.bottomOverlayHeight, 1)
        if animated, fadeAnimator != nil, let fadeTargetHeight, abs(fadeTargetHeight - height) < 0.5 {
            return
        }
        let current = fadeBottom
        fadeAnimator?.stopAnimation(true)
        fadeGuide.bounds.size.height = current
        if animated, abs(current - height) >= 0.5 {
            fadeTargetHeight = height
            fadePendingStartHeight = current
            pendingTransformsTimestamp = CACurrentMediaTime()
            let interfaceSpec = NowPlayingMotionSpec.appleMusic26.interface
            let duration = hidden ? interfaceSpec.coreHide.duration : interfaceSpec.coreShow.duration
            let spring = Spring.smooth(duration: duration)
            let timing = UISpringTimingParameters(
                mass: spring.mass,
                stiffness: spring.stiffness,
                damping: spring.damping,
                initialVelocity: .zero
            )
            let animator = UIViewPropertyAnimator(duration: spring.settlingDuration, timingParameters: timing)
            animator.addAnimations {
                self.fadeGuide.bounds.size.height = height
            }
            fadeAnimator = animator
            animator.addCompletion { [weak self] _ in
                self?.fadeAnimator = nil
                self?.fadeTargetHeight = nil
                self?.fadePendingStartHeight = nil
                self?.refreshVisualGeometry()
                self?.stopDisplayLinkIfIdle()
            }
            animator.startAnimation()
            schedulePendingTransformClear()
            startDisplayLink()
        } else {
            fadeAnimator = nil
            fadeTargetHeight = nil
            fadePendingStartHeight = nil
            schedulePendingTransformClear()
            fadeGuide.bounds.size.height = height
        }
    }

    func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(
            target: LyricsDisplayLinkTarget(owner: self),
            selector: #selector(LyricsDisplayLinkTarget.step(_:))
        )
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stopDisplayLinkIfIdle() {
        if animators.isEmpty && fadeAnimator == nil && scrollMotion == nil && translationOpacityMotion == nil {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    func handleDisplayLinkTick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if (!pendingStartTransforms.isEmpty || fadePendingStartHeight != nil),
           now - pendingTransformsTimestamp > 0.080 {
            pendingStartTransforms.removeAll()
            fadePendingStartHeight = nil
            cancelPendingTransformCommitObserver()
        }
        if scrollMotion != nil {
            stepScroll(timestamp: link.timestamp)
        }
        if translationOpacityMotion != nil {
            stepTranslationOpacityMotion(now: now)
        }
        refreshVisualGeometry()
    }

    @objc func refreshVisualGeometry() {
        updateVisualGeometry(presentation: !animators.isEmpty)
    }

    var fadeBottom: CGFloat {
        if let pending = fadePendingStartHeight {
            return pending
        }
        if fadeAnimator != nil, let presentation = fadeGuide.layer.presentation() {
            return presentation.bounds.height
        }
        return fadeGuide.bounds.height
    }

    func visualMinY(for cell: NativeLyricCell, presentation: Bool) -> CGFloat {
        if presentation && cell.isMoving {
            if let pending = pendingStartTransforms[ObjectIdentifier(cell)] {
                return cell.center.y - cell.bounds.height / 2 + pending.ty
            }
            if let delayedTy = unstartedDelayedRowTranslationY(for: cell) {
                return cell.center.y - cell.bounds.height / 2 + delayedTy
            }
            if let layerMinY = cell.layer.presentation()?.frame.minY {
                return layerMinY
            }
        }
        return cell.frame.minY
    }

    func updateVisualGeometry(presentation: Bool) {
        guard let input, input.isActive, visualHeight > 0, !positioning, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let fade = currentFade()
        let cells = visibleRows
        let lineHeight = LyricsFontMetrics.boldLineHeight(size: input.fontSize)
        let tableFade = fade.shifted(by: Self.viewportOverscan)
        for cell in cells {
            guard let row = indexPath(for: cell)?.row, renderedLines.indices.contains(row) else {
                if translationOpacityMotion == nil,
                   cell.appearance.rawTranslationOpacityMultiplier < 0.999 || cell.hasFadingOutTranslationOverflow {
                    cell.finishTranslationFade()
                }
                continue
            }
            if translationOpacityMotion == nil {
                reconcileSupplementalState(for: cell, at: row)
            }
            let id = renderedLines[row].id
            if isCollapsedInterludeRow(row) {
                cell.setContentHidden(true)
                input.rowGeometry.discardPosition(for: id)
                continue
            }
            let top = visualMinY(for: cell, presentation: presentation)
            let viewportTop = top - contentOffset.y - Self.viewportOverscan
            let bleed = NativeLyricCell.horizontalBleed
            var height = textHeight(of: cell)
            if cell.appearance.rawShowsTranslation,
               cell.appearance.rawTranslationOpacityMultiplier < 0.999,
               renderedLines.indices.contains(row) {
                let unrevealed = 1 - CGFloat(min(max(cell.appearance.rawTranslationOpacityMultiplier, 0), 1))
                height = max(1, height - estimatedTranslationExtraHeight(for: renderedLines[row]) * unrevealed)
            }
            let extraOverflow = cell.fadingTranslationOverflowHeight
            let intersectsFade = viewportTop + height + extraOverflow >= fade.topStart - bleed
                && viewportTop <= fade.bottomEnd + bleed
            if cell.isContentHidden == intersectsFade {
                cell.setContentHidden(!intersectsFade)
                if intersectsFade {
                    syncReadingMotion(for: cell)
                }
            }
            if intersectsFade {
                if !cell.appearance.rawFocused, !isInterludeRow(row) {
                    let radius = if let blurAnchor = layoutAnchorIndex(for: focusedIndex) {
                        motion.blurRadius(rowOffset: visualRowOffset(from: blurAnchor, to: row))
                    } else {
                        motion.blurRadius(
                            verticalDistance: Double(top - (contentOffset.y + Self.viewportOverscan + focusTop)),
                            lineHeight: Double(lineHeight)
                        )
                    }
                    if cell.appearance.rawDistanceBlurRadius != radius {
                        cell.appearance.distanceBlurRadius = radius
                    }
                }
                input.rowGeometry.record(
                    .init(height: height, top: viewportTop), for: id
                )
                let pendingTy = pendingStartTransforms[ObjectIdentifier(cell)]?.ty
                    ?? (presentation && cell.isMoving ? unstartedDelayedRowTranslationY(for: cell) : nil)
                cell.applyEdgeFade(
                    tableFade, viewportTop: viewportTop + Self.viewportOverscan,
                    in: self, presentation: presentation, pendingOffsetY: pendingTy
                )
            } else {
                input.rowGeometry.discardPosition(for: id)
            }
        }
    }

    func correctSettledFocusIfNeeded() {
        guard let input, input.isActive, !browsing, !input.isScrubbing, scrollMotion == nil,
              animators.isEmpty,
              !isRunningTranslationSpring,
              translationOpacityMotion == nil,
              !holdsTranslationAnchor,
              let index = layoutAnchorIndex(for: focusedIndex) else { return }
        let id = renderedLines[index].id
        let cell = displayedCell(forRow: index)
        let height = cell.map(textHeight(of:)) ?? input.rowGeometry.height(for: id)
        let focus = focusTop(forActiveID: id, rowHeight: height)
        let topInset = max(focus, motion.firstLineStartOffset) + Self.viewportOverscan
        let maxOffset = max(contentSize.height - bounds.height, 0)
        let rowTop: CGFloat
        if let cell {
            rowTop = modelTop(of: cell)
        } else if let (nearRow, nearCell) = nearestVisibleRow(to: index) {
            let heights = visibleRows.map(\.bounds.height)
            let average = max(heights.reduce(0, +) / CGFloat(max(heights.count, 1)), 1)
            rowTop = modelTop(of: nearCell) + CGFloat(index - nearRow) * average
        } else {
            rowTop = rectForRow(at: IndexPath(row: index, section: 0)).minY
        }
        let desired = rowTop - focus - Self.viewportOverscan
        let clamped = max(-topInset, min(desired, maxOffset))
        guard abs(clamped - contentOffset.y) > 0.5 else { return }
        positioning = true
        UIView.performWithoutAnimation {
            contentInset.top = topInset
            setContentOffset(CGPoint(x: 0, y: clamped), animated: false)
        }
        positioning = false
        input.rowGeometry.focus(on: id)
        updateVisualGeometry(presentation: false)
        setNeedsLayout()
    }

    func settleFocusAfterAnimationIfNeeded() {
        guard animators.isEmpty, !isRunningTranslationSpring, translationOpacityMotion == nil else { return }
        setNeedsLayout()
        layoutIfNeeded()
        correctSettledFocusIfNeeded()
    }

    func seek(_ index: Int) {
        guard let input, input.isActive, renderedLines.indices.contains(index) else { return }
        resumeTask?.cancel()
        visibility.end()
        endUserInteractionIfNeeded()
        needsFocus = false
        input.isInterfaceHidden = false
        let targetTime = renderedLines[index].time
        input.progressInteraction?.commitSeek(
            to: targetTime,
            preSeekLive: input.timelineAnchor.elapsed()
        )
        input.onSeek(targetTime)
        let animates = wasActive && !input.reducesMotion && lastVisualSize != .zero
        if bounds.width > 0, bounds.height > 0 {
            let currentRow = resolvedRowIndex(for: input.activeID)
            suppressedPreSeekActiveID = currentRow != index ? .some(input.activeID) : nil
            updateFade(animated: animates, interfaceHidden: false)
            align(to: index, cascade: animates, animated: animates,
                  spring: motion.lineChangeSpring, interfaceHidden: false,
                  appearanceAnimated: animates, endsBrowsing: true)
        } else {
            browsing = false
            suppressedPreSeekActiveID = nil
            needsFocus = true
            setNeedsLayout()
        }
    }

    func performSeek(row: Int) {
        seek(row)
    }

    var visibleLineIDs: [Int] {
        visibleRows.compactMap { cell in
            guard let row = indexPath(for: cell)?.row,
                  renderedLines.indices.contains(row) else { return nil }
            return renderedLines[row].id
        }
    }

    var renderedLineCount: Int { renderedLines.count }
    var interfaceFadeHeight: CGFloat { fadeBottom }
    var isInterfaceFadeAnimating: Bool { fadeAnimator != nil }
    var isScrollSpringAnimating: Bool { scrollMotion != nil }
    var isRowTransitionAnimating: Bool { !animators.isEmpty }

    func transitionViewportTop(forRow row: Int) -> CGFloat? {
        guard let cell = displayedCell(forRow: row) else { return nil }
        return cell.center.y - cell.bounds.height / 2 + cell.transform.ty
            - contentOffset.y - Self.viewportOverscan
    }

    func pendingTransitionViewportTop(forRow row: Int) -> CGFloat? {
        guard let cell = displayedCell(forRow: row),
              let transform = pendingStartTransforms[ObjectIdentifier(cell)] else { return nil }
        return cell.center.y - cell.bounds.height / 2 + transform.ty
            - contentOffset.y - Self.viewportOverscan
    }

    func rowDistanceBlurRadius(forRow row: Int) -> Double? {
        displayedCell(forRow: row)?.appearance.distanceBlurRadius
    }

    func isRowBrowsingAppearanceActive(forRow row: Int) -> Bool? {
        displayedCell(forRow: row)?.appearance.browsing
    }

    func isRowFocused(forRow row: Int) -> Bool? {
        displayedCell(forRow: row)?.appearance.focused
    }

    func presentationViewportTop(forRow row: Int) -> CGFloat? {
        guard let cell = displayedCell(forRow: row) else { return nil }
        return visualMinY(for: cell, presentation: !animators.isEmpty)
            - contentOffset.y - Self.viewportOverscan
    }

    var focusLineHeight: CGFloat {
        LyricsFontMetrics.boldLineHeight(size: input?.fontSize ?? 0)
    }

    var expandedInterludeRowIndex: Int? { expandedInterludeRow }

    private func settleRunningAnimationsForDrag() {
        if translationOpacityMotion?.readingSpring != nil {
            cancelTranslationOpacityMotion()
        }
        guard !animators.isEmpty else { return }
        freezeRows()
        UIView.performWithoutAnimation {
            for cell in visibleRows where cell.transform != .identity {
                cell.transform = .identity
            }
        }
        stopDisplayLinkIfIdle()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        scrollMotion = nil
        settleRunningAnimationsForDrag()
        stopDisplayLinkIfIdle()
        suppressedPreSeekActiveID = nil
        browsing = true
        resumeTask?.cancel()
        if !reportsUserInteraction {
            reportsUserInteraction = true
            onUserInteractionChange?(true)
        }
        visibility.begin(isInterfaceVisible: !(input?.isInterfaceHidden ?? false))
        previousOffset = contentOffset.y
        updateAppearances(activeIndex: focusedIndex, animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !positioning else { return }
        if isDragging || isDecelerating {
            if let visible = visibility.update(offsetDelta: contentOffset.y - previousOffset, hideThreshold: 120) {
                input?.isInterfaceHidden = !visible
            }
            previousOffset = contentOffset.y
        }
        setNeedsLayout()
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        guard !positioning else { return }
        if visibility.shouldRevealOnEndDragging(velocityY: velocity.y) {
            input?.isInterfaceHidden = false
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            endUserInteractionIfNeeded()
            stopDisplayLinkIfIdle()
            resumeFollowing()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        endUserInteractionIfNeeded()
        stopDisplayLinkIfIdle()
        resumeFollowing()
    }

    func endUserInteractionIfNeeded() {
        guard reportsUserInteraction else { return }
        reportsUserInteraction = false
        onUserInteractionChange?(false)
    }

    func isRowVisibleInViewport(_ row: Int) -> Bool {
        let fade = currentFade()
        if isCollapsedInterludeRow(row) {
            let rowRect = rectForRow(at: IndexPath(row: row, section: 0))
            let top = rowRect.minY - contentOffset.y - Self.viewportOverscan
            return top >= fade.topStart && top <= fade.bottomEnd
        }
        guard let cell = displayedCell(forRow: row) else { return false }
        let top = visualMinY(for: cell, presentation: !animators.isEmpty)
            - contentOffset.y - Self.viewportOverscan
        let height = textHeight(of: cell)
        return top + height > fade.topStart && top < fade.bottomEnd
    }

    private func resumeFollowing() {
        visibility.end()
        guard browsing, input?.isPlaying != false else { return }
        resumeTask?.cancel()
        resumeTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard let self, let input = self.input, input.isActive, input.isPlaying, self.browsing else { return }
            guard let activeRow = self.layoutAnchorIndex(
                      for: self.activeRowIndex(for: input.activeID, updatingSuppression: false)
                  ),
                  self.isRowVisibleInViewport(activeRow) else {
                return
            }
            self.suppressedPreSeekActiveID = nil
            self.browsing = false
            self.needsFocus = true
            self.update(input)
        }
    }

    func stop() {
        for cell in subviews.compactMap({ $0 as? NativeLyricCell }) {
            cell.appearance.isPageActive = false
            cell.appearance.exitTransition = nil
        }
        pendingAnimatedFocusCells.removeAllObjects()
        scrollMotion = nil
        resumeTask?.cancel()
        endUserInteractionIfNeeded()
        fadePendingStartHeight = nil
        fadeTargetHeight = nil
        freezeRows()
        cancelAllAnimations()
        fadeAnimator?.stopAnimation(true)
        fadeAnimator = nil
        displayLink?.invalidate()
        displayLink = nil
        visibility.end()
    }
}

@MainActor
private final class LyricsDisplayLinkTarget {
    private weak var owner: NativeLyricsScrollView?

    init(owner: NativeLyricsScrollView) {
        self.owner = owner
    }

    @objc func step(_ displayLink: CADisplayLink) {
        guard let owner else {
            displayLink.invalidate()
            return
        }
        owner.handleDisplayLinkTick(displayLink)
    }
}
