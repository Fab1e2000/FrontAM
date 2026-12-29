import SwiftUI
import UIKit

struct NowPlayingQueueList: UIViewRepresentable {
    static let modeControlsHeight: CGFloat = 44
    static let topFadeHeight: CGFloat = 6
    static let bottomFadeHeight: CGFloat = 80
    static let historyRowHeight: CGFloat = 56
    static let historyHeaderHeight: CGFloat = 44
    private static let historyBottomInset: CGFloat = 12
    @ScaledMetric(relativeTo: .body) private var historyTitleSize: CGFloat = 17
    @ScaledMetric(relativeTo: .footnote) private var historyArtistSize: CGFloat = 13
    @ScaledMetric(relativeTo: .headline) private var historyHeadingSize: CGFloat = 17
    @ScaledMetric(relativeTo: .subheadline) private var historyClearSize: CGFloat = 17
    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?
    @Environment(PlayerActions.self) private var actions
    @Environment(PlayerState.self) private var player
    @Environment(\.playerVisualsActive) private var visualsActive
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlayerServices.self) private var services: PlayerServices?
    let entries: [PlayerQueueEntry]
    let version: PlayerQueueVersion
    var history: [PlayerHistoryEntry] = []
    var trackTransitionKey: String = ""
    var subtitle: String = "接下来播放的歌曲"
    var autoplayStartID: UUID?
    var songHeader: NowPlayingQueueSongHeader

    private var autoplayOnly: Bool { autoplayStartID != nil && autoplayStartID == entries.first?.id }

    private var queueItems: [Coordinator.Item] {
        guard !entries.isEmpty else { return [.empty] }
        var items = entries.map { Coordinator.Item.track($0.id) }
        if let autoplayStartID, let index = items.firstIndex(of: .track(autoplayStartID)), index > 0 {
            items.insert(.autoplayHeading, at: index)
        }
        return items
    }
    var showsSongHeader = true
    var usesCompactPadHeader = false
    let headerHeight: CGFloat
    let horizontalInset: CGFloat
    var extraBottomInset: CGFloat = 0
    let onPlay: (Int) -> Void
    let onMove: (IndexSet, Int) -> Void
    let onScroll: (CGFloat) -> Void
    var headerOffset: QueueHeaderOffset?

    private var historyRowHeight: CGFloat {
        let title = ceil(UIFont.systemFont(ofSize: historyTitleSize).lineHeight)
        let artist = ceil(UIFont.systemFont(ofSize: historyArtistSize).lineHeight)
        return max(Self.historyRowHeight, title + artist + 10)
    }

    private var historyHeaderHeight: CGFloat {
        let largest = max(historyHeadingSize, historyClearSize)
        return max(Self.historyHeaderHeight, ceil(UIFont.systemFont(ofSize: largest).lineHeight))
    }

    private func historyHeight(count: Int) -> CGFloat {
        count == 0 ? 0 : historyHeaderHeight + CGFloat(count) * historyRowHeight + Self.historyBottomInset
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> OverflowContainer {
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.showsSeparators = false
        configuration.backgroundColor = .clear
        configuration.trailingSwipeActionsConfigurationProvider = { [weak coordinator = context.coordinator] indexPath in
            coordinator?.trailingActions(at: indexPath)
        }
        var queueConfiguration = configuration
        // The plain list appearance pins its supplementary header.
        queueConfiguration.headerMode = .supplementary
        queueConfiguration.headerTopPadding = 0
        let layout = QueueLayout { [weak coordinator = context.coordinator] section, environment in
            let identifier = coordinator?.dataSource?.sectionIdentifier(for: section)
            if identifier == .history {
                let rowSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1),
                                                     heightDimension: .absolute(coordinator?.latest?.historyRowHeight ?? Self.historyRowHeight))
                let group = NSCollectionLayoutGroup.vertical(layoutSize: rowSize,
                    subitems: [NSCollectionLayoutItem(layoutSize: rowSize)])
                let history = NSCollectionLayoutSection(group: group)
                history.contentInsets.bottom = Self.historyBottomInset
                let header = NSCollectionLayoutBoundarySupplementaryItem(
                    layoutSize: .init(widthDimension: .fractionalWidth(1),
                                      heightDimension: .absolute(coordinator?.latest?.historyHeaderHeight ?? Self.historyHeaderHeight)),
                    elementKind: UICollectionView.elementKindSectionHeader,
                    alignment: .top
                )
                header.pinToVisibleBounds = true
                header.zIndex = 2
                history.boundarySupplementaryItems = [header]
                return history
            }
            if identifier == .header {
                let headerHeight = max(coordinator?.latest?.headerHeight ?? NowPlayingQueuePage.songHeaderHeight, 1)
                let rowSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1),
                                                     heightDimension: .absolute(headerHeight))
                // Shift only the song cell within its group; the following section and snap distance stay put.
                let group = NSCollectionLayoutGroup.custom(layoutSize: rowSize) { environment in
                    [NSCollectionLayoutGroupCustomItem(frame: CGRect(
                        x: 0, y: -NowPlayingSongHeader.lift,
                        width: environment.container.effectiveContentSize.width, height: headerHeight + NowPlayingSongHeader.lift
                    ))]
                }
                return NSCollectionLayoutSection(group: group)
            }
            let listSection = NSCollectionLayoutSection.list(
                using: identifier == .queue ? queueConfiguration : configuration,
                layoutEnvironment: environment
            )
            if identifier == .queue {
                let estimatedHeight: CGFloat = coordinator?.latest?.usesCompactPadHeader == true ? 56 : 102
                let queueHeader = NSCollectionLayoutBoundarySupplementaryItem(
                    layoutSize: .init(widthDimension: .fractionalWidth(1),
                                      heightDimension: .estimated(estimatedHeight)),
                    elementKind: UICollectionView.elementKindSectionHeader,
                    alignment: .top
                )
                queueHeader.pinToVisibleBounds = true
                queueHeader.zIndex = 2
                listSection.boundarySupplementaryItems = [queueHeader]
            }
            return listSection
        }

        let collectionView = EdgeFadedCollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.alwaysBounceVertical = true
        collectionView.panGestureRecognizer.name = PlayerInteraction.queueScrollGestureName
        collectionView.backgroundColor = .clear
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.contentInset.top = NowPlayingSongHeader.lift
        collectionView.contentInset.bottom = extraBottomInset + Self.bottomFadeHeight
        collectionView.extraBottomInset = extraBottomInset
        collectionView.stableQueueHeaderHeight = usesCompactPadHeader ? 56 : 102
        collectionView.contentOffset.y = -collectionView.contentInset.top
        collectionView.topEdgeEffect.isHidden = true
        collectionView.bottomEdgeEffect.isHidden = true
        collectionView.allowsSelection = false
        collectionView.showsVerticalScrollIndicator = true
        collectionView.automaticallyAdjustsScrollIndicatorInsets = false
        collectionView.overrideUserInterfaceStyle = .dark
        collectionView.delegate = context.coordinator
        context.coordinator.attach(to: collectionView, initial: self)
        return OverflowContainer(collectionView: collectionView, overflow: horizontalInset)
    }

    func updateUIView(_ container: OverflowContainer, context: Context) {
        if container.overflow != horizontalInset { container.overflow = horizontalInset }
        if let faded = container.collectionView as? EdgeFadedCollectionView,
           faded.extraBottomInset != extraBottomInset {
            faded.extraBottomInset = extraBottomInset
            faded.setNeedsLayout()
        }
        context.coordinator.update(with: self)
    }

    static func dismantleUIView(_ container: OverflowContainer, coordinator: Coordinator) {
        container.collectionView.cancelInteractiveMovement()
        container.collectionView.prefetchDataSource = nil
        coordinator.cancelArtworkRequests()
    }

    private final class QueueEdgeMaskLayer: CAGradientLayer {
        static let trackTransitionKey = "trackTransitionMask"

        override init() {
            super.init()
            let clear = UIColor.clear.cgColor
            let alpha35 = UIColor.black.withAlphaComponent(0.35).cgColor
            let alpha80 = UIColor.black.withAlphaComponent(0.8).cgColor
            let opaque = UIColor.black.cgColor
            colors = [clear, alpha35, alpha80, opaque, opaque, alpha80, alpha35, clear]
        }

        override init(layer: Any) { super.init(layer: layer) }
        required init?(coder: NSCoder) { super.init(coder: coder) }
    }

    private final class QueueLayout: UICollectionViewCompositionalLayout {
        override func layoutAttributesForInteractivelyMovingItem(
            at indexPath: IndexPath, withTargetPosition position: CGPoint
        ) -> UICollectionViewLayoutAttributes {
            // Keep the raw touch position for UIKit's edge scrolling. Only constrain the visible row.
            let attributes = super.layoutAttributesForInteractivelyMovingItem(at: indexPath, withTargetPosition: position)
            if let bounds = collectionView?.bounds {
                let halfHeight = attributes.size.height / 2
                attributes.center.y = min(bounds.maxY - halfHeight, max(bounds.minY + halfHeight, attributes.center.y))
            }
            return attributes
        }
    }

    private final class LiftedRowMaterial: UIVisualEffectView {
        private let blur = UIViewPropertyAnimator(duration: 1, curve: .linear)

        init() {
            super.init(effect: nil)
            isUserInteractionEnabled = false
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if blur.state == .active { blur.stopAnimation(true) }
            effect = nil
            guard window != nil else { return }
            if UIAccessibility.isReduceTransparencyEnabled {
                effect = UIBlurEffect(style: .systemMaterialDark)
                contentView.backgroundColor = .clear
                return
            }

            // Set the tint after UIKit has applied the list's appearance to the new row.
            // The light blur retains chroma. Limit its luminance for white queue labels.
            contentView.backgroundColor = UIColor.black.withAlphaComponent(0.10)
            // Cell installation can run inside UIKit's animation-disabled configuration pass.
            DispatchQueue.main.async { [weak self] in
                guard let self, window != nil, blur.state == .inactive else { return }
                blur.addAnimations { [weak self] in self?.effect = UIBlurEffect(style: .light) }
                blur.fractionComplete = 0.38
            }
        }

        required init?(coder: NSCoder) { nil }
    }

    @objc(FrontAMEdgeFadedListCell)
    final class EdgeFadedListCell: UICollectionViewListCell {
        var isAutoplayHeading = false
        var usesRoundedLiftStyle = false
        var showsBottomDivider = false {
            didSet { updateBottomDividerVisibility() }
        }
        var dividerLeadingInset: CGFloat = 0 {
            didSet {
                if dividerLeadingInset != oldValue { setNeedsLayout() }
            }
        }
        var dividerTrailingInset: CGFloat = 0 {
            didSet {
                if dividerTrailingInset != oldValue { setNeedsLayout() }
            }
        }
        weak var edgeFadeCollectionView: EdgeFadedCollectionView?
        var contentRevision: UInt64?
        var isAnimatingTrackTransition = false
        var transitionGeneration: UInt64 = 0
        fileprivate var edgeMaskTransition: (spring: CABasicAnimation, deltaY: CGFloat)?

        private(set) var isLifted = false

        private var landing: Task<Void, Never>?
        private let bottomDivider: UIView = {
            let view = UIView()
            view.backgroundColor = UIColor.white.withAlphaComponent(0.12)
            view.isUserInteractionEnabled = false
            view.isHidden = true
            return view
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)
            addSubview(bottomDivider)
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            addSubview(bottomDivider)
        }

        private func updateBottomDividerVisibility() {
            let hidden = !showsBottomDivider || isLifted
            if bottomDivider.isHidden != hidden {
                bottomDivider.isHidden = hidden
                if !hidden { setNeedsLayout() }
            }
        }

        override func updateConfiguration(using state: UICellConfigurationState) {
            super.updateConfiguration(using: state)
            if state.isReordering {
                landing?.cancel()
                landing = nil
                setLifted(true)
                edgeFadeCollectionView?.setReordering(true, for: self)
            } else if isLifted && landing == nil {
                // Reverse the controls immediately, even when the row is still returning.
                edgeFadeCollectionView?.setReordering(false, for: self)
                // Keep the material above the pinned header until the row reaches its slot.
                layer.zPosition = 3
                landing = Task { [weak self] in
                    guard let self else { return }
                    let deadline = CACurrentMediaTime() + 0.5
                    repeat {
                        do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                    } while CACurrentMediaTime() < deadline && window != nil
                        && abs((layer.presentation()?.position.y ?? layer.position.y) - layer.position.y) > 1
                    setLifted(false)
                }
            }
        }

        private func setLifted(_ lifted: Bool) {
            guard lifted != isLifted else { return }
            isLifted = lifted
            updateBottomDividerVisibility()
            if lifted {
                edgeFadeCollectionView?.clearEdgeMasks(for: self)
                var background = UIBackgroundConfiguration.clear()
                let material = LiftedRowMaterial()
                if usesRoundedLiftStyle {
                    material.layer.cornerRadius = 12
                    material.layer.cornerCurve = .continuous
                    material.clipsToBounds = true
                    background.cornerRadius = 12
                    background.backgroundInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)
                }
                background.customView = material
                background.shadowProperties.opacity = 0.07
                background.shadowProperties.radius = 10
                background.shadowProperties.offset = CGSize(width: 0, height: 2)
                backgroundConfiguration = background
            } else {
                landing?.cancel()
                landing = nil
                layer.zPosition = 0
                backgroundConfiguration = .clear()
                edgeFadeCollectionView?.updateEdgeMask(for: self)
                if edgeFadeCollectionView?.liftedCell === self {
                    edgeFadeCollectionView?.setReordering(false, for: self)
                    edgeFadeCollectionView?.liftedCell = nil
                }
            }
        }

        override func prepareForReuse() {
            setLifted(false)
            super.prepareForReuse()
            transitionGeneration &+= 1
            if isAnimatingTrackTransition {
                layer.removeAnimation(forKey: "transform")
                layer.removeAnimation(forKey: "opacity")
            }
            isAnimatingTrackTransition = false
            edgeMaskTransition = nil
            transform = .identity
            alpha = 1
            contentView.transform = .identity
            contentView.alpha = 1
            contentRevision = nil
            showsBottomDivider = false
            edgeFadeCollectionView?.clearEdgeMasks(for: self)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard !bottomDivider.isHidden else { return }
            let scale = max(1, window?.screen.scale ?? traitCollection.displayScale)
            let thickness = 1 / scale
            let width = max(0, bounds.width - dividerLeadingInset - dividerTrailingInset)
            bottomDivider.frame = CGRect(
                x: dividerLeadingInset,
                y: bounds.height - thickness,
                width: width,
                height: thickness
            )
            if subviews.last !== bottomDivider {
                bringSubviewToFront(bottomDivider)
            }
        }

        override func layoutSublayers(of layer: CALayer) {
            super.layoutSublayers(of: layer)
            if layer === self.layer {
                edgeFadeCollectionView?.updateEdgeMask(for: self)
            }
        }
    }

    @objc(FrontAMEdgeFadedCollectionView)
    final class EdgeFadedCollectionView: UICollectionView {
        weak var headerOffset: QueueHeaderOffset?
        fileprivate weak var liftedCell: EdgeFadedListCell? {
            didSet { headerOffset?.hasLiftedRow = liftedCell != nil }
        }

        fileprivate func setReordering(_ active: Bool, for cell: EdgeFadedListCell) {
            if active { liftedCell = cell }
            guard liftedCell === cell, let headerOffset, headerOffset.isReordering != active else { return }
            withAnimation(NowPlayingInterfaceTransition.interfaceAnimation(
                isVisible: !active, reducesMotion: UIAccessibility.isReduceMotionEnabled
            )) {
                headerOffset.isReordering = active
            }
        }

        let headingPosition = HeadingPosition()

        // Measure the actual self-sizing divider. Only the title moves, never the mode controls.
        private func updateHeadingPosition(_ header: UICollectionViewListCell) {
            guard let source = dataSource as? UICollectionViewDiffableDataSource<Coordinator.Section, Coordinator.Item>,
                  let path = source.indexPath(for: .autoplayHeading),
                  let frame = layoutAttributesForItem(at: path)?.frame else {
                headingPosition.update(shift: 0, height: 0)
                return
            }
            let overlap = convert(header.bounds, from: header).maxY - frame.minY
            headingPosition.update(shift: min(frame.height, max(0, overlap)), height: frame.height)
        }

        var queueHeader: UICollectionViewListCell? { header(in: .queue) }
        var historyHeader: UICollectionViewListCell? { header(in: .history) }
        var historyHeight: CGFloat = 0
        var songHeaderHeight: CGFloat = 0
        var extraBottomInset: CGFloat = 0
        var queueRestOffset: CGFloat { historyHeight - adjustedContentInset.top }

        private func header(in section: Coordinator.Section) -> UICollectionViewListCell? {
            guard let source = dataSource as? UICollectionViewDiffableDataSource<Coordinator.Section, Coordinator.Item>,
                  let index = source.index(for: section) else { return nil }
            return supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader,
                              at: IndexPath(item: 0, section: index))
                as? UICollectionViewListCell
        }

        private func section(for cell: UICollectionViewCell) -> Coordinator.Section? {
            guard let source = dataSource as? UICollectionViewDiffableDataSource<Coordinator.Section, Coordinator.Item>,
                  let indexPath = indexPath(for: cell) else { return nil }
            return source.sectionIdentifier(for: indexPath.section)
        }

        private let maskedCells = NSHashTable<UICollectionViewCell>.weakObjects()
        private var isUpdatingEdgeMasks = false
        var stableQueueHeaderHeight: CGFloat = 0

        override func layoutSubviews() {
            super.layoutSubviews()
            // Give even an empty queue enough room for its header to pin above the empty state.
            let spaceToPinQueueHeader = bounds.height + queueRestOffset + songHeaderHeight - contentSize.height
            let bottom = max(extraBottomInset + NowPlayingQueueList.bottomFadeHeight, spaceToPinQueueHeader)
            if contentInset.bottom != bottom { contentInset.bottom = bottom }
            if let header = queueHeader, header.bounds.height > 0,
               abs(header.bounds.height - stableQueueHeaderHeight) > 0.5 {
                stableQueueHeaderHeight = header.bounds.height
            }
            let indicatorTop = adjustedContentInset.top + stableQueueHeaderHeight + NowPlayingQueueList.topFadeHeight
            let indicatorBottom = extraBottomInset > 0
                ? extraBottomInset + 12
                : NowPlayingQueueList.bottomFadeHeight
            let insets = UIEdgeInsets(
                top: indicatorTop,
                left: 0, bottom: indicatorBottom, right: 0
            )
            if verticalScrollIndicatorInsets != insets { verticalScrollIndicatorInsets = insets }
            updateEdgeMasks()
        }

        func updateEdgeMasks() {
            guard !isUpdatingEdgeMasks, bounds.height > 0 else { return }
            isUpdatingEdgeMasks = true
            defer { isUpdatingEdgeMasks = false }

            let queueMetrics = rowFadeMetrics(inHistory: false)
            let historyMetrics = historyHeight > 0 ? rowFadeMetrics(inHistory: true) : queueMetrics
            let viewportMetrics = viewportFadeMetrics()
            for cell in visibleCells where cell.isDescendant(of: self) {
                let metrics = edgeFadeMetrics(for: cell, historyMetrics: historyMetrics,
                                              viewportMetrics: viewportMetrics, queueMetrics: queueMetrics)
                applyEdgeMask(to: cell, metrics: metrics)
            }
            if let queueHeader {
                updateHeadingPosition(queueHeader)
                applyEdgeMask(to: queueHeader, metrics: edgeFadeMetrics(top: bounds.minY, topFadeHeight: 0))
            }
        }

        func updateEdgeMask(for cell: UICollectionViewCell) {
            guard !isUpdatingEdgeMasks, bounds.height > 0, cell.isDescendant(of: self) else { return }
            isUpdatingEdgeMasks = true
            defer { isUpdatingEdgeMasks = false }
            let queueMetrics = rowFadeMetrics(inHistory: false)
            let historyMetrics = historyHeight > 0 ? rowFadeMetrics(inHistory: true) : queueMetrics
            let viewportMetrics = viewportFadeMetrics()
            let metrics = edgeFadeMetrics(for: cell, historyMetrics: historyMetrics,
                                          viewportMetrics: viewportMetrics, queueMetrics: queueMetrics)
            applyEdgeMask(to: cell, metrics: metrics)
        }

        private func edgeFadeMetrics(
            for cell: UICollectionViewCell,
            historyMetrics: EdgeFadeMetrics,
            viewportMetrics: EdgeFadeMetrics,
            queueMetrics: EdgeFadeMetrics
        ) -> EdgeFadeMetrics {
            switch section(for: cell) {
            case .history:
                return historyMetrics
            case .header:
                return viewportMetrics
            case .queue:
                // The pinned and scrolling halves meet here. A row fade would cut through the title.
                if (cell as? EdgeFadedListCell)?.isAutoplayHeading == true {
                    return edgeFadeMetrics(top: queueMetrics.fadeTop, topFadeHeight: 0)
                }
                return queueMetrics
            case nil:
                let y = convert(cell.bounds, from: cell).minY
                if y < historyHeight {
                    return historyMetrics
                } else if y < historyHeight + songHeaderHeight {
                    return viewportMetrics
                } else {
                    return queueMetrics
                }
            }
        }

        func animateTransitionEdgeMask(for cell: EdgeFadedListCell, deltaY: CGFloat, matching spring: CABasicAnimation?) {
            if let animation = spring?.copy() as? CABasicAnimation {
                animation.delegate = nil
                animation.isAdditive = true
                animation.valueFunction = nil
                animation.keyPath = "position"
                animation.byValue = nil
                animation.toValue = NSValue(cgPoint: .zero)
                if animation.beginTime == 0 {
                    animation.beginTime = cell.layer.convertTime(CACurrentMediaTime(), from: nil)
                }
                cell.edgeMaskTransition = (animation, deltaY)
            }
            updateEdgeMask(for: cell)
        }

        fileprivate func clearEdgeMasks(for cell: UICollectionViewCell) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            clearEdgeMasks(in: cell.layer)
            CATransaction.commit()
            maskedCells.remove(cell)
        }

        private struct EdgeFadeMetrics {
            let fadeTop: CGFloat
            let fadeTopEnd: CGFloat
            let fadeBottomStart: CGFloat
            let fadeBottomEnd: CGFloat
            let viewportRect: CGRect
            let locations: [NSNumber]
        }

        private func topFadeStart(inHistory: Bool) -> CGFloat {
            if let header = inHistory ? historyHeader : queueHeader {
                return convert(header.bounds, from: header).maxY
            }
            return bounds.minY + adjustedContentInset.top
        }

        private func rowFadeMetrics(inHistory: Bool) -> EdgeFadeMetrics {
            if inHistory, historyHeight > 0 {
                let bottomEnd = min(bounds.maxY, historyHeight)
                let bottomStart = min(
                    bounds.maxY - NowPlayingQueueList.bottomFadeHeight,
                    historyHeight - NowPlayingQueueList.historyBottomInset
                )
                return edgeFadeMetrics(
                    top: topFadeStart(inHistory: true),
                    topFadeHeight: NowPlayingQueueList.topFadeHeight,
                    bottomEnd: bottomEnd,
                    bottomFadeHeight: max(0, bottomEnd - bottomStart)
                )
            }
            return edgeFadeMetrics(top: topFadeStart(inHistory: false), topFadeHeight: NowPlayingQueueList.topFadeHeight)
        }

        private func viewportFadeMetrics() -> EdgeFadeMetrics {
            let scrolledPastSongHeader = max(0, bounds.minY - queueRestOffset)
            return edgeFadeMetrics(top: bounds.minY, topFadeHeight: min(24, scrolledPastSongHeader))
        }

        private func edgeFadeMetrics(
            top fadeTop: CGFloat,
            topFadeHeight: CGFloat,
            bottomEnd: CGFloat? = nil,
            bottomFadeHeight: CGFloat = NowPlayingQueueList.bottomFadeHeight
        ) -> EdgeFadeMetrics {
            let fadeTopEnd = fadeTop + topFadeHeight
            let defaultBottomEnd = extraBottomInset > 0
                ? max(fadeTop, bounds.maxY - max(0, extraBottomInset - 8))
                : bounds.maxY
            let fadeBottomEnd = bottomEnd ?? defaultBottomEnd
            let fadeBottomStart = fadeBottomEnd - bottomFadeHeight
            let viewportRect = CGRect(
                x: bounds.minX - 64,
                y: fadeTop,
                width: bounds.width + 128,
                height: max(fadeBottomEnd - fadeTop, 0)
            )
            let totalHeight = max(fadeBottomEnd - fadeTop, 1)
            let topEndLoc = Double(min(max((fadeTopEnd - fadeTop) / totalHeight, 0), 1))
            let bottomStartLoc = Double(min(max((fadeBottomStart - fadeTop) / totalHeight, topEndLoc), 1))
            let bottomSpan = 1.0 - bottomStartLoc
            let locations: [NSNumber] = [
                0.0,
                NSNumber(value: 0.3 * topEndLoc),
                NSNumber(value: 0.65 * topEndLoc),
                NSNumber(value: topEndLoc),
                NSNumber(value: bottomStartLoc),
                NSNumber(value: bottomStartLoc + 0.35 * bottomSpan),
                NSNumber(value: bottomStartLoc + 0.7 * bottomSpan),
                1.0
            ]
            return EdgeFadeMetrics(
                fadeTop: fadeTop,
                fadeTopEnd: fadeTopEnd,
                fadeBottomStart: fadeBottomStart,
                fadeBottomEnd: fadeBottomEnd,
                viewportRect: viewportRect,
                locations: locations
            )
        }

        private func applyEdgeMask(to cell: UICollectionViewCell, metrics: EdgeFadeMetrics) {
            let listCell = cell as? EdgeFadedListCell
            guard listCell?.isLifted != true else { return }
            let cellFrame = convert(cell.bounds, from: cell)
            if listCell?.isAnimatingTrackTransition != true,
               cellFrame.minY >= metrics.fadeTopEnd && cellFrame.maxY <= metrics.fadeBottomStart {
                if maskedCells.contains(cell) {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    clearEdgeMasks(in: cell.layer)
                    CATransaction.commit()
                    maskedCells.remove(cell)
                }
                return
            }

            maskedCells.add(cell)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            var targets: [CALayer] = []
            collectEdgeMaskTargets(in: cell.layer, targets: &targets)
            for target in targets {
                let mask = setEdgeMask(on: target, metrics: metrics)
                if let transition = listCell?.edgeMaskTransition {
                    // Rebase the model frame as the list scrolls. The inverse spring only
                    // compensates the animated row translation, so the fade stays at the edge.
                    if mask.animation(forKey: QueueEdgeMaskLayer.trackTransitionKey) == nil,
                       let animation = transition.spring.copy() as? CABasicAnimation {
                        let origin = target.convert(CGPoint.zero, from: layer)
                        let offset = target.convert(CGPoint(x: 0, y: -transition.deltaY), from: layer)
                        animation.fromValue = NSValue(cgPoint: CGPoint(x: offset.x - origin.x, y: offset.y - origin.y))
                        mask.add(animation, forKey: QueueEdgeMaskLayer.trackTransitionKey)
                    }
                } else {
                    mask.removeAnimation(forKey: QueueEdgeMaskLayer.trackTransitionKey)
                }
            }
            CATransaction.commit()
        }

        private func clearEdgeMasks(in layer: CALayer) {
            if layer.mask is QueueEdgeMaskLayer {
                layer.mask = nil
            }
            for sublayer in layer.sublayers ?? [] {
                clearEdgeMasks(in: sublayer)
            }
        }

        @discardableResult
        private func collectEdgeMaskTargets(in layer: CALayer, targets: inout [CALayer]) -> Bool {
            // This UIKit layer survives artwork loading; the hosted rounded clip stays inside it.
            if layer is NowPlayingQueueArtworkSurface.Surface.EdgeFadeLayer {
                targets.append(layer)
                return true
            }

            let firstChildTarget = targets.count
            let hasFilter = layer.compositingFilter != nil
            var descendantsNeedSeparateMasks = false
            for sublayer in layer.sublayers ?? [] {
                if collectEdgeMaskTargets(in: sublayer, targets: &targets) {
                    descendantsNeedSeparateMasks = true
                }
            }

            let hasCustomMask = layer.mask != nil && !(layer.mask is QueueEdgeMaskLayer)
            if (hasFilter || !descendantsNeedSeparateMasks) && !hasCustomMask {
                for target in targets[firstChildTarget...] where target.mask is QueueEdgeMaskLayer {
                    target.mask = nil
                }
                targets.removeSubrange(firstChildTarget...)
                targets.append(layer)
            } else if layer.mask is QueueEdgeMaskLayer {
                layer.mask = nil
            }
            return hasFilter || descendantsNeedSeparateMasks
        }

        private func setEdgeMask(on targetLayer: CALayer, metrics: EdgeFadeMetrics) -> QueueEdgeMaskLayer {
            let maskLayer = (targetLayer.mask as? QueueEdgeMaskLayer) ?? QueueEdgeMaskLayer()
            let localRect = targetLayer.convert(metrics.viewportRect, from: self.layer)
            let topY = targetLayer.convert(CGPoint(x: 0, y: metrics.fadeTop), from: self.layer).y
            let bottomY = targetLayer.convert(CGPoint(x: 0, y: metrics.fadeBottomEnd), from: self.layer).y
            let isFlippedY = topY > bottomY
            let startPoint = CGPoint(x: 0.5, y: isFlippedY ? 1 : 0)
            let endPoint = CGPoint(x: 0.5, y: isFlippedY ? 0 : 1)
            let scale = window?.screen.scale ?? traitCollection.displayScale

            if maskLayer.frame != localRect { maskLayer.frame = localRect }
            if maskLayer.startPoint != startPoint { maskLayer.startPoint = startPoint }
            if maskLayer.endPoint != endPoint { maskLayer.endPoint = endPoint }
            if maskLayer.contentsScale != scale { maskLayer.contentsScale = scale }
            if maskLayer.locations != metrics.locations { maskLayer.locations = metrics.locations }
            if targetLayer.mask !== maskLayer { targetLayer.mask = maskLayer }
            return maskLayer
        }
    }

    final class OverflowContainer: UIView {
        let collectionView: UICollectionView
        var overflow: CGFloat {
            didSet { setNeedsLayout() }
        }

        init(collectionView: UICollectionView, overflow: CGFloat) {
            self.collectionView = collectionView
            self.overflow = overflow
            super.init(frame: .zero)
            clipsToBounds = false
            addSubview(collectionView)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            let targetFrame = bounds.insetBy(dx: -overflow, dy: 0)
            guard collectionView.frame != targetFrame else { return }
            let hadZeroHeight = collectionView.bounds.height == 0 && targetFrame.height > 0
            let queueOffset = (collectionView as? EdgeFadedCollectionView).map {
                $0.contentOffset.y - $0.queueRestOffset
            } ?? 0
            collectionView.frame = targetFrame
            if hadZeroHeight, let faded = collectionView as? EdgeFadedCollectionView, faded.historyHeight > 0 {
                faded.layoutIfNeeded()
                let targetY = faded.queueRestOffset + max(0, queueOffset)
                if abs(faded.contentOffset.y - targetY) > 0.5 {
                    faded.setContentOffset(CGPoint(x: faded.contentOffset.x, y: targetY), animated: false)
                }
            }
        }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            collectionView.frame.contains(point)
        }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            guard let hit = super.hitTest(point, with: event) else { return nil }
            // Keep the side margins available to the enclosing player pan.
            return bounds.contains(point) ? hit : self
        }
    }

    @Observable final class HeadingPosition {
        var shift: CGFloat = 0
        var height: CGFloat = 0

        func update(shift: CGFloat, height: CGFloat) {
            if self.shift != shift { self.shift = shift }
            if self.height != height { self.height = height }
        }
    }

    private struct QueueHeading: View {
        let player: PlayerState
        let autoplay: Bool
        let subtitle: String

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    if autoplay { Image(systemName: "infinity") }
                    Text(autoplay ? "自动连播" : "继续播放")
                }
                .font(.headline.bold())
                .nowPlayingPrimary()
                .accessibilityAddTraits(.isHeader)
                NowPlayingVibrantLabel(text: autoplay ? player.autoplaySubtitle : subtitle, fontSize: 13)
            }
        }
    }

    private struct PinnedHeading: View {
        let player: PlayerState
        let position: HeadingPosition
        let subtitle: String
        let autoplayOnly: Bool

        var body: some View {
            let shift = autoplayOnly ? 0 : position.shift
            QueueHeading(player: player, autoplay: autoplayOnly, subtitle: subtitle)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .offset(y: -shift)
                .accessibilityHidden(shift > 0 && shift >= position.height)
                .overlay(alignment: .topLeading) {
                    if shift > 0 {
                        QueueHeading(player: player, autoplay: true, subtitle: "")
                            .offset(y: position.height - shift)
                            .accessibilityHidden(shift < position.height)
                    }
                }
                .clipped()
                .transaction { $0.animation = nil }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching {
        nonisolated enum Section: Hashable, Sendable { case history, header, queue }
        nonisolated enum Item: Hashable, Sendable {
            case songHeader
            case empty
            case autoplayHeading
            case track(PlayerQueueEntry.ID)
            case history(PlayerHistoryEntry.ID)
        }

        private(set) var latest: NowPlayingQueueList?
        private var previousVisibleList: NowPlayingQueueList?
        private var entriesByID: [PlayerQueueEntry.ID: PlayerQueueEntry] = [:]
        private var historyByID: [PlayerHistoryEntry.ID: PlayerHistoryEntry] = [:]
        private var displayedHistory: [PlayerHistoryEntry] = []
        private var isReturningAfterHistoryClear = false
        private(set) var dataSource: UICollectionViewDiffableDataSource<Section, Item>?
        private weak var collectionView: EdgeFadedCollectionView?
        private var hasApplied = false
        private var requestedItemIdentifiers: [Item] = []
        private var currentItemIdentifiers: [Item] = []
        private var nativeOrderMatches = true
        private var snapshotTargetOffset: CGFloat?
        private var pendingReturnToQueueFromHistory = false
        private var contentRevision: UInt64 = 0
        private(set) var snapshotApplicationCount = 0
        private var prefetchedArtwork: [IndexPath: Task<Void, Never>] = [:]
        @MainActor
        private final class VisibleArtwork {
            let identity: String
            let task: Task<Void, Never>?
            let prefetch: Task<Void, Never>?
            var observer: Task<Void, Never>?
            var isCompleted: Bool

            init(identity: String, task: Task<Void, Never>?, prefetch: Task<Void, Never>?) {
                self.identity = identity
                self.task = task
                self.prefetch = prefetch
                self.isCompleted = (task == nil)
            }

            func cancel() {
                observer?.cancel()
                task?.cancel()
                prefetch?.cancel()
            }
        }
        private var visibleArtwork: [ObjectIdentifier: VisibleArtwork] = [:]

        func trailingActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
            guard case .track(let id) = dataSource?.itemIdentifier(for: indexPath),
                  entriesByID[id] != nil else { return nil }
            let action = UIContextualAction(style: .destructive, title: nil) { [weak self] _, _, completion in
                guard let latest = self?.latest, let entry = latest.player.upcomingQueueEntries.first(where: { $0.id == id }) else {
                    completion(false); return
                }
                latest.player.removeFromQueue(at: entry.queueIndex)
                completion(true)
            }
            action.image = UIImage(systemName: "minus.circle.fill")
            action.accessibilityLabel = "从继续播放列表删除"
            action.image?.accessibilityLabel = "从继续播放列表删除"
            action.backgroundColor = .systemRed
            return UISwipeActionsConfiguration(actions: [action])
        }

        func attach(to collectionView: EdgeFadedCollectionView, initial: NowPlayingQueueList) {
            latest = initial
            self.collectionView = collectionView
            initial.headerOffset?.queue = self
            collectionView.headerOffset = initial.headerOffset
            scrollFeedback = UIImpactFeedbackGenerator(style: .soft, view: collectionView)
            // Different UIHostingConfiguration content types need separate reuse pools.
            func makeRegistration() -> UICollectionView.CellRegistration<EdgeFadedListCell, Item> {
                UICollectionView.CellRegistration { [weak self] cell, _, item in
                    cell.edgeFadeCollectionView = self?.collectionView
                    self?.configure(cell, item: item)
                }
            }
            let songHeaderRegistration = makeRegistration()
            let emptyRegistration = makeRegistration()
            let trackRegistration = makeRegistration()
            let historyRegistration = makeRegistration()
            let dataSource = UICollectionViewDiffableDataSource<Section, Item>(
                collectionView: collectionView
            ) { collectionView, indexPath, item in
                let registration = switch item {
                case .songHeader: songHeaderRegistration
                case .empty, .autoplayHeading: emptyRegistration
                case .track: trackRegistration
                case .history: historyRegistration
                }
                return collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
            }
            let queueHeaderRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
                elementKind: UICollectionView.elementKindSectionHeader
            ) { [weak self] header, _, _ in
                self?.configureHeader(header)
            }
            let historyHeaderRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
                elementKind: UICollectionView.elementKindSectionHeader
            ) { [weak self] header, _, _ in
                self?.configureHistoryHeader(header)
            }
            dataSource.supplementaryViewProvider = { [weak self] collectionView, _, indexPath in
                let registration = self?.dataSource?.sectionIdentifier(for: indexPath.section) == .history
                    ? historyHeaderRegistration : queueHeaderRegistration
                return collectionView.dequeueConfiguredReusableSupplementary(using: registration, for: indexPath)
            }
            dataSource.reorderingHandlers.canReorderItem = { item in
                if case .track = item { true } else { false }
            }
            dataSource.reorderingHandlers.didReorder = { [weak self] transaction in
                self?.didReorder(transaction)
            }
            self.dataSource = dataSource
            update(with: initial)
        }

        @discardableResult
        func update(with list: NowPlayingQueueList, nativeOrder: [Item]? = nil) -> Bool {
            let wasVisible = latest?.visualsActive == true
            latest = list
            guard list.visualsActive else {
                if wasVisible {
                    isReturningAfterHistoryClear = false
                    collectionView?.prefetchDataSource = nil
                    cancelArtworkRequests()
                }
                return false
            }
            let interval = list.services?.diagnostics?.begin("QueueUpdate")
            defer { interval?() }
            guard let dataSource else { return false }
            let previousList = previousVisibleList
            previousVisibleList = list
            if previousList?.player !== list.player
                || (isReturningAfterHistoryClear && (!list.history.isEmpty || collectionView?.isScrollAnimating != true)) {
                isReturningAfterHistoryClear = false
            }
            let previousHistory = displayedHistory
            let history = isReturningAfterHistoryClear ? previousHistory : list.history
            collectionView?.songHeaderHeight = list.headerHeight
            let trackChanged = hasApplied && !list.trackTransitionKey.isEmpty
                && previousList?.trackTransitionKey != list.trackTransitionKey
            let sameSong = previousList?.songHeader.song.id == list.songHeader.song.id
            let returnsToQueue = pendingReturnToQueueFromHistory
            pendingReturnToQueueFromHistory = false
            let entriesChanged = !hasApplied || previousList?.version != list.version || previousList?.autoplayStartID != list.autoplayStartID
            let historyChanged = previousHistory != history
            let historyOrderChanged = hasApplied
                ? historyChanged && previousHistory.map(\.id) != history.map(\.id)
                : !history.isEmpty
            let previousContentOffset = collectionView?.contentOffset.y ?? 0
            let previousQueueOffset = previousContentOffset - (collectionView?.queueRestOffset ?? 0)
            let staysInHistory = hasApplied && !previousHistory.isEmpty
                && previousQueueOffset < -HistoryStops.restTolerance && !history.isEmpty && !returnsToQueue
            let browsingDeepInQueue = previousQueueOffset >= list.headerHeight - HistoryStops.restTolerance
                || collectionView?.isTracking == true || collectionView?.isDecelerating == true
                || collectionView?.hasActiveDrag == true
            let insetChanged = previousList?.horizontalInset != list.horizontalInset
            let headerHeightChanged = hasApplied && previousList?.headerHeight != list.headerHeight
            let targetQueueOffset: CGFloat = if trackChanged && !browsingDeepInQueue && !sameSong {
                0
            } else if headerHeightChanged, let previousHeaderHeight = previousList?.headerHeight {
                NowPlayingRotationTransition.preservedQueueOffset(
                    previousOffset: previousQueueOffset,
                    previousHeaderHeight: previousHeaderHeight,
                    newHeaderHeight: list.headerHeight,
                    restTolerance: HistoryStops.restTolerance
                )
            } else {
                max(0, previousQueueOffset)
            }
            let historySizingChanged = hasApplied && !history.isEmpty && previousList.map {
                $0.historyRowHeight != list.historyRowHeight || $0.historyHeaderHeight != list.historyHeaderHeight
            } == true
            let headerChanged = previousList?.songHeader != list.songHeader
                || headerHeightChanged
            if headerHeightChanged || historySizingChanged {
                collectionView?.collectionViewLayout.invalidateLayout()
            }
            if historySizingChanged, !historyOrderChanged, let previousList, let collectionView {
                collectionView.historyHeight = list.historyHeight(count: history.count)
                collectionView.layoutIfNeeded()
                if staysInHistory {
                    let rowsFromHeader = (previousContentOffset - previousList.historyHeaderHeight) / previousList.historyRowHeight
                    let y = list.historyHeaderHeight + rowsFromHeader * list.historyRowHeight
                    let clamped = min(max(-collectionView.adjustedContentInset.top, y), collectionView.queueRestOffset)
                    collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: clamped), animated: false)
                } else if !isReturningAfterHistoryClear {
                    setQueueOffset(targetQueueOffset, in: collectionView, reason: "historySizingChanged")
                }
            }
            var refreshed = false
            if (previousList?.autoplayOnly != list.autoplayOnly || previousList?.subtitle != list.subtitle || previousList?.usesCompactPadHeader != list.usesCompactPadHeader || insetChanged || previousList?.player !== list.player),
               let header = collectionView?.queueHeader {
                configureHeader(header)
                refreshed = true
            }
            // Ownership changes hide the host, not its artwork subtree: replacing the image
            // after the list has applied its stationary edge mask would reveal an unfaded cover.
            if previousList?.showsSongHeader != list.showsSongHeader,
               let path = dataSource.indexPath(for: .songHeader),
               let cell = collectionView?.cellForItem(at: path) {
                cell.contentView.isHidden = !list.showsSongHeader
                refreshed = true
            }
            let becameActive = !wasVisible
            let becameSceneActive = previousList?.scenePhase != .active && list.scenePhase == .active
            let servicesChanged = previousList?.services !== list.services
            if servicesChanged { cancelArtworkRequests() }
            if !hasApplied || becameActive {
                collectionView?.prefetchDataSource = self
            }
            let dependenciesChanged = previousList.map {
                $0.player !== list.player || $0.actions !== list.actions
            } ?? false
            if insetChanged, let header = collectionView?.historyHeader {
                configureHistoryHeader(header)
            }
            defer {
                if (returnsToQueue || trackChanged || historyOrderChanged || headerHeightChanged), let collectionView {
                    if returnsToQueue {
                        animateReturnToQueue(in: collectionView, reason: "playFromHistory")
                    } else if staysInHistory, let target = snapshotTargetOffset {
                        collectionView.layoutIfNeeded()
                        if abs(collectionView.contentOffset.y - target) > 0.5 {
                            collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: target), animated: false)
                        }
                    } else if !staysInHistory && !isReturningAfterHistoryClear {
                        if historyOrderChanged || headerHeightChanged {
                            UIView.performWithoutAnimation {
                                collectionView.layoutIfNeeded()
                                let reason = trackChanged ? "trackChanged"
                                    : (historyOrderChanged ? "historyOrderChanged" : "headerHeightChanged")
                                setQueueOffset(targetQueueOffset, in: collectionView, reason: reason)
                            }
                        } else {
                            setQueueOffset(targetQueueOffset, in: collectionView, reason: "trackChanged")
                        }
                    }
                    scrollViewDidScroll(collectionView)
                }
                if becameActive || becameSceneActive || entriesChanged || historyChanged || trackChanged || servicesChanged {
                    requestVisibleArtwork(retryMissingCover: true)
                }
            }
            if let nativeOrder {
                currentItemIdentifiers = nativeOrder
                nativeOrderMatches = nativeOrder == requestedItemIdentifiers
            }
            guard entriesChanged || historyChanged || !nativeOrderMatches || insetChanged || headerChanged
                    || dependenciesChanged || servicesChanged || becameActive else { return refreshed }
            contentRevision &+= 1

            var changedItems: Set<Item> = []
            if entriesChanged {
                let previousEntries = entriesByID
                entriesByID = Dictionary(list.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                changedItems = Set(list.entries.compactMap { entry in
                    previousEntries[entry.id].map { $0.artworkIdentity != entry.artworkIdentity || $0.song != entry.song } == true ? .track(entry.id) : nil
                })
            }
            if historyChanged || !hasApplied {
                let previousHistory = historyByID
                displayedHistory = history
                historyByID = Dictionary(uniqueKeysWithValues: history.map { ($0.id, $0) })
                changedItems.formUnion(history.compactMap { entry in
                    guard let previous = previousHistory[entry.id], previous != entry else { return nil }
                    return .history(entry.id)
                })
            }
            if entriesChanged || historyOrderChanged || headerHeightChanged {
                requestedItemIdentifiers = history.map { .history($0.id) } + (list.headerHeight > 0 ? [.songHeader] : [])
                    + list.queueItems
                nativeOrderMatches = currentItemIdentifiers == requestedItemIdentifiers
            }
            if headerChanged || insetChanged || dependenciesChanged || servicesChanged { changedItems.insert(.songHeader) }
            if insetChanged { changedItems.insert(.empty) }

            if !hasApplied || !nativeOrderMatches {
                cancelPrefetches()
                let previousHistoryStop = collectionView.flatMap { historyStops(in: $0)?.rest }
                let previousHistoryIDs = previousHistory.map(\.id)
                let historyIDs = history.map(\.id)
                let historyAppendedCount = (history.count > previousHistory.count
                    && Array(historyIDs.prefix(previousHistory.count)) == previousHistoryIDs)
                    ? (history.count - previousHistory.count) : 0
                let historyPoppedCount = (previousHistory.count > history.count
                    && Array(previousHistoryIDs.prefix(history.count)) == historyIDs)
                    ? (previousHistory.count - history.count) : 0
                let previousEntryIDs = previousList?.entries.map(\.id) ?? []
                let entryIDs = list.entries.map(\.id)
                let queueStep: Int = if trackChanged {
                    if let firstNew = entryIDs.first, let step = previousEntryIDs.firstIndex(of: firstNew), step > 0 {
                        step
                    } else if let firstOld = previousEntryIDs.first, let step = entryIDs.firstIndex(of: firstOld), step > 0 {
                        -step
                    } else if previousEntryIDs.count == 1, entryIDs.isEmpty {
                        1
                    } else if previousEntryIDs.isEmpty, entryIDs.count == 1 {
                        -1
                    } else {
                        0
                    }
                } else {
                    0
                }
                var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
                if !history.isEmpty {
                    snapshot.appendSections([.history])
                    snapshot.appendItems(history.map { .history($0.id) }, toSection: .history)
                }
                collectionView?.historyHeight = list.historyHeight(count: history.count)
                if list.headerHeight > 0 {
                    snapshot.appendSections([.header])
                    snapshot.appendItems([.songHeader], toSection: .header)
                }
                snapshot.appendSections([.queue])
                snapshot.appendItems(list.queueItems, toSection: .queue)
                // Rotation adds or removes the song header. Surviving cells also need the new row margins.
                if hasApplied && insetChanged {
                    changedItems = Set(currentItemIdentifiers)
                }
                snapshot.reconfigureItems(requestedItemIdentifiers.filter(changedItems.contains))
                list.services?.diagnostics?.event("QueueSnapshot")
                snapshotTargetOffset = nil
                let historySectionToggled = previousHistory.isEmpty != history.isEmpty
                let followsNewestHistory = staysInHistory
                    && previousHistoryStop != nil
                    && previousQueueOffset >= (previousHistoryStop ?? 0) - 0.5
                    && (historyAppendedCount > 0 || historyPoppedCount > 0)
                    && collectionView?.isTracking != true
                    && collectionView?.isDecelerating != true
                if staysInHistory, let collectionView {
                    // Keep older rows in place. When viewing the newest end, keep SongHeader anchored on screen.
                    snapshotTargetOffset = min(previousContentOffset, collectionView.queueRestOffset - 0.5)
                    if followsNewestHistory {
                        snapshotTargetOffset = max(
                            -collectionView.adjustedContentInset.top,
                            collectionView.queueRestOffset + previousQueueOffset
                        )
                    }
                } else if !staysInHistory, historyOrderChanged, !historySectionToggled, let collectionView {
                    snapshotTargetOffset = collectionView.queueRestOffset + targetQueueOffset
                }
                snapshotApplicationCount += 1
                let application = snapshotApplicationCount
                let animatesDifferences = hasApplied && !becameActive && !returnsToQueue && !isReturningAfterHistoryClear
                    && !historyOrderChanged && !trackChanged && !headerHeightChanged
                if animatesDifferences {
                    dataSource.apply(snapshot, animatingDifferences: true) { [weak self] in
                        guard let self, self.snapshotApplicationCount == application else { return }
                        self.snapshotTargetOffset = nil
                        self.refreshVisibleDividers()
                    }
                    refreshVisibleDividers()
                } else {
                    UIView.performWithoutAnimation {
                        dataSource.apply(snapshot, animatingDifferences: false)
                        refreshVisibleDividers()
                        if let collectionView, !returnsToQueue {
                            if staysInHistory, let target = snapshotTargetOffset {
                                collectionView.layoutIfNeeded()
                                if abs(collectionView.contentOffset.y - target) > 0.5 {
                                    collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: target), animated: false)
                                }
                            } else if !staysInHistory && !isReturningAfterHistoryClear {
                                collectionView.layoutIfNeeded()
                                let reason = trackChanged ? "trackChanged" : "historyOrderChanged"
                                setQueueOffset(targetQueueOffset, in: collectionView, reason: reason)
                            }
                            collectionView.layoutIfNeeded()
                        }
                    }
                    self.snapshotTargetOffset = nil
                    if hasApplied, !becameActive, !returnsToQueue, !isReturningAfterHistoryClear, let collectionView {
                        let historySlideY: CGFloat = if followsNewestHistory {
                            if historyAppendedCount > 0 {
                                CGFloat(min(historyAppendedCount, 2)) * list.historyRowHeight
                            } else if historyPoppedCount > 0 {
                                -CGFloat(min(historyPoppedCount, 2)) * list.historyRowHeight
                            } else {
                                0
                            }
                        } else {
                            0
                        }
                        let queueSlideY = queueStep != 0
                            ? CGFloat(max(-2, min(2, queueStep))) * list.historyRowHeight
                            : 0
                        let insertedHistoryIDs = (followsNewestHistory && historyAppendedCount > 0)
                            ? Set(history.suffix(historyAppendedCount).map(\.id))
                            : []
                        animateTrackTransitionRows(
                            in: collectionView,
                            insertedHistoryIDs: insertedHistoryIDs,
                            historySlideY: historySlideY,
                            queueSlideY: queueSlideY,
                            animateSongHeader: trackChanged && !sameSong
                        )
                    }
                }
                currentItemIdentifiers = requestedItemIdentifiers
                nativeOrderMatches = true
                hasApplied = true
                return true
            }

            if let collectionView {
                UIView.performWithoutAnimation {
                    for indexPath in collectionView.indexPathsForVisibleItems {
                        guard let item = dataSource.itemIdentifier(for: indexPath),
                              let cell = collectionView.cellForItem(at: indexPath) as? UICollectionViewListCell else { continue }
                        let needsRefresh: Bool
                        switch item {
                        case .track, .history, .autoplayHeading:
                            needsRefresh = dependenciesChanged || insetChanged
                        case .songHeader:
                            needsRefresh = becameActive
                        case .empty:
                            needsRefresh = false
                        }
                        if changedItems.contains(item) || needsRefresh {
                            configure(cell, item: item)
                            refreshed = true
                        }
                    }
                }
            }
            return refreshed
        }

        func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell,
                            forItemAt indexPath: IndexPath) {
            guard let cell = cell as? UICollectionViewListCell,
                  let item = dataSource?.itemIdentifier(for: indexPath) else { return }
            requestVisibleArtwork(for: cell, item: item, at: indexPath)
            if let prepared = cell as? EdgeFadedListCell,
               prepared.contentRevision == contentRevision {
                cell.contentView.isHidden = item == .songHeader && latest?.showsSongHeader == false
                return
            }
            configure(cell, item: item)
        }

        private func requestVisibleArtwork(retryMissingCover: Bool = false) {
            guard latest?.visualsActive == true, let collectionView, let dataSource else { return }
            for indexPath in collectionView.indexPathsForVisibleItems {
                guard let item = dataSource.itemIdentifier(for: indexPath),
                      let cell = collectionView.cellForItem(at: indexPath) else { continue }
                requestVisibleArtwork(for: cell, item: item, at: indexPath, retryMissingCover: retryMissingCover)
            }
        }

        func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
            guard let latest, latest.visualsActive, let dataSource else { return }
            for indexPath in indexPaths where prefetchedArtwork[indexPath] == nil {
                guard let item = dataSource.itemIdentifier(for: indexPath),
                      let identity = artworkIdentity(for: item) else { continue }
                prefetchedArtwork[indexPath] = latest.services?.artwork.prepareQueue(identity, foreground: false)
            }
        }

        func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
            for indexPath in indexPaths { prefetchedArtwork.removeValue(forKey: indexPath)?.cancel() }
        }

        func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell,
                            forItemAt indexPath: IndexPath) {
            visibleArtwork.removeValue(forKey: ObjectIdentifier(cell))?.cancel()
        }

        private func requestVisibleArtwork(
            for cell: UICollectionViewCell,
            item: Item,
            at indexPath: IndexPath,
            retryMissingCover: Bool = false
        ) {
            guard let latest, latest.visualsActive else { return }
            let cellID = ObjectIdentifier(cell)
            let track = song(for: item)
            let identity = track?.artworkLoadID
            if let existing = visibleArtwork[cellID], existing.identity == identity {
                let needsRetry = retryMissingCover && track?.coverURL == nil && existing.isCompleted
                guard needsRetry else { return }
            }
            visibleArtwork.removeValue(forKey: cellID)?.cancel()
            if let identity {
                let task = latest.services?.artwork.prepareQueue(identity, foreground: true)
                let prefetch = prefetchedArtwork.removeValue(forKey: indexPath)
                let entry = VisibleArtwork(identity: identity, task: task, prefetch: prefetch)
                visibleArtwork[cellID] = entry
                if let task {
                    entry.observer = Task { @MainActor [weak entry] in
                        await task.value
                        entry?.isCompleted = true
                    }
                }
            }
        }

        private func song(for item: Item) -> PlayerTrack? {
            switch item {
            case .track(let id): entriesByID[id]?.song
            case .history(let id): historyByID[id]?.song
            case .songHeader, .empty, .autoplayHeading: nil
            }
        }

        private func artworkIdentity(for item: Item) -> String? {
            song(for: item)?.artworkLoadID
        }

        private func cancelPrefetches() {
            for task in prefetchedArtwork.values { task.cancel() }
            prefetchedArtwork.removeAll()
        }

        func cancelArtworkRequests() {
            cancelPrefetches()
            for request in visibleArtwork.values { request.cancel() }
            visibleArtwork.removeAll()
        }

        private func configureHeader(_ header: UICollectionViewListCell) {
            guard let latest else { return }
            header.backgroundConfiguration = .clear()
            guard let position = collectionView?.headingPosition else { return }
            let heading = PinnedHeading(player: latest.player, position: position, subtitle: latest.subtitle, autoplayOnly: latest.autoplayOnly)
            if latest.usesCompactPadHeader {
                header.contentConfiguration = UIHostingConfiguration {
                    HStack(alignment: .center, spacing: 12) {
                        heading
                        Spacer(minLength: 12)
                        NowPlayingPadQueueModeControls().padding(.bottom, 12)
                    }
                    .environment(latest.player)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .margins(.horizontal, latest.horizontalInset)
                .margins(.top, 0)
                .margins(.bottom, 0)
                .minSize(height: 0)
            } else {
                header.contentConfiguration = UIHostingConfiguration {
                    let modes = NowPlayingQueueModeControls()
                        .padding(.vertical, 3)
                        .frame(height: NowPlayingQueueList.modeControlsHeight)
                    VStack(alignment: .leading, spacing: 8) {
                        modes
                        heading
                    }
                    .environment(latest.player)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .margins(.horizontal, latest.horizontalInset)
                .margins(.top, 0)
                .margins(.bottom, 0)
                .minSize(height: 0)
            }
        }

        private func configureHistoryHeader(_ header: UICollectionViewListCell) {
            guard let latest else { return }
            header.backgroundConfiguration = .clear()
            header.contentConfiguration = UIHostingConfiguration {
                HStack {
                    Text("历史记录")
                        .font(.headline.bold())
                        .nowPlayingPrimary()
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { [weak self] in
                        self?.confirmHistoryClear()
                    } label: {
                        NowPlayingVibrantLabel(text: "清除", fontSize: 17)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .margins(.horizontal, latest.horizontalInset)
            .margins(.vertical, 0)
            .minSize(height: 0)
        }

        private func confirmHistoryClear() {
            guard let collectionView, collectionView.window != nil,
                  let player = latest?.player, !player.playbackHistory.isEmpty else { return }
            let presenter = sequence(first: collectionView as UIResponder, next: { $0.next })
                .compactMap { $0 as? UIViewController }.first
            guard let presenter, presenter.presentedViewController == nil else { return }

            let alert = UIAlertController(title: "清除播放历史？", message: nil, preferredStyle: .alert)
            alert.overrideUserInterfaceStyle = UIUserInterfaceStyle(latest?.geometry?.presentationColorScheme ?? .dark)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: "清除", style: .destructive) { [weak self] _ in
                if let self {
                    self.clearHistory(for: player)
                } else {
                    player.clearPlaybackHistory()
                }
            })
            presenter.present(alert, animated: true)
        }

        func clearHistory(for player: PlayerState) {
            guard let collectionView, latest?.player === player, !displayedHistory.isEmpty else {
                player.clearPlaybackHistory()
                return
            }
            // Removing the section would move Continue Playing before UIKit can scroll to it.
            isReturningAfterHistoryClear = true
            player.clearPlaybackHistory()
            animateReturnToQueue(in: collectionView, reason: "clearHistory")
            if !collectionView.isScrollAnimating { finishHistoryClear() }
        }

        private func finishHistoryClear() {
            guard isReturningAfterHistoryClear, var list = latest else { return }
            isReturningAfterHistoryClear = false
            list.history = list.player.playbackHistory
            update(with: list)
        }

        func configure(_ cell: UICollectionViewListCell, item: Item) {
            guard let latest else { return }
            let inset = latest.horizontalInset

            cell.directionalLayoutMargins = NSDirectionalEdgeInsets(
                top: 0, leading: 0, bottom: 0, trailing: inset + 1.5
            )
            (cell as? EdgeFadedListCell)?.isAutoplayHeading = item == .autoplayHeading
            (cell as? EdgeFadedListCell)?.usesRoundedLiftStyle = latest.usesCompactPadHeader
            if let listCell = cell as? EdgeFadedListCell {
                listCell.dividerLeadingInset = inset + 48 + 12
                listCell.dividerTrailingInset = inset
                listCell.showsBottomDivider = shouldShowBottomDivider(for: item, in: latest.queueItems)
            }
            cell.configurationUpdateHandler = nil
            if case .track = item {
                cell.automaticallyUpdatesBackgroundConfiguration = false
                // Keep the lifted material across metadata refreshes during a drag.
                if (cell as? EdgeFadedListCell)?.isLifted != true {
                    cell.backgroundConfiguration = .clear()
                }
            } else {
                if !cell.accessories.isEmpty { cell.accessories = [] }
                cell.backgroundConfiguration = .clear()
            }

            switch item {
            case .songHeader:
                cell.contentConfiguration = UIHostingConfiguration {
                    NowPlayingSongHeader(
                        song: latest.songHeader.song,
                        artworkNamespace: latest.songHeader.artworkNamespace,
                        usesReferenceLayout: true,
                        usesArtworkTransition: false,
                        showsArtwork: true,
                        artworkDecodeSize: latest.songHeader.artworkDecodeSize,
                        clipsToQueueEdges: true
                    )
                    .frame(height: NowPlayingSongHeader.referenceHeight)
                    .padding(.top, NowPlayingSongHeader.topInset)
                    .frame(height: latest.headerHeight + NowPlayingSongHeader.lift, alignment: .top)
                    .environment(latest.player)
                    .environment(latest.actions)
                    .environment(latest.services)
                    .environment(latest.geometry)
                    .environment(\.playerVisualsActive, latest.visualsActive)
                }
                .margins(.horizontal, inset)
                .margins(.vertical, 0)
                .minSize(height: 0)

            case .autoplayHeading:
                cell.contentConfiguration = UIHostingConfiguration {
                    QueueHeading(player: latest.player, autoplay: true, subtitle: "")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .margins(.horizontal, inset)
                .margins(.vertical, 12)
                .minSize(height: 0)

            case .empty:
                cell.contentConfiguration = UIHostingConfiguration {
                    ContentUnavailableView(
                        "后面没有要播放的曲目了",
                        systemImage: "list.bullet"
                    )
                    .foregroundStyle(.white)
                    .listRowSeparator(.hidden)
                    .frame(maxWidth: .infinity)
                }
                .margins(.horizontal, inset)
                .margins(.vertical, 24)
                .minSize(height: 0)

            case .track(let id):
                guard let entry = entriesByID[id] else { return }
                cell.contentConfiguration = UIHostingConfiguration {
                    NowPlayingQueueRow(song: { entry.song }) { [weak self] in
                        self?.playUpcoming(id)
                    }
                    .environment(latest.player)
                    .environment(latest.actions)
                    .environment(latest.services)
                    .environment(latest.geometry)
                    .listRowSeparator(.hidden)
                }
                .margins(.leading, inset)
                .margins(.trailing, 0)
                .margins(.vertical, 4)
                .minSize(height: 0)
                if cell.accessories.count != 1 || cell.accessories.first?.accessoryType != .reorder {
                    cell.accessories = [
                        .reorder(displayed: .always,
                                 options: .init(tintColor: UIColor.white.withAlphaComponent(NowPlayingVisualHierarchy.queueReorderTintAlpha)))
                    ]
                }

            case .history(let id):
                guard let entry = historyByID[id] else { return }
                cell.contentConfiguration = UIHostingConfiguration {
                    NowPlayingQueueRow(song: { entry.song }) { [weak self] in
                        self?.playFromHistory(id)
                    }
                    .environment(\.playerHistoryMenuEvent, id)
                    .environment(latest.player)
                    .environment(latest.actions)
                    .environment(latest.services)
                    .environment(latest.geometry)
                    .listRowSeparator(.hidden)
                }
                .margins(.horizontal, inset)
                .margins(.vertical, 4)
                .minSize(height: 0)
            }
            cell.contentView.isHidden = item == .songHeader && !latest.showsSongHeader
            (cell as? EdgeFadedListCell)?.contentRevision = contentRevision
        }

        func playUpcoming(_ id: UUID) {
            guard let latest, let entry = latest.player.upcomingQueueEntries.first(where: { $0.id == id }) else { return }
            latest.onPlay(entry.queueIndex)
        }

        func playFromHistory(_ id: PlayerHistoryEntry.ID) {
            guard let latest, !isReturningAfterHistoryClear, historyByID[id] != nil else { return }
            let previousTrack = latest.player.currentTrackTransitionKey
            pendingReturnToQueueFromHistory = true
            latest.player.playFromHistory(id)
            // A stale history row can produce no playback update.
            if pendingReturnToQueueFromHistory, latest.player.currentTrackTransitionKey == previousTrack {
                pendingReturnToQueueFromHistory = false
                if let collectionView {
                    animateReturnToQueue(in: collectionView, reason: "playFromHistory")
                }
            }
        }

        private func animateTrackTransitionRows(
            in collectionView: EdgeFadedCollectionView,
            insertedHistoryIDs: Set<PlayerHistoryEntry.ID>,
            historySlideY: CGFloat,
            queueSlideY: CGFloat,
            animateSongHeader: Bool
        ) {
            guard historySlideY != 0 || queueSlideY != 0 || animateSongHeader, let dataSource else { return }

            var animatedRows: [(cell: EdgeFadedListCell, generation: UInt64, deltaY: CGFloat)] = []
            var songHeaderCell: UICollectionViewCell?

            UIView.performWithoutAnimation {
                for indexPath in collectionView.indexPathsForVisibleItems {
                    guard let item = dataSource.itemIdentifier(for: indexPath),
                          let cell = collectionView.cellForItem(at: indexPath) else { continue }
                    switch item {
                    case .history(let id) where historySlideY != 0:
                        guard let listCell = cell as? EdgeFadedListCell else { continue }
                        listCell.layoutIfNeeded()
                        listCell.transitionGeneration &+= 1
                        listCell.isAnimatingTrackTransition = true
                        listCell.transform = CGAffineTransform(translationX: 0, y: historySlideY)
                        listCell.alpha = insertedHistoryIDs.contains(id) ? 0.35 : 1
                        listCell.edgeMaskTransition = nil
                        collectionView.updateEdgeMask(for: listCell)
                        animatedRows.append((listCell, listCell.transitionGeneration, historySlideY))

                    case .track where queueSlideY != 0:
                        guard let listCell = cell as? EdgeFadedListCell else { continue }
                        listCell.layoutIfNeeded()
                        listCell.transitionGeneration &+= 1
                        listCell.isAnimatingTrackTransition = true
                        listCell.transform = CGAffineTransform(translationX: 0, y: queueSlideY)
                        listCell.alpha = 1
                        listCell.edgeMaskTransition = nil
                        collectionView.updateEdgeMask(for: listCell)
                        animatedRows.append((listCell, listCell.transitionGeneration, queueSlideY))

                    case .songHeader where animateSongHeader:
                        cell.layoutIfNeeded()
                        cell.contentView.transform = .identity
                        cell.contentView.alpha = 0.15
                        songHeaderCell = cell

                    default:
                        break
                    }
                }
            }

            if !animatedRows.isEmpty {
                UIView.animate(
                    withDuration: 0.28,
                    delay: 0,
                    usingSpringWithDamping: 1,
                    initialSpringVelocity: 0,
                    options: [.allowUserInteraction, .beginFromCurrentState]
                ) {
                    for (cell, _, deltaY) in animatedRows {
                        cell.transform = .identity
                        cell.alpha = 1
                        let spring = cell.layer.animation(forKey: "transform") as? CABasicAnimation
                        collectionView.animateTransitionEdgeMask(for: cell, deltaY: deltaY, matching: spring)
                    }
                } completion: { _ in
                    for (cell, generation, _) in animatedRows where cell.transitionGeneration == generation {
                        cell.isAnimatingTrackTransition = false
                        cell.edgeMaskTransition = nil
                        collectionView.updateEdgeMask(for: cell)
                    }
                }
            }

            if let songHeaderCell {
                UIView.animate(
                    withDuration: 0.22,
                    delay: 0,
                    options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
                ) {
                    songHeaderCell.contentView.alpha = 1
                }
            }
        }

        func preparePageTransition(returningToQueue: Bool) {
            guard let collectionView else { return }
            if collectionView.isDecelerating || collectionView.isScrollAnimating {
                collectionView.stopScrollingAndZooming()
            }
            if returningToQueue {
                snapshotTargetOffset = nil
                collectionView.layoutIfNeeded()
                setQueueOffset(0, in: collectionView, reason: "returnToQueue")
            }
            scrollViewDidScroll(collectionView)
        }

        private func animateReturnToQueue(in collectionView: EdgeFadedCollectionView, reason: String) {
            collectionView.layoutIfNeeded()
            setQueueOffset(0, in: collectionView, reason: reason, animated: true)
        }

        private func setQueueOffset(_ offset: CGFloat, in collectionView: EdgeFadedCollectionView,
                                    reason: String, animated: Bool = false) {
            let target = collectionView.queueRestOffset + offset
            guard abs(collectionView.contentOffset.y - target) > 0.5 else { return }
            latest?.services?.diagnostics?.queueScroll("setContentOffset reason=\(reason) targetY=\(target) currentY=\(collectionView.contentOffset.y) animated=\(animated)")
            collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: target), animated: animated)
        }

        func collectionView(
            _ collectionView: UICollectionView,
            targetContentOffsetForProposedContentOffset proposedContentOffset: CGPoint
        ) -> CGPoint {
            guard let snapshotTargetOffset else { return proposedContentOffset }
            return CGPoint(x: proposedContentOffset.x, y: snapshotTargetOffset)
        }

        func moveUpcoming(_ id: UUID, relativeTo neighbor: UUID, after: Bool) {
            guard let latest else { return }
            let live = latest.player.upcomingQueueEntries
            guard let source = live.firstIndex(where: { $0.id == id }),
                  let adjacent = live.firstIndex(where: { $0.id == neighbor }) else {
                if latest.version == latest.player.upcomingQueueVersion, !nativeOrderMatches {
                    update(with: latest, nativeOrder: currentItemIdentifiers)
                }
                return
            }
            latest.onMove(IndexSet(integer: source), after ? adjacent + 1 : adjacent)
        }

        private func shouldShowBottomDivider(for item: Item, in queueItems: [Item]) -> Bool {
            guard latest?.usesCompactPadHeader == true, case .track = item else { return false }
            guard let index = queueItems.firstIndex(of: item) else { return false }
            let nextIndex = queueItems.index(after: index)
            guard queueItems.indices.contains(nextIndex), case .track = queueItems[nextIndex] else {
                return false
            }
            return true
        }

        private func refreshVisibleDividers() {
            guard let collectionView, let dataSource, let latest else { return }
            let queueItems = dataSource.snapshot().itemIdentifiers(inSection: .queue)
            let inset = latest.horizontalInset
            for indexPath in collectionView.indexPathsForVisibleItems {
                guard let cell = collectionView.cellForItem(at: indexPath) as? EdgeFadedListCell,
                      let item = dataSource.itemIdentifier(for: indexPath) else { continue }
                cell.dividerLeadingInset = inset + 48 + 12
                cell.dividerTrailingInset = inset
                cell.showsBottomDivider = shouldShowBottomDivider(for: item, in: queueItems)
            }
        }

        private func didReorder(
            _ transaction: NSDiffableDataSourceTransaction<Section, Item>
        ) {
            cancelPrefetches()
            currentItemIdentifiers = transaction.finalSnapshot.itemIdentifiers
            nativeOrderMatches = currentItemIdentifiers == requestedItemIdentifiers
            refreshVisibleDividers()
            guard let section = transaction.sectionTransactions.first(where: { $0.sectionIdentifier == .queue }) else { return }
            for change in section.difference.inferringMoves() {
                guard case let .remove(source, .track(id), destination?) = change else { continue }
                let final = section.finalSnapshot.items
                let after = destination > source
                let neighbor = after ? destination - 1 : destination + 1
                guard final.indices.contains(neighbor), case .track(let neighborID) = final[neighbor] else { return }
                moveUpcoming(id, relativeTo: neighborID, after: after)
                return
            }
        }


        func collectionView(
            _ collectionView: UICollectionView,
            targetIndexPathForMoveOfItemAt originalIndexPath: IndexPath,
            toProposedIndexPath proposedIndexPath: IndexPath
        ) -> IndexPath {
            clampedMoveTarget(from: originalIndexPath, to: proposedIndexPath)
        }

        func collectionView(
            _ collectionView: UICollectionView,
            targetIndexPathForMoveFromItemAt originalIndexPath: IndexPath,
            toProposedIndexPath proposedIndexPath: IndexPath
        ) -> IndexPath {
            clampedMoveTarget(from: originalIndexPath, to: proposedIndexPath)
        }

        private func clampedMoveTarget(from original: IndexPath, to proposed: IndexPath) -> IndexPath {
            guard proposed.section == original.section else {
                return IndexPath(item: proposed.section < original.section ? 0 : max(original.item, 0), section: original.section)
            }
            if let divider = dataSource?.indexPath(for: .autoplayHeading), divider.section == original.section {
                let item = original.item < divider.item
                    ? min(proposed.item, divider.item - 1)
                    : max(proposed.item, divider.item + 1)
                return IndexPath(item: item, section: original.section)
            }
            return proposed
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let latest else { return }
            let historyHeight = collectionView?.historyHeight ?? 0
            let offset = scrollView.contentOffset.y - (historyHeight - scrollView.adjustedContentInset.top)
            if isReturningAfterHistoryClear, !scrollView.isScrollAnimating,
               offset >= -HistoryStops.restTolerance {
                finishHistoryClear()
            }
            let headerOffset = clampedHeaderOffset(for: offset, headerHeight: latest.headerHeight)
            if scrollView.isDragging, let start = dragStartOffset,
               let stops = historyStops(in: scrollView) {
                let armed = stops.isArmed(from: start, at: offset)
                if armed != isHistoryThresholdArmed {
                    isHistoryThresholdArmed = armed
                    if armed {
                        playScrollFeedback()
                    }
                }
            }
            if scrollView.isDragging, let previousOffset = pendingCollapseFeedbackOffset {
                pendingCollapseFeedbackOffset = max(Self.collapseFeedbackDeadzone, headerOffset)
                if headerOffset > previousOffset, maximumScrollOffset(in: scrollView) >= latest.headerHeight {
                    pendingCollapseFeedbackOffset = nil
                    playScrollFeedback()
                }
            }
            if let header = latest.headerOffset, header.rawPoints != -offset { header.rawPoints = -offset }
            latest.onScroll(min(offset, latest.headerHeight))
        }

        private func clampedHeaderOffset(for offset: CGFloat, headerHeight: CGFloat) -> CGFloat {
            guard offset > 0 else { return 0 }
            guard offset < headerHeight - HistoryStops.restTolerance else { return headerHeight }
            return offset
        }

        private var scrollFeedback: UIImpactFeedbackGenerator?
        var scrollFeedbackHandler: (() -> Void)?
        private var pendingCollapseFeedbackOffset: CGFloat?
        private var dragStartOffset: CGFloat?
        private var isHistoryThresholdArmed = false
        private var releaseSnap: (offset: CGFloat, preservesVelocity: Bool)?
        // UIScrollViewDelegate reports release velocity in points per millisecond.
        private static let nativeSnapVelocity: CGFloat = 0.25
        private static let fastSnapVelocity: CGFloat = 0.75
        private static let headerSnapVelocity: CGFloat = 0.08
        private static let headerDirectionalBias: CGFloat = 16
        private static let collapseFeedbackDeadzone: CGFloat = 6

        // Positions are relative to Continue Playing.
        struct HistoryStops {
            static let triggerDistance: CGFloat = 96
            static let minFlickDisplacement: CGFloat = 24
            static let flickVelocity: CGFloat = 0.35
            static let restTolerance: CGFloat = 0.5
            let rest: CGFloat
            let revealThreshold: CGFloat
            var exitThreshold: CGFloat { max(rest, -Self.triggerDistance) }

            init(height: CGFloat, readableHeight: CGFloat) {
                rest = -min(height, max(Self.triggerDistance, readableHeight))
                revealThreshold = -min(height, Self.triggerDistance)
            }

            func isArmed(from start: CGFloat, at offset: CGFloat) -> Bool {
                if start >= -Self.restTolerance {
                    return start <= Self.restTolerance && offset <= revealThreshold
                }
                return offset >= exitThreshold
            }

            func releaseTarget(from start: CGFloat, at offset: CGFloat, projected: CGFloat,
                               velocity: CGFloat) -> CGFloat? {
                let movingDeeper = velocity < 0 && projected < offset
                if start >= -Self.restTolerance {
                    if velocity > 0 && projected >= 0 { return nil }
                    guard min(offset, projected) < 0 else { return nil }
                    // Returning from within the queue lands here. A new drag from rest can reveal History.
                    if start > Self.restTolerance { return 0 }
                    // Already at or past History's top edge (e.g. 1-item history rubber-banding)
                    // or flicking hard into/past it: let UIKit's native bounce/deceleration settle cleanly.
                    if offset <= rest { return nil }
                    if projected <= rest, movingDeeper { return nil }
                    let flickReveal = movingDeeper && velocity <= -Self.flickVelocity
                        && offset <= -Self.minFlickDisplacement && projected <= revealThreshold
                    let reveal = offset <= revealThreshold
                        || (movingDeeper && projected <= revealThreshold)
                        || flickReveal
                    return reveal ? rest : 0
                }

                // If the user already dragged past Continue Playing with upward momentum
                // (common with a 1-item history), let the scroll continue smoothly instead of yanking back.
                if offset > Self.restTolerance && velocity > 0 { return nil }
                // The gesture that exits History ends at Continue Playing when released inside History.
                if offset >= 0 || projected >= 0 { return 0 }
                let returning = velocity > 0 && projected > offset
                // Below the boundary magnet zone, allow free scrolling and stopping anywhere in History.
                if offset <= exitThreshold {
                    return returning && projected >= exitThreshold ? 0 : nil
                }
                if movingDeeper {
                    return projected < exitThreshold ? nil : exitThreshold
                }
                if returning {
                    return 0
                }
                return offset >= exitThreshold / 2 ? 0 : exitThreshold
            }
        }

        private func historyStops(in scrollView: UIScrollView) -> HistoryStops? {
            guard let height = collectionView?.historyHeight, height > 0 else { return nil }
            let readableHeight = scrollView.bounds.height - scrollView.adjustedContentInset.top
                - NowPlayingQueueList.bottomFadeHeight
            return HistoryStops(height: height, readableHeight: readableHeight)
        }

        private func snapTarget(in scrollView: UIScrollView, projectedY: CGFloat,
                                velocity: CGFloat) -> CGFloat? {
            let queueRest = (collectionView?.historyHeight ?? 0) - scrollView.adjustedContentInset.top
            if let start = dragStartOffset, let stops = historyStops(in: scrollView),
               let target = stops.releaseTarget(from: start, at: scrollView.contentOffset.y - queueRest,
                                                projected: projectedY - queueRest, velocity: velocity) {
                return queueRest + target
            }
            return headerDragTarget(in: scrollView, queueRest: queueRest, projectedY: projectedY, velocity: velocity)
        }

        private func playScrollFeedback() {
            if let scrollFeedbackHandler {
                scrollFeedbackHandler()
            } else {
                scrollFeedback?.impactOccurred()
            }
        }

        private func maximumScrollOffset(in scrollView: UIScrollView) -> CGFloat {
            scrollView.contentSize.height + scrollView.adjustedContentInset.bottom
                - scrollView.bounds.height + scrollView.adjustedContentInset.top - (collectionView?.historyHeight ?? 0)
        }

        private func headerDragTarget(in scrollView: UIScrollView, queueRest: CGFloat, projectedY: CGFloat,
                                      velocity: CGFloat) -> CGFloat? {
            let target = projectedY - queueRest
            let offset = scrollView.contentOffset.y - queueRest
            guard offset >= 0, target >= 0,
                  let headerHeight = latest?.headerHeight, headerHeight > 0, target <= headerHeight else { return nil }
            // Scroll velocity follows contentOffset; pan translation follows the finger.
            let fingerTranslation = scrollView.panGestureRecognizer.translation(in: scrollView).y
            let isScrollingDown = velocity > 0 || (velocity == 0 && fingerTranslation < 0)
            let isScrollingUp = velocity < 0 || (velocity == 0 && fingerTranslation > 0)
            let canHideHeader = maximumScrollOffset(in: scrollView) >= headerHeight
            let bias = min(Self.headerDirectionalBias, headerHeight / 2)

            if velocity >= Self.headerSnapVelocity, offset < headerHeight, canHideHeader {
                return queueRest + headerHeight
            }
            if velocity <= -Self.headerSnapVelocity, offset > 0 {
                return queueRest
            }
            if isScrollingDown, offset < headerHeight, canHideHeader {
                return queueRest + (target >= bias ? headerHeight : 0)
            }
            if isScrollingUp, offset > 0 {
                return queueRest + (target <= headerHeight - bias && canHideHeader ? 0 : (canHideHeader ? headerHeight : 0))
            }

            guard target > 0, target < headerHeight else { return nil }
            let hidesHeader = target >= headerHeight / 2 && canHideHeader
            return queueRest + (hidesHeader ? headerHeight : 0)
        }

        func scrollViewWillEndDragging(
            _ scrollView: UIScrollView,
            withVelocity velocity: CGPoint,
            targetContentOffset: UnsafeMutablePointer<CGPoint>
        ) {
            let projectedY = targetContentOffset.pointee.y
            let target = snapTarget(in: scrollView, projectedY: projectedY, velocity: velocity.y)
            let offset = scrollView.contentOffset.y
            if let target {
                let displacement = target - offset
                let projectedDisplacement = projectedY - offset
                let movesTowardTarget = displacement * velocity.y > 0
                let hasMomentum = abs(velocity.y) >= Self.nativeSnapVelocity
                    && (abs(projectedDisplacement) >= abs(displacement) * 0.35 || abs(velocity.y) >= Self.fastSnapVelocity)
                let preservesVelocity = movesTowardTarget && hasMomentum
                releaseSnap = (target, preservesVelocity)
                // Hand forward-moving snaps with sufficient momentum directly to UIKit's native deceleration.
                targetContentOffset.pointee.y = preservesVelocity ? target : offset
            } else {
                releaseSnap = nil
            }
            dragStartOffset = nil
            latest?.services?.diagnostics?.queueScroll(
                "scrollViewWillEndDragging offset=\(offset) velocity.y=\(velocity.y) "
                    + "projectedY=\(projectedY) snapY=\(String(describing: target)) "
                    + "preservesVelocity=\(releaseSnap?.preservesVelocity == true)"
            )
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            pendingCollapseFeedbackOffset = nil
            let offset = scrollView.contentOffset
            let target: CGFloat? = if decelerate && releaseSnap?.preservesVelocity == true {
                nil
            } else {
                releaseSnap?.offset ?? (!decelerate && dragStartOffset != nil
                    ? snapTarget(in: scrollView, projectedY: offset.y, velocity: 0) : nil)
            }
            releaseSnap = nil
            dragStartOffset = nil
            latest?.services?.diagnostics?.queueScroll(
                "scrollViewDidEndDragging offset=\(offset.y) decelerate=\(decelerate) "
                    + "target=\(String(describing: target)) willAnimate=\(target != nil && target != offset.y)"
            )
            if let target, target != offset.y {
                scrollView.setContentOffset(CGPoint(x: offset.x, y: target), animated: true)
            }
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            finishHistoryClear()
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            finishHistoryClear()
            guard let latest else { return }
            let historyHeight = collectionView?.historyHeight ?? 0
            let offset = scrollView.contentOffset.y - (historyHeight - scrollView.adjustedContentInset.top)
            dragStartOffset = offset
            releaseSnap = nil
            isHistoryThresholdArmed = historyStops(in: scrollView)?.isArmed(from: offset, at: offset) ?? false
            let clamped = clampedHeaderOffset(for: offset, headerHeight: latest.headerHeight)
            pendingCollapseFeedbackOffset = offset >= -HistoryStops.restTolerance
                ? max(Self.collapseFeedbackDeadzone, clamped)
                : nil
            scrollFeedback?.prepare()
            latest.services?.diagnostics?.queueScroll(
                "scrollViewWillBeginDragging offset=\(scrollView.contentOffset.y) queueOffset=\(offset)"
            )
        }
    }
}
