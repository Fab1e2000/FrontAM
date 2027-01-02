import FrontAMCore
import FrontAMNavigation
import SwiftUI
import UIKit

extension View {
    func detailCoverShadow(on pageBackground: Color, coverSize: CGSize? = nil) -> some View {
        background {
            RoundedRectangle(cornerRadius: DesignTokens.Radius.detailCover)
                .fill(pageBackground)
                .shadow(color: .black.opacity(0.14), radius: 10, y: 2)
                .frame(width: coverSize?.width, height: coverSize?.height)
        }
    }

    public func detailLoadingMask(awaitingDetail: Bool, pageColor: Color) -> some View {
        modifier(DetailLoadingMask(awaitingDetail: awaitingDetail, pageColor: pageColor))
    }
}

private struct DetailLoadingMask: ViewModifier {
    let awaitingDetail: Bool
    let pageColor: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!awaitingDetail)
            .accessibilityHidden(awaitingDetail)
            .overlay {
                // Keep the scroll view and any cover zoom target laid out beneath the color.
                pageColor.ignoresSafeArea()
                    .opacity(awaitingDetail ? 1 : 0)
                    .transaction(value: awaitingDetail) {
                        // Detail publication may disable animations for the content underneath.
                        $0.disablesAnimations = false
                        $0.animation = reduceMotion || awaitingDetail ? nil : .easeInOut
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

public struct CollectionDetail {
    public enum Kind { case album, playlist }

    public let kind: Kind
    public let title: String
    public var subtitle: String?
    public var caption: String?
    public var albumReleaseDateText: String?
    @ArtworkResource public var artwork: Artwork
    public let tint: Color
    public var albumBackdrop: AlbumArtworkBackdrop? = nil
    public var isInLibrary = true
    public var isPinned = false
    public let songs: [LibrarySongItem]
    public var route: LibraryRoute?
    public var albumArtistRoute: LibraryRoute?

    public var isOfflineArtistAlbum: Bool {
        if case .libraryArtistAlbum = route { return true }
        return false
    }

    public init(kind: Kind,
                title: String,
                subtitle: String? = nil,
                caption: String? = nil,
                artwork: Artwork,
                tint: Color,
                albumBackdrop: AlbumArtworkBackdrop? = nil,
                isInLibrary: Bool = true,
                isPinned: Bool = false,
                songs: [LibrarySongItem],
                route: LibraryRoute? = nil,
                albumReleaseDateText: String? = nil,
                albumArtistRoute: LibraryRoute? = nil) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.caption = caption
        self.artwork = artwork
        self.tint = tint
        self.albumBackdrop = albumBackdrop
        self.isInLibrary = isInLibrary
        self.isPinned = isPinned
        self.songs = songs
        self.route = route
        self.albumReleaseDateText = albumReleaseDateText
        self.albumArtistRoute = albumArtistRoute
    }
}

public struct CollectionDetailView: View {
    public let detail: CollectionDetail?
    public var awaitingDetail = false
    public var loadError: String? = nil
    public var retry: (() -> Void)? = nil
    public var hasMoreSongs: Bool = false
    public var totalSongCount: Int? = nil
    public var onReachedEnd: (() -> Void)? = nil
    public var onPrepareCompleteCollection: (() async -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.artworkLoadAction) private var artworkLoader
    @Environment(\.libraryNavigationChrome) private var navigationChrome
    @Environment(\.libraryNavigationPreview) private var navigationPreview
    @State private var preparedPreview: (LibraryNavigationPreview, AlbumArtworkBackdrop)?
    @State private var resolvedBackdrop: (artwork: Artwork, color: AlbumArtworkBackdrop)?
    @State private var detailHasAppeared = false

    private var matchingPreview: LibraryNavigationPreview? {
        guard let navigationPreview, navigationPreview.route == detail?.route else { return nil }
        return navigationPreview
    }

    private var pendingPreview: LibraryNavigationPreview? {
        guard detail?.kind == .album, detail?.albumBackdrop == nil, let preview = matchingPreview,
              preview.albumBackdrop == nil, preview.backdropFile != nil else { return nil }
        return preview
    }

    private var hasExtractablePlaylistBackdrop: Bool {
        guard detail?.kind == .playlist, let artwork = detail?.artwork else { return false }
        switch artwork {
        case .file, .deferred, .image: return true
        case .favorites, .playlist, .folder, .missing: return false
        }
    }

    private var albumBackdrop: AlbumArtworkBackdrop? {
        if detail?.kind == .album {
            if let color = detail?.albumBackdrop ?? matchingPreview?.albumBackdrop { return color }
            if let artwork = detail?.artwork, let cached = artworkLoader.provider.cachedBackdrop(for: artwork) { return cached }
            return preparedPreview?.1
        }
        guard let detail, detail.kind == .playlist, hasExtractablePlaylistBackdrop else { return nil }
        if let color = detail.albumBackdrop ?? matchingPreview?.albumBackdrop { return color }
        if let cached = artworkLoader.provider.cachedBackdrop(for: detail.artwork) { return cached }
        if resolvedBackdrop?.artwork == detail.artwork { return resolvedBackdrop?.color }
        return nil
    }

    private func pageBackground(for backdrop: AlbumArtworkBackdrop?) -> Color {
        if let backdrop { return backdrop.color }
        if case .favorites? = detail?.artwork {
            return colorScheme == .dark ? Color(red: 38 / 255, green: 39 / 255, blue: 42 / 255) : Artwork.favoritesBackground
        }
        return Color(.systemBackground)
    }

    public var body: some View {
        let backdrop = albumBackdrop
        let pageColor = pageBackground(for: backdrop)
        ZStack {
            if let detail {
                CollectionDetailContent(detail: detail, awaitingDetail: awaitingDetail, pageBackground: pageColor,
                    albumBackdrop: backdrop, matchingPreview: matchingPreview, hasMoreSongs: hasMoreSongs,
                    totalSongCount: totalSongCount, onReachedEnd: onReachedEnd,
                    onPrepareCompleteCollection: onPrepareCompleteCollection)
            } else if let loadError {
                ContentUnavailableView {
                    Label(pageText("暂时无法读取"), systemImage: "exclamationmark.circle")
                } description: {
                    Text(loadError)
                } actions: {
                    if let retry { Button(pageText("重试"), action: retry) }
                }
            } else {
                Color.clear.ignoresSafeArea(.container, edges: .vertical)
            }
        }
        .background(pageColor)
        .detailLoadingMask(awaitingDetail: awaitingDetail, pageColor: pageColor)
        .environment(\.colorScheme, backdrop?.colorScheme ?? colorScheme)
        .toolbarColorScheme(backdrop?.colorScheme, for: .navigationBar)
        .task(id: pendingPreview) {
            guard let preview = pendingPreview, let file = preview.backdropFile,
                  let color = await artworkLoader.provider.loadBackdrop(for: file), !Task.isCancelled else { return }
            preparedPreview = (preview, color)
        }
        .task(id: detail?.artwork) {
            guard let detail, detail.kind == .playlist else { return }
            guard hasExtractablePlaylistBackdrop else {
                resolvedBackdrop = nil
                return
            }
            let artwork = detail.artwork
            let result = await CollectionBackdropResolver.resolve(artwork: artwork, loadArtwork: artworkLoader)
            guard !Task.isCancelled else { return }
            if let result {
                resolvedBackdrop = (artwork, result)
            } else {
                resolvedBackdrop = nil
            }
        }
        .onAppear { detailHasAppeared = true }
        .onChange(of: backdrop, initial: true) { _, backdrop in
            if detail?.kind == .album || detail?.kind == .playlist {
                navigationChrome?.setBackdrop(
                    color: backdrop?.uiColor,
                    colorScheme: backdrop?.colorScheme,
                    animated: detailHasAppeared && !reducesMotion
                )
            } else {
                navigationChrome?.setColorScheme(nil)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if detail != nil, let loadError {
                HStack {
                    Text(loadError).font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    if let retry { Button(pageText("重试"), action: retry) }
                }
                .padding()
                .background(.regularMaterial)
                .padding(.bottom, sizeClass == .regular ? 88 : 0)
            }
        }
    }

    public init(detail: CollectionDetail? = nil,
                awaitingDetail: Bool = false,
                loadError: String? = nil,
                retry: (() -> Void)? = nil,
                hasMoreSongs: Bool = false,
                totalSongCount: Int? = nil,
                onReachedEnd: (() -> Void)? = nil,
                onPrepareCompleteCollection: (() async -> Void)? = nil) {
        self.detail = detail
        self.awaitingDetail = awaitingDetail
        self.loadError = loadError
        self.retry = retry
        self.hasMoreSongs = hasMoreSongs
        self.totalSongCount = totalSongCount
        self.onReachedEnd = onReachedEnd
        self.onPrepareCompleteCollection = onPrepareCompleteCollection
    }
}

@MainActor
func initialDetailContainerSize(chrome: FrontAMNavigationChrome?) -> CGSize {
    if let size = chrome?.controller?.viewIfLoaded?.bounds.size, size.width > 0, size.height > 0 {
        return size
    }
    if let size = chrome?.controller?.navigationController?.viewIfLoaded?.bounds.size, size.width > 0, size.height > 0 {
        return size
    }
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    if let window = activeScene?.windows.first(where: \.isKeyWindow) ?? activeScene?.windows.first {
        let size = window.bounds.size
        if size.width > 0, size.height > 0 { return size }
    }
    return .zero
}

private struct CollectionContainerGeometry: Equatable, Sendable {
    var size: CGSize = .zero
    var leadingSafeArea: CGFloat = 0
    var trailingSafeArea: CGFloat = 0

    var horizontalSafeArea: EdgeInsets {
        EdgeInsets(top: 0, leading: leadingSafeArea, bottom: 0, trailing: trailingSafeArea)
    }
}

private struct CollectionDetailContent: View {
    @State private var coverSize: CGSize?
    let detail: CollectionDetail
    let awaitingDetail: Bool
    let pageBackground: Color
    let albumBackdrop: AlbumArtworkBackdrop?
    let matchingPreview: LibraryNavigationPreview?
    let hasMoreSongs: Bool
    let totalSongCount: Int?
    let onReachedEnd: (() -> Void)?
    let onPrepareCompleteCollection: (() async -> Void)?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.songMenuActions) private var songActions
    @Environment(\.collectionMenuActions) private var collectionActions
    @Environment(\.openLibraryRoute) private var openRoute
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closeLibraryDetail) private var closeLibraryDetail
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.immersiveCollectionDetailEnabled) private var immersiveEnabled
    @Environment(\.libraryNavigationChrome) private var chrome
    @ScaledMetric(relativeTo: .subheadline) private var albumFooterFontSize: CGFloat = 15
    @State private var query = ""
    @State private var sort = DetailSort.order
    @State private var pendingSortedPlay = false
    @State private var isConfirmingAlbumDeletion = false
    @State private var headerScrollDistance = PlaylistScrollDistance()
    @State private var containerGeometry = CollectionContainerGeometry()
    @State private var searchProjection = AsyncListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>()

    private var horizontalSafeArea: EdgeInsets { containerGeometry.horizontalSafeArea }

    private var usesDefaultFavoritesStyle: Bool {
        if case .favorites = detail.artwork { return true }
        return false
    }

    private var isFavoritesCollection: Bool {
        usesDefaultFavoritesStyle || detail.route == .playlist("favorites")
    }

    private var effectiveContainerSize: CGSize {
        if containerGeometry.size.width > 0, containerGeometry.size.height > 0 { return containerGeometry.size }
        return initialDetailContainerSize(chrome: chrome)
    }

    private var isRegularLandscape: Bool {
        guard sizeClass == .regular else { return false }
        let size = effectiveContainerSize
        guard size.width > 0, size.height > 0 else { return true }
        return size.width > size.height
    }
    private var usesSplitHeader: Bool { isRegularLandscape && !textSize.isAccessibilitySize }
    private var usesImmersiveHeader: Bool { immersiveEnabled && !usesDefaultFavoritesStyle && !isRegularLandscape && !usesSplitHeader }
    private var stackedCoverSide: CGFloat {
        if textSize.isAccessibilitySize && !usesDefaultFavoritesStyle { return 180 }
        let width = effectiveContainerSize.width
        guard sizeClass == .regular, width > 0 else { return 266 }
        return min(max(266, (width * 0.68).rounded()), 520)
    }

    private var displayedArtwork: Artwork {
        if case .missing = detail.artwork, let matchingPreview { return matchingPreview.artwork }
        return detail.artwork
    }

    private var palette: CollectionPagePalette {
        CollectionPagePalette(
            background: UIColor(pageBackground),
            isDark: (albumBackdrop?.colorScheme ?? colorScheme) == .dark
        )
    }

    var body: some View {
        Group {
            if detail.kind == .album { nativeAlbumList } else { legacyList }
        }
        .onGeometryChange(for: CollectionContainerGeometry.self) { proxy in
            CollectionContainerGeometry(
                size: proxy.size,
                leadingSafeArea: proxy.safeAreaInsets.leading,
                trailingSafeArea: proxy.safeAreaInsets.trailing
            )
        } action: { _, geometry in
            let sizeChanged = abs(containerGeometry.size.width - geometry.size.width) > 0.5
                || abs(containerGeometry.size.height - geometry.size.height) > 0.5
            let insetsChanged = abs(containerGeometry.leadingSafeArea - geometry.leadingSafeArea) > 0.5
                || abs(containerGeometry.trailingSafeArea - geometry.trailingSafeArea) > 0.5
            if sizeChanged || insetsChanged {
                containerGeometry = geometry
            }
        }
        .environment(\.collectionPagePalette, palette)
        .libraryTitleDisplayMode(.inline)
        .modifier(FavoritesTitleHidden(isHidden: isFavoritesCollection))
        .librarySearchable(text: $query, prompt: pageText("搜索"), enabled: detail.kind != .album && !usesImmersiveHeader && sizeClass != .regular)
        .onChange(of: usesImmersiveHeader) { _, immersive in
            if immersive { query = "" }
        }
        .onChange(of: sizeClass) { _, current in
            if current == .regular { query = "" }
        }
        .toolbar { if !awaitingDetail && !detail.isOfflineArtistAlbum { detailToolbar } }
        .libraryRootAccountButton()
        .nativeAlert(message: detail.route.map { collectionActions.deletionMessage(for: $0) }, isPresented: $isConfirmingAlbumDeletion,
                     colorScheme: albumBackdrop?.colorScheme, actions: [
            NativeAlertAction(pageText("从资料库删除"), style: .destructive) {
                guard let route = detail.route else { return }
                if case .album(let id) = route, !collectionActions.usesManagedCollectionActions(id) {
                    closeDetail()
                }
                withAnimation(reducesMotion ? nil : .default) { collectionActions.delete(route) }
            },
            NativeAlertAction(pageText("取消"), style: .cancel),
        ])
    }

    @ToolbarContentBuilder private var detailToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if let route = detail.route {
                    let item = LibraryShelfItem(id: detail.title, title: detail.title, artwork: detail.artwork, route: route,
                        isInLibrary: detail.isInLibrary, isPinned: detail.isPinned)
                    let sections = toolbarActions.toolbarSections(for: item, route: route)
                    if detail.kind == .playlist, !sections.isEmpty {
                        LibraryMenuContents(sections: Array(sections.prefix(1)), firstSectionIsRow: false)
                        Section {
                            DetailSortMenu(sort: $sort)
                        }
                        LibraryMenuContents(sections: Array(sections.dropFirst(1)), firstSectionIsRow: false)
                    } else {
                        LibraryMenuContents(sections: sections, firstSectionIsRow: detail.kind == .album)
                    }
                }
            } label: {
                Label(pageText("更多"), systemImage: "ellipsis").foregroundStyle(palette.iconColor)
            }
            .menuOrder(.fixed)
        }
    }

    private var nativeAlbumList: some View {
        let summary = self.summary
        var list = NativePlaylistTrackList(songs: detail.songs, title: detail.title,
            header: AnyView(headerContainer(albumBackground: albumBackdrop?.color)),
            banner: nil, footer: AnyView(albumFooter(summary: summary)),
            showsAddMusicRow: false, pageColor: UIColor(pageBackground), scheme: colorScheme,
            rowStyle: .trackNumber, headerSeparatorInset: 20,
            scrollDistance: usesImmersiveHeader ? headerScrollDistance : nil,
            footerContentID: "\(detail.albumReleaseDateText ?? "")\n\(summary)\n\(sizeClass == .regular)\n\(usesSplitHeader)",
            onPlaySong: { _, index in songActions.play(detail.songs, index, detail.title) })
        list.allowsHeaderOverflow = usesImmersiveHeader
        list.snapsBackToHeader = usesImmersiveHeader
        return list
            .ignoresSafeArea(.container, edges: .vertical)
    }

    private func albumFooter(summary: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let date = detail.albumReleaseDateText {
                Text(date).accessibilityIdentifier("album.release-date")
            }
            Text(summary)
        }
        .font(.system(size: albumFooterFontSize))
        .foregroundStyle(palette.secondaryColor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, usesSplitHeader ? 28 : 20)
        .padding(.top, detail.albumReleaseDateText == nil ? 20 : 17)
        .padding(.bottom, sizeClass == .regular ? 96 : 32)
    }

    private struct CompleteCollectionSearchRequest: Equatable {
        let active: Bool
        let hasMore: Bool
    }

    private struct SortedPlayTrigger: Equatable {
        let pending: Bool
        let hasMore: Bool
        let input: TrackFilterProjectionInput
    }

    private var legacyList: some View {
        let activeSort = detail.kind == .playlist ? sort : .order
        let filterInput = TrackFilterProjectionInput(tracks: detail.songs, query: query, sort: activeSort)
        let needsProjection = !filterInput.followsPlaylistOrder
        let shownSongs: [LibrarySongItem] = if needsProjection {
            searchProjection.currentValue(
                for: filterInput,
                fastPath: TrackFilterProjection.fastPath,
                placeholder: { input in
                    input.query.isEmpty
                        ? TrackFilterProjectionResult(input: input.tracks, totalDuration: input.tracks.reduce(0) { $0 + $1.duration })
                        : .empty
                }
            ).tracks
        } else {
            detail.songs
        }
        let footerText = (query.isEmpty && hasMoreSongs)
            ? pageText("\(totalSongCount ?? shownSongs.count)首歌")
            : summary(for: shownSongs)
        let playAction: (() -> Void)? = needsProjection ? {
            LibraryHaptics.impact()
            if (!hasMoreSongs || LibraryNetworkAccess.isOffline),
               searchProjection.isResolved(for: filterInput, fastPath: TrackFilterProjection.fastPath) {
                pendingSortedPlay = false
                guard !shownSongs.isEmpty else { return }
                songActions.play(shownSongs, 0, detail.title)
            } else {
                pendingSortedPlay = true
            }
        } : nil
        var list = NativePlaylistTrackList(
            songs: shownSongs,
            title: detail.title,
            header: AnyView(headerContainer(albumBackground: albumBackdrop?.color,
                                            onPlay: playAction)),
            banner: nil,
            footer: AnyView(Text(footerText)
                .font(.subheadline)
                .foregroundStyle(palette.secondaryColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, usesSplitHeader ? 28 : 20)
                .padding(.top, 20)
                .padding(.bottom, sizeClass == .regular ? 96 : 32)),
            showsAddMusicRow: false,
            pageColor: UIColor(pageBackground),
            scheme: albumBackdrop?.colorScheme ?? colorScheme,
            rowCornerRadius: 6,
            headerSeparatorInset: 20,
            lastSongSeparatorLeading: 20,
            swipeMode: .standard(animateFavoriteRemoval: detail.route == .playlist("favorites")),
            scrollDistance: (usesDefaultFavoritesStyle || usesImmersiveHeader) ? headerScrollDistance : nil,
            footerContentID: "\(footerText)\n\(sizeClass == .regular)\n\(usesSplitHeader)",
            onPlaySong: { _, index in songActions.play(shownSongs, index, detail.title) },
            onReachedEnd: (filterInput.followsPlaylistOrder && hasMoreSongs) ? onReachedEnd : nil
        )
        list.usesDetailInk = true
        list.allowsHeaderOverflow = usesImmersiveHeader
        list.snapsBackToHeader = usesImmersiveHeader
        return list
        .ignoresSafeArea(.container, edges: .vertical)
        .task(id: CompleteCollectionSearchRequest(active: needsProjection, hasMore: hasMoreSongs)) {
            if needsProjection && hasMoreSongs { await onPrepareCompleteCollection?() }
        }
        .task(id: filterInput) {
            guard needsProjection else { return }
            await TrackFilterProjection.update(searchProjection, for: filterInput)
        }
        .task(id: SortedPlayTrigger(pending: pendingSortedPlay, hasMore: hasMoreSongs, input: filterInput)) {
            guard pendingSortedPlay else { return }
            if hasMoreSongs && !LibraryNetworkAccess.isOffline {
                await onPrepareCompleteCollection?()
                if !Task.isCancelled && hasMoreSongs { pendingSortedPlay = false }
                return
            }
            let result: TrackFilterProjectionResult
            if let immediate = searchProjection.resolvedValue(for: filterInput)
                ?? TrackFilterProjection.fastPath(filterInput) {
                result = immediate
            } else if let loaded = await TrackFilterProjection.result(for: filterInput) {
                result = loaded
            } else {
                pendingSortedPlay = false
                return
            }
            guard !Task.isCancelled, pendingSortedPlay else { return }
            pendingSortedPlay = false
            guard !result.tracks.isEmpty else { return }
            songActions.play(result.tracks, 0, detail.title)
        }
        .onChange(of: sort) { _, _ in pendingSortedPlay = false }
        .onChange(of: query) { _, _ in pendingSortedPlay = false }
        .onDisappear { pendingSortedPlay = false }
    }

    private func closeDetail() {
        if let close = closeLibraryDetail.handler { close() } else { dismiss() }
    }

    private var toolbarActions: CollectionMenuActions {
        var actions = collectionActions
        if detail.kind == .album {
            actions.requestDelete = { _ in isConfirmingAlbumDeletion = true }
        }
        return actions
    }

    @ViewBuilder private func headerContainer(albumBackground: Color?, onPlay: (() -> Void)? = nil) -> some View {
        if usesSplitHeader {
            splitHeader(albumBackground: albumBackground, onPlay: onPlay)
        } else {
            VStack(spacing: 0) {
                header
                CollectionActions(detail: detail, albumBackground: albumBackground, onPlay: onPlay)
                    .padding(.top, 13.5 + 4.0 / 3)
                    .padding(.bottom, 23 + 2.0 / 3)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func splitHeader(albumBackground: Color?, onPlay: (() -> Void)? = nil) -> some View {
        let coverSide: CGFloat = 272
        return HStack(alignment: .bottom, spacing: 32) {
            Group {
                if case .favorites = detail.artwork {
                    LibraryArtworkSurface(
                        content: RoundedRectangle(cornerRadius: DesignTokens.Radius.detailCover)
                            .fill(Artwork.favoritesBackground)
                            .overlay {
                                Image(systemName: "star.fill")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 140)
                                    .foregroundStyle(Artwork.favoritesRed)
                            },
                        cornerRadius: DesignTokens.Radius.detailCover,
                        isZoomAlignmentTarget: true
                    )
                    .frame(width: coverSide, height: coverSide)
                    .detailCoverShadow(on: pageBackground)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(pageText("喜爱歌曲"))
                } else {
                    headerArtwork
                        .frame(width: coverSide, height: coverSide)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Text(detail.title)
                        .font(.title.weight(.bold))
                        .multilineTextAlignment(.leading)
                        .accessibilityAddTraits(.isHeader)
                    if isFavoritesCollection {
                        Image(systemName: "star.fill")
                            .font(.callout)
                            .foregroundStyle(palette.secondaryColor)
                            .accessibilityHidden(true)
                    }
                }
                if let subtitle = detail.subtitle {
                    headerSubtitle(subtitle)
                        .padding(.top, 4)
                }
                if let caption = detail.caption {
                    Text(caption)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryColor)
                        .padding(.top, 6)
                }
                Spacer(minLength: 18)
                CollectionActions(detail: detail, albumBackground: albumBackground, onPlay: onPlay)
            }
            .frame(maxWidth: .infinity, minHeight: coverSide, alignment: .bottomLeading)
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(2)
    }

    private var header: some View {
        VStack(spacing: 0) {
            if usesImmersiveHeader {
                ImmersiveCollectionHeaderArtwork(
                    pageBackground: pageBackground,
                    isZoomAlignmentTarget: detail.kind == .album || !usesDefaultFavoritesStyle,
                    horizontalBleed: horizontalSafeArea
                ) {
                    ArtworkView(
                        artwork: displayedArtwork,
                        contentID: matchingPreview?.contentID ?? detail.route.map { String(describing: $0) },
                        previewArtwork: matchingPreview?.artwork,
                        cornerRadius: 0,
                        hidesLoadingPlaceholder: true,
                        showsBorder: false,
                        fillsSlot: true
                    )
                    .environment(\.nativeArtworkSurfaceEnabled, false)
                }
            } else {
                let side = stackedCoverSide
                headerArtwork
                    .frame(width: side, height: side)
                    .padding(.top, 13)
                    .padding(.bottom, usesDefaultFavoritesStyle ? 36 : 23)
                    .frame(maxWidth: .infinity)
                    .background {
                        if usesDefaultFavoritesStyle {
                            CollectionHeaderGradient(color: pageBackground)
                                .background {
                                    Artwork.favoritesBackground
                                        .padding(.top, -500) // Cover pull-down without stretching the fade.
                                        .padding(.bottom, 2) // Keep the light edge under the fade during zoom.
                                }
                                .padding(.top, -140)
                                .padding(.bottom, -86)
                        }
                    }
            }
            VStack(spacing: 0) {
                Text(detail.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle = detail.subtitle {
                    headerSubtitle(subtitle)
                        .padding(.top, 4)
                }
                if let caption = detail.caption {
                    Text(caption)
                        .font(.caption2.weight(isFavoritesCollection ? .semibold : .bold))
                        .foregroundStyle(palette.secondaryColor)
                        .padding(.top, 5 - 2.0 / 3)
                }
            }
            .padding(.horizontal, 20)
        }
        .lineLimit(textSize.isAccessibilitySize ? nil : 2)
    }

    @ViewBuilder private func headerSubtitle(_ subtitle: String) -> some View {
        if detail.kind == .album, let route = detail.albumArtistRoute {
            // Capture the route action from the page before UIKit hosts the album header.
            let open = openRoute
            Button {
                open(route)
            } label: {
                Text(subtitle).font(.title3)
            }
            .buttonStyle(.plain)
        } else {
            Text(subtitle).font(.title3)
        }
    }

    @ViewBuilder private var headerArtwork: some View {
        if case .favorites = detail.artwork {
            FavoritesHeaderStar(regularSide: sizeClass == .regular ? stackedCoverSide : nil)
        } else {
            ArtworkView(artwork: displayedArtwork,
                        contentID: matchingPreview?.contentID ?? detail.route.map { String(describing: $0) },
                        previewArtwork: matchingPreview?.artwork,
                        cornerRadius: DesignTokens.Radius.detailCover,
                        isZoomAlignmentTarget: detail.kind == .album || !usesDefaultFavoritesStyle,
                        onCoverSize: { coverSize = $0 })
                .detailCoverShadow(on: pageBackground, coverSize: coverSize)
        }
    }

    private var summary: String { summary(for: detail.songs) }

    private func summary(for songs: [LibrarySongItem]) -> String {
        let minutes = songs.reduce(0) { $0 + $1.duration } / 60
        return pageText("\(songs.count)首歌，\(minutes)分钟")
    }
}

private struct FavoritesTitleHidden: ViewModifier {
    let isHidden: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if isHidden { content.libraryNavigationTitle("") } else { content }
    }
}

private struct FavoritesHeaderStar: View {
    var regularSide: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.playlistScrollDistance) private var playlistScrollDistance
    @State private var scrollDistance: CGFloat = 0

    var body: some View {
        let currentDistance = playlistScrollDistance?.distance ?? scrollDistance
        let searchClearance = min(max(playlistScrollDistance?.searchBarClearance ?? 0, 0), 33)
        let distance = min(max(currentDistance, 0), 490)
        let opacity = 1 - min(max(distance - 130, 0) / 360, 1)
        let blurRadius = reducesMotion ? 0 : min(max(distance - 110, 0) * 0.15, 57)
        let starWidth = regularSide.map { ($0 * 0.68).rounded() } ?? 241
        let pullScaleBase = regularSide ?? 266
        let verticalOffset: CGFloat = regularSide != nil
            ? (reducesMotion ? 0 : distance * 0.24)
            : (-33 + searchClearance + (reducesMotion ? 0 : distance * 0.24))
        Color.clear.overlay(alignment: regularSide != nil ? .center : .top) {
            if opacity > 0.001 {
                Image(systemName: "star.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: starWidth)
                    .foregroundStyle(Artwork.favoritesRed)
                    .scaleEffect(reducesMotion ? 1 : 1 + max(-currentDistance, 0) / pullScaleBase, anchor: .bottom)
                    .blur(radius: blurRadius)
                    .opacity(opacity)
                    .offset(y: verticalOffset)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pageText("喜爱歌曲"))
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, distance in
            if playlistScrollDistance == nil { scrollDistance = min(distance, 500) }
        }
    }
}

private struct CollectionActions: View {
    let detail: CollectionDetail
    let albumBackground: Color?
    var onPlay: (() -> Void)? = nil
    @Environment(\.collectionMenuActions) private var actions
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.collectionPagePalette) private var palette

    private var canPlay: Bool { detail.route != nil && !detail.songs.isEmpty }

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 14))
            : AnyLayout(HStackLayout(spacing: 14))
        VStack(spacing: 0) {
            layout {
                circleButton(pageText("随机播放"), systemImage: "shuffle") {
                    guard canPlay, let route = detail.route else { return }
                    actions.play(route, true)
                }
                .disabled(!canPlay)
                Button {
                    guard canPlay, let route = detail.route else { return }
                    if let onPlay { onPlay() } else { actions.play(route, false) }
                } label: {
                    HStack(spacing: 5.5) {
                        Image(systemName: "play.fill").font(.system(size: 18, weight: .semibold))
                        Text(pageText("播放"))
                    }
                    .font(.headline)
                    .foregroundStyle(palette?.playForeground ?? albumBackground ?? Color(.systemBackground))
                    .padding(.vertical, textSize.isAccessibilitySize ? 10 : 0)
                    .padding(.horizontal, textSize.isAccessibilitySize ? 20 : 0)
                    .frame(width: textSize.isAccessibilitySize ? nil : 160)
                    .frame(minHeight: 48)
                    .background(Color.primary, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(PlainButtonStyle().preparingFeedback { LibraryHaptics.prepareImpact() })
                .disabled(!canPlay)
                switch detail.kind {
                case .album:
                    if detail.isOfflineArtistAlbum {
                        EmptyView()
                    } else if case .album(let id) = detail.route, actions.usesManagedCollectionActions(id), !detail.isInLibrary {
                        albumCollectionButton
                    } else {
                        if let route = detail.route { CollectionDownloadButton(route: route, songs: detail.songs).foregroundStyle(.primary) }
                    }
                case .playlist:
                    if let route = detail.route { CollectionDownloadButton(route: route, songs: detail.songs).foregroundStyle(.primary) }
                }
            }
            if let route = detail.route { CollectionDownloadSummary(route: route) }
        }
    }

    private var albumCollectionButton: some View {
        Button {
            guard !detail.isInLibrary, let route = detail.route else { return }
            actions.addToLibrary(route)
        } label: {
            Image(systemName: detail.isInLibrary ? "arrow.down" : "plus")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(CollectionCircleButtonStyle().preparingFeedback { LibraryHaptics.prepareSuccess() })
        .accessibilityLabel(pageText("收藏专辑"))
        .accessibilityIdentifier("album-collection-action")
    }

    private func circleButton(_ title: String, systemImage: String,
                              action: @escaping () -> Void) -> some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(CollectionCircleButtonStyle().preparingFeedback { LibraryHaptics.prepareImpact() })
    }
}

public struct DrawnCheckmark: View {
    public let animates: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var progress: CGFloat = 1

    public var body: some View {
        CheckmarkShape()
            .trim(from: 0, to: progress)
            .stroke(Color.primary, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .frame(width: 48, height: 48)
            .onAppear {
                guard animates, !reducesMotion else { progress = 1; return }
                progress = 0
                withAnimation(.timingCurve(0.25, 0.6, 0.35, 1, duration: 0.5)) { progress = 1 }
            }
            .accessibilityHidden(true)
    }
}

private struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: CGPoint(x: center.x - 6.8, y: center.y + 1.3))
        path.addLine(to: CGPoint(x: center.x - 1.7, y: center.y + 7.7))
        path.addLine(to: CGPoint(x: center.x + 8, y: center.y - 6.3))
        return path
    }
}

public struct DownloadProgressRing: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    public let progress: Double

    public var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.3), lineWidth: 2)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reducesMotion ? nil : .linear(duration: 0.1), value: progress)
            RoundedRectangle(cornerRadius: 2.5)
                .fill(Color.primary)
                .frame(width: 10, height: 10)
        }
        .frame(width: 27, height: 27)
    }
}
