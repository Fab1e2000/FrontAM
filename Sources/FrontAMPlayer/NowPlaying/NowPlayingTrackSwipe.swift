import SwiftUI
import UIKit

public enum PlayerTrackSwipeGestureRole: Sendable {
    case highlight
    case yieldsToTrackSwipe
}

private struct PlayerTrackSwipeGestureRoleKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable (UIGestureRecognizer) -> PlayerTrackSwipeGestureRole? = { _ in nil }
}

extension EnvironmentValues {
    public var playerTrackSwipeGestureRole: @MainActor @Sendable (UIGestureRecognizer) -> PlayerTrackSwipeGestureRole? {
        get { self[PlayerTrackSwipeGestureRoleKey.self] }
        set { self[PlayerTrackSwipeGestureRoleKey.self] = newValue }
    }

    @Entry var nowPlayingTrackSwipeController: TrackSwipeController? = nil
    @Entry var nowPlayingVibrantDeferBlendMode: Bool = false
}

struct TrackSwipeThresholds: Equatable, Sendable {
    let commitFraction: CGFloat
    let hapticRearmFraction: CGFloat
    let commitVelocity: CGFloat
    let minimumFlickDistance: CGFloat

    static let compact = Self(
        commitFraction: 0.30,
        hapticRearmFraction: 0.22,
        commitVelocity: 600,
        minimumFlickDistance: 0
    )

    static let fullScreen = Self(
        commitFraction: 0.58,
        hapticRearmFraction: 0.49,
        commitVelocity: 1400,
        minimumFlickDistance: 88
    )

    static func fullScreenTriggerDistance(viewportWidth: CGFloat) -> CGFloat {
        min(max(viewportWidth, 240) * 0.72, 200)
    }

    static func fullScreenVisualGain(slotDistance: CGFloat, triggerDistance: CGFloat) -> CGFloat {
        guard triggerDistance > 1 else { return 1 }
        return (max(slotDistance, 1) * fullScreen.commitFraction) / triggerDistance
    }
}

struct LandscapeSongHeaderLayout {
    let collapseDistance: CGFloat
    let titleY: CGFloat
    let opacity: CGFloat
    let queueBottom: CGFloat

    static let queueTop: CGFloat = 44

    init(page: NowPlayingPage, height: CGFloat, rawPoints: CGFloat) {
        let rows = LandscapePlayerRows(height: height)
        collapseDistance = max(0, rows.lyricsTop - Self.queueTop)
        let travel = page == .queue ? min(collapseDistance, -rawPoints) : 0
        titleY = height * (page == .artwork ? 0.245 : 0.185) - travel
        queueBottom = rows.contentBottom
        opacity = page == .queue ? max(0, min(1, 1 - travel / 44, (queueBottom - titleY - 22) / 32)) : 1
    }

    func visibleFrame(minX: CGFloat, size: CGSize) -> CGRect? {
        guard opacity > 0, size.width > 1, size.height > 0 else { return nil }
        let frame = CGRect(x: minX, y: titleY - size.height / 2, width: size.width, height: size.height)
        return frame.intersection(CGRect(x: minX, y: 0, width: size.width, height: queueBottom))
    }
}

struct NowPlayingTrackSwipeHitPolicy: Equatable, Sendable {
    enum Mode: Equatable, Sendable {
        case portrait(contentMinX: CGFloat, contentMaxX: CGFloat, progressTopY: CGFloat, compactHeaderFrame: CGRect?)
        case padSplit(controlsMinX: CGFloat, controlsMaxX: CGFloat, progressTopY: CGFloat, sidePanelMinX: CGFloat)
        case landscapeColumns(artworkMaxX: CGFloat, controlsMinX: CGFloat, progressTopY: CGFloat, compactHeaderFrame: CGRect?)
    }

    let page: NowPlayingPage
    let mode: Mode

    var dismissalFrame: CGRect = .null

    @MainActor
    static func portraitHeader(
        page: NowPlayingPage, contentMinX: CGFloat, size: CGSize,
        queue: QueueHeaderOffset, layout: ReferenceNowPlayingLayout, progressTop: CGFloat
    ) -> CGRect? {
        guard page != .artwork, size.width > 1, size.height > 0 else { return nil }
        let isQueue = page == .queue
        guard !isQueue || !queue.isArtworkOffscreen else { return nil }
        let origin = NowPlayingDismissalHandleLayout.height
        let side = NowPlayingSongHeader.referenceHeight
        let top = origin + NowPlayingSongHeader.sharedTopInset + (isQueue ? queue.rawPoints : 0)
        let title = CGRect(x: contentMinX + side + 12, y: top + max(0, (side - size.height) / 2),
                           width: size.width, height: size.height)
        guard isQueue else { return title }
        // The queue viewport starts above the page by 'lift', just like QueueArtworkScrollMask.
        let maskTop = origin - NowPlayingSongHeader.lift
        let height = queue.viewportHeight > 0 ? queue.viewportHeight - NowPlayingSongHeader.lift : progressTop
        let bottom = min(progressTop, origin + layout.visiblePageHeight(height))
        return title.intersection(CGRect(x: title.minX, y: maskTop, width: title.width, height: max(0, bottom - maskTop)))
    }

    func allowsCompactHeaderTouch(at point: CGPoint) -> Bool {
        guard page != .artwork, !dismissalFrame.contains(point) else { return false }
        switch mode {
        case let .portrait(_, _, _, frame), let .landscapeColumns(_, _, _, frame):
            return frame?.contains(point) == true
        case .padSplit:
            return false
        }
    }

    func allowsTouch(at point: CGPoint) -> Bool {
        guard !dismissalFrame.contains(point) else { return false }
        if allowsCompactHeaderTouch(at: point) { return true }
        switch mode {
        case let .portrait(contentMinX, contentMaxX, progressTopY, _):
            let isInSideMargin = point.x < contentMinX || point.x > contentMaxX
            switch page {
            case .artwork:
                return point.y < progressTopY || isInSideMargin
            case .lyrics:
                return isInSideMargin
            case .queue:
                return point.y >= progressTopY && isInSideMargin
            }

        case let .padSplit(controlsMinX, controlsMaxX, progressTopY, sidePanelMinX):
            if point.x >= sidePanelMinX {
                return false
            }
            let isInSideMargin = point.x < controlsMinX || point.x > controlsMaxX
            return point.y < progressTopY || isInSideMargin

        case let .landscapeColumns(artworkMaxX, controlsMinX, progressTopY, _):
            if point.x <= artworkMaxX {
                return true
            }
            if page == .artwork {
                return point.x < controlsMinX || point.y < progressTopY
            }
            return point.x < controlsMinX
        }
    }

    enum Target { case header, surface }

