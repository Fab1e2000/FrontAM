import FrontAMCore
import SwiftUI
import UIKit

extension CollectionPagePalette {
    fileprivate func rowPalette(for state: UICellConfigurationState) -> Self {
        let fill = state.isSwiped ? swiped : (state.isSelected ? highlight : background)
        return Self(background: fill, isDark: isDark)
    }
}

@MainActor @Observable
public final class PlaylistScrollDistance {
    public var distance: CGFloat = 0
}

extension EnvironmentValues {
    @Entry public var playlistScrollDistance: PlaylistScrollDistance? = nil
}

public enum NativePlaylistSwipeMode {
    case standard(animateFavoriteRemoval: Bool)
    case editablePlaylist(remove: (LibrarySongItem) -> Void)
}

@MainActor
public enum CollectionTrackUI {
    public static func translucentCellBackground(for cell: UICollectionViewListCell,
                                          state: UICellConfigurationState,
                                          traitCollection: UITraitCollection,
                                          palette: CollectionPagePalette? = nil) -> UIBackgroundConfiguration {
        var background = cell.defaultBackgroundConfiguration().updated(for: state)
        let isDark = palette?.isDark ?? (traitCollection.userInterfaceStyle == .dark)
        let overlay: UIColor = isDark ? .white : .black
        if state.isSwiped {
            background.backgroundColor = palette?.swiped ?? overlay.withAlphaComponent(0.06)
        } else if state.isSelected {
            if let palette {
                background.backgroundColor = palette.highlight
            } else {
                let selectionOverlay: UIColor = isDark ? .white : .black
                background.backgroundColor = selectionOverlay.withAlphaComponent(isDark ? 0.10 : 0.06)
            }
        } else {
            background.backgroundColor = .clear
        }
        background.cornerRadius = state.isSwiped ? 26 : 0
        return background
    }

    public static func songAccessibilityLabel(for song: LibrarySongItem, subtitle: String? = nil) -> String {
        var components = [song.title, subtitle ?? song.artist].filter { !$0.isEmpty }
        if let reason = song.unavailabilityReason, !reason.isEmpty {
            components.append(reason)
        }
        if song.isFavorite { components.append(pageText("已喜爱")) }
        return components.joined(separator: ", ")
    }

    public static func leadingSwipeConfiguration(for song: LibrarySongItem,
                                          songActions: SongMenuActions,
                                          notify: @escaping (LibraryToast) -> Void) -> UISwipeActionsConfiguration {
        let next = UIContextualAction(style: .normal, title: nil) { _, _, done in
            songActions.playNext(song)
            if !songActions.defersQueueNotice { notify(.playingNext) }
            done(true)
        }
        next.image = UIImage(systemName: "text.line.first.and.arrowtriangle.forward")
        next.backgroundColor = .systemIndigo
        next.accessibilityLabel = pageText("插播")
        next.image?.accessibilityLabel = pageText("插播")

        let later = UIContextualAction(style: .normal, title: nil) { _, _, done in
            songActions.playLater(song)
            if !songActions.defersQueueNotice { notify(.addedToQueue) }
            done(true)
        }
        later.image = UIImage(systemName: "text.line.last.and.arrowtriangle.forward")
        later.backgroundColor = .systemOrange
        later.accessibilityLabel = pageText("添加到队列")
        later.image?.accessibilityLabel = pageText("添加到队列")

        return UISwipeActionsConfiguration(actions: [next, later])
    }

    public static func trailingSwipeConfiguration(for song: LibrarySongItem,
                                           mode: NativePlaylistSwipeMode,
                                           downloads: (any FrontAMDownloadSource)?,
                                           songActions: SongMenuActions,
                                           notify: @escaping (LibraryToast) -> Void,
                                           colorScheme: ColorScheme? = nil, source: UIView? = nil) -> UISwipeActionsConfiguration? {
        switch mode {
        case .editablePlaylist(let remove):
            let removeAction = UIContextualAction(style: .normal, title: nil) { [weak source] _, _, done in
                done(true)
                CenteredActionSheet.confirmRemoveFromPlaylist(colorScheme: colorScheme, from: source) { remove(song) }
            }
            removeAction.image = UIImage(systemName: "minus.circle.fill")
            removeAction.backgroundColor = .systemRed
            removeAction.accessibilityLabel = pageText("移除")
            removeAction.image?.accessibilityLabel = pageText("移除")
            let configuration = UISwipeActionsConfiguration(actions: [removeAction])
            configuration.performsFirstActionWithFullSwipe = true
            return configuration

        case .standard(let animateFavoriteRemoval):
            let chosen = OnlineSongTrailingSwipe.actions(
                isFavorite: song.isFavorite,
                downloadState: downloads?.state(of: song.id),
                canDownload: downloads?.isDownloadable(song) == true
            )
            let items = chosen.map { action in
                standardTrailingAction(action, song: song, animateFavoriteRemoval: animateFavoriteRemoval,
                                       downloads: downloads, songActions: songActions, notify: notify,
                                       colorScheme: colorScheme, source: source)
            }
            guard !items.isEmpty else { return nil }
            let configuration = UISwipeActionsConfiguration(actions: items)
            configuration.performsFirstActionWithFullSwipe = true
            return configuration
        }
    }

