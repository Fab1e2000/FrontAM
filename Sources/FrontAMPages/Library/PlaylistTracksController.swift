import FrontAMCore
import SwiftUI
import UIKit

@MainActor
public final class PlaylistTracksController: UICollectionViewController, UICollectionViewDataSourcePrefetching {
    private enum Section: Hashable {
        case main, indexed(String)
    }

    private enum Item: Hashable {
        case header, banner, sectionHeading(String), song(PlaylistTrackPosition), addMusic, footer
    }

    private struct AppliedEnvironment {
        var scenePhase: ScenePhase
        var songPlaybackIndicatorsActive: Bool
        var dynamicTypeSize: DynamicTypeSize
        var accessibilityReduceMotion: Bool
        var immersiveCollectionDetailEnabled: Bool
        weak var songRowPlayback: (any FrontAMTrackPlayback)?
        weak var libraryDownloads: AnyObject?
    }

    private var model: NativePlaylistTrackList?
    private var environment = EnvironmentValues()
    private var appliedEnvironment: AppliedEnvironment?
    private var rowPositions: [PlaylistTrackPosition] = []
    private var indexByID: [PlaylistTrackPosition: Int] = [:]
    private final class TrackDataSource: UICollectionViewDiffableDataSource<Section, Item> {
        override func indexTitles(for collectionView: UICollectionView) -> [String]? {
            let titles = snapshot().sectionIdentifiers.compactMap { section -> String? in
                if case .indexed(let title) = section { return title }
                return nil
            }
            return titles.isEmpty ? nil : titles
        }

        override func collectionView(_ collectionView: UICollectionView, indexPathForIndexTitle title: String,
                                     at index: Int) -> IndexPath {
            IndexPath(item: 0, section: snapshot().indexOfSection(.indexed(title)) ?? 0)
        }
    }

    private var source: TrackDataSource!
    private let headerHost = HostedSectionController(rootView: AnyView(EmptyView()))
    private let bannerHost = HostedSectionController(rootView: AnyView(EmptyView()))
    private let prefetchTasks = CollectionArtworkPrefetchTasks()
    private var observedSongID: String?
    private weak var observedAnalyzer: (any FrontAMSpectrumSource)?
    private var observedActive = false
    private var playbackObservationToken = 0
    private var lastReachedEndCount: Int?
    private let footerContinuation = UIView()
    private var headerReturn: (time: CFTimeInterval, distance: CGFloat, duration: Double, slope: Double)?
    private var returnLink: CADisplayLink?