    @MainActor
    func target(at point: CGPoint, view: UIView?) -> Target? {
        guard allowsTouch(at: point) else { return nil }
        if allowsCompactHeaderTouch(at: point) {
            return Self.isSliderTouchView(view) ? nil : .header
        }
        return Self.isExcludedTouchView(view) ? nil : .surface
    }

    @MainActor
    static func isSliderTouchView(_ view: UIView?) -> Bool {
        var current = view
        while let candidate = current {
            if candidate is NowPlayingScrubbingSlider
                || candidate is AlignedSystemVolumeView
                || candidate is UISlider {
                return true
            }
            current = candidate.superview
        }
        return false
    }

    @MainActor
    static func isExcludedTouchView(_ view: UIView?) -> Bool {
        var current = view
        while let candidate = current {
            if candidate is NowPlayingScrubbingSlider
                || candidate is AlignedSystemVolumeView
                || candidate is UISlider
                || candidate is NowPlayingQueueList.OverflowContainer
                || candidate is NowPlayingQueueList.EdgeFadedCollectionView
                || candidate is NativeLyricsViewportView
                || candidate is NativeLyricsScrollView
                || candidate is UIScrollView {
                return true
            }
            current = candidate.superview
        }
        return false
    }
}

@Observable @MainActor
final class TrackSwipeOffsetModel {
    var value: CGFloat = 0
    var edgeStrength: Double = 0
}

struct TrackSwipeVibrantEdge: Equatable {
    let motion: TrackSwipeOffsetModel
    let baseOffset: CGFloat
    let isPinned: Bool
    let isActive: Bool
    let slotWidth: CGFloat
    let insets: TrackSwipeViewportInsets

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.motion === rhs.motion &&
        lhs.baseOffset == rhs.baseOffset &&
        lhs.isPinned == rhs.isPinned &&
        lhs.isActive == rhs.isActive &&
        lhs.slotWidth == rhs.slotWidth &&
        lhs.insets == rhs.insets
    }
}

private struct TrackSwipeVibrantEdgeKey: EnvironmentKey {
    static let defaultValue: TrackSwipeVibrantEdge? = nil
}

extension EnvironmentValues {
    var trackSwipeVibrantEdge: TrackSwipeVibrantEdge? {
        get { self[TrackSwipeVibrantEdgeKey.self] }
        set { self[TrackSwipeVibrantEdgeKey.self] = newValue }
    }
}

struct TrackSwipeViewportInsets: Equatable {
    var leadingBleed: CGFloat = 0
    var trailingBleed: CGFloat = 0
    var leadingFade: CGFloat = 14
    var trailingFade: CGFloat = 14
    var fadesOnlyWhenSliding: Bool = false

    static let header = TrackSwipeViewportInsets(
        leadingBleed: 12,
        trailingBleed: 12,
        leadingFade: 12,
        trailingFade: 12,
        fadesOnlyWhenSliding: false
    )

    static let miniPlayer = TrackSwipeViewportInsets(
        leadingBleed: 8,
        trailingBleed: 0,
        leadingFade: 8,
        trailingFade: 14,
        fadesOnlyWhenSliding: true
    )
}

@Observable @MainActor
final class TrackSwipeController {
    static let spring = Spring(duration: 0.22, bounce: 0.26)
    static let maxSpringVelocity: CGFloat = 700
    private static let rubberBandLimit: CGFloat = 0.45
    static let thresholdFraction: CGFloat = TrackSwipeThresholds.compact.commitFraction
    static let hapticRearmFraction: CGFloat = TrackSwipeThresholds.compact.hapticRearmFraction
    static let thresholdVelocity: CGFloat = TrackSwipeThresholds.compact.commitVelocity

    @ObservationIgnored let thresholds: TrackSwipeThresholds

    init(thresholds: TrackSwipeThresholds = .compact) {
        self.thresholds = thresholds
    }

    private struct Drag {
        let distance: CGFloat
        let trigger: CGFloat
        let gain: CGFloat
        let base: CGFloat
    }

    private var drag: Drag?
    var isDragging: Bool { drag != nil }
    var isSettling = false
    var currentStep = 0

    private(set) var exitingSlot: (step: Int, track: PlayerTrack)?
    private(set) var pinnedArtistDuringTransition: String?
    private(set) var offsetSign = 0
    private(set) var showsPreviousSlot = false
    private(set) var showsNextSlot = false
    private(set) var allowsOppositePreviousSlot = true
    private(set) var allowsOppositeNextSlot = true

    @ObservationIgnored let motion = TrackSwipeOffsetModel()
    @ObservationIgnored private var rawDragOffset: CGFloat = 0
    @ObservationIgnored private var springStartOffset: CGFloat = 0
    @ObservationIgnored private var springVelocity: CGFloat = 0
    @ObservationIgnored private var springStartDate: Date = .now
    @ObservationIgnored private var springSettlingDuration: TimeInterval = 0.05
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var lastTrackKey: String?
    @ObservationIgnored private var hapticArmedDirection = 0

    @ObservationIgnored private(set) var activeDistance: CGFloat?
    @ObservationIgnored private(set) var titleSize = CGSize.zero
    @ObservationIgnored var dismissalFrame = CGRect.null
    @ObservationIgnored var landscapeHeight: CGFloat?
    @ObservationIgnored var progressTopY: CGFloat?
    @ObservationIgnored weak var rootPan: UIPanGestureRecognizer?

    func recordTitle(size: CGSize, pageDistance: CGFloat?) {
        if size.width > 1, size.height > 0 { titleSize = size }
        guard size.width > 1 || pageDistance != nil else { return }
        let distance = pageDistance ?? (size.width + Self.slotSpacing)
        if distance.isFinite, distance > 1 { activeDistance = distance }
    }

    static let slotSpacing: CGFloat = 24
    var draggingDistance: CGFloat? { drag?.distance }

    func viewportChanged(from old: CGSize, to new: CGSize) {
        if abs(old.width - new.width) > 1 || abs(old.height - new.height) > 1 {
            cancelMotion()
        }
    }

    @ObservationIgnored var feedbackHandler: () -> Void = { ReferenceTrackSwipeFeedback.selection() }
    @ObservationIgnored var prepareFeedbackHandler: () -> Void = { ReferenceTrackSwipeFeedback.prepare() }
    // A supplied clock is advanced by the caller through stepSpringFrame(at:).
    @ObservationIgnored var nowProvider: (() -> Date)?

    var dragOffset: CGFloat {
        get { rawDragOffset }
        set {
            rawDragOffset = newValue
            updateMotionOutput(offset: newValue)
        }
    }

    var isActive: Bool { isDragging || isSettling }