    private static func standardTrailingAction(_ action: OnlineSongTrailingSwipe,
                                               song: LibrarySongItem,
                                               animateFavoriteRemoval: Bool,
                                               downloads: (any FrontAMDownloadSource)?,
                                               songActions: SongMenuActions,
                                               notify: @escaping (LibraryToast) -> Void,
                                               colorScheme: ColorScheme?, source: UIView?) -> UIContextualAction {
        switch action {
        case .like:
            let like = UIContextualAction(style: .normal, title: nil) { _, _, done in
                done(true)
                let asyncFavorite = songActions.isAsynchronousFavorite(song)
                if !asyncFavorite { LibraryHaptics.success() }
                songActions.toggleFavorite(song)
                if !asyncFavorite { notify(.favorited) }
            }
            like.image = UIImage(systemName: "heart.fill")
            like.backgroundColor = .systemPink
            like.accessibilityLabel = pageText("喜欢")
            like.image?.accessibilityLabel = pageText("喜欢")
            return like
        case .download, .stopDownload:
            let active = action == .stopDownload
            let download = UIContextualAction(style: .normal, title: nil) { _, _, done in
                done(true)
                if active { downloads?.stop([song]) } else { downloads?.download([song]) }
            }
            download.image = UIImage(systemName: active ? "stop.fill" : "arrow.down")
            download.backgroundColor = .systemBlue
            download.accessibilityLabel = active ? pageText("停止下载") : pageText("下载")
            download.image?.accessibilityLabel = active ? pageText("停止下载") : pageText("下载")
            return download
        case .removeFromLiked:
            let remove = UIContextualAction(style: .normal, title: nil) { [weak source] _, _, done in
                done(true)
                let asyncFavorite = songActions.isAsynchronousFavorite(song)
                CenteredActionSheet.confirmRemoveFromLiked(colorScheme: colorScheme, from: source) {
                    if !asyncFavorite { LibraryHaptics.success() }
                    if animateFavoriteRemoval && !UIAccessibility.isReduceMotionEnabled {
                        withAnimation { songActions.removeFromFavorites(song) }
                    } else {
                        songActions.removeFromFavorites(song)
                    }
                    if !asyncFavorite { notify(.unfavorited) }
                }
            }
            remove.image = UIImage(systemName: "trash")
            remove.backgroundColor = .systemRed
            remove.accessibilityLabel = pageText("从喜欢歌曲移除")
            remove.image?.accessibilityLabel = pageText("从喜欢歌曲移除")
            return remove
        }
    }

    public static func contextMenuConfiguration(for song: LibrarySongItem,
                                         traits: UITraitCollection,
                                         menuProvider: @escaping () -> UIMenu) -> UIContextMenuConfiguration {
        UIContextMenuConfiguration(identifier: song.id as NSString) {
            let lines = [song.title, song.artist, song.album]
            let size = MenuPreviewCard.size(for: lines, compatibleWith: traits)
            let host = UIHostingController(rootView: MenuPreviewCard(artwork: song.artwork, lines: lines)
                .menuPreviewAppearance(ColorScheme(traits.userInterfaceStyle) ?? .light)
                .frame(width: size.width, height: size.height))
            host.traitOverrides.preferredContentSizeCategory = traits.preferredContentSizeCategory
            host.safeAreaRegions = []
            host.preferredContentSize = size
            host.view.backgroundColor = .clear
            return host
        } actionProvider: { _ in
            menuProvider()
        }
    }
}

public enum NativeTrackRowStyle {
    case artwork, trackNumber
}

public struct NativeTrackSection: Equatable {
    public let title: String
    public let songIDs: [String]

    public init(title: String, songIDs: [String]) {
        self.title = title
        self.songIDs = songIDs
    }
}

public struct NativePlaylistTrackList: UIViewControllerRepresentable {
    public let songs: [LibrarySongItem]
    public let title: String
    public let header: AnyView?
    public let banner: AnyView?
    public let footer: AnyView?
    public let footerContentID: String?
    public let showsAddMusicRow: Bool
    public let pageColor: UIColor
    public let scheme: ColorScheme
    public var rowStyle: NativeTrackRowStyle = .artwork
    public var indexedSections: [NativeTrackSection]? = nil
    public var usesLibrarySongAppearance = false
    public var rowCornerRadius: CGFloat = 5
    public var headerSeparatorInset: CGFloat = 0
    public var lastSongSeparatorLeading: CGFloat = 20
    public var swipeMode: NativePlaylistSwipeMode = .standard(animateFavoriteRemoval: false)
    var usesDetailInk = false
    var snapsBackToHeader = false
    var allowsHeaderOverflow = false
    var footerContinuationColor: UIColor?
    public var scrollDistance: PlaylistScrollDistance? = nil
    public var pendingPlaybackSongID: String? = nil
    var rowPositions: [PlaylistTrackPosition]? = nil
    var pendingPlaybackPosition: PlaylistTrackPosition? = nil
    var removeTrackAtIndex: ((Int) -> Void)? = nil
    public let onPlaySong: (LibrarySongItem, Int) -> Void
    public var onAddMusic: (() -> Void)? = nil
    public var onReachedEnd: (() -> Void)? = nil

    public func makeUIViewController(context: Context) -> PlaylistTracksController {
        PlaylistTracksController()
    }

    public func updateUIViewController(_ controller: PlaylistTracksController, context: Context) {
        controller.update(self, environment: context.environment)
    }

