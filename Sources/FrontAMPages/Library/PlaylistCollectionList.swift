import FrontAMCore
import SwiftUI
import UIKit

public struct GenericCollectionList<Item: Identifiable & Equatable>: UIViewControllerRepresentable where Item.ID == String {
    public let items: [Item]
    public let menu: (Item) -> UIMenu
    public let open: (Item, @escaping () -> UIView?) -> Void
    public let moveItem: ((_ id: String, _ folderID: String) -> Void)?
    public let shelfItem: (Item) -> LibraryShelfItem
    public let route: (Item) -> LibraryRoute
    public var deselectsImmediately = false
    public var header: AnyView? = nil
    public var wrapsAccessibilityText = false
    public var bottomPadding: CGFloat = 0
    public var allowsDragging = true

    public init(items: [Item], menu: @escaping (Item) -> UIMenu,
                open: @escaping (Item, @escaping () -> UIView?) -> Void,
                moveItem: ((String, String) -> Void)? = nil,
                shelfItem: @escaping (Item) -> LibraryShelfItem, route: @escaping (Item) -> LibraryRoute,
                deselectsImmediately: Bool = false, header: AnyView? = nil,
                wrapsAccessibilityText: Bool = false, bottomPadding: CGFloat = 0, allowsDragging: Bool = true) {
        self.items = items
        self.menu = menu
        self.open = open
        self.moveItem = moveItem
        self.shelfItem = shelfItem
        self.route = route
        self.deselectsImmediately = deselectsImmediately
        self.header = header
        self.wrapsAccessibilityText = wrapsAccessibilityText
        self.bottomPadding = bottomPadding
        self.allowsDragging = allowsDragging
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeUIViewController(context: Context) -> UICollectionViewController {
        let coordinator = context.coordinator
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.backgroundColor = .clear
        configuration.itemSeparatorHandler = { [weak coordinator] indexPath, separator in
            coordinator?.separator(at: indexPath, base: separator) ?? separator
        }
        let controller = PlaylistListController(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
        let collectionView = controller.collectionView!
        collectionView.backgroundColor = .clear
        collectionView.contentInset.bottom = bottomPadding
        collectionView.delegate = coordinator
        collectionView.prefetchDataSource = coordinator
        collectionView.dragDelegate = coordinator
        collectionView.dropDelegate = coordinator
        collectionView.dragInteractionEnabled = allowsDragging
        coordinator.attach(to: collectionView, initial: self, environment: context.environment)
        return controller
    }

    public func updateUIViewController(_ controller: UICollectionViewController, context: Context) {
        if controller.collectionView.dragInteractionEnabled != allowsDragging {
            controller.collectionView.dragInteractionEnabled = allowsDragging
        }
        context.coordinator.update(with: self, environment: context.environment,
                                   animated: context.transaction.animation != nil && !context.transaction.disablesAnimations)
    }

    @MainActor
    public final class Coordinator: NSObject, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching, UICollectionViewDragDelegate, UICollectionViewDropDelegate {
        private typealias Row = PlaylistListController.Row

        private var latest: GenericCollectionList<Item>?
        private var itemsByID: [String: Item] = [:]
        private var dataSource: UICollectionViewDiffableDataSource<Int, Row>?
        private var hasApplied = false
        private var environment = EnvironmentValues()
        private weak var collectionView: UICollectionView?
        private var configuredColorScheme: ColorScheme?
        private var configuredDynamicTypeSize: DynamicTypeSize?
        private var configuredLocale: Locale?
        private let prefetchTasks = CollectionArtworkPrefetchTasks()

        private static var separatorLeading: CGFloat { 20 + 64 + 12 }
        private static var rowHeight: CGFloat { 80 }

        public func attach(to collectionView: UICollectionView, initial: GenericCollectionList<Item>, environment: EnvironmentValues) {
            self.collectionView = collectionView
            let registration = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
                switch row {
                case .header: self?.configureHeader(cell)
                case .item(let id): self?.configure(cell, id: id)
                }
            }
            dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, id in
                collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: id)
            }
            update(with: initial, environment: environment)
        }

