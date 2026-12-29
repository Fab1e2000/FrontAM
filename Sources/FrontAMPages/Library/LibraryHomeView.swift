import FrontAMCore
import FrontAMNavigation
import SwiftUI
import UIKit

public struct LibraryShelfItem: Identifiable, Equatable {
    public let id: String
    public let title: String
    public var subtitle: String?
    @ArtworkResource public var artwork: Artwork
    public var route: LibraryRoute?
    public var isFavorite = false
    public var isInLibrary = true
    public var isPinned = false
    public var addedOrder = 0
    public var songID: String? = nil
    public var year: Int?
    public var sourceOwnerID: String?
    public var albumArtist: String?
    public var albumBackdrop: AlbumArtworkBackdrop? = nil
    public var artistReferences: [LibraryArtistReference] = []
    public var artistAvatar: ArtistAvatarArtwork? = nil

    public init(id: String,
                title: String,
                subtitle: String? = nil,
                artwork: Artwork,
                route: LibraryRoute? = nil,
                isFavorite: Bool = false,
                isInLibrary: Bool = true,
                isPinned: Bool = false,
                addedOrder: Int = 0,
                songID: String? = nil,
                year: Int? = nil,
                sourceOwnerID: String? = nil,
                albumArtist: String? = nil,
                albumBackdrop: AlbumArtworkBackdrop? = nil,
                artistReferences: [LibraryArtistReference] = [],
                artistAvatar: ArtistAvatarArtwork? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.artwork = artwork
        self.route = route
        self.isFavorite = isFavorite
        self.isInLibrary = isInLibrary
        self.isPinned = isPinned
        self.addedOrder = addedOrder
        self.songID = songID
        self.year = year
        self.sourceOwnerID = sourceOwnerID
        self.albumArtist = albumArtist
        self.albumBackdrop = albumBackdrop
        self.artistReferences = artistReferences
        self.artistAvatar = artistAvatar
    }
}

public enum LibraryRoute: Hashable {
    case category(LibraryCategory)
    case downloadedCategory(LibraryCategory)
    case downloadedAlbum(String)
    case downloadedPlaylist(String)
    case downloadedArtist(LibraryArtistIdentity)
    case album(String)
    case artist(String)
    case libraryArtist(LibraryArtistIdentity)
    case libraryArtistAlbum(LibraryArtistIdentity, String)
    case artistSection(String, ArtistSection)
    case playlist(String)
    case playlistFolder(String)
    case searchCategory(String)
}

public struct LibraryHomeView: View {
    public let pinned: [LibraryShelfItem]
    public let recentlyAdded: [LibraryShelfItem]
    public let playlistLibrary: any FrontAMPlaylistSource
    public var isContentReady = true
    public var reorderPinned: ([LibraryRoute]) -> Bool = { _ in false }
    public var playSong: (String) -> Void = { _ in }
    public var songForMenu: (String) -> LibrarySongItem? = { _ in nil }
    @State private var isCreatingPlaylist = false
    @Environment(\.collectionMenuActions) private var actions
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var isEditingPinned = false
    @State private var tapActions: [String: PinnedTapAction] = [:]
    @Namespace private var playlistCreationTransition

