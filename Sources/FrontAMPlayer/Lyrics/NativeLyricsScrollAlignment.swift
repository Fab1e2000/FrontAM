// Adapted from MeloX AppleMusicLyricsView (GPL-3.0), commit
import SwiftUI
import UIKit

extension NativeLyricsScrollView {
    static let scrubbingSpring = Spring(stiffness: 676, damping: 52)
    static let longJumpSpring = Spring(duration: 0.55, bounce: 0)

    func activeRowIndex(for activeID: Int?, updatingSuppression: Bool) -> Int? {
        if let suppressed = suppressedPreSeekActiveID {
            if activeID != suppressed {
                if updatingSuppression { suppressedPreSeekActiveID = nil }
                return resolvedRowIndex(for: activeID)
            }
            return focusedIndex ?? resolvedRowIndex(for: activeID)
        }
        return resolvedRowIndex(for: activeID)
    }

    func resolvedRowIndex(for activeID: Int?) -> Int? {
        if let activeID { return lineIndices[activeID] }
        return renderedLines.first?.id == Self.introInterludeLineID ? 0 : nil
    }

    func targetOffset(for index: Int, activeID: Int? = nil,
                      interfaceHidden: Bool? = nil) -> CGFloat {
        guard renderedLines.indices.contains(index) else { return contentOffset.y }
        let focus = focusTop(forActiveID: activeID, interfaceHidden: interfaceHidden)
        let topInset = max(focus, motion.firstLineStartOffset) + Self.viewportOverscan
        let rowTop = rectForRow(at: IndexPath(row: index, section: 0)).minY
        return clampedOffset(rowTop - focus - Self.viewportOverscan, topInset: topInset)
    }

    func clampedOffset(_ offset: CGFloat, topInset: CGFloat) -> CGFloat {
        let maxOffset = max(contentSize.height - bounds.height, 0)
        return max(-topInset, min(offset, maxOffset))
    }

    private func materializeRow(_ index: Int, focus: CGFloat, topInset: CGFloat,
                                target: inout CGFloat) -> NativeLyricCell? {
        var cell = displayedCell(forRow: index)
        if cell == nil {
            scrollToRow(at: IndexPath(row: index, section: 0), at: .top, animated: false)
            setNeedsLayout()
            layoutIfNeeded()
            cell = displayedCell(forRow: index)
            target = contentOffset.y
        }
        var attempts = 0
        while cell == nil, attempts < 6 {
            guard let (nearRow, nearCell) = nearestVisibleRow(to: index) else { break }
            let heights = visibleRows.map(\.bounds.height)
            let average = max(heights.reduce(0, +) / CGFloat(max(heights.count, 1)), 1)
            let step = CGFloat(index - nearRow) * average
            let next = clampedOffset(
                modelTop(of: nearCell) + step - focus - Self.viewportOverscan,
                topInset: topInset
            )
            attempts += 1
            guard abs(next - target) > 0.5 else { break }
            target = next
            setContentOffset(CGPoint(x: 0, y: target), animated: false)
            setNeedsLayout()
            layoutIfNeeded()
            cell = displayedCell(forRow: index)
        }
        return cell
    }

    func nearestVisibleRow(to index: Int) -> (row: Int, cell: NativeLyricCell)? {
        var best: (row: Int, cell: NativeLyricCell)?
        for cell in visibleRows {
            guard let row = indexPath(for: cell)?.row else { continue }
            if best == nil || abs(row - index) < abs(best!.row - index) {
                best = (row, cell)
            }
        }
        return best
    }

    var focusTop: CGFloat {
        focusTop(forActiveID: input?.activeID)
    }

    func focusTop(forActiveID activeID: Int?, interfaceHidden: Bool? = nil,
                  rowHeight: CGFloat? = nil) -> CGFloat {
        guard let input else { return 0 }
        let effectiveHeight = max(visualHeight - input.topOverlayHeight, 1)
        let bottom = max(visualHeight - input.bottomOverlayHeight, 1)
        let shownVisible = max(bottom - input.topOverlayHeight, 1)
        let lineHeight = LyricsFontMetrics.boldLineHeight(size: input.fontSize)
        let height = rowHeight ?? activeRowHeight(for: activeID) ?? lineHeight
        if input.hasSeparateControls {
            // Keep the active text block centered on the player as controls fade.
            let center = effectiveHeight * NowPlayingColumns.lyricsMidpointFraction
            return input.topOverlayHeight + max(0, center - height / 2)
        }
        let preferredOffset = effectiveHeight * (motion.selectedLineTopRelativePercent / 100) - lineHeight / 2
        return input.topOverlayHeight + min(max(preferredOffset, shownVisible * 0.08),
                                            max(shownVisible * 0.08, shownVisible * 0.84 - height))
    }