    public init() {
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: .init(appearance: .plain)))
    }

    public required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.delaysContentTouches = false
        collectionView.clipsToBounds = false
        collectionView.prefetchDataSource = self
        collectionView.register(PlaylistTrackCell.self, forCellWithReuseIdentifier: "song")
        collectionView.register(AlbumSelectionCell.self, forCellWithReuseIdentifier: "trackNumber")
        collectionView.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "sectionHeading")
        collectionView.register(PlaylistAddMusicCell.self, forCellWithReuseIdentifier: "addMusic")
        collectionView.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "header")
        collectionView.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "banner")
        collectionView.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "footer")

        configureHostedController(headerHost)
        configureHostedController(bannerHost)

        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.backgroundColor = .clear
        configuration.separatorConfiguration.color = model?.usesLibrarySongAppearance == true ? .separator : currentPalette.separator
        configuration.itemSeparatorHandler = { [weak self] path, separator in
            guard let self, let item = source?.itemIdentifier(for: path) else { return separator }
            var result = separator
            result.color = model?.usesLibrarySongAppearance == true ? .separator : currentPalette.separator
            let isRegular = traitCollection.horizontalSizeClass == .regular
            let pageMargin: CGFloat = isRegular ? 28 : 20
            switch item {
            case .header:
                let inset = isRegular ? pageMargin : (model?.headerSeparatorInset ?? 0)
                result.topSeparatorVisibility = .hidden
                let hasRows = model?.songs.isEmpty == false || model?.showsAddMusicRow == true
                result.bottomSeparatorVisibility = hasRows && model?.usesLibrarySongAppearance != true ? .automatic : .hidden
                result.bottomSeparatorInsets = .init(top: 0, leading: inset, bottom: 0, trailing: inset)
            case .banner, .sectionHeading:
                result.topSeparatorVisibility = .hidden
                result.bottomSeparatorVisibility = .hidden
            case .footer:
                if model?.rowStyle != .trackNumber { result.topSeparatorVisibility = .hidden }
                result.bottomSeparatorVisibility = .hidden
            case .song(let id):
                let isFirstLibrarySong = model?.usesLibrarySongAppearance == true && id == rowPositions.first
                result.topSeparatorVisibility = isFirstLibrarySong ? .hidden : .automatic
                result.bottomSeparatorVisibility = .automatic
                let isLastSong = id == rowPositions.last
                let leading: CGFloat = (isLastSong && model?.showsAddMusicRow == false)
                    ? (isRegular ? pageMargin : (model?.lastSongSeparatorLeading ?? 20))
                    : (model?.rowStyle == .trackNumber ? (isRegular ? 59 : 51) : (isRegular ? 88 : 80))
                result.bottomSeparatorInsets = .init(top: 0, leading: leading, bottom: 0, trailing: pageMargin)
            case .addMusic:
                result.topSeparatorVisibility = .automatic
                result.bottomSeparatorVisibility = model?.songs.isEmpty == false ? .automatic : .hidden
                result.bottomSeparatorInsets = .init(top: 0, leading: pageMargin, bottom: 0, trailing: pageMargin)
            }
            return result
        }
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { [weak self] (_: PlaylistTracksController, _: UITraitCollection) in
            self?.collectionView.collectionViewLayout.invalidateLayout()
        }
        configuration.leadingSwipeActionsConfigurationProvider = { [weak self] path in
            guard let self, let song = song(at: path) else { return nil }
            return CollectionTrackUI.leadingSwipeConfiguration(
                for: song,
                songActions: environment.songMenuActions,
                notify: environment.collectionMenuActions.notify
            )
        }
        configuration.trailingSwipeActionsConfigurationProvider = { [weak self] path in
            guard let self, let model, case .song(let id) = source.itemIdentifier(for: path),
                  let song = song(for: id) else { return nil }
            let swipeMode: NativePlaylistSwipeMode
            if let remove = model.removeTrackAtIndex, let index = indexByID[id] {
                swipeMode = .editablePlaylist { _ in remove(index) }
            } else { swipeMode = model.swipeMode }
            return CollectionTrackUI.trailingSwipeConfiguration(
                for: song,
                mode: swipeMode,
                downloads: environment.libraryDownloads,
                songActions: environment.songMenuActions,
                notify: environment.collectionMenuActions.notify,
                colorScheme: model.scheme, source: collectionView
            )
        }
        collectionView.setCollectionViewLayout(UICollectionViewCompositionalLayout { section, environment in
            var sectionConfiguration = configuration
            if section > 0 { sectionConfiguration.headerMode = .firstItemInSection }
            return NSCollectionLayoutSection.list(using: sectionConfiguration, layoutEnvironment: environment)
        }, animated: false)

        source = TrackDataSource(collectionView: collectionView) { [weak self] collection, path, item in
            guard let self else { return nil }
            switch item {
            case .song(let id):
                if model?.rowStyle == .trackNumber {
                    let cell = collection.dequeueReusableCell(withReuseIdentifier: "trackNumber", for: path) as! AlbumSelectionCell
                    configureTrackNumberCell(cell, id: id)
                    return cell
                }
                let cell = collection.dequeueReusableCell(withReuseIdentifier: "song", for: path) as! PlaylistTrackCell
                configureSongCell(cell, id: id)
                return cell
            case .addMusic:
                let cell = collection.dequeueReusableCell(withReuseIdentifier: "addMusic", for: path) as! PlaylistAddMusicCell
                cell.palette = currentPalette
                return cell
            case .header:
                return hostedCell(in: collection, at: path, identifier: "header", host: headerHost)
            case .banner:
                return hostedCell(in: collection, at: path, identifier: "banner", host: bannerHost)
            case .sectionHeading(let title):
                let cell = collection.dequeueReusableCell(withReuseIdentifier: "sectionHeading", for: path) as! UICollectionViewListCell
                var content = UIListContentConfiguration.header()
                content.text = title
                content.textProperties.color = .label
                content.textProperties.font = UIFontMetrics(forTextStyle: .subheadline)
                    .scaledFont(for: .systemFont(ofSize: 15, weight: .semibold))
                let horizontalMargin: CGFloat = collection.traitCollection.horizontalSizeClass == .regular ? 28 : 20
                content.directionalLayoutMargins = .init(top: path.section == 1 ? 8 : 18, leading: horizontalMargin, bottom: 6, trailing: horizontalMargin)
                cell.contentConfiguration = content
                cell.backgroundConfiguration = .clear()
                cell.isAccessibilityElement = true
                cell.accessibilityTraits = .header
                cell.accessibilityLabel = title
                cell.accessibilityIdentifier = "library.track.group.\(title)"
                return cell
            case .footer:
                let cell = collection.dequeueReusableCell(withReuseIdentifier: "footer", for: path) as! UICollectionViewListCell
                cell.backgroundConfiguration = .clear()
                cell.contentConfiguration = UIHostingConfiguration {
                    hosted(model?.footer)
                }.margins(.all, 0)
                return cell
            }
        }
        observePlayback()
    }

    private func configureHostedController(_ host: HostedSectionController) {
        addChild(host)
        host.safeAreaRegions = []
        host.sizingOptions = .intrinsicContentSize
        host.view.backgroundColor = .clear
        host.view.clipsToBounds = false
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.onHeightChange = { [weak host] in
            var view = host?.view.superview
            while let current = view {
                if let cell = current as? UICollectionViewCell {
                    cell.invalidateIntrinsicContentSize()
                    break
                }
                view = current.superview
            }
        }
        host.didMove(toParent: self)
    }

    private func hostedCell(in collection: UICollectionView,
                            at path: IndexPath,
                            identifier: String,
                            host: HostedSectionController) -> UICollectionViewListCell {
        let cell = collection.dequeueReusableCell(withReuseIdentifier: identifier, for: path) as! UICollectionViewListCell
        cell.backgroundConfiguration = .clear()
        let allowsOverflow = model?.rowStyle != .trackNumber || model?.allowsHeaderOverflow == true
        cell.clipsToBounds = !allowsOverflow
        cell.contentView.clipsToBounds = !allowsOverflow
        if host.view.superview !== cell.contentView {
            cell.contentView.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
                host.view.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor)
            ])
        }
        return cell
    }

    private func hosted<V: View>(_ content: V) -> some View {
        content
            .environment(\.songMenuActions, environment.songMenuActions)
            .environment(\.collectionMenuActions, environment.collectionMenuActions)
            .environment(\.libraryDownloads, environment.libraryDownloads)
            .environment(\.songRowPlayback, environment.songRowPlayback)
            .environment(\.songPlaybackIndicatorsActive, environment.songPlaybackIndicatorsActive)
            .environment(\.collectionPagePalette, environment.collectionPagePalette)
            .environment(\.playlistScrollDistance, model?.scrollDistance)
            .environment(\.immersiveCollectionDetailEnabled, environment.immersiveCollectionDetailEnabled)
            .environment(\.colorScheme, model?.scheme ?? environment.colorScheme)
            .environment(\.locale, environment.locale)
            .environment(\.dynamicTypeSize, environment.dynamicTypeSize)
            .environment(\.scenePhase, environment.scenePhase)
            .environment(\.artworkLoadAction, environment.artworkLoadAction)
            .environment(\.nativeArtworkSurfaceEnabled, true)
    }

    public func update(_ model: NativePlaylistTrackList, environment: EnvironmentValues) {
        loadViewIfNeeded()
        let previousSongs = self.model?.songs ?? []
        let previousIndices = indexByID
        let previousScheme = self.model?.scheme
        let previousColor = self.model?.pageColor
        let previousBanner = self.model?.banner != nil
        let previousAddMusic = self.model?.showsAddMusicRow
        let previousFooter = self.model?.footer != nil
        let footerContentChanged = self.model?.footerContentID != model.footerContentID
        let previousHeader = self.model?.header != nil
        let previousTitle = self.model?.title
        let sectionsChanged = self.model?.indexedSections != model.indexedSections
        let rowStyleChanged = self.model?.rowStyle != model.rowStyle
        let allowsHeaderOverflowChanged = (self.model?.allowsHeaderOverflow ?? false) != model.allowsHeaderOverflow
        let previousLastID = rowPositions.last
        let previousPendingSongID = self.model?.pendingPlaybackSongID
        let previousPendingPosition = self.model?.pendingPlaybackPosition
        let songsChanged = self.model?.songs != model.songs || self.model?.rowPositions != model.rowPositions
        let backgroundChanged = previousColor != model.pageColor
        let schemeChanged = previousScheme != model.scheme
        let playbackVisualsChanged = appliedEnvironment.map {
            $0.scenePhase != environment.scenePhase
                || $0.songPlaybackIndicatorsActive != environment.songPlaybackIndicatorsActive
        } ?? true
        let environmentChanged = appliedEnvironment.map {
            $0.dynamicTypeSize != environment.dynamicTypeSize
                || $0.songRowPlayback !== environment.songRowPlayback
                || $0.libraryDownloads !== environment.libraryDownloads
                || $0.accessibilityReduceMotion != environment.accessibilityReduceMotion
                || $0.immersiveCollectionDetailEnabled != environment.immersiveCollectionDetailEnabled
        } ?? true

        if let color = model.footerContinuationColor {
            if footerContinuation.superview == nil {
                let background = UIView()
                background.isUserInteractionEnabled = false
                background.addSubview(footerContinuation)
                collectionView.backgroundView = background
            }
            footerContinuation.backgroundColor = color
        } else if footerContinuation.superview != nil {
            footerContinuation.removeFromSuperview()
            collectionView.backgroundView = nil
        }
        let inkChanged = (self.model?.usesDetailInk ?? false) != model.usesDetailInk
        self.model = model
        self.environment = environment
        self.appliedEnvironment = AppliedEnvironment(
            scenePhase: environment.scenePhase,
            songPlaybackIndicatorsActive: environment.songPlaybackIndicatorsActive,
            dynamicTypeSize: environment.dynamicTypeSize,
            accessibilityReduceMotion: environment.accessibilityReduceMotion,
            immersiveCollectionDetailEnabled: environment.immersiveCollectionDetailEnabled,
            songRowPlayback: environment.songRowPlayback,
            libraryDownloads: environment.libraryDownloads
        )

        let positions = songsChanged ? (model.rowPositions ?? PlaylistTrackPosition.positions(for: model.songs)) : rowPositions
        let positionsChanged = rowPositions != positions
        if positionsChanged {
            if rowPositions.count != positions.count { lastReachedEndCount = nil }
            rowPositions = positions
            indexByID = Dictionary(uniqueKeysWithValues: positions.enumerated().map { ($0.element, $0.offset) })
        }
        if !previousSongs.isTriviallyIdentical(to: model.songs) {
            for case let cell as PlaylistTrackCell in collectionView.visibleCells {
                if let path = collectionView.indexPath(for: cell), let latest = song(at: path) {
                    cell.rebindArtwork(to: latest)
                }
            }
        }
        if previousBanner && model.banner == nil { lastReachedEndCount = nil }
        let ids = rowPositions

        if schemeChanged { overrideUserInterfaceStyle = model.scheme == .dark ? .dark : .light }
        if backgroundChanged {
            if previousColor != nil, collectionView.window != nil, !environment.accessibilityReduceMotion {
                UIView.animate(withDuration: 0.24, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.collectionView.backgroundColor = model.pageColor
                }
            } else {
                collectionView.backgroundColor = model.pageColor
            }
        }
        let allowsOverflow = model.rowStyle != .trackNumber || model.allowsHeaderOverflow
        if rowStyleChanged || allowsHeaderOverflowChanged {
            collectionView.clipsToBounds = !allowsOverflow
            if let headerCell = collectionView.cellForItem(at: IndexPath(item: 0, section: 0)) {
                headerCell.clipsToBounds = !allowsOverflow
                headerCell.contentView.clipsToBounds = !allowsOverflow
            }
        }
        headerHost.rootView = model.header.map { AnyView(hosted($0)) } ?? AnyView(EmptyView())
        bannerHost.rootView = model.banner.map { AnyView(hosted($0)) } ?? AnyView(EmptyView())

        if previousPendingSongID != model.pendingPlaybackSongID || previousPendingPosition != model.pendingPlaybackPosition {
            for path in collectionView.indexPathsForVisibleItems {
                guard case .song(let id) = source.itemIdentifier(for: path),
                      id.songID == previousPendingSongID || id.songID == model.pendingPlaybackSongID,
                      let cell = collectionView.cellForItem(at: path) as? PlaylistTrackCell else { continue }
                cell.setPreparingPlayback(isPreparingPlayback(at: id, model: model))
            }
        }

        let structureChanged = previousBanner != (model.banner != nil)
            || previousFooter != (model.footer != nil)
            || previousHeader != (model.header != nil)
            || previousAddMusic != model.showsAddMusicRow
            || previousIndices.count != ids.count
            || sectionsChanged
        if inkChanged && !songsChanged {
            for case let cell as PlaylistTrackCell in collectionView.visibleCells {
                guard let path = collectionView.indexPath(for: cell),
                      case .song(let position) = source.itemIdentifier(for: path) else { continue }
                cell.setUsesDetailInk(model.usesDetailInk)
                if !model.usesDetailInk { configureSongCell(cell, id: position) }
            }
        }
        let globalAppearanceChanged = schemeChanged || backgroundChanged || environmentChanged || (inkChanged && songsChanged)
        let albumTitleChanged = model.rowStyle == .trackNumber && previousTitle != model.title
        let albumPlaybackChanged = model.rowStyle == .trackNumber && playbackVisualsChanged
        guard songsChanged || structureChanged || globalAppearanceChanged || albumTitleChanged || footerContentChanged
            || allowsHeaderOverflowChanged || (ids.isEmpty && model.footer != nil) else {
            if albumPlaybackChanged, let songID = environment.songRowPlayback?.currentSongID,
               let id = rowPositions.first(where: { $0.songID == songID }),
               source.indexPath(for: .song(id)) != nil {
                var snapshot = source.snapshot()
                snapshot.reconfigureItems([.song(id)])
                source.apply(snapshot, animatingDifferences: false)
            } else if playbackVisualsChanged {
                observePlayback()
            }
            return
        }

        let previous = source.snapshot()
        let rebuildsSnapshot = structureChanged || positionsChanged || previous.numberOfSections == 0
        var snapshot = previous
        if rebuildsSnapshot {
            snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
            snapshot.appendSections([.main])
            var items: [Item] = model.header == nil ? [] : [.header]
            if model.banner != nil { items.append(.banner) }
            if model.indexedSections == nil { items.append(contentsOf: ids.map(Item.song)) }
            if model.showsAddMusicRow { items.append(.addMusic) }
            if model.footer != nil { items.append(.footer) }
            snapshot.appendItems(items)
            let rowsBySongID = Dictionary(grouping: model.indexedSections == nil ? [] : ids, by: \.songID)
            var groupedIDs: Set<String> = []
            for group in model.indexedSections ?? [] {
                let songs = group.songIDs.filter { groupedIDs.insert($0).inserted }.flatMap { rowsBySongID[$0] ?? [] }
                guard !songs.isEmpty else { continue }
                let section = Section.indexed(group.title)
                snapshot.appendSections([section])
                snapshot.appendItems([.sectionHeading(group.title)] + songs.map(Item.song), toSection: section)
            }
        }

        var reconfigured: [Item] = []
        let isNewAppearance = previous.numberOfItems == 0
        let reloadsFooter = footerContentChanged && previous.indexOfItem(.footer) != nil && model.footer != nil
        if !isNewAppearance {
            if structureChanged || globalAppearanceChanged || albumTitleChanged || allowsHeaderOverflowChanged {
                if model.header != nil && previousHeader { reconfigured.append(.header) }
                if model.banner != nil && previousBanner { reconfigured.append(.banner) }
            }
            if globalAppearanceChanged && model.showsAddMusicRow && previousAddMusic == true {
                reconfigured.append(.addMusic)
            }
            if !reloadsFooter, model.footer != nil, previousFooter,
               structureChanged || globalAppearanceChanged || albumTitleChanged || ids.isEmpty {
                reconfigured.append(.footer)
            }
            for id in ids {
                guard let current = song(for: id), let oldIndex = previousIndices[id] else { continue }
                let old = previousSongs[oldIndex]
                let separatorChanged = (id == previousLastID) != (id == ids.last) || previousAddMusic != model.showsAddMusicRow
                let visualMetadataChanged = old.title != current.title
                    || old.artist != current.artist
                    || old.isFavorite != current.isFavorite
                    || old.unavailabilityReason != current.unavailabilityReason
                    || !old.hasSameRowArtwork(as: current)
                    || old.trackNumber != current.trackNumber
                let playbackRowAffected = albumPlaybackChanged && environment.songRowPlayback?.currentSongID == id.songID
                if visualMetadataChanged || globalAppearanceChanged || separatorChanged || playbackRowAffected {
                    reconfigured.append(.song(id))
                }
            }
        }
        let snapshotChanged = sectionsChanged || (rebuildsSnapshot && previous.itemIdentifiers != snapshot.itemIdentifiers)
        guard snapshotChanged || !reconfigured.isEmpty || reloadsFooter else {
            if environmentChanged || playbackVisualsChanged || isNewAppearance { observePlayback() }
            return
        }
        if !reconfigured.isEmpty {
            let present = Set(snapshot.itemIdentifiers)
            snapshot.reconfigureItems(reconfigured.filter { present.contains($0) })
        }
        if reloadsFooter { snapshot.reloadItems([.footer]) }
        let isSmallShrink = !isNewAppearance
            && ids.count < previousIndices.count
            && (previousIndices.count - ids.count) <= 2
            && !collectionView.isDragging
            && !collectionView.isDecelerating
            && !environment.accessibilityReduceMotion
        let wasAtTop = (model.rowStyle == .artwork || model.allowsHeaderOverflow) && !model.usesLibrarySongAppearance && !isNewAppearance
            && !collectionView.isDragging
            && !collectionView.isDecelerating
            && collectionView.contentOffset.y <= -collectionView.adjustedContentInset.top + 1
        let animateAlbumChanges = model.rowStyle == .trackNumber && !isNewAppearance && !previousIndices.isEmpty && snapshotChanged
            && !collectionView.isDragging && !collectionView.isDecelerating && !environment.accessibilityReduceMotion
        source.apply(snapshot, animatingDifferences: model.rowStyle == .trackNumber ? animateAlbumChanges : isSmallShrink)
        if wasAtTop {
            collectionView.layoutIfNeeded()
            let topOffset = -collectionView.adjustedContentInset.top
            if abs(collectionView.contentOffset.y - topOffset) > 0.5 {
                collectionView.contentOffset.y = topOffset
            }
        }
        if environmentChanged || playbackVisualsChanged || isNewAppearance { observePlayback() }
    }

    private final class HostedSectionController: UIHostingController<AnyView> {
        var onHeightChange: (() -> Void)?
        private var pendingInvalidatedHeight: CGFloat?

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let width = view.bounds.width
            guard width > 0 else { return }
            let targetHeight = sizeThatFits(in: CGSize(width: width, height: UIView.layoutFittingExpandedSize.height)).height
            if abs(targetHeight - view.bounds.height) <= 0.5 {
                pendingInvalidatedHeight = nil
                return
            }
            if let pending = pendingInvalidatedHeight, abs(pending - targetHeight) <= 0.5 {
                return
            }
            pendingInvalidatedHeight = targetHeight
            onHeightChange?()
        }
    }

    private var currentPalette: CollectionPagePalette {
        CollectionPagePalette(
            background: model?.pageColor ?? .systemBackground,
            isDark: model?.scheme == .dark
        )
    }

    private func configureSongCell(_ cell: PlaylistTrackCell, id: PlaylistTrackPosition) {
        guard let song = song(for: id), let model else { return }
        let palette = currentPalette
        let secondary = model.usesDetailInk ? palette.secondary : UIColor.secondaryLabel
        let icons = model.usesDetailInk ? palette.icon : UIColor.secondaryLabel
        cell.setUsesDetailInk(model.usesDetailInk)
        let isCurrent = observedSongID == id.songID
        cell.palette = palette
        cell.configure(
            song: song,
            cornerRadius: model.rowCornerRadius,
            subtitleColor: secondary,
            favoriteColor: model.usesLibrarySongAppearance ? .systemYellow : icons,
            downloadColor: icons,
            moreColor: model.usesLibrarySongAppearance ? .label : icons,
            isCurrent: isCurrent,
            isPlayingActive: isCurrent && observedActive,
            analyzer: environment.songRowPlayback?.playbackSpectrum,
            samples: { [weak self] in self?.environment.songRowPlayback?.spectrumLevels() ?? [] },
            downloads: environment.libraryDownloads,
            accessibilityLayout: environment.dynamicTypeSize.isAccessibilitySize,
            showsWideColumns: model.usesLibrarySongAppearance,
            play: { [weak self] in self?.playSong(id: id) ?? false },
            loadAction: environment.artworkLoadAction,
            menuProvider: { [weak self] in self?.menu(for: id) ?? UIMenu(children: []) }
        )
        cell.setPreparingPlayback(isPreparingPlayback(at: id, model: model))
    }

    private func isPreparingPlayback(at position: PlaylistTrackPosition, model: NativePlaylistTrackList) -> Bool {
        if let pending = model.pendingPlaybackPosition { return pending == position }
        return model.pendingPlaybackSongID == position.songID
    }

    private func configureTrackNumberCell(_ cell: AlbumSelectionCell, id: PlaylistTrackPosition) {
        guard let song = song(for: id) else { return }
        cell.palette = currentPalette
        cell.configurationUpdateHandler = { [weak self] view, state in
            guard let self, let albumCell = view as? AlbumSelectionCell, let palette = albumCell.palette else { return }
            let row = palette.rowPalette(for: state)
            albumCell.more.tintColor = row.icon
            let content = self.hosted(NativeAlbumRowContent(song: song, secondary: row.secondaryColor, icon: row.iconColor, play: { [weak self] in
                _ = self?.playSong(id: id)
            }))
            let leadingMargin: CGFloat = albumCell.traitCollection.horizontalSizeClass == .regular ? 28 : 20
            albumCell.contentConfiguration = UIHostingConfiguration { content }
                .margins(.all, 0).margins(.leading, leadingMargin).margins(.trailing, 2)
        }
        cell.more.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.menu(for: id).children ?? [])
        }])
        cell.accessibilityLabel = CollectionTrackUI.songAccessibilityLabel(for: song)
        cell.accessibilityTraits.insert(.button)
        cell.setNeedsUpdateConfiguration()
    }

    private func song(for id: PlaylistTrackPosition) -> LibrarySongItem? {
        guard let index = indexByID[id] else { return nil }
        return model?.songs[index]
    }

    private func song(at path: IndexPath) -> LibrarySongItem? {
        guard case .song(let id) = source.itemIdentifier(for: path) else { return nil }
        return song(for: id)
    }

    private func observePlayback() {
        playbackObservationToken &+= 1
        let token = playbackObservationToken
        let playback = environment.songRowPlayback
        let sceneActive = environment.scenePhase != .background
        let indicatorsActive = environment.songPlaybackIndicatorsActive
        let reduceMotion = environment.accessibilityReduceMotion
        let (hasCurrent, currentID, isPlaying, isLoading, analyzer) = withObservationTracking {
            (playback?.currentSongID != nil, playback?.currentSongID, playback?.isPlaying == true, playback?.isLoading == true, playback?.playbackSpectrum)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.playbackObservationToken == token else { return }
                self.observePlayback()
            }
        }
        let nextID = hasCurrent ? currentID : nil
        let nextActive = indicatorsActive && isPlaying && !isLoading && sceneActive && !reduceMotion
        let oldID = observedSongID
        let oldActive = observedActive
        let analyzerChanged = analyzer !== observedAnalyzer
        observedAnalyzer = analyzer
        observedSongID = nextID
        observedActive = nextActive
        guard oldID != nextID || oldActive != nextActive || analyzerChanged else { return }
        for path in collectionView.indexPathsForVisibleItems {
            guard case .song(let id) = source.itemIdentifier(for: path),
                  id.songID == oldID || id.songID == nextID,
                  let cell = collectionView.cellForItem(at: path) as? PlaylistTrackCell else { continue }
            let isCurrent = nextID == id.songID
            cell.updatePlaybackState(isCurrent: isCurrent, isActive: isCurrent && nextActive, analyzer: analyzer) { [weak self] in
                self?.environment.songRowPlayback?.spectrumLevels() ?? []
            }
        }
    }

    private func menu(for id: PlaylistTrackPosition) -> UIMenu {
        guard let song = song(for: id) else { return UIMenu(children: []) }
        let removeAction: (() -> Void)?
        if let remove = model?.removeTrackAtIndex, let index = indexByID[id] {
            removeAction = { remove(index) }
        } else if case .editablePlaylist(let remove) = model?.swipeMode {
            removeAction = { remove(song) }
        } else {
            removeAction = nil
        }
        let open = environment.openLibraryRoute
        if model?.rowStyle == .trackNumber {
            let downloads = environment.libraryDownloads
            let sections = environment.songMenuActions.albumTrackSections(for: song,
                isDownloaded: downloads?.state(of: id.songID) == .downloaded,
                download: { downloads?.download([song]) }, removeDownload: { downloads?.requestRemoval([song]) },
                notify: environment.collectionMenuActions.notify, colorScheme: model?.scheme,
                source: { [weak self] in self?.collectionView }, open: { open($0) })
            return sections.nativeMenu(firstSectionIsRow: (sections.first?.count ?? 0) > 1)
        }
        let sections = environment.songMenuActions.rowMenuSections(
            for: song,
            inAlbum: false,
            removeFromPlaylist: removeAction,
            colorScheme: model?.scheme, source: { [weak self] in self?.collectionView },
            open: { [actions = environment.songMenuActions] route in open(route, preview: actions.albumPreview(song, route)) }
        )
        return sections.nativeMenu(firstSectionIsRow: (sections.first?.count ?? 0) > 1)
    }

    public override func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch source.itemIdentifier(for: indexPath) {
        case .song, .addMusic: true
        default: false
        }
    }

    public override func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        switch source.itemIdentifier(for: indexPath) {
        case .song, .addMusic: true
        default: false
        }
    }

    public override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        defer { collectionView.deselectItem(at: indexPath, animated: !environment.accessibilityReduceMotion) }
        switch source.itemIdentifier(for: indexPath) {
        case .song(let id):
            _ = playSong(id: id)
        case .addMusic:
            model?.onAddMusic?()
        default:
            break
        }
    }

    private func playSong(id: PlaylistTrackPosition) -> Bool {
        guard let model, let song = song(for: id), let index = indexByID[id] else { return false }
        model.onPlaySong(song, index)
        return true
    }

    public override func collectionView(_ collectionView: UICollectionView,
                                 contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
                                 point: CGPoint) -> UIContextMenuConfiguration? {
        guard let path = indexPaths.first, case .song(let id) = source.itemIdentifier(for: path),
              let song = song(for: id) else { return nil }
        return CollectionTrackUI.contextMenuConfiguration(for: song, traits: collectionView.traitCollection) { [weak self] in
            self?.menu(for: id) ?? UIMenu(children: [])
        }
    }

    public override func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        if let cell = cell as? PlaylistTrackCell, case .song(let id) = source.itemIdentifier(for: indexPath) {
            if let latest = song(for: id) { cell.rebindArtwork(to: latest) }
            cell.setSpectrumDisplayed(true)
            cell.updatePlaybackState(isCurrent: observedSongID == id.songID, isActive: observedActive,
                                     analyzer: observedAnalyzer) { [weak self] in
                self?.environment.songRowPlayback?.spectrumLevels() ?? []
            }
        }
        let prefetchThreshold = min(15, max(3, rowPositions.count / 4))
        guard let onReachedEnd = model?.onReachedEnd, !rowPositions.isEmpty,
              case .song(let id) = source.itemIdentifier(for: indexPath),
              rowPositions.suffix(prefetchThreshold).contains(id),
              lastReachedEndCount != rowPositions.count else { return }
        lastReachedEndCount = rowPositions.count
        onReachedEnd()
    }

    public override func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? PlaylistTrackCell)?.setSpectrumDisplayed(false)
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutFooterContinuation()
        updateScrollMetrics()
    }

    public override func scrollViewDidChangeAdjustedContentInset(_ scrollView: UIScrollView) {
        updateScrollMetrics()
    }

    private func layoutFooterContinuation() {
        guard let background = footerContinuation.superview else { return }
        let end = collectionView.convert(CGPoint(x: 0, y: collectionView.contentSize.height), to: background).y
        let top = max(background.bounds.minY, end.rounded(.down))
        footerContinuation.frame = CGRect(x: 0, y: top, width: background.bounds.width,
                                          height: max(0, background.bounds.maxY - top))
    }

    public override func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                                  targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard model?.snapsBackToHeader == true, velocity.y < 0 else { return }
        let top = -scrollView.adjustedContentInset.top
        let distance = scrollView.contentOffset.y - top
        let bottom = scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
        guard distance > 0, scrollView.contentOffset.y <= bottom else { return }
        let projectedDistance = targetContentOffset.pointee.y - top
        guard velocity.y < -2 || (velocity.y < -0.5 && projectedDistance < scrollView.bounds.width) else { return }
        guard !environment.accessibilityReduceMotion,
              let scene = scrollView.window?.windowScene else {
            targetContentOffset.pointee.y = top
            return
        }
        let maybeLink: CADisplayLink?
        if #available(iOS 27.0, *) {
            maybeLink = scene.displayLink(target: self, selector: #selector(advanceHeaderReturn(_:)))
        } else {
            maybeLink = scene.screen.displayLink(withTarget: self, selector: #selector(advanceHeaderReturn(_:)))
        }
        guard let link = maybeLink else {
            targetContentOffset.pointee.y = top
            return
        }
        // The recording shows exponential deceleration. Preserve release velocity and taper the final pixels to rest.
        let returnSpeed = abs(velocity.y) * 1000
        let duration = min(2.6, 7 * distance / returnSpeed)
        targetContentOffset.pointee.y = scrollView.contentOffset.y
        headerReturn = (CACurrentMediaTime(), distance, duration, returnSpeed * duration / distance)
        returnLink = link
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
    }

    @objc private func advanceHeaderReturn(_ link: CADisplayLink) {
        guard let move = headerReturn, !collectionView.isTracking, collectionView.window != nil else {
            cancelHeaderReturn()
            return
        }
        if collectionView.isDecelerating { collectionView.stopScrollingAndZooming() }
        let t = min(1, max(0, (link.targetTimestamp - move.time) / move.duration))
        let taper = 1 - t * t * t * t
        let remaining = exp(-move.slope * t) * taper * taper
        collectionView.contentOffset.y = -collectionView.adjustedContentInset.top + move.distance * remaining
        if t == 1 { cancelHeaderReturn() }
    }

    private func cancelHeaderReturn() {
        returnLink?.invalidate()
        returnLink = nil
        headerReturn = nil
    }

    public override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        cancelHeaderReturn()
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        cancelHeaderReturn()
    }

    public override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if model?.snapsBackToHeader == true, scrollView.contentOffset.y < -scrollView.adjustedContentInset.top {
            scrollView.contentOffset.y = -scrollView.adjustedContentInset.top
        }
        layoutFooterContinuation()
        updateScrollMetrics()
    }

    private func updateScrollMetrics() {
        guard let scrollDistance = model?.scrollDistance else { return }
        let next = min(collectionView.contentOffset.y + collectionView.adjustedContentInset.top, 500)
        if abs(scrollDistance.distance - next) > 0.25 {
            scrollDistance.distance = next
        }
        let clearance = revealedSearchBarHeight()
        if abs(scrollDistance.searchBarClearance - clearance) > 0.25 {
            scrollDistance.searchBarClearance = clearance
        }
    }

    private func activeSearchBar() -> UISearchBar? {
        var current: UIViewController? = self
        while let controller = current {
            if let search = controller.navigationItem.searchController {
                return search.searchBar
            }
            current = controller.parent
        }
        return nil
    }

    private func revealedSearchBarHeight() -> CGFloat {
        guard let navBar = navigationController?.navigationBar,
              let searchBar = activeSearchBar(),
              searchBar.window != nil,
              navBar.window != nil,
              !searchBar.isHidden,
              searchBar.alpha > 0.01 else { return 0 }
        var visibleRect = searchBar.bounds
        guard visibleRect.height > 0.5 else { return 0 }
        var current: UIView = searchBar
        while current !== navBar, let parent = current.superview {
            if parent.isHidden || parent.alpha <= 0.01 || parent.bounds.height <= 0.5 { return 0 }
            visibleRect = current.convert(visibleRect, to: parent)
            if parent.clipsToBounds {
                visibleRect = visibleRect.intersection(parent.bounds)
            }
            if visibleRect.isNull || visibleRect.height <= 0.5 { return 0 }
            current = parent
        }
        guard current === navBar else { return 0 }
        if navBar.clipsToBounds {
            visibleRect = visibleRect.intersection(navBar.bounds)
        }
        return visibleRect.isNull ? 0 : max(0, visibleRect.height)
    }

    public func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        guard model?.rowStyle != .trackNumber else { return }
        let pixels = FrontAMArtworkSize.pixelSize(48 * max(1, traitCollection.displayScale))
        let loadAction = environment.artworkLoadAction
        let provider = loadAction.provider
        for path in indexPaths {
            guard case .song(let id) = source.itemIdentifier(for: path),
                  let song = song(for: id) else { continue }
            switch song.artwork {
            case .file(let url):
                guard provider.cached(url, pixels: pixels) == nil else { continue }
                prefetchTasks.start(at: path, itemID: id.songID) {
                    _ = await provider.loadThumbnail(url, pixels: pixels)
                }
            case .deferred(let loadID, _):
                if provider.cachedResolved(loadID, pixels: pixels) != nil { continue }
                if let resolved = provider.resolvedURL(for: loadID) {
                    prefetchTasks.start(at: path, itemID: id.songID) {
                        _ = await provider.loadThumbnail(resolved, pixels: pixels)
                    }
                    continue
                }
                prefetchTasks.start(at: path, itemID: id.songID) {
                    if let file = await loadAction.resolve?(loadID) {
                        guard !Task.isCancelled else { return }
                        provider.registerResolvedArtwork(loadID, url: file)
                        _ = await provider.loadThumbnail(file, pixels: pixels)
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