    public var body: some View {
        Group {
            if sizeClass == .regular {
                regularLibraryBody
            } else {
                compactLibraryBody
            }
        }
        .transaction(value: isContentReady) {
            $0.animation = nil
            $0.disablesAnimations = true
        }
        .libraryHomeNavigation(title: pageText("资料库"))
        .toolbar {
            if isEditingPinned {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(pageText("完成"), systemImage: "checkmark", role: .confirm) {
                        isEditingPinned = false
                    }
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(pageText("新建播放列表"), systemImage: "text.badge.plus") { isCreatingPlaylist = true }
                        .disabled(!isContentReady)
                }
                .matchedTransitionSource(id: "newPlaylist", in: playlistCreationTransition)
                ToolbarItem(placement: .topBarTrailing) {
                    Menu(pageText("更多"), systemImage: "ellipsis") {
                        Button(pageText("编辑置顶"), systemImage: "pin") { isEditingPinned = true }
                            .disabled(pinned.isEmpty)
                    }
                }
                FrontAMPageToolbar()
            }
        }
        .onChange(of: pinned.isEmpty) { _, isEmpty in if isEmpty { isEditingPinned = false } }
        .sheet(isPresented: $isCreatingPlaylist) {
            if sizeClass == .regular {
                NewPlaylistView(library: playlistLibrary)
            } else {
                NewPlaylistView(library: playlistLibrary)
                    .navigationTransition(.zoom(sourceID: "newPlaylist", in: playlistCreationTransition))
            }
        }
    }

    private var regularLibraryBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if isContentReady {
                    if !pinned.isEmpty {
                        PinnedCollectionView(items: pinned, isEditing: isEditingPinned, tapActions: $tapActions,
                                    reorder: reorderPinned) { item in
                            guard let route = item.route else { return }
                            LibraryHaptics.success()
                            withAnimation { actions.togglePin(route) }
                        }
                        .padding(.top, 10)
                    }
                    RecentlyAddedGrid(items: recentlyAdded,
                                      showsHeader: !pinned.isEmpty,
                                      playSong: playSong, songForMenu: songForMenu)
                        .padding(.top, 8)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 96)
        }
        .background(Color(.systemBackground))
    }

    private var compactLibraryBody: some View {
        List {
            if isContentReady {
                if !pinned.isEmpty {
                    PinnedCollectionView(items: pinned, isEditing: isEditingPinned, tapActions: $tapActions,
                                reorder: reorderPinned) { item in
                        guard let route = item.route else { return }
                        LibraryHaptics.success()
                        withAnimation { actions.togglePin(route) }
                    }
                        .frame(maxHeight: .infinity, alignment: .top)
                        .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 22, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                Section {
                    LibraryCategoryRows()
                }
                .listSectionSeparator(.hidden, edges: .top)
                Section {
                    RecentlyAddedGrid(items: recentlyAdded,
                                      showsHeader: true,
                                      playSong: playSong, songForMenu: songForMenu)
                        .padding(.top, 17)
                        .padding(.bottom, 16)
                        .frame(maxHeight: textSize.isAccessibilitySize ? nil : .infinity, alignment: .top)
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
    }

    public init(pinned: [LibraryShelfItem],
                recentlyAdded: [LibraryShelfItem],
                playlistLibrary: any FrontAMPlaylistSource,
                isContentReady: Bool = true,
                reorderPinned: @escaping ([LibraryRoute]) -> Bool = { _ in false },
                playSong: @escaping (String) -> Void = { _ in },
                songForMenu: @escaping (String) -> LibrarySongItem? = { _ in nil }) {
        self.pinned = pinned
        self.recentlyAdded = recentlyAdded
        self.playlistLibrary = playlistLibrary
        self.isContentReady = isContentReady
        self.reorderPinned = reorderPinned
        self.playSong = playSong
        self.songForMenu = songForMenu
    }
}

public enum LibraryCategory: CaseIterable, Hashable {
    case playlists, artists, albums, songs, downloaded

    public var title: LocalizedStringKey {
        switch self {
        case .playlists: "播放列表"
        case .artists: "艺人"
        case .albums: "专辑"
        case .songs: "歌曲"
        case .downloaded: "已下载"
        }
    }

    public var systemImage: String {
        switch self {
        case .playlists: "music.note.list"
        case .artists: "music.microphone"
        case .albums: "square.stack"
        case .songs: "music.note"
        case .downloaded: "arrow.down.circle"
        }
    }
}

private struct LibraryCategoryRows: View {
    @ScaledMetric(relativeTo: .title2) private var iconWidth = 24.0
    @ScaledMetric(relativeTo: .body) private var iconSpacing = 17.0

    var body: some View {
        let separatorInset = iconWidth + iconSpacing
        ForEach(LibraryCategory.allCases, id: \.self) { category in
            LibraryRouteLink(value: LibraryRoute.category(category)) {
                HStack(spacing: iconSpacing) {
                    Image(systemName: category.systemImage)
                        .foregroundStyle(.primary)
                        .font(.title2)
                        .frame(width: iconWidth)
                        .accessibilityHidden(true)
                    Text(category.title, bundle: .module).font(.body)
                }
                .frame(minHeight: 44)
                .alignmentGuide(.listRowSeparatorLeading) { dimensions in
                    dimensions[.leading] + separatorInset
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
        }
    }
}

private struct RecentlyAddedGrid: View {
    let items: [LibraryShelfItem]
    var showsHeader = true
    var playSong: (String) -> Void = { _ in }
    var songForMenu: (String) -> LibrarySongItem? = { _ in nil }
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var visibleItems: [LibraryShelfItem] { Array(items.prefix(sizeClass == .regular ? 24 : 6)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if showsHeader {
                Text(pageText("最近添加"))
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            if textSize.isAccessibilitySize {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(visibleItems) { item in
                        RecentlyAddedCard(item: item, playSong: playSong, songForMenu: songForMenu)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                RecentlyAddedCollection(items: visibleItems,
                                        playSong: playSong, songForMenu: songForMenu)
            }
        }
    }
}

private struct RecentlyAddedCard: View {
    let item: LibraryShelfItem
    let playSong: (String) -> Void
    let songForMenu: (String) -> LibrarySongItem?

    var body: some View {
        Group {
            if let songID = item.songID {
                RecentSongCard(item: item, songID: songID, play: { playSong(songID) }, songForMenu: songForMenu)
            } else {
                CollectionCardLink(item: item) { AlbumCard(item: item) }
                    .environment(\.nativeArtworkSurfaceEnabled, true)
            }
        }
        .environment(\.nativeArtworkSurfaceEnabled, false)
    }
}

private struct RecentlyAddedCollection: UIViewRepresentable {
    let items: [LibraryShelfItem]
    let playSong: (String) -> Void
    let songForMenu: (String) -> LibrarySongItem?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        let isRegular = context.environment.horizontalSizeClass == .regular
        let layout = LibraryShelfFlowLayout()
        layout.minimumInteritemSpacing = Metrics.spacing(isRegular: isRegular)
        layout.minimumLineSpacing = Metrics.rowSpacing
        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.allowsSelection = false
        view.clipsToBounds = false
        view.contentInsetAdjustmentBehavior = .never
        view.delegate = context.coordinator
        context.coordinator.attach(to: view, initial: self, environment: context.environment)
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        let isRegular = context.environment.horizontalSizeClass == .regular
        if let layout = view.collectionViewLayout as? UICollectionViewFlowLayout {
            let targetSpacing = Metrics.spacing(isRegular: isRegular)
            if layout.minimumInteritemSpacing != targetSpacing {
                layout.minimumInteritemSpacing = targetSpacing
                layout.invalidateLayout()
            }
        }
        let animated = !context.transaction.disablesAnimations && !context.environment.accessibilityReduceMotion
        let animationsWereEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(animated)
        defer { UIView.setAnimationsEnabled(animationsWereEnabled) }
        context.animate {
            context.coordinator.update(with: self, environment: context.environment, animated: animated)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICollectionView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let isRegular = context.environment.horizontalSizeClass == .regular
        return CGSize(width: width, height: Metrics.height(for: items, width: width, traits: uiView.traitCollection, isRegular: isRegular))
    }

    private enum Metrics {
        static let rowSpacing: CGFloat = 20
        static let titleSpacing: CGFloat = 7

        static func spacing(isRegular: Bool) -> CGFloat {
            isRegular ? 16 : 12
        }

        static func columns(for width: CGFloat, isRegular: Bool) -> Int {
            guard isRegular, width >= 520 else { return 2 }
            let gap = spacing(isRegular: true)
            return max(3, min(5, Int(floor((width + gap) / (168 + gap)))))
        }

        static func itemWidth(_ width: CGFloat, isRegular: Bool) -> CGFloat {
            let cols = columns(for: width, isRegular: isRegular)
            let gap = spacing(isRegular: isRegular)
            return max(0, (width - gap * CGFloat(cols - 1)) / CGFloat(cols))
        }

        static func itemHeight(hasSubtitle: Bool, width: CGFloat, traits: UITraitCollection, isRegular: Bool) -> CGFloat {
            let font = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits)
            let lines: CGFloat = hasSubtitle ? 2 : 1
            let text = ceil(font.lineHeight) * lines + (hasSubtitle ? 1 : 0)
            return itemWidth(width, isRegular: isRegular) + titleSpacing + text
        }

        static func height(for items: [LibraryShelfItem], width: CGFloat, traits: UITraitCollection, isRegular: Bool) -> CGFloat {
            guard !items.isEmpty else { return 0 }
            let cols = columns(for: width, isRegular: isRegular)
            var total: CGFloat = 0
            var rows = 0
            var index = 0
            while index < items.count {
                let end = min(index + cols, items.count)
                let rowHasSubtitle = items[index..<end].contains { $0.subtitle != nil }
                total += itemHeight(hasSubtitle: rowHasSubtitle, width: width, traits: traits, isRegular: isRegular)
                rows += 1
                index += cols
            }
            if rows > 1 { total += CGFloat(rows - 1) * rowSpacing }
            return total
        }
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegateFlowLayout {
        private weak var collectionView: UICollectionView?
        private var dataSource: UICollectionViewDiffableDataSource<Int, String>?
        private var latest: RecentlyAddedCollection?
        private var environment = EnvironmentValues()
        private var itemsByID: [String: LibraryShelfItem] = [:]
        private var hasApplied = false
        private var configuredColorScheme: ColorScheme?
        private var configuredDynamicTypeSize: DynamicTypeSize?
        private var configuredLocale: Locale?
        private var configuredSizeClass: UserInterfaceSizeClass?

        func attach(to view: UICollectionView, initial: RecentlyAddedCollection, environment: EnvironmentValues) {
            collectionView = view
            let registration = UICollectionView.CellRegistration<UICollectionViewCell, String> { [weak self] cell, _, id in
                self?.configure(cell, id: id)
            }
            dataSource = UICollectionViewDiffableDataSource(collectionView: view) { collectionView, indexPath, id in
                collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: id)
            }
            update(with: initial, environment: environment, animated: false)
        }

        func update(with view: RecentlyAddedCollection, environment: EnvironmentValues, animated: Bool) {
            latest = view
            self.environment = environment
            guard let source = dataSource else { return }
            let identifiers = view.items.map(\.id)
            guard Set(identifiers).count == identifiers.count else { return }
            let previous = itemsByID
            let updated = Dictionary(uniqueKeysWithValues: zip(identifiers, view.items))
            let previousIdentifiers = source.snapshot().itemIdentifiers
            let appearanceChanged = configuredColorScheme != environment.colorScheme
                || configuredDynamicTypeSize != environment.dynamicTypeSize
                || configuredLocale != environment.locale
            let sizeClassChanged = configuredSizeClass != environment.horizontalSizeClass
            let existing = Set(previousIdentifiers)
            let changed = identifiers.filter { existing.contains($0) && (previous[$0] != updated[$0] || appearanceChanged) }
            guard !hasApplied || previousIdentifiers != identifiers || !changed.isEmpty || sizeClassChanged else { return }
            let needsLayout = previousIdentifiers.count != identifiers.count
                || configuredDynamicTypeSize != environment.dynamicTypeSize
                || sizeClassChanged
            itemsByID = updated
            configuredColorScheme = environment.colorScheme
            configuredDynamicTypeSize = environment.dynamicTypeSize
            configuredLocale = environment.locale
            configuredSizeClass = environment.horizontalSizeClass
            var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
            snapshot.appendSections([0])
            snapshot.appendItems(identifiers)
            snapshot.reconfigureItems(changed)
            let shouldAnimate = hasApplied && !previousIdentifiers.isEmpty && previousIdentifiers != identifiers && animated
            source.apply(snapshot, animatingDifferences: shouldAnimate) { [weak self] in
                if needsLayout { self?.collectionView?.collectionViewLayout.invalidateLayout() }
            }
            hasApplied = true
        }

        private func configure(_ cell: UICollectionViewCell, id: String) {
            guard let item = itemsByID[id], let latest else { return }
            let environment = environment
            let playSong = latest.playSong
            let songForMenu = latest.songForMenu
            cell.backgroundColor = .clear
            cell.contentConfiguration = UIHostingConfiguration {
                RecentlyAddedCard(item: item, playSong: playSong, songForMenu: songForMenu)
                .libraryHostedAppearance(environment)
                .environment(\.openLibraryRoute, environment.openLibraryRoute)
                .environment(\.collectionMenuActions, environment.collectionMenuActions)
                .environment(\.songMenuActions, environment.songMenuActions)
                .environment(\.libraryZoomNamespace, environment.libraryZoomNamespace)
            }
            .margins(.all, 0)
        }

        func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                            sizeForItemAt indexPath: IndexPath) -> CGSize {
            let isRegular = environment.horizontalSizeClass == .regular
            let width = Metrics.itemWidth(collectionView.bounds.width, isRegular: isRegular)
            let hasSubtitle = dataSource?.itemIdentifier(for: indexPath).flatMap { itemsByID[$0]?.subtitle != nil } ?? true
            return CGSize(width: width, height: Metrics.itemHeight(hasSubtitle: hasSubtitle, width: collectionView.bounds.width, traits: collectionView.traitCollection, isRegular: isRegular))
        }
    }
}

private struct RecentSongCard: View {
    let item: LibraryShelfItem
    let songID: String
    var play: () -> Void
    var songForMenu: (String) -> LibrarySongItem?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.songMenuActions) private var actions
    @Environment(\.openLibraryRoute) private var open

    var body: some View {
        let song = songForMenu(songID)
        let lines = song.map { [$0.title, $0.artist, $0.album] } ?? [item.title] + (item.subtitle.map { [$0] } ?? [])
        AlbumCard(item: item)
            .padding(8)
            .contentShape(.rect)
            .nativeContextMenu(
                identity: item.id,
                menu: {
                    guard let song = songForMenu(songID) else { return UIMenu() }
                    return actions.rowMenuSections(for: song, colorScheme: colorScheme) { open($0, preview: actions.albumPreview(song, $0)) }.nativeMenu(firstSectionIsRow: true)
                },
                preview: { AnyView(MenuPreviewCard(artwork: song?.artwork ?? item.artwork, lines: lines)) },
                previewSize: { MenuPreviewCard.size(for: lines, compatibleWith: $0) },
                commit: { _ in play() },
                tap: play
            )
            .padding(-8)
    }
}

public struct DownloadedLibraryView: View {
    @ScaledMetric(relativeTo: .title2) private var categoryIconWidth: CGFloat = 24
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.openLibraryRoute) private var openRoute
    public let albums: [LibraryShelfItem]
    public var storageError: String?
    public var retryStorage: (() -> Void)?

    public var body: some View {
        Group {
            if sizeClass == .regular {
                regularBody
            } else {
                compactBody
            }
        }
        .libraryNavigationTitle(pageText("已下载"))
        .libraryTitleDisplayMode(sizeClass == .regular ? .large : .inline)
    }

    private var regularBody: some View {
        let iconWidth = categoryIconWidth
        let columns = [
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16)
        ]
        return ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach([LibraryCategory.playlists, .artists, .albums, .songs], id: \.self) { category in
                        Button {
                            openRoute(LibraryRoute.downloadedCategory(category))
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: category.systemImage)
                                    .foregroundStyle(.primary)
                                    .font(.title3)
                                    .frame(width: iconWidth)
                                Text(category.title, bundle: .module)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 20)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        }
                        .buttonStyle(DownloadedCategoryPillButtonStyle())
                    }
                }
                if let storageError {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(storageError, systemImage: "exclamationmark.circle")
                            .font(.footnote)
                        if let retryStorage { Button(pageText("重试"), action: retryStorage) }
                    }
                }
                if !albums.isEmpty {
                    VStack(alignment: .leading, spacing: 13) {
                        Text(pageText("最近下载"))
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        LibraryCollectionGrid(rowSpacing: 20) {
                            ForEach(albums) { item in CollectionCardLink(item: item) { AlbumCard(item: item) } }
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 12)
            .padding(.bottom, 96)
        }
    }

    private var compactBody: some View {
        let iconWidth = categoryIconWidth
        return List {
            Section {
                ForEach([LibraryCategory.playlists, .artists, .albums, .songs], id: \.self) { category in
                    LibraryRouteLink(value: LibraryRoute.downloadedCategory(category)) {
                        HStack(spacing: 17) {
                            Image(systemName: category.systemImage).foregroundStyle(.primary)
                                .font(.title2).frame(width: iconWidth)
                            Text(category.title, bundle: .module).font(.body)
                        }
                        .frame(minHeight: 44)
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + iconWidth + 17 }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                }
            }
            .listSectionSeparator(.hidden, edges: .top)
            if let storageError {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(storageError, systemImage: "exclamationmark.circle")
                            .font(.footnote)
                        if let retryStorage { Button(pageText("重试"), action: retryStorage) }
                    }
                }
            }
            if !albums.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 13) {
                        Text(pageText("最近下载")).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        LibraryCollectionGrid(rowSpacing: 20) {
                            ForEach(albums) { item in CollectionCardLink(item: item) { AlbumCard(item: item) } }
                        }
                    }
                    .padding(.top, 17).padding(.bottom, 16)
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                    .listRowSeparator(.hidden)
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
    }

    public init(albums: [LibraryShelfItem], storageError: String? = nil, retryStorage: (() -> Void)? = nil) {
        self.albums = albums
        self.storageError = storageError
        self.retryStorage = retryStorage
    }
}

private struct DownloadedCategoryPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                Capsule()
                    .fill(Color(.secondarySystemBackground))
                    .overlay {
                        if configuration.isPressed {
                            Capsule().fill(Color.primary.opacity(0.08))
                        }
                    }
            }
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

public typealias DownloadedMockView = DownloadedLibraryView