    private func activeRowHeight(for activeID: Int?) -> CGFloat? {
        guard let activeID else { return nil }
        if let index = lineIndices[activeID] {
            if let cell = displayedCell(forRow: index) {
                return textHeight(of: cell)
            }
            if renderedLines.indices.contains(index) {
                return input?.rowGeometry.height(for: renderedLines[index].id)
            }
        }
        return input?.rowGeometry.height(for: activeID)
    }

    func textHeight(of cell: NativeLyricCell) -> CGFloat {
        max(cell.bounds.height - effectiveLineSpacing, 1)
    }

    func modelTop(of cell: UIView) -> CGFloat {
        cell.center.y - cell.bounds.height / 2
    }

    func visibleCell(forRow row: Int) -> NativeLyricCell? {
        guard renderedLines.indices.contains(row) else { return nil }
        return cellForRow(at: IndexPath(row: row, section: 0)) as? NativeLyricCell
    }

    func displayedCell(forRow row: Int) -> NativeLyricCell? {
        guard let cell = visibleCell(forRow: row) else { return nil }
        return visibleRows.contains { $0 === cell } ? cell : nil
    }

    func updateAppearances(activeIndex: Int?, animated: Bool) {
        guard let input else { return }
        let unblurred = browsing || input.isScrubbing
        for cell in visibleRows {
            guard let row = indexPath(for: cell)?.row else { continue }
            if isCollapsedInterludeRow(row) {
                pendingAnimatedFocusCells.remove(cell)
                continue
            }
            let appearance = cell.appearance
            let isInterlude = isInterludeRow(row)
            let desiredFocused = row == activeIndex
            let focused = (!isInterlude && animated && desiredFocused && pendingAnimatedFocusCells.contains(cell))
                ? false : desiredFocused
            if !desiredFocused || isInterlude {
                pendingAnimatedFocusCells.remove(cell)
            }
            let wasFocused = appearance.rawFocused
            let focusChanged = wasFocused != focused
            let browsingChanged = appearance.rawBrowsing != unblurred
            if focusChanged || browsingChanged {
                appearance.animated = animated && !isInterlude
            } else if !animated, !isRunningTranslationSpring, animators.isEmpty {
                appearance.animated = false
            }
            if focusChanged {
                if wasFocused, !focused,
                   appearance.animated,
                   !input.reducesMotion,
                   !unblurred,
                   input.isActive,
                   renderedLines.indices.contains(row),
                   let firstWord = renderedLines[row].words.first,
                   let lastWord = renderedLines[row].words.last,
                   motion.lineFinishProgressAnimationDuration > 0 {
                    let live = input.timelineAnchor.elapsed()
                    let nowTime = input.progressInteraction?.displayProgress(live: live) ?? live
                    if nowTime >= firstWord.start {
                        appearance.exitTransition = TimedLineExitTransition(
                            startedAt: ProcessInfo.processInfo.systemUptime,
                            duration: motion.lineFinishProgressAnimationDuration,
                            fromTime: nowTime,
                            toTime: max(nowTime, lastWord.end + 0.08)
                        )
                    } else {
                        appearance.exitTransition = nil
                    }
                } else if focused {
                    appearance.exitTransition = nil
                }
                appearance.focused = focused
            }
            if unblurred || input.reducesMotion || !input.isActive {
                if appearance.exitTransition != nil {
                    appearance.exitTransition = nil
                }
            }
            if browsingChanged { appearance.browsing = unblurred }
            if appearance.rawReducesMotion != input.reducesMotion {
                appearance.reducesMotion = input.reducesMotion
            }
            if appearance.rawIncreasedContrast != input.increasedContrast {
                appearance.increasedContrast = input.increasedContrast
            }
            if appearance.rawIsPageActive != input.isActive {
                appearance.isPageActive = input.isActive
            }
            if isInterlude {
                let interval = interludeIntervals[renderedLines[row].id]
                if appearance.rawInterludeInterval != interval {
                    appearance.interludeInterval = interval
                }
            }
            if isInterlude || !renderedLines[row].words.isEmpty {
                if (focused || appearance.exitTransition != nil),
                   appearance.rawTimelineAnchor != input.timelineAnchor {
                    appearance.timelineAnchor = input.timelineAnchor
                }
                appearance.progressInteraction = input.progressInteraction
            }
        }
    }