        public func update(with list: GenericCollectionList<Item>, environment: EnvironmentValues, animated: Bool = false) {
            guard let dataSource else { return }
            self.environment = environment
            let previous = itemsByID
            let previousList = latest
            latest = list
            var rows: [Row] = []
            var unique: [String: Item] = [:]
            var changed: [Row] = []

            if list.header != nil, let path = dataSource.indexPath(for: .header),
               let cell = collectionView?.cellForItem(at: path) as? UICollectionViewListCell {
                configureHeader(cell)
            }
            let appearanceChanged = configuredColorScheme != environment.colorScheme
                || configuredDynamicTypeSize != environment.dynamicTypeSize || configuredLocale != environment.locale
            for item in list.items where unique[item.id] == nil {
                unique[item.id] = item
                let row = Row.item(item.id)
                rows.append(row)
                if let old = previous[item.id], old != item || appearanceChanged { changed.append(row) }
            }
            itemsByID = unique
            let sameStructure = (previousList?.header != nil) == (list.header != nil)
                && previousList?.items.elementsEqual(list.items, by: { $0.id == $1.id }) == true
            if hasApplied, sameStructure, changed.isEmpty { return }

            var snapshot: NSDiffableDataSourceSnapshot<Int, Row>
            if hasApplied, sameStructure {
                snapshot = dataSource.snapshot()
            } else {
                snapshot = NSDiffableDataSourceSnapshot<Int, Row>()
                snapshot.appendSections([0])
                if list.header != nil { snapshot.appendItems([.header]) }
                snapshot.appendItems(rows)
            }
            snapshot.reconfigureItems(changed)
            let needsLayout = configuredDynamicTypeSize != environment.dynamicTypeSize
            configuredColorScheme = environment.colorScheme
            configuredDynamicTypeSize = environment.dynamicTypeSize
            configuredLocale = environment.locale
            dataSource.apply(snapshot, animatingDifferences: hasApplied && animated && !environment.accessibilityReduceMotion) { [weak self] in
                if needsLayout { self?.collectionView?.collectionViewLayout.invalidateLayout() }
            }
            hasApplied = true
        }

        private func item(at indexPath: IndexPath) -> Item? {
            guard case .item(let id) = dataSource?.itemIdentifier(for: indexPath) else { return nil }
            return itemsByID[id]
        }

        private func configureHeader(_ cell: UICollectionViewListCell) {
            let header = latest?.header
            let environment = environment
            cell.contentConfiguration = UIHostingConfiguration {
                header.libraryHostedAppearance(environment)
            }.margins(.all, 0)
            cell.backgroundConfiguration = .clear()
            cell.accessories = []
            cell.accessibilityTraits = []
        }

        private func configure(_ cell: UICollectionViewListCell, id: String) {
            guard let item = itemsByID[id], let latest else { return }
            let environment = environment
            cell.contentConfiguration = UIHostingConfiguration {
                PlaylistListRow(item: latest.shelfItem(item), usesCellArtwork: true,
                                wrapsAccessibilityText: latest.wrapsAccessibilityText)
                    .libraryHostedAppearance(environment)
                    .environment(\.nativeArtworkSurfaceEnabled, false)
            }
                .margins(.leading, 20)
                .margins(.trailing, 8)
                .margins(.vertical, 0)
                .minSize(height: Self.rowHeight)
            cell.backgroundConfiguration = cell.defaultBackgroundConfiguration()
            cell.accessories = [.disclosureIndicator()]
            cell.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
            cell.accessibilityTraits = .button
        }

        public func separator(at indexPath: IndexPath, base: UIListSeparatorConfiguration) -> UIListSeparatorConfiguration {
            var separator = base
            separator.topSeparatorVisibility = .hidden
            if case .header = dataSource?.itemIdentifier(for: indexPath) {
                separator.bottomSeparatorVisibility = .hidden
                return separator
            }
            let isLast = indexPath.item == (dataSource?.snapshot().numberOfItems ?? 0) - 1
            separator.bottomSeparatorVisibility = isLast ? .hidden : .visible
            separator.bottomSeparatorInsets = NSDirectionalEdgeInsets(top: 0, leading: Self.separatorLeading, bottom: 0, trailing: 20)
            return separator
        }