    public init(songs: [LibrarySongItem],
                title: String,
                header: AnyView? = nil,
                banner: AnyView? = nil,
                footer: AnyView? = nil,
                showsAddMusicRow: Bool,
                pageColor: UIColor,
                scheme: ColorScheme,
                rowStyle: NativeTrackRowStyle = .artwork,
                indexedSections: [NativeTrackSection]? = nil,
                usesLibrarySongAppearance: Bool = false,
                rowCornerRadius: CGFloat = 5,
                headerSeparatorInset: CGFloat = 0,
                lastSongSeparatorLeading: CGFloat = 20,
                swipeMode: NativePlaylistSwipeMode = .standard(animateFavoriteRemoval: false),
                scrollDistance: PlaylistScrollDistance? = nil,
                pendingPlaybackSongID: String? = nil,
                footerContentID: String? = nil,
                onPlaySong: @escaping (LibrarySongItem, Int) -> Void,
                onAddMusic: (() -> Void)? = nil,
                onReachedEnd: (() -> Void)? = nil) {
        self.songs = songs
        self.title = title
        self.header = header
        self.banner = banner
        self.footer = footer
        self.footerContentID = footerContentID
        self.showsAddMusicRow = showsAddMusicRow
        self.pageColor = pageColor
        self.scheme = scheme
        self.rowStyle = rowStyle
        self.indexedSections = indexedSections
        self.usesLibrarySongAppearance = usesLibrarySongAppearance
        self.rowCornerRadius = rowCornerRadius
        self.headerSeparatorInset = headerSeparatorInset
        self.lastSongSeparatorLeading = lastSongSeparatorLeading
        self.swipeMode = swipeMode
        self.scrollDistance = scrollDistance
        self.pendingPlaybackSongID = pendingPlaybackSongID
        self.onPlaySong = onPlaySong
        self.onAddMusic = onAddMusic
        self.onReachedEnd = onReachedEnd
    }
}

@MainActor
public final class PlaylistTracksController: UICollectionViewController, UICollectionViewDataSourcePrefetching {
    private enum Section: Hashable {
        case main, indexed(String)
    }

    private enum Item: Hashable {
        case header, banner, sectionHeading(String), song(PlaylistTrackPosition), addMusic, footer
    }