    private func schedulePendingFocusPromotion(expectedIndex: Int) {
        guard pendingAnimatedFocusCells.count > 0 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let input = self.input, input.isActive,
                  self.focusedIndex == expectedIndex else { return }
            let animated = !input.reducesMotion
            for cell in self.pendingAnimatedFocusCells.allObjects {
                guard self.indexPath(for: cell)?.row == expectedIndex else { continue }
                self.pendingAnimatedFocusCells.remove(cell)
                if cell.appearance.rawTimelineAnchor != input.timelineAnchor {
                    cell.appearance.timelineAnchor = input.timelineAnchor
                }
                cell.appearance.progressInteraction = input.progressInteraction
                cell.appearance.animated = animated
                if !cell.appearance.rawFocused {
                    cell.appearance.focused = true
                }
            }
        }
    }

    private func applyExpandedInterludeRow(_ nextExpandedRow: Int?) -> (previous: Int?, changed: Bool) {
        let previous = expandedInterludeRow
        guard previous != nextExpandedRow else { return (previous, false) }
        expandedInterludeRow = nextExpandedRow
        if let previous, let cell = displayedCell(forRow: previous) {
            configure(cell, at: previous)
        }
        if let nextExpandedRow, let cell = displayedCell(forRow: nextExpandedRow) {
            configure(cell, at: nextExpandedRow)
        }
        UIView.performWithoutAnimation {
            performBatchUpdates(nil)
        }
        return (previous, true)
    }

    private func rowHeightShift(forRow row: Int, previousExpanded: Int?, nextExpanded: Int?) -> CGFloat {
        var shift: CGFloat = 0
        if let previousExpanded, previousExpanded != nextExpanded, row > previousExpanded {
            shift -= expandedInterludeRowHeight
        }
        if let nextExpanded, nextExpanded != previousExpanded, row > nextExpanded {
            shift += expandedInterludeRowHeight
        }
        return shift
    }

    func followScrollTarget(to index: Int?, animated: Bool) {
        guard let anchorIndex = layoutAnchorIndex(for: index), input != nil else { return }
        if !animators.isEmpty || isRunningTranslationSpring || translationOpacityMotion != nil {
            freezeRows()
            cancelAllAnimations()
            stopDisplayLinkIfIdle()
        }
        let anchorID = renderedLines[anchorIndex].id
        focusedIndex = index
        hasAlignedLayout = true
        needsFocus = false
        let nextExpandedRow = desiredExpandedInterludeRow(for: index)
        if nextExpandedRow != expandedInterludeRow {
            let anchorShift = rowHeightShift(
                forRow: anchorIndex,
                previousExpanded: expandedInterludeRow,
                nextExpanded: nextExpandedRow
            )
            positioning = true
            _ = applyExpandedInterludeRow(nextExpandedRow)
            if abs(anchorShift) > 0.5, animated {
                let focus = focusTop(forActiveID: anchorID)
                let topInset = max(focus, motion.firstLineStartOffset) + Self.viewportOverscan
                let compensated = clampedOffset(contentOffset.y + anchorShift, topInset: topInset)
                setContentOffset(CGPoint(x: 0, y: compensated), animated: false)
            }
            positioning = false
        }
        let focus = focusTop(forActiveID: anchorID)
        let topInset = max(focus, motion.firstLineStartOffset) + Self.viewportOverscan
        if abs(contentInset.top - topInset) > 0.5 {
            contentInset.top = topInset
        }
        input?.rowGeometry.focus(on: anchorID)
        updateAppearances(activeIndex: index, animated: animated)
        if !animated {
            pendingAnimatedFocusCells.removeAllObjects()
            scrollMotion = nil
            let target = targetOffset(for: anchorIndex, activeID: anchorID)
            setContentOffset(CGPoint(x: 0, y: target), animated: false)
            refreshVisualGeometry()
            stopDisplayLinkIfIdle()
            return
        }
        startScroll(to: anchorIndex, spring: scrollMotion?.spring ?? Self.scrubbingSpring)
    }

    private func startScroll(to row: Int, spring: Spring) {
        if scrollMotion?.spring == spring {
            scrollMotion?.row = row
        } else {
            scrollMotion = ScrollMotion(row: row, spring: spring, timestamp: CACurrentMediaTime())
        }
        startDisplayLink()
    }

    func stepScroll(timestamp: CFTimeInterval) {
        guard var scroll = scrollMotion, renderedLines.indices.contains(scroll.row), let input, input.isActive else {
            scrollMotion = nil
            stopDisplayLinkIfIdle()
            return
        }
        let row = scroll.row
        let elapsed = min(max(timestamp - scroll.timestamp, 1.0 / 240.0), 1.0 / 20.0)
        scroll.timestamp = timestamp

        if focusedIndex == row, let cell = displayedCell(forRow: row), !cell.appearance.rawFocused,
           isRowVisibleInViewport(row) {
            pendingAnimatedFocusCells.remove(cell)
            if cell.appearance.rawTimelineAnchor != input.timelineAnchor {
                cell.appearance.timelineAnchor = input.timelineAnchor
            }
            cell.appearance.progressInteraction = input.progressInteraction
            cell.appearance.animated = !input.reducesMotion
            cell.appearance.focused = true
        }

        let activeID = renderedLines[row].id
        let focus = focusTop(forActiveID: activeID)
        let topInset = max(focus, motion.firstLineStartOffset) + Self.viewportOverscan
        if abs(contentInset.top - topInset) > 0.5 {
            contentInset.top = topInset
        }
        let target: CGFloat
        if let cell = displayedCell(forRow: row) {
            target = clampedOffset(modelTop(of: cell) - focus - Self.viewportOverscan, topInset: topInset)
        } else {
            target = targetOffset(for: row, activeID: activeID)
        }
        let offset = contentOffset.y
        let position = offset + scroll.offsetRemainder
        if abs(position - target) <= 0.5 && abs(scroll.velocity) <= 10.0 {
            setContentOffset(CGPoint(x: 0, y: target), animated: false)
            scroll.velocity = 0
            scroll.offsetRemainder = 0
            scrollMotion = input.isScrubbing ? scroll : nil
            if focusedIndex == row, let cell = displayedCell(forRow: row), !cell.appearance.rawFocused {
                if pendingAnimatedFocusCells.contains(cell) {
                    schedulePendingFocusPromotion(expectedIndex: row)
                } else {
                    if cell.appearance.rawTimelineAnchor != input.timelineAnchor {
                        cell.appearance.timelineAnchor = input.timelineAnchor
                    }
                    cell.appearance.progressInteraction = input.progressInteraction
                    cell.appearance.animated = !input.reducesMotion
                    cell.appearance.focused = true
                }
            }
            if !input.isScrubbing {
                stopDisplayLinkIfIdle()
                setNeedsLayout()
            }
            return
        }
        let next = scroll.spring.value(fromValue: position, toValue: target,
                                       initialVelocity: scroll.velocity, time: elapsed)
        scroll.velocity = scroll.spring.velocity(fromValue: position, toValue: target,
                                                  initialVelocity: scroll.velocity, time: elapsed)
        scrollMotion = scroll
        let nextOffset = clampedOffset(next, topInset: topInset)
        if abs(nextOffset - offset) > 0.01 {
            setContentOffset(CGPoint(x: 0, y: nextOffset), animated: false)
        }
        let remainder = nextOffset - contentOffset.y
        let pixel = 1 / max(traitCollection.displayScale, 1)
        scrollMotion?.offsetRemainder = abs(remainder) <= pixel ? remainder : 0
    }

    func captureInFlightRowSnapshots() -> [Int: InFlightRowSnapshot] {
        guard !animators.isEmpty else { return [:] }
        let captureTime = CACurrentMediaTime()
        var animationByCell: [ObjectIdentifier: RowAnimation] = [:]
        animationByCell.reserveCapacity(animators.count)
        for animation in animators.values {
            if let cell = animation.cell {
                animationByCell[ObjectIdentifier(cell)] = animation
            }
        }
        var snapshots: [Int: InFlightRowSnapshot] = [:]
        for cell in subviews.compactMap({ $0 as? NativeLyricCell }) {
            let cellKey = ObjectIdentifier(cell)
            guard let row = indexPath(for: cell)?.row,
                  !isCollapsedInterludeRow(row),
                  let anim = animationByCell[cellKey] else { continue }
            let destScreenY = modelTop(of: cell) - contentOffset.y
            let caAnim = (cell.layer.animationKeys() ?? [])
                .first(where: { $0.contains("transform") })
                .flatMap { cell.layer.animation(forKey: $0) }
            let tyAtCapture: CGFloat
            let velocityAtCapture: CGFloat
            let remainingDelay: TimeInterval

            if pendingStartTransforms[cellKey] == nil, let caAnim, caAnim.beginTime > 0 {
                let actualActiveStart = cell.layer.convertTime(caAnim.beginTime, to: nil)
                if captureTime < actualActiveStart {
                    tyAtCapture = anim.startTy
                    velocityAtCapture = 0
                    remainingDelay = actualActiveStart - captureTime
                } else {
                    let activeElapsed = captureTime - actualActiveStart
                    tyAtCapture = cell.layer.presentation()?.affineTransform().ty
                        ?? anim.spring.value(
                            fromValue: anim.startTy,
                            toValue: 0,
                            initialVelocity: anim.initialVelocity,
                            time: activeElapsed
                        )
                    velocityAtCapture = anim.spring.velocity(
                        fromValue: anim.startTy,
                        toValue: 0,
                        initialVelocity: anim.initialVelocity,
                        time: activeElapsed
                    )
                    remainingDelay = 0
                }
            } else {
                let scheduledActiveStart = anim.startTime + anim.delay
                if captureTime < scheduledActiveStart {
                    tyAtCapture = anim.startTy
                    velocityAtCapture = anim.delay > 0 ? 0 : anim.initialVelocity
                    remainingDelay = scheduledActiveStart - captureTime
                } else {
                    let activeElapsed = captureTime - scheduledActiveStart
                    tyAtCapture = anim.spring.value(
                        fromValue: anim.startTy,
                        toValue: 0,
                        initialVelocity: anim.initialVelocity,
                        time: activeElapsed
                    )
                    velocityAtCapture = anim.spring.velocity(
                        fromValue: anim.startTy,
                        toValue: 0,
                        initialVelocity: anim.initialVelocity,
                        time: activeElapsed
                    )
                    remainingDelay = 0
                }
            }

            snapshots[row] = InFlightRowSnapshot(
                destScreenY: destScreenY,
                spring: anim.spring,
                tyAtCapture: tyAtCapture,
                velocityAtCapture: velocityAtCapture,
                captureTime: captureTime,
                remainingDelayAtCapture: remainingDelay
            )
        }
        return snapshots
    }

    func align(to index: Int?, cascade: Bool, animated: Bool = false,
               spring: LyricPhysicalSpringParameters? = nil,
               interfaceHidden: Bool? = nil,
               appearanceAnimated: Bool = false,
               endsBrowsing: Bool = false) {
        guard let anchorIndex = layoutAnchorIndex(for: index), input != nil else { return }
        let inFlightByRow = captureInFlightRowSnapshots()
        let oldOffset = contentOffset.y
        var stationaryOldScreenTops: [Int: CGFloat] = [:]
        for cell in subviews.compactMap({ $0 as? NativeLyricCell }) {
            guard let row = indexPath(for: cell)?.row,
                  !isCollapsedInterludeRow(row),
                  inFlightByRow[row] == nil else { continue }
            stationaryOldScreenTops[row] = modelTop(of: cell) + cell.transform.ty - oldOffset
        }
        if isRunningTranslationSpring || translationOpacityMotion != nil {
            cancelAllAnimations()
            stopDisplayLinkIfIdle()
        }
        freezeRows()
        let anchorID = renderedLines[anchorIndex].id
        let estimatedFocus = focusTop(forActiveID: anchorID, interfaceHidden: interfaceHidden)
        let estimatedTarget = targetOffset(for: anchorIndex, activeID: anchorID, interfaceHidden: interfaceHidden)
        let wantsAnimation = cascade || animated
        let scrollsWholeList = wantsAnimation
            && (scrollMotion != nil || abs(estimatedTarget - oldOffset) > visualHeight)
        if focusedIndex != index { holdsTranslationAnchor = false }
        focusedIndex = index
        hasAlignedLayout = true
        needsFocus = false

        positioning = true
        deferringFocusAppearance = appearanceAnimated && !scrollsWholeList
        let nextExpandedRow = desiredExpandedInterludeRow(for: index)
        let (previousExpandedRow, expandedRowChanged) = applyExpandedInterludeRow(nextExpandedRow)
        var focus: CGFloat = expandedRowChanged
            ? focusTop(forActiveID: anchorID, interfaceHidden: interfaceHidden)
            : estimatedFocus
        if scrollsWholeList {
            UIView.performWithoutAnimation {
                for cell in visibleRows where cell.transform != .identity { cell.transform = .identity }
            }
            if endsBrowsing { browsing = false }
            input?.rowGeometry.focus(on: anchorID)
            updateAppearances(activeIndex: index, animated: appearanceAnimated)
            contentInset.top = max(focus, motion.firstLineStartOffset) + Self.viewportOverscan
            startScroll(to: anchorIndex, spring: Self.longJumpSpring)
            positioning = false
            setNeedsLayout()
            return
        }
        if scrollMotion != nil {
            scrollMotion = nil
            stopDisplayLinkIfIdle()
        }
        var topInset: CGFloat = max(focus, motion.firstLineStartOffset) + Self.viewportOverscan
        var target: CGFloat = expandedRowChanged
            ? targetOffset(for: anchorIndex, activeID: anchorID, interfaceHidden: interfaceHidden)
            : estimatedTarget
        contentInset.top = topInset
        setContentOffset(CGPoint(x: 0, y: target), animated: false)
        setNeedsLayout()
        layoutIfNeeded()

        if let cell = materializeRow(anchorIndex, focus: focus, topInset: topInset, target: &target) {
            convergeMeasuredTarget(for: cell, activeID: anchorID, interfaceHidden: interfaceHidden,
                                   focus: &focus, topInset: &topInset, target: &target)
        }

        positioning = false
        setNeedsLayout()
        layoutIfNeeded()
        if let cell = displayedCell(forRow: anchorIndex) {
            positioning = true
            convergeMeasuredTarget(for: cell, activeID: anchorID, interfaceHidden: interfaceHidden,
                                   focus: &focus, topInset: &topInset, target: &target)
        }
        target = contentOffset.y
        positioning = true
        let handoffTime = CACurrentMediaTime()
        var oldScreenTops = stationaryOldScreenTops
        var velocityByRow: [Int: CGFloat] = [:]
        if wantsAnimation && !scrollsWholeList {
            for (row, snapshot) in inFlightByRow {
                let state = snapshot.state(at: handoffTime)
                oldScreenTops[row] = state.screenY
                velocityByRow[row] = state.velocity
            }
        }
        let delta = target - oldOffset
        let cells = visibleRows
        var anyCellDisplaced = false
        UIView.performWithoutAnimation {
            for cell in cells {
                guard wantsAnimation, let row = indexPath(for: cell)?.row, !isCollapsedInterludeRow(row) else {
                    cell.transform = .identity
                    continue
                }
                if expandedRowChanged, row == nextExpandedRow {
                    cell.transform = .identity
                    continue
                }
                let startTy: CGFloat
                if let oldScreenTop = oldScreenTops[row] {
                    let newScreenTop = modelTop(of: cell) - target
                    startTy = oldScreenTop - newScreenTop
                } else {
                    let shift = rowHeightShift(
                        forRow: row,
                        previousExpanded: previousExpandedRow,
                        nextExpanded: nextExpandedRow
                    )
                    startTy = delta - shift
                }
                if abs(startTy) >= 0.5 {
                    cell.transform = CGAffineTransform(translationX: 0, y: startTy)
                    anyCellDisplaced = true
                } else {
                    cell.transform = .identity
                }
            }
        }
        let animates = wantsAnimation && anyCellDisplaced
        positioning = false
        deferringFocusAppearance = false
        if endsBrowsing { browsing = false }
        input?.rowGeometry.focus(on: anchorID)
        updateAppearances(activeIndex: index, animated: appearanceAnimated)
        if appearanceAnimated, let index {
            schedulePendingFocusPromotion(expectedIndex: index)
        }
        updateVisualGeometry(presentation: animates)
        guard animates else {
            setNeedsLayout()
            return
        }
        let timingSpring = spring ?? motion.lineChangeSpring
        let analyticalSpring = Spring(
            mass: Double(timingSpring.mass),
            stiffness: Double(timingSpring.stiffness),
            damping: Double(timingSpring.damping)
        )
        var animatedEntries: [(cell: NativeLyricCell, row: Int)] = []
        animatedEntries.reserveCapacity(cells.count)
        for cell in cells {
            guard let row = indexPath(for: cell)?.row,
                  !isCollapsedInterludeRow(row),
                  abs(cell.transform.ty) >= 0.5 else {
                cell.transform = .identity
                continue
            }
            let destination = cell.center.y - cell.bounds.height / 2 - target - Self.viewportOverscan
            let current = destination + cell.transform.ty
            guard max(current, destination) + cell.bounds.height > -NativeLyricCell.horizontalBleed,
                  min(current, destination) < visualHeight + NativeLyricCell.horizontalBleed else {
                cell.transform = .identity
                continue
            }
            animatedEntries.append((cell, row))
        }
        guard !animatedEntries.isEmpty else {
            setNeedsLayout()
            return
        }
        let fade = currentFade()
        let visibleFadeRows = animatedEntries.compactMap { entry -> Int? in
            let top = entry.cell.center.y - entry.cell.bounds.height / 2 + entry.cell.transform.ty
                - target - Self.viewportOverscan
            let height = textHeight(of: entry.cell)
            return (top + height > fade.topStart && top < fade.bottomEnd) ? entry.row : nil
        }
        let movingUp: Bool = if abs(delta) >= 0.5 {
            delta >= 0
        } else {
            (animatedEntries.first?.cell.transform.ty ?? 0) >= 0
        }
        let cascadeAnchorRow: Int = if movingUp {
            visibleFadeRows.min() ?? animatedEntries.map(\.row).min() ?? anchorIndex
        } else {
            min(visibleFadeRows.max() ?? animatedEntries.map(\.row).max() ?? anchorIndex, anchorIndex + 2)
        }
        let stepDelay: TimeInterval = movingUp ? motion.cascadeDelay : 0.035
        let maxCascadeDelay: TimeInterval = movingUp ? 0.30 : 0.14
        var createdAnimator = false
        pendingTransformsTimestamp = handoffTime
        for (cell, row) in animatedEntries {
            let cellKey = ObjectIdentifier(cell)
            let startTy = cell.transform.ty
            let vy = velocityByRow[row] ?? 0
            let hasInFlightVelocity = abs(vy) > 15
            let unitVy: CGFloat = abs(startTy) > 1 ? min(max(-vy / startTy, -24), 24) : 0
            let offset = visualRowOffset(from: cascadeAnchorRow, to: row)
            let rank = movingUp ? max(offset, 0) : max(-offset, 0)
            let delay = (cascade && !hasInFlightVelocity)
                ? min(Double(rank) * stepDelay, maxCascadeDelay) : 0
            pendingStartTransforms[cellKey] = cell.transform
            let animator = UIViewPropertyAnimator(duration: motion.lineChangeDuration, timingParameters:
                UISpringTimingParameters(mass: timingSpring.mass, stiffness: timingSpring.stiffness,
                                         damping: timingSpring.damping,
                                         initialVelocity: CGVector(dx: 0, dy: unitVy)))
            let id = UUID()
            animators[id] = RowAnimation(
                cell: cell,
                animator: animator,
                spring: analyticalSpring,
                startTy: startTy,
                initialVelocity: delay == 0 ? vy : 0,
                startTime: handoffTime,
                delay: delay
            )
            createdAnimator = true
            cell.isMoving = true
            animator.addAnimations { [weak cell] in cell?.transform = .identity }
            animator.addCompletion { [weak self, weak cell] _ in
                cell?.isMoving = false
                self?.animators.removeValue(forKey: id)
                self?.refreshVisualGeometry()
                self?.stopDisplayLinkIfIdle()
                self?.settleFocusAfterAnimationIfNeeded()
            }
            animator.startAnimation(afterDelay: delay)
            if delay == 0 {
                applyLayerInitialVelocity(unitVy, to: cell.layer)
            }
        }
        if createdAnimator {
            schedulePendingTransformClear()
            startDisplayLink()
        }
        updateVisualGeometry(presentation: createdAnimator)
        setNeedsLayout()
    }

    private func convergeMeasuredTarget(for cell: NativeLyricCell, activeID: Int,
                                        interfaceHidden: Bool?, focus: inout CGFloat,
                                        topInset: inout CGFloat, target: inout CGFloat) {
        for _ in 0..<4 {
            let height = textHeight(of: cell)
            let measuredFocus = focusTop(forActiveID: activeID, interfaceHidden: interfaceHidden,
                                         rowHeight: height)
            let measuredTopInset = max(measuredFocus, motion.firstLineStartOffset)
                + Self.viewportOverscan
            let desired = modelTop(of: cell) - measuredFocus - Self.viewportOverscan
            let clamped = clampedOffset(desired, topInset: measuredTopInset)
            let insetDelta = abs(measuredTopInset - contentInset.top)
            let offsetDelta = abs(clamped - contentOffset.y)
            focus = measuredFocus
            topInset = measuredTopInset
            target = clamped
            guard insetDelta > 0.5 || offsetDelta > 0.5 else { break }
            contentInset.top = topInset
            setContentOffset(CGPoint(x: 0, y: target), animated: false)
            setNeedsLayout()
            layoutIfNeeded()
        }
    }

    func freezeRows() {
        let preCommit = pendingStartTransforms
        let snapshots = captureInFlightRowSnapshots()
        pendingStartTransforms.removeAll()
        schedulePendingTransformClear()
        isRunningTranslationSpring = false
        guard !animators.isEmpty else { return }
        let now = CACurrentMediaTime()
        let cells = subviews.compactMap { $0 as? NativeLyricCell }
        let transforms: [CGAffineTransform] = cells.map { cell in
            let key = ObjectIdentifier(cell)
            if let row = indexPath(for: cell)?.row, let snapshot = snapshots[row] {
                let liveScreenY = snapshot.state(at: now).screenY
                let destScreenY = modelTop(of: cell) - contentOffset.y
                return CGAffineTransform(translationX: 0, y: liveScreenY - destScreenY)
            }
            return preCommit[key]
                ?? cell.layer.presentation()?.affineTransform()
                ?? cell.transform
        }
        for animation in animators.values { animation.animator.stopAnimation(true) }
        animators.removeAll()
        UIView.performWithoutAnimation {
            for (cell, transform) in zip(cells, transforms) {
                for key in cell.layer.animationKeys() ?? [] where key.contains("transform") {
                    cell.layer.removeAnimation(forKey: key)
                }
                cell.isMoving = false
                cell.transform = transform
            }
        }
    }

    func unstartedDelayedRowTranslationY(
        for cell: NativeLyricCell,
        now: CFTimeInterval = CACurrentMediaTime()
    ) -> CGFloat? {
        guard !animators.isEmpty else { return nil }
        guard let animation = animators.values.first(where: { $0.cell === cell }),
              animation.delay > 0,
              abs(animation.startTy) >= 0.5 else {
            return nil
        }
        let activeStart = animation.startTime + animation.delay
        if now < activeStart {
            return animation.startTy
        }
        if now < activeStart + 0.030 {
            let presentedTy = cell.layer.presentation()?.affineTransform().ty ?? 0
            if abs(presentedTy) < 0.05 {
                return animation.startTy
            }
        }
        return nil
    }

    func cancelAnimations(for cell: NativeLyricCell?) {
        guard let cell else { return }
        let key = ObjectIdentifier(cell)
        let matching = animators.filter { $0.value.cell === cell }
        for (id, animation) in matching {
            animation.animator.stopAnimation(true)
            animators.removeValue(forKey: id)
        }
        for animKey in cell.layer.animationKeys() ?? [] where animKey.contains("transform") {
            cell.layer.removeAnimation(forKey: animKey)
        }
        pendingStartTransforms.removeValue(forKey: key)
        translationOpacityMotion?.cells.remove(cell)
        translationOpacityMotion?.readingDisplacements.removeValue(forKey: key)
        translationOpacityMotion?.readingOffsets.removeValue(forKey: key)
        translationOpacityMotion?.startOpacities.removeValue(forKey: key)
        cell.isMoving = false
        cell.transform = .identity
        let hasReadingDisplacements = !(translationOpacityMotion?.readingDisplacements.isEmpty ?? true)
        if animators.isEmpty && !hasReadingDisplacements {
            isRunningTranslationSpring = false
            stopDisplayLinkIfIdle()
        }
    }

    func cancelAllAnimations() {
        cancelTranslationOpacityMotion()
        isRunningTranslationSpring = false
        for animation in animators.values { animation.animator.stopAnimation(true) }
        animators.removeAll()
        pendingStartTransforms.removeAll()
        for cell in subviews.compactMap({ $0 as? NativeLyricCell }) {
            for animKey in cell.layer.animationKeys() ?? [] where animKey.contains("transform") {
                cell.layer.removeAnimation(forKey: animKey)
            }
            cell.isMoving = false
            cell.transform = .identity
            cell.finishTranslationFade()
        }
    }

    func schedulePendingTransformClear() {
        guard !pendingStartTransforms.isEmpty || fadePendingStartHeight != nil else {
            cancelPendingTransformCommitObserver()
            return
        }
        guard pendingTransformCommitObserver == nil else { return }
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
            false,
            CFIndex.max
        ) { [weak self] _, _ in
            self?.pendingTransformCommitObserver = nil
            self?.pendingStartTransforms.removeAll()
            self?.fadePendingStartHeight = nil
        }
        pendingTransformCommitObserver = observer
        if let observer {
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
    }

    func cancelPendingTransformCommitObserver() {
        guard let observer = pendingTransformCommitObserver else { return }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        pendingTransformCommitObserver = nil
    }
}