        public func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
            item(at: indexPath) != nil
        }

        public func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
            item(at: indexPath) != nil
        }

        public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            let deselectsImmediately = latest?.deselectsImmediately == true
            defer {
                if deselectsImmediately {
                    collectionView.deselectItem(at: indexPath, animated: true)
                }
            }
            if let item = item(at: indexPath), let latest {
                latest.open(item) { [weak self] in
                    guard let self, let path = self.dataSource?.indexPath(for: .item(item.id)),
                          let cell = self.collectionView?.cellForItem(at: path) else { return nil }
                    return cell.libraryArtworkSource()
                }
            }
        }

        public func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
                            point: CGPoint) -> UIContextMenuConfiguration? {
            guard indexPaths.count == 1, let indexPath = indexPaths.first, let item = item(at: indexPath),
                  let latest else { return nil }
            let shelfItem = latest.shelfItem(item)
            let environment = environment
            let traits = collectionView.traitCollection.modifyingTraits {
                $0.preferredContentSizeCategory = UIContentSizeCategory(environment.dynamicTypeSize)
            }
            return UIContextMenuConfiguration(identifier: item.id as NSString) {
                let size = MenuPreviewCard.size(for: shelfItem.previewLines, compatibleWith: traits)
                let preview = UIHostingController(rootView: MenuPreviewCard(artwork: shelfItem.artwork, lines: shelfItem.previewLines)
                    .libraryHostedAppearance(environment)
                    .menuPreviewAppearance(environment.colorScheme)
                    .frame(width: size.width, height: size.height))
                preview.traitOverrides.preferredContentSizeCategory = traits.preferredContentSizeCategory
                preview.safeAreaRegions = []
                preview.preferredContentSize = size
                preview.view.backgroundColor = .clear
                return preview
            } actionProvider: { _ in
                latest.menu(item)
            }
        }

        public func collectionView(_ collectionView: UICollectionView,
                            willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
                            animator: any UIContextMenuInteractionCommitAnimating) {
            guard let id = configuration.identifier as? String, let item = itemsByID[id], let latest else { return }
            animator.preferredCommitStyle = .dismiss
            animator.addCompletion { [weak self] in
                latest.open(item) { [weak self] in
                    guard let self, let path = self.dataSource?.indexPath(for: .item(id)),
                          let cell = self.collectionView?.cellForItem(at: path) else { return nil }
                    return cell.libraryArtworkSource()
                }
            }
        }

        public func collectionView(_ collectionView: UICollectionView, itemsForBeginning session: UIDragSession,
                            at indexPath: IndexPath) -> [UIDragItem] {
            guard let item = item(at: indexPath), let latest else { return [] }
            let shelfItem = latest.shelfItem(item)
            let dragItem = UIDragItem(itemProvider: NSItemProvider(object: item.id as NSString))
            dragItem.localObject = item.id
            if let image = Self.thumbnail(for: shelfItem.artwork, scale: collectionView.traitCollection.displayScale) {
                dragItem.previewProvider = {
                    let view = UIImageView(image: image)
                    view.frame = CGRect(x: 0, y: 0, width: 64, height: 64)
                    let parameters = UIDragPreviewParameters()
                    parameters.visiblePath = UIBezierPath(roundedRect: view.bounds, cornerRadius: 8)
                    return UIDragPreview(view: view, parameters: parameters)
                }
            }
            return [dragItem]
        }

        private static func thumbnail(for artwork: Artwork, scale: CGFloat) -> UIImage? {
            let renderer = ImageRenderer(content: ArtworkView(artwork: artwork, cornerRadius: 8).frame(width: 64, height: 64))
            renderer.scale = scale
            return renderer.uiImage
        }

        public func collectionView(_ collectionView: UICollectionView, canHandle session: UIDropSession) -> Bool {
            latest?.moveItem != nil && session.localDragSession != nil
        }

        public func collectionView(_ collectionView: UICollectionView, dropSessionDidUpdate session: UIDropSession,
                            withDestinationIndexPath destinationIndexPath: IndexPath?) -> UICollectionViewDropProposal {
            guard let destinationIndexPath, let item = item(at: destinationIndexPath),
                  case .playlistFolder = (latest?.route(item)) else {
                return UICollectionViewDropProposal(operation: .cancel)
            }
            return UICollectionViewDropProposal(operation: .move, intent: .insertIntoDestinationIndexPath)
        }

        public func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
            guard let destination = coordinator.destinationIndexPath,
                  let targetItem = item(at: destination),
                  case .playlistFolder(let folderID) = latest?.route(targetItem), let latest else { return }
            let cell = collectionView.cellForItem(at: destination)
            for item in coordinator.items {
                guard let id = item.dragItem.localObject as? String else { continue }
                if let cell {
                    let target = CGRect(x: 20 + 32 - 1, y: cell.bounds.midY - 1, width: 2, height: 2)
                    coordinator.drop(item.dragItem, intoItemAt: destination, rect: target)
                }
                latest.moveItem?(id, folderID)
            }
        }

        public func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
            guard let latest else { return }
            let pixels = FrontAMArtworkSize.pixelSize(64 * max(1, collectionView.traitCollection.displayScale))
            let loadAction = environment.artworkLoadAction
            for path in indexPaths {
                guard let item = item(at: path) else { continue }
                let artwork = latest.shelfItem(item).artwork
                switch artwork {
                case .file(let url):
                    guard loadAction.provider.cached(url, pixels: pixels) == nil else { continue }
                    prefetchTasks.start(at: path, itemID: item.id) {
                        _ = await loadAction.provider.loadThumbnail(url, pixels: pixels)
                    }
                case .deferred(let loadID, _):
                    if loadAction.provider.cachedResolved(loadID, pixels: pixels) != nil { continue }
                    if let resolved = loadAction.provider.resolvedURL(for: loadID) {
                        prefetchTasks.start(at: path, itemID: item.id) {
                            _ = await loadAction.provider.loadThumbnail(resolved, pixels: pixels)
                        }
                        continue
                    }
                    prefetchTasks.start(at: path, itemID: item.id) {
                        if let file = await loadAction.resolve?(loadID) {
                            guard !Task.isCancelled else { return }
                            loadAction.provider.registerResolvedArtwork(loadID, url: file)
                            _ = await loadAction.provider.loadThumbnail(file, pixels: pixels)
                            return
                        }
                        guard !Task.isCancelled else { return }
                        loadAction(loadID)
                    }
                default:
                    break
                }
            }
        }

        public func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
            prefetchTasks.cancel(at: indexPaths)
        }
    }
}