    func syncTrack(song: PlayerTrack, queueIndex: Int) {
        let key = "\(queueIndex):\(song.id)"
        guard let lastTrackKey else {
            self.lastTrackKey = key
            return
        }
        guard key != lastTrackKey else { return }
        self.lastTrackKey = key
        cancelMotion()
    }

    func currentOffset(at date: Date) -> CGFloat {
        if isDragging { return rawDragOffset }
        guard isSettling else { return 0 }
        let dt = max(0, date.timeIntervalSince(springStartDate))
        return springStartOffset + Self.spring.value(
            target: -springStartOffset,
            initialVelocity: springVelocity,
            time: dt
        )
    }

    func isArtistPinned(
        at offset: CGFloat,
        song: PlayerTrack,
        previous: PlayerAdjacentTrack?,
        next: PlayerAdjacentTrack?
    ) -> Bool {
        if let pinnedArtistDuringTransition, !song.artists.isEmpty, pinnedArtistDuringTransition == song.artists {
            return true
        }
        guard !song.artists.isEmpty else { return false }
        if offset > 0, let previous {
            return previous.track.artists == song.artists
        }
        if offset < 0, let next {
            return next.track.artists == song.artists
        }
        return false
    }

    // UIKit translations and velocities stay in finger points for the entire session.
    func panBegan(
        translation: CGFloat,
        distance: CGFloat,
        triggerDistance: CGFloat? = nil,
        previous: PlayerAdjacentTrack?,
        next: PlayerAdjacentTrack?
    ) {
        let live = currentOffset(at: nowProvider?() ?? .now)
        stopSpringDrivers()
        isSettling = false
        let fullScreen = thresholds == .fullScreen
        let slot = max(fullScreen ? activeDistance ?? distance : distance, 1)
        let trigger = (fullScreen ? triggerDistance : nil) ?? (slot * thresholds.commitFraction)
        let gain = (fullScreen && triggerDistance != nil)
            ? TrackSwipeThresholds.fullScreenVisualGain(slotDistance: slot, triggerDistance: trigger)
            : 1
        let session = Drag(distance: slot, trigger: trigger, gain: gain, base: live)
        drag = session
        hapticArmedDirection = 0
        if !fullScreen {
            if live >= trigger, previous != nil { hapticArmedDirection = 1 }
            if live <= -trigger, next != nil { hapticArmedDirection = -1 }
        }
        prepareFeedbackHandler()
        applyDrag(session, translation: translation, previous: previous, next: next)
    }

    func panChanged(
        translation: CGFloat,
        previous: PlayerAdjacentTrack?,
        next: PlayerAdjacentTrack?
    ) {
        guard let drag else { return }
        applyDrag(drag, translation: translation, previous: previous, next: next)
    }

    private static func fullScreenCommit(
        translation: CGFloat, velocity: CGFloat, trigger: CGFloat,
        previous: PlayerAdjacentTrack?, next: PlayerAdjacentTrack?
    ) -> (entry: PlayerAdjacentTrack, direction: CGFloat)? {
        let limits = TrackSwipeThresholds.fullScreen
        let flick = abs(translation) >= limits.minimumFlickDistance
            && abs(velocity) > limits.commitVelocity && translation.sign == velocity.sign
        guard abs(translation) >= trigger || flick else { return nil }
        if translation < 0, let next { return (next, -1) }
        if translation > 0, let previous { return (previous, 1) }
        return nil
    }

    // Mini player keeps its original 1:1 travel, velocity and half-slot interruption rules.
    static func resolveCommit(
        rawDragOffset: CGFloat,
        dragBaseOffset: CGFloat,
        translation: CGFloat,
        velocity: CGFloat,
        distance: CGFloat,
        previous: PlayerAdjacentTrack?,
        next: PlayerAdjacentTrack?
    ) -> (entry: PlayerAdjacentTrack, direction: CGFloat)? {
        let safeDistance = max(distance, 1)
        let threshold = safeDistance * Self.thresholdFraction
        let rearm = safeDistance * Self.hapticRearmFraction

        let canCommitPrevious = previous != nil && (
            dragBaseOffset < rearm ||
            translation > 12 ||
            velocity > Self.thresholdVelocity ||
            rawDragOffset > safeDistance * 0.5
        )
        let canCommitNext = next != nil && (
            dragBaseOffset > -rearm ||
            translation < -12 ||
            velocity < -Self.thresholdVelocity ||
            rawDragOffset < -safeDistance * 0.5
        )

        if let next, canCommitNext,
           rawDragOffset <= -threshold || (velocity < -Self.thresholdVelocity && (rawDragOffset <= 0 || translation < -12)) {
            return (next, -1)
        } else if let previous, canCommitPrevious,
                  rawDragOffset >= threshold || (velocity > Self.thresholdVelocity && (rawDragOffset >= 0 || translation > 12)) {
            return (previous, 1)
        }
        return nil
    }

    func panEnded(
        translation: CGFloat,
        velocity: CGFloat,
        song: PlayerTrack,
        previous: PlayerAdjacentTrack?,
        next: PlayerAdjacentTrack?,
        reduceMotion: Bool,
        select: (Int) -> Void
    ) {
        guard let session = drag else { return }
        let safeDistance = session.distance
        // UIKit may deliver the last movement only in .ended. Only the chosen track
        // can fire feedback here, and only if .changed did not already arm it.
        updateDragOffset(session, translation: translation, previous: previous, next: next)
        let chosen = thresholds == .fullScreen
            ? Self.fullScreenCommit(translation: translation, velocity: velocity, trigger: session.trigger,
                                    previous: previous, next: next)
            : Self.resolveCommit(rawDragOffset: rawDragOffset, dragBaseOffset: session.base,
                                 translation: translation, velocity: velocity, distance: safeDistance,
                                 previous: previous, next: next)
        if let chosen {
            let entry = chosen.entry
            let direction = chosen.direction
            let expectedArm = direction == 1 ? 1 : -1
            if hapticArmedDirection != expectedArm {
                feedbackHandler()
            }
            let sameArtists = !song.artists.isEmpty && song.artists == entry.track.artists
            pinnedArtistDuringTransition = sameArtists ? song.artists : nil
            exitingSlot = (step: currentStep, track: song)
            currentStep += direction < 0 ? 1 : -1
            lastTrackKey = "\(entry.index):\(entry.track.id)"

            let rebased = rawDragOffset - direction * safeDistance
            drag = nil
            rawDragOffset = 0
            hapticArmedDirection = 0

            startSpring(from: rebased, velocity: velocity * session.gain, reduceMotion: reduceMotion)
            select(entry.index)
            return
        }

        if rawDragOffset > 0, let previous, !song.artists.isEmpty, song.artists == previous.track.artists {
            pinnedArtistDuringTransition = song.artists
        } else if rawDragOffset < 0, let next, !song.artists.isEmpty, song.artists == next.track.artists {
            pinnedArtistDuringTransition = song.artists
        } else {
            pinnedArtistDuringTransition = nil
        }

        let releaseOffset = rawDragOffset
        drag = nil
        rawDragOffset = 0
        hapticArmedDirection = 0
        startSpring(from: releaseOffset, velocity: velocity * session.gain, reduceMotion: reduceMotion)
    }