    private var model: NativePlaylistTrackList?
    private var environment = EnvironmentValues()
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
            switch item {
            case .header:
                let inset = model?.headerSeparatorInset ?? 0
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
                result.topSeparatorVisibility = .automatic
                result.bottomSeparatorVisibility = .automatic
                let isLastSong = id == rowPositions.last
                let leading: CGFloat = (isLastSong && model?.showsAddMusicRow == false)
                    ? (model?.lastSongSeparatorLeading ?? 20)
                    : (model?.rowStyle == .trackNumber ? 51 : 80)
                result.bottomSeparatorInsets = .init(top: 0, leading: leading, bottom: 0, trailing: 20)
            case .addMusic:
                result.topSeparatorVisibility = .automatic
                result.bottomSeparatorVisibility = model?.songs.isEmpty == false ? .automatic : .hidden
                result.bottomSeparatorInsets = .init(top: 0, leading: 20, bottom: 0, trailing: 20)
            }
            return result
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
                content.directionalLayoutMargins = .init(top: path.section == 1 ? 8 : 18, leading: 20, bottom: 6, trailing: 20)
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
            .environment(\.songPlaybackIndicatorsActive, model?.rowStyle == .trackNumber ? environment.songPlaybackIndicatorsActive : true)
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
        let playbackVisualsChanged = self.environment.scenePhase != environment.scenePhase
            || self.environment.songPlaybackIndicatorsActive != environment.songPlaybackIndicatorsActive
        let environmentChanged = self.environment.dynamicTypeSize != environment.dynamicTypeSize
            || self.environment.songRowPlayback !== environment.songRowPlayback
            || self.environment.libraryDownloads !== environment.libraryDownloads
            || self.environment.accessibilityReduceMotion != environment.accessibilityReduceMotion
            || self.environment.immersiveCollectionDetailEnabled != environment.immersiveCollectionDetailEnabled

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
            || (ids.isEmpty && model.footer != nil) else {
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
            if structureChanged || globalAppearanceChanged || albumTitleChanged {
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
            albumCell.contentConfiguration = UIHostingConfiguration { content }
                .margins(.all, 0).margins(.leading, 20).margins(.trailing, 2)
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
              let link = scrollView.window?.windowScene?.displayLink(target: self, selector: #selector(advanceHeaderReturn(_:))) else {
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
        guard let scrollDistance = model?.scrollDistance else { return }
        let next = min(scrollView.contentOffset.y + scrollView.adjustedContentInset.top, 500)
        if abs(scrollDistance.distance - next) > 0.25 {
            scrollDistance.distance = next
        }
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

private final class AccessibleTrackTitle: UILabel {
    var play: (() -> Bool)?

    override func accessibilityActivate() -> Bool {
        play?() ?? false
    }
}

private final class PlaylistTrackCell: UICollectionViewListCell {
    private var usesDetailInk = false

    func setUsesDetailInk(_ enabled: Bool) {
        usesDetailInk = enabled
        downloadBadge.usesDetailInk = enabled
        setNeedsUpdateConfiguration()
    }

    private let favoriteStar = UIImageView()
    private let artworkContainer = UIView()
    private let artworkCover = UIView()
    private var coverWidth: NSLayoutConstraint?
    private var coverHeight: NSLayoutConstraint?
    private let placeholderView = UIView()
    private let placeholderIcon = UIImageView()
    private let artworkImageView = UIImageView()
    private let playbackOverlay = UIView()
    private let spectrumView = SpectrumBarsView()
    private var spectrumDisplayed = false
    func setSpectrumDisplayed(_ displayed: Bool) {
        spectrumDisplayed = displayed
        if !displayed { spectrumView.active = false }
    }
    private let titleLabel = AccessibleTrackTitle()
    private let subtitleLabel = UILabel()
    private let textStack = UIStackView()
    private let downloadBadge = PlaylistDownloadBadgeView()
    private let moreButton = UIButton(type: .system)
    private var isPreparingPlayback = false
    private lazy var playbackPreparationIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.backgroundColor = .systemBackground.withAlphaComponent(0.9)
        indicator.layer.cornerRadius = 15
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.isUserInteractionEnabled = false
        artworkContainer.addSubview(indicator)
        NSLayoutConstraint.activate([
            indicator.centerXAnchor.constraint(equalTo: artworkContainer.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: artworkContainer.centerYAnchor),
            indicator.widthAnchor.constraint(equalToConstant: 30),
            indicator.heightAnchor.constraint(equalToConstant: 30)
        ])
        return indicator
    }()

    private var song: LibrarySongItem?
    private var downloads: (any FrontAMDownloadSource)?
    private var loadAction = ArtworkLoadAction()
    private var menuProvider: () -> UIMenu = { UIMenu(children: []) }
    private var artworkGeneration = 0
    private var downloadObservationToken = 0
    private var appliedArtwork: Artwork?
    private var observedArtworkIdentity: ObjectIdentifier?
    private var artworkObservationToken = 0
    private var artworkLoadTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        automaticallyUpdatesBackgroundConfiguration = false

        let starConfig = UIImage.SymbolConfiguration(pointSize: 9, weight: .regular)
        favoriteStar.image = UIImage(systemName: "star.fill", withConfiguration: starConfig)
        favoriteStar.contentMode = .center
        favoriteStar.translatesAutoresizingMaskIntoConstraints = false
        favoriteStar.isHidden = true
        contentView.addSubview(favoriteStar)

        artworkContainer.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(artworkContainer)

        artworkCover.clipsToBounds = true
        artworkCover.layer.borderColor = UIColor.black.withAlphaComponent(0.06).cgColor
        artworkCover.translatesAutoresizingMaskIntoConstraints = false
        artworkContainer.addSubview(artworkCover)

        placeholderView.backgroundColor = .secondarySystemFill
        placeholderView.translatesAutoresizingMaskIntoConstraints = false
        artworkCover.addSubview(placeholderView)

        placeholderIcon.tintColor = .tertiaryLabel
        placeholderIcon.contentMode = .scaleAspectFit
        placeholderIcon.translatesAutoresizingMaskIntoConstraints = false
        placeholderView.addSubview(placeholderIcon)

        artworkImageView.contentMode = .scaleAspectFill
        artworkImageView.clipsToBounds = true
        artworkImageView.translatesAutoresizingMaskIntoConstraints = false
        artworkCover.addSubview(artworkImageView)

        playbackOverlay.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        playbackOverlay.isHidden = true
        playbackOverlay.translatesAutoresizingMaskIntoConstraints = false
        artworkCover.addSubview(playbackOverlay)

        spectrumView.barColor = .white
        spectrumView.translatesAutoresizingMaskIntoConstraints = false
        playbackOverlay.addSubview(spectrumView)

        titleLabel.font = .preferredFont(forTextStyle: .callout)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.isAccessibilityElement = true
        titleLabel.accessibilityTraits = .button
        subtitleLabel.isAccessibilityElement = false

        subtitleLabel.font = .preferredFont(forTextStyle: .footnote)
        subtitleLabel.adjustsFontForContentSizeCategory = true

        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.addArrangedSubview(titleLabel)
        textStack.addArrangedSubview(subtitleLabel)
        contentView.addSubview(textStack)

        downloadBadge.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(downloadBadge)

        let moreConfig = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        moreButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: moreConfig), for: .normal)
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.accessibilityLabel = pageText("更多")
        moreButton.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(moreButton)

        moreButton.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.menuProvider().children ?? [])
        }])
        moreButton.isAccessibilityElement = true

        let starCenterConstraint = favoriteStar.centerXAnchor.constraint(equalTo: artworkContainer.leadingAnchor, constant: -10.5)
        let artworkTop = artworkContainer.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 4)
        let artworkBottom = artworkContainer.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -4)
        let textTop = textStack.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 4)
        let textBottom = textStack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -4)

        let coverWidth = artworkCover.widthAnchor.constraint(equalToConstant: 48)
        let coverHeight = artworkCover.heightAnchor.constraint(equalToConstant: 48)
        self.coverWidth = coverWidth
        self.coverHeight = coverHeight

        NSLayoutConstraint.activate([
            artworkCover.centerXAnchor.constraint(equalTo: artworkContainer.centerXAnchor),
            artworkCover.centerYAnchor.constraint(equalTo: artworkContainer.centerYAnchor),
            coverWidth, coverHeight,

            artworkContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            artworkContainer.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            artworkContainer.widthAnchor.constraint(equalToConstant: 48),
            artworkContainer.heightAnchor.constraint(equalToConstant: 48),
            artworkTop, artworkBottom,

            starCenterConstraint,
            favoriteStar.centerYAnchor.constraint(equalTo: artworkContainer.centerYAnchor),
            favoriteStar.widthAnchor.constraint(equalToConstant: 10),
            favoriteStar.heightAnchor.constraint(equalToConstant: 12),

            placeholderView.leadingAnchor.constraint(equalTo: artworkCover.leadingAnchor),
            placeholderView.trailingAnchor.constraint(equalTo: artworkCover.trailingAnchor),
            placeholderView.topAnchor.constraint(equalTo: artworkCover.topAnchor),
            placeholderView.bottomAnchor.constraint(equalTo: artworkCover.bottomAnchor),

            placeholderIcon.centerXAnchor.constraint(equalTo: placeholderView.centerXAnchor),
            placeholderIcon.centerYAnchor.constraint(equalTo: placeholderView.centerYAnchor),
            placeholderIcon.widthAnchor.constraint(equalToConstant: 18),
            placeholderIcon.heightAnchor.constraint(equalToConstant: 18),

            artworkImageView.leadingAnchor.constraint(equalTo: artworkCover.leadingAnchor),
            artworkImageView.trailingAnchor.constraint(equalTo: artworkCover.trailingAnchor),
            artworkImageView.topAnchor.constraint(equalTo: artworkCover.topAnchor),
            artworkImageView.bottomAnchor.constraint(equalTo: artworkCover.bottomAnchor),

            playbackOverlay.leadingAnchor.constraint(equalTo: artworkCover.leadingAnchor),
            playbackOverlay.trailingAnchor.constraint(equalTo: artworkCover.trailingAnchor),
            playbackOverlay.topAnchor.constraint(equalTo: artworkCover.topAnchor),
            playbackOverlay.bottomAnchor.constraint(equalTo: artworkCover.bottomAnchor),

            spectrumView.centerXAnchor.constraint(equalTo: playbackOverlay.centerXAnchor),
            spectrumView.centerYAnchor.constraint(equalTo: playbackOverlay.centerYAnchor),
            spectrumView.widthAnchor.constraint(equalToConstant: 16),
            spectrumView.heightAnchor.constraint(equalToConstant: 20),

            textStack.leadingAnchor.constraint(equalTo: artworkContainer.trailingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            textTop, textBottom,

            moreButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -6),
            moreButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 44),
            moreButton.heightAnchor.constraint(equalToConstant: 44),

            downloadBadge.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: 2),
            downloadBadge.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            textStack.trailingAnchor.constraint(lessThanOrEqualTo: downloadBadge.leadingAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        artworkGeneration &+= 1
        appliedArtwork = nil
        observedArtworkIdentity = nil
        downloadObservationToken &+= 1
        artworkLoadTask?.cancel()
        artworkLoadTask = nil
        displayArtwork(nil)
        playbackOverlay.isHidden = true
        setSpectrumDisplayed(false)
        setPreparingPlayback(false)
        song = nil
        titleLabel.play = nil
        titleLabel.accessibilityIdentifier = nil
        downloads = nil
    }

    func configure(song: LibrarySongItem,
                   cornerRadius: CGFloat,
                   subtitleColor: UIColor,
                   favoriteColor: UIColor,
                   downloadColor: UIColor,
                   moreColor: UIColor,
                   isCurrent: Bool,
                   isPlayingActive: Bool,
                   analyzer: (any FrontAMSpectrumSource)? = nil,
                   samples: @escaping () -> [Float],
                   downloads: (any FrontAMDownloadSource)?,
                   accessibilityLayout: Bool,
                   play: @escaping () -> Bool,
                   loadAction: ArtworkLoadAction,
                   menuProvider: @escaping () -> UIMenu) {
        let sameSong = self.song?.id == song.id
        self.song = song
        self.downloads = downloads
        self.loadAction = loadAction
        self.menuProvider = menuProvider

        let scale = max(1, traitCollection.displayScale)
        artworkCover.layer.cornerRadius = cornerRadius
        artworkCover.layer.borderWidth = 1 / scale
        playbackOverlay.layer.cornerRadius = cornerRadius

        let isAccessibility = accessibilityLayout || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        downloadBadge.usesAccessibilityLayout = isAccessibility
        titleLabel.numberOfLines = isAccessibility ? 0 : 1
        subtitleLabel.numberOfLines = isAccessibility ? 0 : 1
        titleLabel.text = song.title
        titleLabel.textColor = song.unavailabilityReason == nil ? .label : .secondaryLabel
        subtitleLabel.text = song.unavailabilityReason ?? song.artist
        subtitleLabel.textColor = subtitleColor

        favoriteStar.isHidden = !song.isFavorite
        favoriteStar.tintColor = favoriteColor
        moreButton.tintColor = moreColor
        downloadBadge.secondaryColor = downloadColor
        isAccessibilityElement = false
        let label = CollectionTrackUI.songAccessibilityLabel(for: song)
        accessibilityLabel = label
        titleLabel.accessibilityLabel = label
        titleLabel.accessibilityIdentifier = "library.track.\(song.id)"
        titleLabel.play = play

        updatePlaybackState(isCurrent: isCurrent, isActive: isPlayingActive, analyzer: analyzer, samples: samples)
        applyArtwork(song.rowArtworkSnapshot, retainingImage: sameSong)
        setNeedsUpdateProperties()
        observeDownloads()
        setNeedsUpdateConfiguration()
    }

    func setPreparingPlayback(_ preparing: Bool) {
        guard isPreparingPlayback != preparing else { return }
        isPreparingPlayback = preparing
        titleLabel.accessibilityValue = preparing ? pageText("正在准备播放") : nil
        if preparing { playbackPreparationIndicator.startAnimating() }
        else { playbackPreparationIndicator.stopAnimating() }
    }

    func updatePlaybackState(isCurrent: Bool, isActive: Bool, analyzer: (any FrontAMSpectrumSource)? = nil, samples: @escaping () -> [Float]) {
        spectrumView.analyzer = analyzer
        playbackOverlay.isHidden = !isCurrent
        if isCurrent {
            spectrumView.samples = samples
            spectrumView.active = isActive && spectrumDisplayed
        } else {
            spectrumView.active = false
            spectrumView.stop()
        }
    }

    var palette: CollectionPagePalette? {
        didSet { if oldValue != palette { setNeedsUpdateConfiguration() } }
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        backgroundConfiguration = CollectionTrackUI.translucentCellBackground(for: self, state: state, traitCollection: traitCollection, palette: palette)
        guard let palette, usesDetailInk else { return }
        let row = palette.rowPalette(for: state)
        subtitleLabel.textColor = row.secondary
        favoriteStar.tintColor = row.icon
        moreButton.tintColor = row.icon
        downloadBadge.secondaryColor = row.icon
    }

    func rebindArtwork(to latest: LibrarySongItem) {
        guard song?.id == latest.id, song?.artworkIdentity != latest.artworkIdentity else { return }
        song = latest
        setNeedsUpdateProperties()
    }

    override func updateProperties() {
        super.updateProperties()
        // Bind from the cell's update pass so the enclosing list doesn't observe this resource.
        guard let identity = song?.artworkIdentity, identity != observedArtworkIdentity else { return }
        observedArtworkIdentity = identity
        observeArtwork(afterPublication: false)
    }

    private func observeArtwork(afterPublication: Bool) {
        guard let song else { return }
        let identity = song.artworkIdentity
        artworkObservationToken &+= 1
        let token = artworkObservationToken
        let artwork = withObservationTracking { song.artwork } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.artworkObservationToken == token, self.song?.artworkIdentity == identity else { return }
                self.observeArtwork(afterPublication: true)
            }
        }
        if afterPublication || artwork != appliedArtwork {
            applyArtwork(artwork, retainingImage: true)
        }
    }

    private func applyArtwork(_ artwork: Artwork, retainingImage: Bool) {
        appliedArtwork = artwork
        artworkGeneration &+= 1
        let generation = artworkGeneration
        artworkLoadTask?.cancel()
        artworkLoadTask = nil

        let pixels = FrontAMArtworkSize.pixelSize(48 * max(1, traitCollection.displayScale))
        if !retainingImage { displayArtwork(nil) }
        switch artwork {
        case .favorites:
            placeholderView.backgroundColor = UIColor(Artwork.favoritesBackground)
            placeholderIcon.image = UIImage(systemName: "star.fill")
            placeholderIcon.tintColor = UIColor(Artwork.favoritesRed)
            displayArtwork(nil)
        case .playlist:
            configurePlaceholder(symbol: "music.note.list")
            displayArtwork(nil)
        case .missing, .folder:
            configurePlaceholder(symbol: "music.note")
            displayArtwork(nil)
        case .deferred(let loadID, let kind):
            configurePlaceholder(symbol: kind == .playlist ? "music.note.list" : "music.note")
            if let cached = loadAction.provider.cachedResolved(loadID, pixels: pixels) {
                displayArtwork(cached, fadeFromPlaceholder: retainingImage)
                return
            }
            if let resolved = loadAction.provider.resolvedURL(for: loadID) {
                artworkLoadTask = Task { [weak self] in
                    let loaded = await self?.loadFileImage(resolved, pixels: pixels, generation: generation) ?? true
                    guard !loaded, !Task.isCancelled else { return }
                    if let file = await self?.loadAction.resolve?(loadID) {
                        guard !Task.isCancelled else { return }
                        self?.loadAction.provider.registerResolvedArtwork(loadID, url: file)
                        _ = await self?.loadFileImage(file, pixels: pixels, generation: generation)
                        return
                    }
                    guard !Task.isCancelled else { return }
                    self?.loadAction(loadID)
                }
                return
            }
            guard let resolve = loadAction.resolve else {
                loadAction(loadID)
                return
            }
            artworkLoadTask = Task { [weak self] in
                if let file = await resolve(loadID) {
                    guard !Task.isCancelled else { return }
                    self?.loadAction.provider.registerResolvedArtwork(loadID, url: file)
                    await self?.loadFileImage(file, pixels: pixels, generation: generation)
                    return
                }
                guard !Task.isCancelled else { return }
                self?.loadAction(loadID)
            }
        case .file(let url):
            configurePlaceholder(symbol: "music.note")
            if let cached = loadAction.provider.cached(url, pixels: pixels) {
                displayArtwork(cached, fadeFromPlaceholder: retainingImage)
                return
            }
            artworkLoadTask = Task { [weak self] in
                await self?.loadFileImage(url, pixels: pixels, generation: generation)
            }
        case .image(let swiftUIImage):
            configurePlaceholder(symbol: "music.note")
            let renderer = ImageRenderer(content: swiftUIImage.resizable().scaledToFill().frame(width: 48, height: 48))
            renderer.scale = max(1, traitCollection.displayScale)
            displayArtwork(renderer.uiImage, fadeFromPlaceholder: retainingImage)
        }
    }

    private func configurePlaceholder(symbol: String) {
        placeholderView.backgroundColor = .secondarySystemFill
        placeholderIcon.image = UIImage(systemName: symbol)
        placeholderIcon.tintColor = .tertiaryLabel
    }

    @discardableResult
    private func loadFileImage(_ url: URL, pixels: Int, generation: Int) async -> Bool {
        let image = await loadAction.provider.loadThumbnail(url, pixels: pixels)
        guard !Task.isCancelled, artworkGeneration == generation else { return true }
        guard let image else { return false }
        displayArtwork(image, fadeFromPlaceholder: true)
        return true
    }

    private func displayArtwork(_ image: UIImage?, fadeFromPlaceholder: Bool = false) {
        guard artworkImageView.image !== image else { return }
        let fade = fadeFromPlaceholder && artworkImageView.image == nil && image != nil
            && window != nil && !traitCollection.accessibilityContrast.isHigh
            && !UIAccessibility.isReduceMotionEnabled
        artworkImageView.layer.removeAnimation(forKey: "opacity")
        artworkImageView.image = image
        let size = image?.size ?? CGSize(width: 1, height: 1)
        let longSide = max(size.width, size.height, 1)
        coverWidth?.constant = 48 * size.width / longSide
        coverHeight?.constant = 48 * size.height / longSide
        placeholderView.isHidden = image != nil && !fade
        artworkImageView.alpha = fade ? 0 : 1
        if fade {
            UIView.animate(withDuration: 0.2) {
                self.artworkImageView.alpha = 1
            } completion: { finished in
                if finished && self.artworkImageView.image === image {
                    self.placeholderView.isHidden = true
                }
            }
        }
    }

    private func observeDownloads() {
        downloadObservationToken &+= 1
        let token = downloadObservationToken
        guard let song else {
            downloadBadge.configure(state: nil, visible: false, onTap: nil)
            return
        }
        guard let downloads, song.isOnline || downloads.managedSongIDs.contains(song.id) else {
            downloadBadge.configure(state: nil, visible: false, onTap: nil)
            return
        }
        let state = withObservationTracking {
            downloads.state(of: song.id)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.downloadObservationToken == token else { return }
                self.observeDownloads()
            }
        }
        downloadBadge.configure(state: state, visible: state != nil) { [weak self] in
            guard let self, let song = self.song, let downloads = self.downloads else { return }
            if case .failed = state {
                guard downloads.isDownloadable(song) else { return }
                downloads.download([song])
            } else if state?.isActive == true {
                downloads.stop([song])
            }
        }
    }
}