@MainActor final class CollectionArtworkPrefetchTasks {
    private struct Entry: Sendable {
        let id: UUID
        let itemID: String
        let task: Task<Void, Never>
    }

    private var entries: [IndexPath: Entry] = [:]

    deinit {
        for entry in entries.values { entry.task.cancel() }
    }

    func start(at path: IndexPath, itemID: String, operation: @escaping @MainActor () async -> Void) {
        guard entries[path]?.itemID != itemID else { return }
        entries[path]?.task.cancel()
        let id = UUID()
        let task = Task { [weak self] in
            defer {
                if self?.entries[path]?.id == id { self?.entries[path] = nil }
            }
            guard !Task.isCancelled else { return }
            await operation()
        }
        entries[path] = Entry(id: id, itemID: itemID, task: task)
    }

    func cancel(at paths: [IndexPath]) {
        for path in paths { entries.removeValue(forKey: path)?.task.cancel() }
    }
}

extension PlaylistEntry {
    public var signature: String {
        let item = shelfItem
        let contents: [String]
        if case .folder(_, let playlists) = self { contents = playlists.prefix(4).map(\.id) }
        else { contents = [] }
        return ([item.title, item.subtitle ?? "", item.isFavorite ? "1" : "0"] + contents).joined(separator: "\u{1}")
    }
}

final class PlaylistListController: UICollectionViewController {
    enum Row: Hashable { case header, item(String) }

    private var source: UICollectionViewDiffableDataSource<Int, Row>? {
        collectionView.dataSource as? UICollectionViewDiffableDataSource<Int, Row>
    }

    func selectedRows() -> [Row] {
        (collectionView.indexPathsForSelectedItems ?? []).compactMap { source?.itemIdentifier(for: $0) }
    }

    func updateSelection(of rows: [Row], selected: Bool, animated: Bool) {
        for row in rows {
            guard let path = source?.indexPath(for: row) else { continue }
            if selected { collectionView.selectItem(at: path, animated: animated, scrollPosition: []) }
            else { collectionView.deselectItem(at: path, animated: animated) }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        clearsSelectionOnViewWillAppear = false
        super.viewWillAppear(animated)
        let rows = selectedRows()
        guard !rows.isEmpty else { return }
        guard let transitionCoordinator else {
            updateSelection(of: rows, selected: false, animated: animated)
            return
        }
        transitionCoordinator.animate(alongsideTransition: { [weak self] _ in
            self?.updateSelection(of: rows, selected: false, animated: animated)
        }, completion: { [weak self] context in
            if context.isCancelled { self?.updateSelection(of: rows, selected: true, animated: false) }
        })
    }
}