    func panCancelled(reduceMotion: Bool) {
        guard isDragging else { return }
        let releaseOffset = rawDragOffset
        drag = nil
        rawDragOffset = 0
        hapticArmedDirection = 0
        startSpring(from: releaseOffset, velocity: 0, reduceMotion: reduceMotion)
    }

    func finishSettling() {
        stopSpringDrivers()
        isSettling = false
        exitingSlot = nil
        pinnedArtistDuringTransition = nil
        updateMotionOutput(offset: 0)
    }

    private func updateDragOffset(
        _ session: Drag,
        translation: CGFloat,
        previous: PlayerAdjacentTrack?,
        next: PlayerAdjacentTrack?
    ) {
        let distance = session.distance
        let canPrevious = previous != nil
        let canNext = next != nil
        let fullScreen = thresholds == .fullScreen
        // Carry the spring visually, retiring an opposing slot by the earliest new flick.
        let delta = translation * session.gain
        let opposing = fullScreen && session.base * delta < 0
        let carry = opposing ? max(0, 1 - abs(translation) / thresholds.minimumFlickDistance) : 1
        let base = session.base * carry
        let raw = base + delta
        if (raw > 0 && !canPrevious) || (raw < 0 && !canNext) {
            // Keep an already damped base intact. Dampen only further outward travel.
            if base * raw <= 0 {
                rawDragOffset = Self.rubberBand(raw, dimension: distance)
            } else if base * delta > 0 {
                let remaining = max(0, distance - abs(base) / Self.rubberBandLimit)
                rawDragOffset = base + (remaining > 0 ? Self.rubberBand(delta, dimension: remaining) : 0)
            } else {
                rawDragOffset = raw
            }
        } else if fullScreen {
            // Unit slope at the trigger, asymptotically approaching the adjacent slot.
            let start = max(distance * thresholds.commitFraction, abs(base))
            let excess = abs(raw) - start
            let room = max(0, distance - start)
            if excess > 0 {
                let bounded = start + room * excess / (room + excess)
                rawDragOffset = raw < 0 ? -bounded : bounded
            } else {
                rawDragOffset = raw
            }
        } else {
            rawDragOffset = raw
        }

        if let exiting = exitingSlot {
            if (exiting.step < currentStep && rawDragOffset < -2) || (exiting.step > currentStep && rawDragOffset > 2) {
                exitingSlot = nil
                pinnedArtistDuringTransition = nil
            }
        } else if pinnedArtistDuringTransition != nil, abs(translation) > 8 {
            pinnedArtistDuringTransition = nil
        }
    }

    private func applyDrag(
        _ session: Drag,
        translation: CGFloat,
        previous: PlayerAdjacentTrack?,
        next: PlayerAdjacentTrack?
    ) {
        updateDragOffset(session, translation: translation, previous: previous, next: next)
        let travel = thresholds == .fullScreen ? translation : rawDragOffset
        let threshold = session.trigger
        let rearm = threshold * thresholds.hapticRearmFraction / thresholds.commitFraction
        if travel >= threshold, previous != nil {
            if hapticArmedDirection != 1 {
                hapticArmedDirection = 1
                feedbackHandler()
            }
        } else if travel <= -threshold, next != nil {
            if hapticArmedDirection != -1 {
                hapticArmedDirection = -1
                feedbackHandler()
            }
        } else if abs(travel) <= rearm {
            hapticArmedDirection = 0
        }

        updateMotionOutput(offset: rawDragOffset)
    }

    private func startSpring(from offset: CGFloat, velocity: CGFloat, reduceMotion: Bool) {
        stopSpringDrivers()
        if reduceMotion || (abs(offset) < 0.1 && abs(velocity) < 1) {
            isSettling = false
            exitingSlot = nil
            pinnedArtistDuringTransition = nil
            updateMotionOutput(offset: 0)
            return
        }

        let clampedVelocity = max(-Self.maxSpringVelocity, min(Self.maxSpringVelocity, velocity))
        springStartOffset = offset
        springVelocity = clampedVelocity
        springStartDate = nowProvider?() ?? .now
        springSettlingDuration = max(
            Self.spring.settlingDuration(target: -offset, initialVelocity: clampedVelocity, epsilon: 0.1),
            0.05
        )
        isSettling = true
        updateMotionOutput(offset: offset)
        if nowProvider == nil {
            startDisplayLink()
            scheduleSettleTask(after: springSettlingDuration + 0.05)
        }
    }

    private func scheduleSettleTask(after delay: TimeInterval) {
        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.finishSettling()
        }
    }

    func cancelMotion() {
        // Invalidate before disabling UIKit: cancellation callbacks can be synchronous.
        drag = nil
        if let rootPan, rootPan.isEnabled {
            rootPan.isEnabled = false
            rootPan.isEnabled = true
        }
        stopSpringDrivers()
        isSettling = false
        rawDragOffset = 0
        exitingSlot = nil
        pinnedArtistDuringTransition = nil
        hapticArmedDirection = 0
        updateMotionOutput(offset: 0)
    }

    private func startDisplayLink() {
        let link = CADisplayLink(
            target: TrackSwipeDisplayLinkTarget(owner: self),
            selector: #selector(TrackSwipeDisplayLinkTarget.step(_:))
        )
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 120, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopSpringDrivers() {
        settleTask?.cancel()
        settleTask = nil
        displayLink?.invalidate()
        displayLink = nil
    }

    fileprivate func stepDisplayLink(_ displayLink: CADisplayLink) {
        guard isSettling else {
            displayLink.invalidate()
            if self.displayLink === displayLink { self.displayLink = nil }
            return
        }
        let lookahead = min(max(displayLink.targetTimestamp - CACurrentMediaTime(), 0), 0.05)
        let sampleDate = Date.now.addingTimeInterval(lookahead)
        stepSpringFrame(at: sampleDate)
    }

    func stepSpringFrame(at sampleDate: Date) {
        guard isSettling else { return }
        let dt = max(0, sampleDate.timeIntervalSince(springStartDate))
        if dt >= springSettlingDuration {
            finishSettling()
            return
        }
        updateMotionOutput(offset: currentOffset(at: sampleDate))
    }

    private func updateMotionOutput(offset: CGFloat) {
        if motion.value != offset {
            motion.value = offset
        }
        let nextStrength = min(Double(abs(offset)) / 6.0, 1.0)
        if motion.edgeStrength != nextStrength {
            motion.edgeStrength = nextStrength
        }
        syncDiscreteState(offset: offset)
    }

    private func syncDiscreteState(offset: CGFloat) {
        let sign = offset > 0 ? 1 : (offset < 0 ? -1 : 0)
        if offsetSign != sign { offsetSign = sign }

        let showPrevious = offset > 0.25
        if showsPreviousSlot != showPrevious { showsPreviousSlot = showPrevious }

        let showNext = offset < -0.25
        if showsNextSlot != showNext { showsNextSlot = showNext }

        let allowOppositePrevious: Bool
        let allowOppositeNext: Bool
        if !isDragging, let exiting = exitingSlot {
            let isExitingLeft = exiting.step < currentStep
            allowOppositePrevious = isExitingLeft || abs(offset) > 12
            allowOppositeNext = !isExitingLeft || abs(offset) > 12
        } else {
            allowOppositePrevious = true
            allowOppositeNext = true
        }
        if allowsOppositePreviousSlot != allowOppositePrevious {
            allowsOppositePreviousSlot = allowOppositePrevious
        }
        if allowsOppositeNextSlot != allowOppositeNext {
            allowsOppositeNextSlot = allowOppositeNext
        }
    }

    private static func rubberBand(_ offset: CGFloat, dimension: CGFloat) -> CGFloat {
        let absOffset = abs(offset)
        let damped = (1 - 1 / ((absOffset * 0.55 / dimension) + 1)) * dimension * rubberBandLimit
        return offset >= 0 ? damped : -damped
    }
}