private extension UIAccessibilityContrast {
    var isHigh: Bool { self == .high }
}

private final class PlaylistDownloadBadgeView: UIView {
    var usesDetailInk = false {
        didSet { if oldValue != usesDetailInk { updateIndicatorColors() } }
    }
    var secondaryColor: UIColor = UIColor.label.withAlphaComponent(0.26) {
        didSet {
            imageView.tintColor = secondaryColor
            if usesDetailInk { updateIndicatorColors() }
        }
    }
    private let button = UIButton(type: .system)
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let ringView = UIView()
    private let trackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()
    private var widthConstraint: NSLayoutConstraint!
    private var tapHandler: (() -> Void)?
    var usesAccessibilityLayout = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        widthConstraint = widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            widthConstraint,
            heightAnchor.constraint(equalToConstant: 44)
        ])

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = false
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)

        spinner.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        spinner.isUserInteractionEnabled = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)

        ringView.translatesAutoresizingMaskIntoConstraints = false
        ringView.isUserInteractionEnabled = false
        ringView.isHidden = true
        ringView.clipsToBounds = true
        addSubview(ringView)
        let path = UIBezierPath(arcCenter: CGPoint(x: 7, y: 7), radius: 6,
                                startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true).cgPath
        trackLayer.path = path
        progressLayer.path = path
        trackLayer.fillColor = UIColor.clear.cgColor
        trackLayer.lineWidth = 1.7
        trackLayer.strokeColor = UIColor.label.withAlphaComponent(0.3).cgColor
        ringView.layer.addSublayer(trackLayer)

        progressLayer.fillColor = UIColor.clear.cgColor
        progressLayer.lineWidth = 1.7
        progressLayer.lineCap = .round
        progressLayer.strokeColor = UIColor.label.cgColor
        progressLayer.strokeEnd = 0
        ringView.layer.addSublayer(progressLayer)

        button.addAction(UIAction { _ in LibraryHaptics.prepareImpact() }, for: .touchDown)
        button.addAction(UIAction { [weak self] _ in self?.tapHandler?() }, for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)

        NSLayoutConstraint.activate([
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 14),
            imageView.heightAnchor.constraint(equalToConstant: 14),

            ringView.leadingAnchor.constraint(equalTo: imageView.leadingAnchor),
            ringView.trailingAnchor.constraint(equalTo: imageView.trailingAnchor),
            ringView.topAnchor.constraint(equalTo: imageView.topAnchor),
            ringView.bottomAnchor.constraint(equalTo: imageView.bottomAnchor),

            spinner.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 3),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),

            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: PlaylistDownloadBadgeView, _: UITraitCollection) in
            self?.updateIndicatorColors()
        }
    }

    private func updateIndicatorColors() {
        let color = usesDetailInk ? secondaryColor : .label
        trackLayer.strokeColor = color.withAlphaComponent(0.3).cgColor
        progressLayer.strokeColor = color.cgColor
        spinner.color = usesDetailInk ? color : nil
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if button.isUserInteractionEnabled {
            return bounds.inset(by: UIEdgeInsets(top: 0, left: -12, bottom: 0, right: 0)).contains(point)
        }
        return super.point(inside: point, with: event)
    }

    func configure(state: FrontAMDownloadState?, visible: Bool, onTap: (() -> Void)?) {
        tapHandler = onTap
        imageView.isHidden = true
        spinner.stopAnimating()
        spinner.isHidden = true
        ringView.isHidden = true
        button.isUserInteractionEnabled = false
        button.isAccessibilityElement = false
        button.accessibilityValue = nil
        isAccessibilityElement = false
        accessibilityLabel = nil

        guard visible, let state else {
            widthConstraint.constant = 0
            isHidden = true
            return
        }

        isHidden = false
        button.isAccessibilityElement = state != .downloaded
        switch state {
        case .downloaded:
            widthConstraint.constant = 14
            imageView.image = UIImage(systemName: "arrow.down.circle.fill",
                                      withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            imageView.tintColor = secondaryColor
            imageView.isHidden = false
            isAccessibilityElement = true
            accessibilityLabel = pageText("已下载")
        case .failed:
            widthConstraint.constant = usesAccessibilityLayout ? 44 : 28
            imageView.image = UIImage(systemName: "exclamationmark.circle",
                                      withConfiguration: UIImage.SymbolConfiguration(pointSize: 14))
            imageView.tintColor = usesDetailInk ? secondaryColor : .label
            imageView.isHidden = false
            button.isUserInteractionEnabled = true
            button.accessibilityLabel = pageText("下载失败，轻点重试")
        case .queued, .waiting, .downloading:
            widthConstraint.constant = usesAccessibilityLayout ? 44 : 28
            let progress: CGFloat = if case .downloading(let value) = state { CGFloat(min(1, max(0, value))) } else { 0 }
            ringView.isHidden = false
            progressLayer.strokeEnd = progress
            button.isUserInteractionEnabled = true
            button.accessibilityLabel = state == .waiting ? pageText("等待 Wi-Fi，轻点停止下载") : pageText("停止下载")
            button.accessibilityValue = state.accessibilityStatus
        case .finishing:
            widthConstraint.constant = usesAccessibilityLayout ? 44 : 28
            spinner.isHidden = false
            spinner.startAnimating()
            spinner.accessibilityElementsHidden = true
            button.isUserInteractionEnabled = true
            button.accessibilityLabel = pageText("停止下载")
            button.accessibilityValue = state.accessibilityStatus
        }
    }
}

