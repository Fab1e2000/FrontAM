import FrontAMCore
import FrontAMNavigation
import SwiftUI

public struct LibraryArtistDetailView: View {
    private enum Sort: Hashable {
        case name, addedDate, year
    }

    public let artist: LibraryArtistEntry
    private let beginPlay: (Bool) -> Task<Void, Never>?
    public var isCatalogAlbum: (String) -> Bool = { _ in false }
    public var downloadedOnly = false
    public var isEmbeddedInSplit = false

    @Environment(\.collectionMenuActions) private var actions
    @Environment(\.openLibraryRoute) private var openRoute
    @Environment(\.artworkLoadAction) private var loadArtwork
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var layout = LibraryLayout.grid
    @State private var sort = Sort.name
    @State private var albumQuery = ""
    @State private var playTask: Task<Void, Never>?

    private var margin: CGFloat { isEmbeddedInSplit ? 28 : DesignTokens.Spacing.pageMargin }
    private let rowCover: CGFloat = 64

    private var route: LibraryRoute { downloadedOnly ? .downloadedArtist(artist.id) : .libraryArtist(artist.id) }

    private var sortedAlbums: [LibraryShelfItem] {
        let sorted: [LibraryShelfItem] = switch sort {
        case .name: artist.albums
        case .addedDate: artist.albums.sorted { $0.addedOrder > $1.addedOrder }
        case .year: artist.albums.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        }
        guard isEmbeddedInSplit else { return sorted }
        let term = albumQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return sorted }
        return sorted.filter { album in
            if album.title.localizedCaseInsensitiveContains(term) { return true }
            if let year = album.year, String(year).contains(term) { return true }
            return false
        }
    }

    public var body: some View {
        let albums = sortedAlbums
        List {
            header
                .listRowInsets(.init(top: isEmbeddedInSplit ? 16 : 20, leading: margin, bottom: 24, trailing: margin))
                .listRowSeparator(.hidden)
            if albums.isEmpty {
                let term = albumQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                Group {
                    if isEmbeddedInSplit && !term.isEmpty {
                        ContentUnavailableView.search(text: term)
                    } else {
                        ContentUnavailableView(pageText("暂无专辑"), systemImage: "square.stack")
                    }
                }
                .listRowSeparator(.hidden)
            } else if layout == .grid {
                LibraryCollectionGrid(rowSpacing: 16, alignment: isEmbeddedInSplit ? .leading : .center) {
                    ForEach(albums) { album in
                        Button { openAlbum(album) } label: {
                            AlbumCard(item: displayAlbum(album))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowInsets(.init(top: 0, leading: margin, bottom: 0, trailing: margin))
                .listRowSeparator(.hidden)
            } else {
                ForEach(albums) { album in
                    let preview = albumPreview(album)
                    LibraryRouteLink(value: preview.route, preview: preview) {
                        HStack(spacing: 12) {
                            ArtworkView(artwork: album.artwork, cornerRadius: DesignTokens.Radius.songRowCover)
                                .frame(width: rowCover)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(album.title).lineLimit(textSize.isAccessibilitySize ? nil : 1)
                                if let year = album.year { Text(yearLabel(year)).foregroundStyle(.secondary) }
                            }
                        }
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + rowCover + 12 }
                    }
                    .listRowInsets(.init(top: 8, leading: margin, bottom: 8, trailing: margin))
                    .listRowSeparator(album.id == albums.first?.id ? .hidden : .automatic, edges: .top)
                    .listRowSeparator(album.id == albums.last?.id ? .hidden : .automatic, edges: .bottom)
                }
            }
        }
        .listStyle(.plain)
        .contentMargins(.bottom, sizeClass == .regular ? 96 : 0, for: .scrollContent)
        .libraryTitleDisplayMode(.inline)
        .librarySearchable(text: $albumQuery, prompt: pageText("搜索专辑"), enabled: isEmbeddedInSplit, usesStackedPlacement: true, alwaysVisible: isEmbeddedInSplit)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(artist.isFavorite ? pageText("取消喜爱") : pageText("喜爱"), systemImage: artist.isFavorite ? "star.fill" : "star") {
                    actions.toggleFavorite(route)
                }
                .tint(artist.isFavorite ? .yellow : .primary)
                LibrarySortMenu(layout: $layout, sort: $sort, options: [
                    .init(sort: .name, title: pageText("名称"), subtitle: "A-Z"),
                    .init(sort: .addedDate, title: pageText("添加日期")),
                    .init(sort: .year, title: pageText("年份"))
                ], leading: menuActions)
                .menuOrder(.fixed)
            }
        }
        .onChange(of: artist.id) { _, _ in albumQuery = "" }
        .onDisappear { playTask?.cancel() }
    }

    private var header: some View {
        VStack(spacing: isEmbeddedInSplit ? 20 : 18) {
            VStack(spacing: isEmbeddedInSplit ? 12 : 10) {
                ArtistAvatar(source: artist.libraryAvatar, identity: artist.id)
                    .frame(width: isEmbeddedInSplit ? 120 : 86)
                    .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                if let online = artist.catalogRoute {
                    Button { openRoute(online) } label: {
                        HStack(spacing: 4) {
                            Text(artist.name)
                            Image(systemName: "chevron.right")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(pageText("前往在线艺人主页"))
                } else {
                    Text(artist.name)
                }
            }
            .font(.title.bold())
            .multilineTextAlignment(.center)
            if artist.songs.contains(where: { $0.unavailabilityReason == nil })
                || artist.albums.contains(where: { $0.sourceOwnerID != nil && $0.isInLibrary }) {
                PlayShuffleButtons(play: { startPlayback(false) }, shuffle: { startPlayback(true) })
            }
        }
    }

    private var menuActions: LibraryMenuSections {
        var groups: LibraryMenuSections = [
            [.init(title: artist.isFavorite ? pageText("取消喜爱") : pageText("喜爱"), systemImage: artist.isFavorite ? "star.slash" : "star") {
                actions.toggleFavorite(route)
            }],
            [.init(title: artist.isPinned ? pageText("取消置顶") : pageText("置顶艺人"), systemImage: artist.isPinned ? "pin.slash" : "pin") {
                LibraryHaptics.success()
                actions.togglePin(route)
            }]
        ]
        if let online = artist.catalogRoute {
            groups.append([.init(title: pageText("前往艺人"), systemImage: "music.microphone") { openRoute(online) }])
        }
        return groups
    }

    private func startPlayback(_ shuffled: Bool) {
        playTask?.cancel()
        playTask = beginPlay(shuffled)
    }

    private func displayAlbum(_ album: LibraryShelfItem) -> LibraryShelfItem {
        var item = album
        item.subtitle = album.year.map(yearLabel)
        return item
    }

    private func yearLabel(_ year: Int) -> String { pageText("\(year.formatted(.number.grouping(.never)))年") }

    private func albumPreview(_ album: LibraryShelfItem) -> LibraryNavigationPreview {
        let offline = album.sourceOwnerID == nil && isCatalogAlbum(album.id)
        let route: LibraryRoute
        if downloadedOnly { route = .downloadedAlbum(album.id) }
        else { route = offline ? .libraryArtistAlbum(artist.id, album.id) : .album(album.id) }
        return .init(route: route, ownerID: album.sourceOwnerID, title: album.title,
                     subtitle: album.subtitle, artwork: album.artwork, albumBackdrop: album.albumBackdrop,
                     artworkProvider: loadArtwork.provider)
    }

    private func openAlbum(_ album: LibraryShelfItem) {
        let preview = albumPreview(album)
        openRoute(preview.route, preview: preview)
    }

    public init(artist: LibraryArtistEntry,
                play: @escaping (Bool) async -> Void,
                isCatalogAlbum: @escaping (String) -> Bool = { _ in false }) {
        self.init(artist: artist, beginPlay: { shuffled in Task { await play(shuffled) } }, isCatalogAlbum: isCatalogAlbum)
    }

    public init(artist: LibraryArtistEntry, beginPlay: @escaping (Bool) -> Task<Void, Never>?,
                isCatalogAlbum: @escaping (String) -> Bool = { _ in false },
                downloadedOnly: Bool = false,
                isEmbeddedInSplit: Bool = false) {
        self.downloadedOnly = downloadedOnly
        self.isEmbeddedInSplit = isEmbeddedInSplit
        self.artist = artist
        self.beginPlay = beginPlay
        self.isCatalogAlbum = isCatalogAlbum
    }
}