struct NowPlayingTrackSwipe<Title: View, Artist: View>: View {
    let song: PlayerTrack
    var pageDistance: CGFloat? = nil
    var slotHeight: CGFloat? = nil
    var rowSpacing: CGFloat? = 2
    var viewportInsets: TrackSwipeViewportInsets = .header
    var viewportWidth: CGFloat? = nil
    var usesUIKitTouchSurface = false
    @ViewBuilder let title: (_ track: PlayerTrack, _ marqueeActive: Bool) -> Title
    @ViewBuilder let artist: (_ track: PlayerTrack, _ interactive: Bool) -> Artist

    @Environment(PlayerState.self) private var player
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.playerTrackSwipeGestureRole) private var gestureRole
    @Environment(\.nowPlayingTrackSwipeController) private var sharedController
    @Environment(\.playerVisualsActive) private var visualsActive
    @State private var localController = TrackSwipeController()
    @State private var measuredSize = CGSize.zero

    private var controller: TrackSwipeController {
        sharedController ?? localController
    }

    private struct ActiveDistanceKey: Equatable {
        let isActive: Bool
        let size: CGSize
        let pageDistance: CGFloat?
    }

    private struct Slot: Identifiable {
        let id: String
        let step: Int
        let track: PlayerTrack
        let baseOffset: CGFloat
        let isCurrent: Bool
        let keepMarqueeActive: Bool
    }

    private var verticalMaskOverflow: CGFloat {
        rowSpacing == nil ? 0 : 8
    }

    private var activeWidth: CGFloat {
        viewportWidth ?? measuredSize.width
    }

    var body: some View {
        let displayedSong = player.presentedTrack ?? song
        let displayedQueueIndex = player.presentedQueueIndex
        let previous = player.presentedPreviousInOrder
        let next = player.presentedNextInOrder
        let distance = controller.draggingDistance ?? max(pageDistance ?? (activeWidth + TrackSwipeController.slotSpacing), 1)
        let pinnedArtist = controller.isArtistPinned(
            at: CGFloat(controller.offsetSign),
            song: displayedSong,
            previous: previous,
            next: next
        )

        let slots = visibleSlots(
            currentSong: displayedSong,
            distance: distance,
            previous: previous,
            next: next
        )

        trackLayers(slots: slots, pinnedArtist: pinnedArtist)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: slotHeight, alignment: rowSpacing == nil ? .topLeading : .leading)
            .padding(.leading, viewportInsets.leadingBleed)
            .padding(.trailing, viewportInsets.trailingBleed)
            .clipped()
            .padding(.leading, -viewportInsets.leadingBleed)
            .padding(.trailing, -viewportInsets.trailingBleed)
            .overlay(alignment: rowSpacing == nil ? .topLeading : .leading) {
                if !viewportInsets.fadesOnlyWhenSliding {
                    artistInteractionOverlay(currentSong: displayedSong, pinnedArtist: pinnedArtist)
                }
            }
            .contentShape(.rect)
            .modifier(TrackSwipeGestureModifier(
                isEnabled: sharedController == nil,
                usesUIKitTouchSurface: usesUIKitTouchSurface,
                pan: NowPlayingHorizontalPan(
                    controller: controller,
                    gestureRole: gestureRole,
                    onStart: { translation in
                        controller.panBegan(
                            translation: translation,
                            distance: distance,
                            previous: previous,
                            next: next
                        )
                    },
                    onChange: { translation in
                        controller.panChanged(
                            translation: translation,
                            previous: previous,
                            next: next
                        )
                    },
                    onEnd: { translation, velocity in
                        controller.panEnded(
                            translation: translation,
                            velocity: velocity,
                            song: displayedSong,
                            previous: previous,
                            next: next,
                            reduceMotion: accessibilityReduceMotion,
                            select: player.skip(toQueueIndex:)
                        )
                    },
                    onCancel: {
                        controller.panCancelled(reduceMotion: accessibilityReduceMotion)
                    }
                )
            ))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                guard viewportWidth == nil, measuredSize != size else { return }
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { measuredSize = size }
            }
            .onChange(of: ActiveDistanceKey(
                isActive: visualsActive,
                size: CGSize(width: activeWidth, height: measuredSize.height),
                pageDistance: pageDistance
            ), initial: true) { _, state in
                guard let sharedController, state.isActive else { return }
                sharedController.recordTitle(size: state.size, pageDistance: state.pageDistance)
            }
            .onChange(of: "\(displayedQueueIndex):\(displayedSong.id)", initial: true) { _, _ in
                guard sharedController == nil else { return }
                localController.syncTrack(song: displayedSong, queueIndex: displayedQueueIndex)
            }
            .onDisappear {
                guard sharedController == nil else { return }
                localController.cancelMotion()
            }
    }

    @ViewBuilder
    private func trackLayers(slots: [Slot], pinnedArtist: Bool) -> some View {
        let titleStack = applyEdgeFade(
            ZStack(alignment: rowSpacing == nil ? .topLeading : .leading) {
                ForEach(slots) { slot in
                    title(slot.track, slot.keepMarqueeActive)
                        .modifier(TrackSwipeSlotOffsetModifier(
                            motion: controller.motion,
                            baseOffset: slot.baseOffset,
                            isPinned: false
                        ))
                        .allowsHitTesting(slot.isCurrent)
                        .accessibilityHidden(!slot.isCurrent)
                }
            },
            isStationary: false
        )

        let separatesArtistInteraction = !viewportInsets.fadesOnlyWhenSliding
        let rawArtistStack = ZStack(alignment: rowSpacing == nil ? .topLeading : .leading) {
            ForEach(slots) { slot in
                let slotPinned = slot.isCurrent && pinnedArtist
                let hidden = !slot.isCurrent && pinnedArtist
                artist(slot.track, slot.isCurrent)
                    .environment(\.nowPlayingArtistLayerRole, separatesArtistInteraction ? .visualOnly : .combined)
                    .environment(\.nowPlayingVibrantDeferBlendMode, separatesArtistInteraction)
                    .modifier(TrackSwipeSlotOffsetModifier(
                        motion: controller.motion,
                        baseOffset: slot.baseOffset,
                        isPinned: slotPinned || hidden
                    ))
                    .opacity(hidden ? 0 : 1)
                    .allowsHitTesting(separatesArtistInteraction ? false : slot.isCurrent)
                    .accessibilityHidden(separatesArtistInteraction ? true : !slot.isCurrent)
            }
        }

        let artistStack = applyArtistEdgeFade(rawArtistStack, isStationary: pinnedArtist)

        if let rowSpacing {
            VStack(alignment: .leading, spacing: rowSpacing) {
                titleStack
                artistStack
            }
        } else {
            ZStack(alignment: .topLeading) {
                titleStack
                artistStack
            }
        }
    }

    @ViewBuilder
    private func artistInteractionOverlay(currentSong: PlayerTrack, pinnedArtist: Bool) -> some View {
        let interactiveArtist = artist(currentSong, true)
            .environment(\.nowPlayingArtistLayerRole, .interactionOnly)
            .modifier(TrackSwipeSlotOffsetModifier(
                motion: controller.motion,
                baseOffset: 0,
                isPinned: pinnedArtist
            ))
            .allowsHitTesting(!controller.isDragging)

        if let rowSpacing {
            VStack(alignment: .leading, spacing: rowSpacing) {
                title(currentSong, false)
                    .hidden()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                interactiveArtist
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ZStack(alignment: .topLeading) {
                Color.clear
                interactiveArtist
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func applyArtistEdgeFade<Layer: View>(_ layer: Layer, isStationary: Bool) -> some View {
        if viewportInsets.fadesOnlyWhenSliding {
            applyEdgeFade(layer, isStationary: isStationary)
        } else {
            applyEdgeFade(layer, isStationary: isStationary)
                .blendMode(.plusLighter)
        }
    }

    private func applyEdgeFade<Layer: View>(_ layer: Layer, isStationary: Bool) -> some View {
        layer
            .frame(maxWidth: .infinity, alignment: rowSpacing == nil ? .topLeading : .leading)
            .padding(.leading, viewportInsets.leadingBleed)
            .padding(.trailing, viewportInsets.trailingBleed)
            .modifier(ReferenceTrackSwipeEdgeFade(
                enabled: true,
                slotWidth: activeWidth,
                insets: viewportInsets,
                verticalOverflow: verticalMaskOverflow,
                motion: viewportInsets.fadesOnlyWhenSliding ? controller.motion : nil,
                isStationary: isStationary
            ))
            .padding(.leading, -viewportInsets.leadingBleed)
            .padding(.trailing, -viewportInsets.trailingBleed)
    }

    private func visibleSlots(
        currentSong: PlayerTrack,
        distance: CGFloat,
        previous: PlayerAdjacentTrack?,
        next: PlayerAdjacentTrack?
    ) -> [Slot] {
        let currentStep = controller.currentStep
        var result: [Slot] = []

        if controller.showsPreviousSlot {
            let exiting = controller.exitingSlot?.step == currentStep - 1 ? controller.exitingSlot : nil
            let track = exiting?.track ?? (controller.allowsOppositePreviousSlot ? previous?.track : nil)
            if let track {
                result.append(Slot(
                    id: "\(currentStep - 1):\(track.id)",
                    step: currentStep - 1,
                    track: track,
                    baseOffset: -distance,
                    isCurrent: false,
                    keepMarqueeActive: exiting != nil
                ))
            }
        }

        result.append(Slot(
            id: "\(currentStep):\(currentSong.id)",
            step: currentStep,
            track: currentSong,
            baseOffset: 0,
            isCurrent: true,
            keepMarqueeActive: true
        ))

        if controller.showsNextSlot {
            let exiting = controller.exitingSlot?.step == currentStep + 1 ? controller.exitingSlot : nil
            let track = exiting?.track ?? (controller.allowsOppositeNextSlot ? next?.track : nil)
            if let track {
                result.append(Slot(
                    id: "\(currentStep + 1):\(track.id)",
                    step: currentStep + 1,
                    track: track,
                    baseOffset: distance,
                    isCurrent: false,
                    keepMarqueeActive: exiting != nil
                ))
            }
        }

        return result
    }

    static func selectTarget(
        translation: CGFloat,
        velocity: CGFloat,
        previous: PlayerAdjacentTrack?,
        next: PlayerAdjacentTrack?,
        distance: CGFloat,
        select: (Int) -> Void
    ) -> CGFloat? {
        guard let target = TrackSwipeController.resolveCommit(
            rawDragOffset: translation,
            dragBaseOffset: 0,
            translation: translation,
            velocity: velocity,
            distance: distance,
            previous: previous,
            next: next
        ) else { return nil }
        select(target.entry.index)
        return translation - target.direction * distance
    }
}

struct NowPlayingRootTrackSwipeInstaller: UIViewRepresentable {
    typealias Target = NowPlayingTrackSwipeHitPolicy.Target
    let controller: TrackSwipeController
    let safeInsets: UIEdgeInsets
    let gestureRole: @MainActor (UIGestureRecognizer) -> PlayerTrackSwipeGestureRole?
    let shouldReceiveTouch: @MainActor (CGPoint, UIView?) -> Target?
    let onStart: (CGFloat, Target?) -> Void
    let onChange: (CGFloat) -> Void
    let onEnd: (_ translation: CGFloat, _ velocity: CGFloat) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            controller: controller, safeInsets: safeInsets,
            gestureRole: gestureRole,
            shouldReceiveTouch: shouldReceiveTouch,
            onStart: onStart,
            onChange: onChange,
            onEnd: onEnd,
            onCancel: onCancel
        )
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.safeInsets = safeInsets
        coordinator.gestureRole = gestureRole
        coordinator.shouldReceiveTouch = shouldReceiveTouch
        coordinator.onStart = onStart
        coordinator.onChange = onChange
        coordinator.onEnd = onEnd
        coordinator.onCancel = onCancel
        view.coordinator = coordinator
        view.attachIfNeeded()
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            attachIfNeeded()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                coordinator?.detach()
            } else {
                attachIfNeeded()
            }
        }

        func attachIfNeeded() {
            guard window != nil else { return }
            let targetHost = nearestHostingView() ?? superview
            coordinator?.attach(to: targetHost, referenceView: self)
        }

        private func nearestHostingView() -> UIView? {
            var responder: UIResponder? = next
            while let current = responder {
                if let vc = current as? UIViewController {
                    return vc.view
                }
                responder = current.next
            }
            return nil
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let controller: TrackSwipeController
        var safeInsets: UIEdgeInsets
        private weak var headerScrollPan: UIPanGestureRecognizer?
        private var activeTarget: Target?
        var gestureRole: @MainActor (UIGestureRecognizer) -> PlayerTrackSwipeGestureRole?
        var shouldReceiveTouch: @MainActor (CGPoint, UIView?) -> Target?
        var onStart: (CGFloat, Target?) -> Void
        var onChange: (CGFloat) -> Void
        var onEnd: (_ translation: CGFloat, _ velocity: CGFloat) -> Void
        var onCancel: () -> Void

        private lazy var pan: UIPanGestureRecognizer = {
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.maximumNumberOfTouches = 1
            recognizer.name = PlayerInteraction.trackSwipeGestureName
            recognizer.cancelsTouchesInView = true
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        private weak var attachedHostView: UIView?
        private weak var referenceView: UIView?

        init(
            controller: TrackSwipeController, safeInsets: UIEdgeInsets,
            gestureRole: @escaping @MainActor (UIGestureRecognizer) -> PlayerTrackSwipeGestureRole?,
            shouldReceiveTouch: @escaping @MainActor (CGPoint, UIView?) -> Target?,
            onStart: @escaping (CGFloat, Target?) -> Void,
            onChange: @escaping (CGFloat) -> Void,
            onEnd: @escaping (_ translation: CGFloat, _ velocity: CGFloat) -> Void,
            onCancel: @escaping () -> Void
        ) {
            self.controller = controller
            self.safeInsets = safeInsets
            self.gestureRole = gestureRole
            self.shouldReceiveTouch = shouldReceiveTouch
            self.onStart = onStart
            self.onChange = onChange
            self.onEnd = onEnd
            self.onCancel = onCancel
        }

        func attach(to hostView: UIView?, referenceView: UIView) {
            guard attachedHostView !== hostView || self.referenceView !== referenceView else { return }
            detach()
            guard let hostView else { return }
            self.referenceView = referenceView
            attachedHostView = hostView
            controller.rootPan = pan
            hostView.addGestureRecognizer(pan)
        }

        func detach() {
            if controller.rootPan === pan {
                controller.cancelMotion()
                controller.rootPan = nil
            }
            headerScrollPan = nil
            activeTarget = nil
            attachedHostView?.removeGestureRecognizer(pan)
            attachedHostView = nil
            referenceView = nil
        }

        @objc private func handle(_ recognizer: UIPanGestureRecognizer) {
            let view = referenceView ?? recognizer.view
            let translation = recognizer.translation(in: view).x
            let velocity = recognizer.velocity(in: view).x
            switch recognizer.state {
            case .began:
                cancelHighlight(from: recognizer.view)
                onStart(translation, activeTarget)
            case .changed:
                onChange(translation)
            case .ended:
                onEnd(translation, velocity)
            case .cancelled, .failed:
                onCancel()
            default:
                break
            }
        }

        private func cancelHighlight(from view: UIView?) {
            var cursor = view
            while let current = cursor {
                for recognizer in current.gestureRecognizers ?? []
                where gestureRole(recognizer) == .highlight && recognizer.isEnabled {
                    recognizer.isEnabled = false
                    recognizer.isEnabled = true
                }
                cursor = current.superview
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let referenceView, let window = referenceView.window, touch.window === window,
                  let host = attachedHostView, referenceView.isDescendant(of: host),
                  !referenceView.isHidden, referenceView.alpha > 0.01 else { return false }
            return receive(at: touch.location(in: referenceView), in: referenceView.bounds, view: touch.view)
        }

        func receive(at point: CGPoint, in bounds: CGRect, view: UIView?) -> Bool {
            headerScrollPan = nil
            activeTarget = nil
            let valid = bounds.inset(by: UIEdgeInsets(top: -safeInsets.top, left: -safeInsets.left,
                                                     bottom: -safeInsets.bottom, right: -safeInsets.right))
            guard !bounds.isEmpty, valid.contains(point), let target = shouldReceiveTouch(point, view) else { return false }
            activeTarget = target
            if target == .header {
                // Scope priority to the scroll view under this touch, including plain SwiftUI lyrics.
                var cursor = view
                while let candidate = cursor, candidate !== attachedHostView {
                    if let scroll = candidate as? UIScrollView {
                        headerScrollPan = scroll.panGestureRecognizer
                        break
                    }
                    cursor = candidate.superview
                }
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let host = pan.view?.window ?? pan.view
            let translation = pan.translation(in: host)
            let dx = abs(translation.x)
            let dy = abs(translation.y)
            if dx > 0 || dy > 0 {
                return dx > dy * 1.15
            }
            let velocity = pan.velocity(in: host)
            return abs(velocity.x) > abs(velocity.y) * 1.15
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard otherGestureRecognizer !== gestureRecognizer else { return false }
            return otherGestureRecognizer === headerScrollPan || gestureRole(otherGestureRecognizer) == .yieldsToTrackSwipe
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            gestureRole(otherGestureRecognizer) == .highlight
        }
    }
}

struct NowPlayingHorizontalPan: UIGestureRecognizerRepresentable {
    let controller: TrackSwipeController
    let gestureRole: @MainActor (UIGestureRecognizer) -> PlayerTrackSwipeGestureRole?
    var shouldReceiveTouch: (@MainActor (UITouch, UIGestureRecognizer) -> Bool)? = nil
    let onStart: (CGFloat) -> Void
    let onChange: (CGFloat) -> Void
    let onEnd: (_ translation: CGFloat, _ velocity: CGFloat) -> Void
    let onCancel: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(gestureRole: gestureRole, shouldReceiveTouch: shouldReceiveTouch)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.name = PlayerInteraction.trackSwipeGestureName
        pan.cancelsTouchesInView = true
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        handle(recognizer)
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.gestureRole = gestureRole
        context.coordinator.shouldReceiveTouch = shouldReceiveTouch
    }

    func handle(_ recognizer: UIPanGestureRecognizer) {
        handle(
            recognizer.state,
            translation: recognizer.translation(in: recognizer.view).x,
            velocity: recognizer.velocity(in: recognizer.view).x,
            from: recognizer.view
        )
    }

    func handle(
        _ state: UIGestureRecognizer.State,
        translation: CGFloat,
        velocity: CGFloat = 0,
        from view: UIView? = nil
    ) {
        switch state {
        case .began:
            cancelHighlight(from: view)
            onStart(translation)
        case .changed:
            onChange(translation)
        case .ended:
            onEnd(translation, velocity)
        case .cancelled, .failed:
            onCancel()
        default:
            break
        }
    }

    private func cancelHighlight(from view: UIView?) {
        var cursor = view
        while let current = cursor {
            for recognizer in current.gestureRecognizers ?? []
            where gestureRole(recognizer) == .highlight
                && recognizer.isEnabled {
                recognizer.isEnabled = false
                recognizer.isEnabled = true
            }
            cursor = current.superview
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var gestureRole: @MainActor (UIGestureRecognizer) -> PlayerTrackSwipeGestureRole?
        var shouldReceiveTouch: (@MainActor (UITouch, UIGestureRecognizer) -> Bool)?

        init(
            gestureRole: @escaping @MainActor (UIGestureRecognizer) -> PlayerTrackSwipeGestureRole?,
            shouldReceiveTouch: (@MainActor (UITouch, UIGestureRecognizer) -> Bool)? = nil
        ) {
            self.gestureRole = gestureRole
            self.shouldReceiveTouch = shouldReceiveTouch
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            shouldReceiveTouch?(touch, gestureRecognizer) ?? true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let host = pan.view?.window ?? pan.view
            let translation = pan.translation(in: host)
            let dx = abs(translation.x)
            let dy = abs(translation.y)
            if dx > 0 || dy > 0 {
                return dx > dy * 1.15
            }
            let velocity = pan.velocity(in: host)
            return abs(velocity.x) > abs(velocity.y) * 1.15
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard otherGestureRecognizer !== gestureRecognizer else { return false }
            return gestureRole(otherGestureRecognizer) == .yieldsToTrackSwipe
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            gestureRole(otherGestureRecognizer) == .highlight
        }
    }
}

private struct TrackSwipeGestureModifier: ViewModifier {
    let isEnabled: Bool
    let usesUIKitTouchSurface: Bool
    let pan: NowPlayingHorizontalPan

    @ViewBuilder func body(content: Content) -> some View {
        if !isEnabled {
            content
        } else if usesUIKitTouchSurface {
            content.overlay { TrackSwipeTouchSurface(pan: pan) }
        } else {
            content.gesture(pan)
        }
    }
}

struct TrackSwipeTouchSurface: UIViewRepresentable {
    fileprivate let pan: NowPlayingHorizontalPan

    func makeCoordinator() -> Coordinator { Coordinator(pan: pan) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        let gesture = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        gesture.name = PlayerInteraction.trackSwipeGestureName
        gesture.cancelsTouchesInView = true
        gesture.delaysTouchesBegan = false
        gesture.delaysTouchesEnded = false
        gesture.delegate = context.coordinator
        view.addGestureRecognizer(gesture)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.pan = pan }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var controller: TrackSwipeController { pan.controller }
        fileprivate var pan: NowPlayingHorizontalPan {
            didSet { directionDelegate.gestureRole = pan.gestureRole }
        }
        private let directionDelegate: NowPlayingHorizontalPan.Coordinator

        fileprivate init(pan: NowPlayingHorizontalPan) {
            self.pan = pan
            directionDelegate = NowPlayingHorizontalPan.Coordinator(gestureRole: pan.gestureRole)
        }
        @objc func handle(_ gesture: UIPanGestureRecognizer) { pan.handle(gesture) }

        func handle(
            _ state: UIGestureRecognizer.State,
            translation: CGFloat,
            velocity: CGFloat = 0,
            from view: UIView? = nil
        ) {
            pan.handle(state, translation: translation, velocity: velocity, from: view)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            directionDelegate.gestureRecognizerShouldBegin(gestureRecognizer)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            directionDelegate.gestureRecognizer(gestureRecognizer, shouldBeRequiredToFailBy: otherGestureRecognizer)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            directionDelegate.gestureRecognizer(gestureRecognizer, shouldRecognizeSimultaneouslyWith: otherGestureRecognizer)
        }
    }
}

@MainActor enum ReferenceTrackSwipeFeedback {
    private static let generator = UISelectionFeedbackGenerator()
    static func prepare() { generator.prepare() }
    static func selection() {
        generator.selectionChanged()
        generator.prepare()
    }
}

@MainActor
private final class TrackSwipeDisplayLinkTarget {
    private weak var owner: TrackSwipeController?

    init(owner: TrackSwipeController) {
        self.owner = owner
    }

    @objc func step(_ displayLink: CADisplayLink) {
        guard let owner else {
            displayLink.invalidate()
            return
        }
        owner.stepDisplayLink(displayLink)
    }
}

private struct TrackSwipeSlotOffsetModifier: ViewModifier {
    let motion: TrackSwipeOffsetModel
    let baseOffset: CGFloat
    let isPinned: Bool

    func body(content: Content) -> some View {
        content.offset(x: isPinned ? 0 : motion.value + baseOffset)
    }
}

private struct ReferenceTrackSwipeEdgeFade: ViewModifier {
    let enabled: Bool
    let slotWidth: CGFloat
    let insets: TrackSwipeViewportInsets
    var verticalOverflow: CGFloat = 0
    var motion: TrackSwipeOffsetModel? = nil
    var isStationary = false

    func body(content: Content) -> some View {
        let totalWidth = insets.leadingBleed + slotWidth + insets.trailingBleed
        let hasValidBounds = enabled && slotWidth > 1 && totalWidth > 1
        let strength: Double = {
            guard hasValidBounds else { return 0.0 }
            guard insets.fadesOnlyWhenSliding else { return 1.0 }
            guard !isStationary, let motion else { return 0.0 }
            return motion.edgeStrength
        }()
        let leadStop = hasValidBounds ? min(Double(insets.leadingFade / totalWidth), 0.45) : 0.0
        let trailStop = hasValidBounds ? max(1.0 - min(Double(insets.trailingFade / totalWidth), 0.45), leadStop) : 1.0
        let edgeAlpha = 1.0 - strength
        content
            .padding(.vertical, verticalOverflow)
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(edgeAlpha), location: 0),
                        .init(color: .black, location: leadStop),
                        .init(color: .black, location: trailStop),
                        .init(color: .black.opacity(edgeAlpha), location: 1)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .padding(.vertical, -verticalOverflow)
    }
}