private final class PlaylistAddMusicCell: UICollectionViewListCell {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        automaticallyUpdatesBackgroundConfiguration = false

        let iconBox = UIView()
        iconBox.backgroundColor = .tertiarySystemFill
        iconBox.layer.cornerRadius = 5
        iconBox.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(iconBox)

        let plusIcon = UIImageView(image: UIImage(systemName: "plus",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)))
        plusIcon.tintColor = .label
        plusIcon.contentMode = .scaleAspectFit
        plusIcon.translatesAutoresizingMaskIntoConstraints = false
        iconBox.addSubview(plusIcon)

        let label = UILabel()
        label.text = pageText("添加音乐")
        label.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 16))
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textColor = .label
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)

        NSLayoutConstraint.activate([
            iconBox.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            iconBox.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 4),
            iconBox.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -4),
            iconBox.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            iconBox.widthAnchor.constraint(equalToConstant: 48),
            iconBox.heightAnchor.constraint(equalToConstant: 48),

            plusIcon.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
            plusIcon.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),

            label.leadingAnchor.constraint(equalTo: iconBox.trailingAnchor, constant: 12),
            label.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -20),
            label.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
            label.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 4),
            label.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var palette: CollectionPagePalette? {
        didSet { if oldValue != palette { setNeedsUpdateConfiguration() } }
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        backgroundConfiguration = CollectionTrackUI.translucentCellBackground(for: self, state: state, traitCollection: traitCollection, palette: palette)
    }
}

private struct NativeAlbumRowContent: View {
    let song: LibrarySongItem
    let secondary: Color
    let icon: Color
    let play: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        HStack(spacing: 9) {
            AlbumSongPosition(song: song, foreground: secondary, favoriteColor: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.callout)
                    .foregroundStyle(song.unavailabilityReason == nil ? Color.primary : secondary)
                    .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                if let reason = song.unavailabilityReason {
                    Text(reason).font(.footnote).foregroundStyle(secondary)
                        .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAction { play() }
            .accessibilityValue(song.isFavorite ? pageText("已喜爱") : "")
            SongDownloadStatus(song: song, secondaryStyle: AnyShapeStyle(icon))
                .foregroundStyle(icon)
                .environment(\.detailDownloadInk, icon)
        }
        .frame(minHeight: 52 + 1.0 / 3)
    }
}

public final class AlbumSelectionCell: UICollectionViewListCell {
    public let more = UIButton(type: .system)
    public var palette: CollectionPagePalette? {
        didSet { if oldValue != palette { setNeedsUpdateConfiguration() } }
    }
    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        automaticallyUpdatesBackgroundConfiguration = false
        more.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        more.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)), for: .normal)
        more.tintColor = .label
        more.showsMenuAsPrimaryAction = true
        more.accessibilityLabel = pageText("更多")
        accessories = [.customView(configuration: .init(customView: more, placement: .trailing(),
            reservedLayoutWidth: .custom(44), maintainsFixedSize: true))]
    }
    public required init?(coder: NSCoder) { fatalError() }

    public override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        backgroundConfiguration = CollectionTrackUI.translucentCellBackground(for: self, state: state, traitCollection: traitCollection, palette: palette)
    }
}
