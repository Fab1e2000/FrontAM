import FrontAMCore
import FrontAMNavigation
import SwiftUI

private struct PlaylistRootChrome: ViewModifier {
    let isRoot: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if isRoot { content.libraryNavigationTitle("") } else { content }
    }
}

private struct RootArtworkName: ViewModifier {
    let title: String?
    @ViewBuilder func body(content: Content) -> some View {
        if let title { content.accessibilityElement(children: .ignore).accessibilityLabel(title) }
        else { content }
    }
}

private struct PlaylistContainerGeometry: Equatable, Sendable {
    var size: CGSize = .zero
    var leadingSafeArea: CGFloat = 0
    var trailingSafeArea: CGFloat = 0

    var horizontalSafeArea: EdgeInsets {
        EdgeInsets(top: 0, leading: leadingSafeArea, bottom: 0, trailing: trailingSafeArea)
    }
}

public struct PlaylistDetailView: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.scenePhase) private var scenePhase
    public let playlistID: String
    @Environment(\.musicAppName) private var musicAppName
    @Environment(\.isHotChartDetail) private var isHotChart
    @Environment(\.featuredPlaylistDetailStyle) private var featuredStyle
    private var hasFeaturedHeader: Bool { isHotChart || featuredByline != nil || featuredStyle != nil }
    @Environment(\.immersiveCollectionDetailEnabled) private var immersiveEnabled
    private var effectiveContainerSize: CGSize {
        if containerGeometry.size.width > 0, containerGeometry.size.height > 0 {
            return containerGeometry.size
        }
        return initialDetailContainerSize(chrome: chrome)
    }
    private var isCompactLandscape: Bool {
        let size = effectiveContainerSize
        return sizeClass == .compact && (
            verticalSizeClass == .compact
            || (size.width > size.height && size.width >= 500)
        )
    }
    private var isRegularLandscape: Bool {
        guard sizeClass == .regular else { return false }
        let size = effectiveContainerSize
        guard size.width > 0, size.height > 0 else { return true }
        return size.width > size.height
    }
    private var usesSplitHeader: Bool { (isRegularLandscape || isCompactLandscape) && !textSize.isAccessibilitySize }
    private var usesImmersiveHeader: Bool { immersiveEnabled && !hasFeaturedHeader && !isRegularLandscape && !isCompactLandscape && !usesSplitHeader }
    private var stackedCoverSide: CGFloat {
        let width = effectiveContainerSize.width
        guard sizeClass == .regular, width > 0 else { return Self.coverSize }
        return min(max(Self.coverSize, (width * 0.68).rounded()), 520)
    }
    @Environment(\.dailyRecommendationByline) private var featuredByline
    @Environment(\.dailyRecommendationPalette) private var dailyPalette
    @Environment(\.dailyRecommendationBackdropStyle) private var dailyBackdropStyle
    private var isDailyRecommendation: Bool { featuredByline != nil && !isHotChart && featuredStyle == nil }
    private var usesFeaturedFirstSongCover: Bool {
        if let featuredStyle, featuredStyle.featuredRibbonAction != nil {
            return featuredStyle.featuredRibbonBackdropStyle == .firstSongCover
        }
        return isDailyRecommendation && dailyBackdropStyle == .firstSongCover
    }
    private var artistsBackground: Color {
        if usesFeaturedFirstSongCover {
            if let preparedBackdrop {
                return Self.derivedArtistsBackground(from: preparedBackdrop)
            }
            return Color(.secondarySystemBackground)
        }
        if let featuredStyle { return featuredStyle.artistsBackground }
        if isHotChart { return Color(.sRGB, red: 107 / 255, green: 67 / 255, blue: 218 / 255) }
        if isDailyRecommendation {
            return (dailyPalette ?? HomeRibbonPalette.defaultPalette(for: .dailySongs))
                .artistsBackground(for: dailyBackdropStyle)
        }
        if let dailyPalette { return dailyPalette.artistsBackground(for: dailyBackdropStyle) }
        return DailyFeaturedArtists.backgroundColor
    }

    private static func derivedArtistsBackground(from backdrop: AlbumArtworkBackdrop) -> Color {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        guard backdrop.uiColor.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return backdrop.color
        }
        let adjustedBrightness: CGFloat = backdrop.colorScheme == .dark
            ? max(0.08, brightness * 0.80)
            : max(0.62, brightness * 0.90)
        let adjustedSaturation = min(1.0, saturation * 1.06)
        return Color(UIColor(hue: hue, saturation: adjustedSaturation, brightness: adjustedBrightness, alpha: 1))
    }
    @Environment(\.openLibraryRoute) private var openRoute
    @State private var dailyScroll = PlaylistScrollDistance()
    @State private var containerGeometry = PlaylistContainerGeometry()
    private var horizontalSafeArea: EdgeInsets { containerGeometry.horizontalSafeArea }
    @State private var coverSize: CGSize?
    @State private var detailHasAppeared = false
    @State private var submission = PlaylistSubmission()
    public let library: any FrontAMPlaylistSource
    public let songs: [LibrarySongItem]
    public var availableSongs: (@MainActor () -> [LibrarySongItem])? = nil
    public var externalActions: ExternalPlaylistActions? = nil
    public var externalArtwork: AnyView? = nil
    public var recentlyPlayedSongs: [LibrarySongItem] = []
    @Environment(\.artworkLoadAction) private var loadArtwork
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closeLibraryDetail) private var closeLibraryDetail
    @Environment(\.songMenuActions) private var songActions
    @Environment(\.collectionMenuActions) private var collectionActions
    @Environment(\.libraryDownloads) private var downloads
    @Environment(\.libraryNavigationPreview) private var navigationPreview
    @Environment(\.libraryNavigationChrome) private var chrome
    @Environment(\.colorScheme) private var colorScheme
    @State private var backdrop: (artwork: Artwork, color: AlbumArtworkBackdrop)?
    @State private var query = ""
    @State private var sort = DetailSort.order
    @State private var projection = AsyncListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>()
    @State private var orderedProjection = LibraryListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>()
    @State private var durationProjection = LibraryListProjection<[LibrarySongItem], Int>()
    @State private var showsAddMusic = false
    @State private var showsEditor = false
    private let loadsOnlineDetailOnAppearance: Bool
    private let prepareAddition: ((@escaping @MainActor ([LibrarySongItem]) -> Void) -> Void)?
    @State private var pendingAddition: FrontAMPendingPlaylistAddition?
    @State private var loadedOnlinePlaylistID: String?
    @State private var pendingPlayback: PlaylistTrackSelection?

    private static let coverSize: CGFloat = 266
    private static let coverTopInset: CGFloat = 14

    private let downloadedTracks: [LibrarySongItem]?
    private var isDownloadedScope: Bool { downloadedTracks != nil }

    private var playlist: LibraryPlaylistItem? {
        guard var item = library.playlist(playlistID) else { return nil }
        if isDownloadedScope {
            item.isReadOnlyContent = true
            item.isAccountEditable = false
            item.isSubscribed = false
        }
        return item
    }

    private var route: LibraryRoute { isDownloadedScope ? .downloadedPlaylist(playlistID) : .playlist(playlistID) }
    private var hasMore: Bool { !isDownloadedScope && library.onlineHasMore.contains(playlistID) }

    private var matchingPreview: LibraryNavigationPreview? {
        guard let preview = navigationPreview, preview.route == route, preview.ownerID == playlist?.sourceOwnerID else { return nil }
        return preview
    }

    private var currentArtwork: Artwork {
        guard let playlist else { return .missing }
        if isDownloadedScope, playlist.artwork == .playlist { return downloadedTracks?.first?.artwork ?? .playlist }
        return library.displayArtwork(of: playlist)
    }

    private var backgroundArtwork: Artwork {
        if currentArtwork == .playlist, awaitingInitialDetail, let preview = matchingPreview {
            return preview.backdropFile.map(Artwork.file) ?? preview.artwork
        }
        return currentArtwork
    }

    private var awaitingInitialDetail: Bool {
        guard !isDownloadedScope, let playlist else { return false }
        return library.isAwaitingInitialOnlineDetail(for: playlist)
    }

    private var hasExtractableArtwork: Bool {
        switch backgroundArtwork {
        case .file, .deferred, .image: true
        case .favorites, .playlist, .folder, .missing: false
        }
    }

    private var preparedBackdrop: AlbumArtworkBackdrop? {
        if !usesFeaturedFirstSongCover {
            if let featuredStyle { return featuredStyle.backdrop }
            if isHotChart { return HomeMetrics.hotChartBackdrop }
            if isDailyRecommendation {
                return (dailyPalette ?? HomeRibbonPalette.defaultPalette(for: .dailySongs))
                    .detailBackdrop(for: dailyBackdropStyle)
            }
        }
        if let preview = matchingPreview, preview.usesPlaceholderCover { return preview.albumBackdrop }
        let artwork = backgroundArtwork
        if let resolved = loadArtwork.provider.cachedBackdrop(for: artwork)
            ?? (backdrop?.artwork == artwork ? backdrop?.color : nil)
            ?? (matchingPreview?.artwork == artwork ? matchingPreview?.albumBackdrop : nil) {
            return resolved
        }
        guard hasExtractableArtwork else { return nil }
        return backdrop?.color ?? matchingPreview?.albumBackdrop
    }
    private var pageBackground: Color { preparedBackdrop?.color ?? Color(.systemBackground) }

    private var palette: CollectionPagePalette {
        CollectionPagePalette(
            background: UIColor(pageBackground),
            isDark: (preparedBackdrop?.colorScheme ?? colorScheme) == .dark
        )
    }

    private var tracks: [LibrarySongItem] { downloadedTracks ?? library.songs(in: playlistID) }

    public var body: some View {
        let input = TrackFilterProjectionInput(tracks: tracks, query: query, sort: sort)
        let requestedPlayback = pendingPlayback
        Group {
            if let playlist {
                let awaitingDetail = awaitingInitialDetail
                content(playlist, input: input, awaitingDetail: awaitingDetail)
                    .libraryTitleDisplayMode(.inline)
                    .toolbarColorScheme(preparedBackdrop?.colorScheme, for: .navigationBar)
            } else {
                ContentUnavailableView(pageText("播放列表已删除"), systemImage: "music.note.list")
            }
        }
        .task(id: backgroundArtwork) {
            guard (!hasFeaturedHeader || usesFeaturedFirstSongCover), matchingPreview?.usesPlaceholderCover != true else { return }
            let artwork = backgroundArtwork
            let result = await CollectionBackdropResolver.resolve(artwork: artwork, loadArtwork: loadArtwork)
            guard !Task.isCancelled else { return }
            if let result {
                backdrop = (artwork, result)
            } else if !hasExtractableArtwork {
                backdrop = nil
            }
        }
        .onChange(of: preparedBackdrop, initial: true) { _, value in
            chrome?.setBackdrop(color: value?.uiColor, colorScheme: value?.colorScheme, animated: detailHasAppeared && !reducesMotion)
        }
        .task(id: playlistID) {
            guard !isDownloadedScope, loadsOnlineDetailOnAppearance, playlist?.isReadOnly == true, loadedOnlinePlaylistID != playlistID else { return }
            loadedOnlinePlaylistID = playlistID
            await library.loadOnlinePlaylist?(playlistID)
        }
        .task(id: FullCollectionRequest(playlistID: playlistID, query: query, sort: sort,
                                        hasMore: hasMore)) {
            guard !isDownloadedScope else { return }
            if !query.isEmpty || sort != .order {
                _ = await library.prepareCompleteCollection(playlistID)
            }
        }
        .task(id: input) {
            await TrackFilterProjection.update(projection, for: input)
        }
        .task(id: requestedPlayback) {
            guard let requestedPlayback else { return }
            let result = await requestedPlayback.prepare(in: library, projection: projection)
            guard !Task.isCancelled, pendingPlayback == requestedPlayback,
                  requestedPlayback.query == query, requestedPlayback.sort == sort else { return }
            pendingPlayback = nil
            finishPlayback(result, acknowledged: true)
        }
        .onChange(of: query) { _, _ in pendingPlayback = nil }
        .onChange(of: sort) { _, _ in pendingPlayback = nil }
        .onChange(of: playlistID) { _, _ in
            pendingPlayback = nil
            backdrop = nil
            sort = .order
        }
        .onDisappear { pendingPlayback = nil }
        .playlistSubmission(submission, colorScheme: preparedBackdrop?.colorScheme)
        .playlistDeletionConfirmation(library)
        .onChange(of: playlist == nil) { _, missing in
            if missing {
                if let close = closeLibraryDetail.handler { close() } else { dismiss() }
            }
        }
        .sheet(isPresented: $showsAddMusic) {
            PlaylistAddMusicContent(playlistID: playlistID, library: library, songs: availableSongsProvider,
                                    recentlyPlayedSongs: recentlyPlayedSongs)
                .preferredColorScheme(preparedBackdrop?.colorScheme)
        }
        .sheet(isPresented: $showsEditor) {
            PlaylistEditorContent(playlistID: playlistID, library: library, songs: availableSongsProvider)
                .preferredColorScheme(preparedBackdrop?.colorScheme)
        }
        .sheet(item: $pendingAddition) { addition in
            PlaylistDestinationPicker(library: library, excluding: playlistID, songs: addition.songs)
                .preferredColorScheme(preparedBackdrop?.colorScheme)
        }
    }

    private var availableSongsProvider: @MainActor () -> [LibrarySongItem] {
        if let availableSongs { return availableSongs }
        let songs = songs
        return { songs }
    }

    private struct FullCollectionRequest: Equatable {
        let playlistID: String
        let query: String
        let sort: DetailSort
        let hasMore: Bool
    }

    private func content(
        _ playlist: LibraryPlaylistItem, input: TrackFilterProjectionInput, awaitingDetail: Bool
    ) -> some View {
        let tracks = input.tracks
        let hasMore = self.hasMore
        let displayed = input.followsPlaylistOrder
            ? orderedProjection.value(for: input, calculate: input.calculate)
            : projection.currentValue(
                for: input,
                fastPath: TrackFilterProjection.fastPath,
                placeholder: { value in
                    value.query.isEmpty
                        ? TrackFilterProjectionResult(input: value.tracks, totalDuration: totalDuration(of: value.tracks))
                        : .empty
                }
            )
        let scheme = preparedBackdrop?.colorScheme ?? colorScheme
        let errorBanner: AnyView?
        if isDownloadedScope {
            errorBanner = tracks.isEmpty
                ? AnyView(ContentUnavailableView(pageText("暂无已下载的歌曲"), systemImage: "arrow.down.circle"))
                : nil
        } else {
            errorBanner = library.onlineErrors[playlistID].map { error in
                AnyView(VStack(alignment: .leading, spacing: 8) {
                    Text(error).font(.subheadline).foregroundStyle(palette.secondaryColor)
                    Button(pageText("重试")) { Task { await library.loadOnlinePlaylist?(playlistID) } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 8))
            }
        }
        let summary = (query.isEmpty && !tracks.isEmpty)
            ? (isDownloadedScope
               ? pageText("\(tracks.count) 首已下载")
               : hasMore ? pageText("\(library.onlineTrackCounts[playlistID] ?? tracks.count)首歌")
               : pageText("\(tracks.count)首歌，\(totalDuration(of: tracks) / 60)分钟"))
            : nil
        var artistIDs = Set<String>()
        let artists = !hasFeaturedHeader ? [] : tracks.flatMap(\.artistReferences).filter { artistIDs.insert($0.id).inserted }
        let regularBottomClearance = sizeClass == .regular
        let summaryFooter: AnyView? = summary.map { text in
            AnyView(VStack(alignment: .leading, spacing: 0) {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, usesSplitHeader ? (isCompactLandscape ? 20 : 28) : 20)
                    .padding(.top, 14)
                    .padding(.bottom, artists.isEmpty ? (regularBottomClearance ? 96 : 30) : 20)
                if !artists.isEmpty {
                    DailyFeaturedArtists(sectionBackground: artistsBackground, artists: artists, owner: playlist.sourceOwnerID, open: openRoute, chrome: chrome)
                }
            })
        } ?? (regularBottomClearance ? AnyView(Color.clear.frame(height: 96)) : nil)
        let footerContentID: String? = {
            let layoutKey = regularBottomClearance ? "regular:\(usesSplitHeader)" : "compact:\(usesSplitHeader)"
            guard let summary else { return regularBottomClearance ? "spacer|\(layoutKey)" : nil }
            return !hasFeaturedHeader
                ? "\(summary)|\(layoutKey)"
                : "\(summary)|\(layoutKey)|" + artists.map { $0.id + $0.name }.joined(separator: "|")
        }()
        let headerBottomPadding: CGFloat = hasFeaturedHeader
            ? 20
            : (usesSplitHeader
                ? (isCompactLandscape ? 20 : 28)
                : (tracks.isEmpty && !awaitingDetail ? 39 : 24))
        var list = NativePlaylistTrackList(
            songs: awaitingDetail ? [] : displayed.tracks,
            title: playlist.title,
            header: AnyView(header(playlist, tracks: tracks, input: input, displayed: displayed)
                .padding(.horizontal, (hasFeaturedHeader || usesImmersiveHeader || usesSplitHeader) ? 0 : 20)
                .padding(.bottom, headerBottomPadding)),
            banner: errorBanner,
            footer: summaryFooter,
            showsAddMusicRow: query.isEmpty && playlist.canEditTracks,
            pageColor: UIColor(pageBackground),
            scheme: scheme,
            rowCornerRadius: 5,
            headerSeparatorInset: 20,
            lastSongSeparatorLeading: 20,
            swipeMode: !playlist.canEditTracks || (playlist.isAccountEditable && library.accountWriter == nil)
                ? .standard(animateFavoriteRemoval: false)
                : .editablePlaylist(remove: { song in
                    Self.removeSongFromEditablePlaylist(
                        song,
                        playlist: playlist,
                        playlistID: playlistID,
                        in: library,
                        submission: submission,
                        animateLocalRemoval: !reducesMotion
                    )
                }),
            pendingPlaybackSongID: pendingPlayback?.startsAtFirstTrack == true ? nil : pendingPlayback?.songID,
            footerContentID: footerContentID,
            onPlaySong: { _, index in requestPlayback(at: index, in: playlist, displayed: displayed) },
            onAddMusic: { showsAddMusic = true },
            onReachedEnd: {
                guard hasMore, input.followsPlaylistOrder,
                      library.onlineErrors[playlistID] == nil else { return }
                Task { await library.loadMoreOnlinePlaylist?(playlistID) }
            }
        )
        list.scrollDistance = (!usesSplitHeader && (hasFeaturedHeader || usesImmersiveHeader)) ? dailyScroll : nil
        list.usesDetailInk = true
        list.snapsBackToHeader = !usesSplitHeader && (hasFeaturedHeader || usesImmersiveHeader)
        list.footerContinuationColor = artists.isEmpty ? nil : UIColor(artistsBackground)
        list.rowPositions = awaitingDetail ? [] : displayed.rowPositions
        list.pendingPlaybackPosition = pendingPlayback.flatMap {
            $0.startsAtFirstTrack ? nil : .init(songID: $0.songID, occurrence: $0.occurrence)
        }
        if playlist.canEditTracks && !playlist.isAccountEditable {
            list.removeTrackAtIndex = { index in
                guard displayed.sourceIndices.indices.contains(index) else { return }
                if !withAnimation(reducesMotion ? nil : .default, {
                    library.removeSong(at: displayed.sourceIndices[index], from: playlistID, expectedSongIDs: displayed.sourceSongIDs)
                }) {
                    songActions.notify(.error(pageText("播放列表已更改，请重试")))
                }
            }
        }
        return list
        .ignoresSafeArea(.container, edges: .vertical)
        .background {
            ZStack {
                pageBackground.animation(detailHasAppeared && !reducesMotion ? .easeInOut(duration: 0.24) : nil, value: preparedBackdrop)
                Color.clear
                    .onGeometryChange(for: PlaylistContainerGeometry.self) { proxy in
                        PlaylistContainerGeometry(
                            size: proxy.size,
                            leadingSafeArea: proxy.safeAreaInsets.leading,
                            trailingSafeArea: proxy.safeAreaInsets.trailing
                        )
                    } action: { geometry in
                        let sizeChanged = abs(containerGeometry.size.width - geometry.size.width) > 0.5
                            || abs(containerGeometry.size.height - geometry.size.height) > 0.5
                        let insetsChanged = abs(containerGeometry.leadingSafeArea - geometry.leadingSafeArea) > 0.5
                            || abs(containerGeometry.trailingSafeArea - geometry.trailingSafeArea) > 0.5
                        if sizeChanged || insetsChanged {
                            containerGeometry = geometry
                        }
                    }
            }
            .ignoresSafeArea()
        }
        .detailLoadingMask(awaitingDetail: (!hasFeaturedHeader && awaitingDetail) || (matchingPreview?.usesPlaceholderCover == true && !detailHasAppeared),
                           pageColor: pageBackground)
        .onAppear { detailHasAppeared = true }
        .environment(\.colorScheme, scheme)
        .environment(\.collectionPagePalette, palette)
        .modifier(PlaylistRootChrome(isRoot: chrome?.isRoot == true))
        .libraryRootAccountButton()
        .modifier(PlaylistDetailSearch(query: $query, enabled: !hasFeaturedHeader && !usesImmersiveHeader && (awaitingDetail || !tracks.isEmpty)))
        .onChange(of: usesImmersiveHeader) { _, immersive in
            if immersive { query = "" }
        }
        .toolbar {
            if !awaitingDetail || hasFeaturedHeader {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if hasFeaturedHeader {
                        ShareLink(item: ([playlist.title, featuredStyle?.byline ?? featuredByline ?? playlist.subtitle ?? musicAppName] + tracks.map { "\($0.title) — \($0.artist)" }).joined(separator: "\n")) {
                            Label(pageText("共享"), systemImage: "square.and.arrow.up").foregroundStyle(palette.iconColor)
                        }
                    } else {
                        Button {} label: { Label(pageText("开始协作"), systemImage: "person.fill.badge.plus").foregroundStyle(palette.iconColor) }
                            .disabled(true)
                        Button {} label: { Label(pageText("共享"), systemImage: "square.and.arrow.up").foregroundStyle(palette.iconColor) }
                            .disabled(true)
                    }
                }
                if !hasFeaturedHeader { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        detailMenu(playlist)
                    } label: {
                        Label(pageText("更多"), systemImage: "ellipsis").foregroundStyle(palette.iconColor)
                    }
                    .menuOrder(.fixed)
                    .environment(\.colorScheme, scheme)
                }
            }
        }
    }

    @ViewBuilder private func header(_ playlist: LibraryPlaylistItem,
                                     tracks: [LibrarySongItem],
                                     input: TrackFilterProjectionInput,
                                     displayed: TrackFilterProjectionResult) -> some View {
        if usesSplitHeader {
            splitPlaylistHeader(playlist, tracks: tracks, input: input, displayed: displayed)
        } else {
            stackedPlaylistHeader(playlist, tracks: tracks, input: input, displayed: displayed)
        }
    }

    private func splitPlaylistHeader(_ playlist: LibraryPlaylistItem,
                                     tracks: [LibrarySongItem],
                                     input: TrackFilterProjectionInput,
                                     displayed: TrackFilterProjectionResult) -> some View {
        let coverSide: CGFloat = isCompactLandscape ? 180 : 272
        let headerSpacing: CGFloat = isCompactLandscape ? 20 : 32
        let horizontalPadding: CGFloat = isCompactLandscape ? 20 : 28
        let topPadding: CGFloat = isCompactLandscape ? 12 : 20
        let playButtonWidth: CGFloat = isCompactLandscape ? 136 : 156
        let showsActionButtons = hasFeaturedHeader || !tracks.isEmpty || library.canCollectPreview(playlist)
        return HStack(alignment: .bottom, spacing: headerSpacing) {
            Group {
                if usesFeaturedFirstSongCover {
                    LibraryArtworkSurface(
                        content: detailArtwork(playlist).environment(\.nativeArtworkSurfaceEnabled, false),
                        cornerRadius: DesignTokens.Radius.detailCover,
                        isZoomAlignmentTarget: true
                    )
                } else if let featuredStyle {
                    LibraryArtworkSurface(
                        content: Group {
                            if let ribbonAction = featuredStyle.featuredRibbonAction {
                                HomeRibbonBackdrop(
                                    action: ribbonAction,
                                    style: featuredStyle.featuredRibbonBackdropStyle,
                                    palette: featuredStyle.featuredRibbonPalette,
                                    isActive: scenePhase != .background
                                )
                                .overlay {
                                    Text(playlist.title)
                                        .font(.title2.bold())
                                        .foregroundStyle(.white)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 16)
                                        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
                                }
                            } else {
                                featuredStyle.headerArtwork
                                    .frame(width: coverSide, height: coverSide)
                                    .clipped()
                            }
                        },
                        cornerRadius: DesignTokens.Radius.detailCover,
                        isZoomAlignmentTarget: true
                    )
                } else if hasFeaturedHeader {
                    LibraryArtworkSurface(
                        content: HomeRibbonBackdrop(
                            action: isHotChart ? .hotSongs : .dailySongs,
                            style: isHotChart ? .meshGradient : dailyBackdropStyle,
                            palette: isHotChart ? nil : dailyPalette,
                            isActive: scenePhase != .background
                        )
                        .overlay {
                            Text(isHotChart ? HomeQuickAction.hotSongs.title : playlist.title)
                                .font(.title2.bold())
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                                .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
                        },
                        cornerRadius: DesignTokens.Radius.detailCover,
                        isZoomAlignmentTarget: true
                    )
                } else {
                    LibraryArtworkSurface(content: Group {
                        if matchingPreview?.usesPlaceholderCover == true {
                            Rectangle().fill(.white.opacity(0.14))
                                .overlay { Image(systemName: "music.note.list").font(.system(size: 48)).foregroundStyle(.white.opacity(0.8)) }
                                .clipShape(.rect(cornerRadius: DesignTokens.Radius.detailCover))
                        } else if let externalArtwork {
                            externalArtwork.clipShape(.rect(cornerRadius: DesignTokens.Radius.detailCover))
                        } else {
                            detailArtwork(playlist)
                        }
                    }.environment(\.nativeArtworkSurfaceEnabled, false), cornerRadius: DesignTokens.Radius.detailCover, isZoomAlignmentTarget: true)
                }
            }
            .frame(width: coverSide, height: coverSide)
            .detailCoverShadow(
                on: pageBackground,
                coverSize: (usesFeaturedFirstSongCover || (featuredStyle == nil && !hasFeaturedHeader && externalArtwork == nil)) ? coverSize : nil
            )
            .modifier(RootArtworkName(title: chrome?.isRoot == true ? playlist.title : nil))
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: isCompactLandscape ? 6 : 20)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(isHotChart ? HomeQuickAction.hotSongs.title : playlist.title)
                        .font(.title.bold())
                        .multilineTextAlignment(.leading)
                        .accessibilityAddTraits(.isHeader)
                    if playlist.id == "favorites" {
                        Image(systemName: "star.fill")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryColor)
                            .accessibilityHidden(true)
                    }
                }
                Text(featuredStyle?.byline ?? featuredByline ?? playlist.subtitle ?? (isHotChart ? musicAppName : pageText("我")))
                    .font(.title3)
                    .padding(.top, 4)
                if let featuredStyle {
                    if let caption = featuredStyle.updateCaption {
                        Text(caption)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryColor)
                            .padding(.top, 6)
                    } else if let updatedAt = playlist.updatedAt {
                        if featuredStyle.usesRelativeUpdateDate {
                            Text("更新于 \(updatedAt, format: .relative(presentation: .named))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondaryColor)
                                .padding(.top, 6)
                        } else {
                            Text(DailyRecommendationDate.caption(updatedAt))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondaryColor)
                                .padding(.top, 6)
                        }
                    }
                    if let accessory = featuredStyle.headerAccessory {
                        accessory.padding(.top, 10)
                    }
                } else if hasFeaturedHeader {
                    let dateCaption = isHotChart
                        ? playlist.updatedAt.map { DailyRecommendationDate.caption($0) }
                        : playlist.subtitle.map { DailyRecommendationDate.caption($0) }
                    if let dateCaption {
                        Text(dateCaption)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryColor)
                            .padding(.top, 6)
                    }
                } else if externalActions == nil, let updatedAt = playlist.updatedAt {
                    Text("更新于 \(updatedAt, format: .relative(presentation: .named))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryColor)
                        .padding(.top, 6)
                }
                Spacer(minLength: isCompactLandscape ? 12 : 20)
                if showsActionButtons {
                    HStack(spacing: 14) {
                        Button {
                            guard !self.tracks.isEmpty else { return }
                            pendingPlayback = nil
                            collectionActions.play(route, true)
                        } label: {
                            Label(pageText("随机播放"), systemImage: "shuffle").labelStyle(.iconOnly)
                        }
                        .buttonStyle(CollectionCircleButtonStyle().preparingFeedback { LibraryHaptics.prepareImpact() })
                        .disabled(tracks.isEmpty)
                        Button {
                            guard !self.tracks.isEmpty else { return }
                            playFromHeader(playlist, input: input, displayed: displayed)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "play.fill").font(.system(size: 18, weight: .semibold))
                                Text(pageText("播放"))
                            }
                            .font(.headline)
                            .foregroundStyle(palette.playForeground)
                            .frame(width: playButtonWidth, height: 48)
                            .background(Color.primary, in: .capsule)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(PlainButtonStyle().preparingFeedback { LibraryHaptics.prepareImpact() })
                        .disabled(tracks.isEmpty)
                        if hasFeaturedHeader, featuredStyle?.allowsCollectAndDownload != true, let externalActions {
                            Button(action: externalActions.addSongs) { Image(systemName: "plus") }
                                .buttonStyle(CollectionCircleButtonStyle())
                                .accessibilityLabel(pageText("添加到播放列表"))
                                .disabled(tracks.isEmpty)
                        } else if library.canCollectPreview(playlist) {
                            Button {
                                externalActions?.collect?()
                            } label: {
                                Image(systemName: "plus")
                            }
                            .buttonStyle(CollectionCircleButtonStyle().preparingFeedback { LibraryHaptics.prepareSuccess() })
                            .accessibilityLabel(pageText("收藏歌单"))
                        } else {
                            CollectionDownloadButton(route: route, songs: tracks).foregroundStyle(.primary)
                        }
                    }
                    if (!hasFeaturedHeader || featuredStyle?.allowsCollectAndDownload == true) && !library.canCollectPreview(playlist) {
                        CollectionDownloadSummary(route: route)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: coverSide, alignment: .bottomLeading)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, topPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stackedPlaylistHeader(_ playlist: LibraryPlaylistItem,
                                       tracks: [LibrarySongItem],
                                       input: TrackFilterProjectionInput,
                                       displayed: TrackFilterProjectionResult) -> some View {
        VStack(spacing: 0) {
            if usesFeaturedFirstSongCover {
                ImmersiveCollectionHeaderArtwork(
                    pageBackground: pageBackground,
                    isZoomAlignmentTarget: true,
                    horizontalBleed: horizontalSafeArea
                ) {
                    immersivePlaylistArtwork(playlist)
                }
                .modifier(RootArtworkName(title: chrome?.isRoot == true ? playlist.title : nil))
            } else if let featuredStyle {
                if let ribbonAction = featuredStyle.featuredRibbonAction {
                    Color.clear.aspectRatio(1.28, contentMode: .fit)
                        .fixedSize(horizontal: false, vertical: true)
                        .background {
                            FeaturedPlaylistArtwork(
                                action: ribbonAction,
                                style: featuredStyle.featuredRibbonBackdropStyle,
                                palette: featuredStyle.featuredRibbonPalette,
                                backdrop: featuredStyle.backdrop
                            )
                                .padding(.top, -120)
                                .padding(.bottom, -78)
                                .padding(.leading, -horizontalSafeArea.leading)
                                .padding(.trailing, -horizontalSafeArea.trailing)
                        }
                } else if let side = featuredStyle.heroSquareSize {
                    let effectiveSide = sizeClass == .regular ? max(side, stackedCoverSide) : side
                    FeaturedSquareHeroArtwork(
                        side: effectiveSide,
                        pageBackground: featuredStyle.backdrop.color,
                        content: featuredStyle.headerArtwork
                    )
                    .padding(.top, sizeClass == .regular ? Self.coverTopInset : -8)
                    .padding(.bottom, sizeClass == .regular ? 22 : 6)
                    .modifier(RootArtworkName(title: chrome?.isRoot == true ? playlist.title : nil))
                } else {
                    ImmersiveCollectionHeaderArtwork(
                        pageBackground: featuredStyle.backdrop.color,
                        isZoomAlignmentTarget: true,
                        horizontalBleed: horizontalSafeArea
                    ) {
                        featuredStyle.headerArtwork
                    }
                    .modifier(RootArtworkName(title: chrome?.isRoot == true ? playlist.title : nil))
                }
            } else if hasFeaturedHeader {
                let effectiveBackdrop = isHotChart
                    ? HomeMetrics.hotChartBackdrop
                    : (dailyPalette ?? HomeRibbonPalette.defaultPalette(for: .dailySongs))
                        .detailBackdrop(for: dailyBackdropStyle)
                Color.clear.aspectRatio(1.28, contentMode: .fit)
                    .fixedSize(horizontal: false, vertical: true)
                    .background {
                        FeaturedPlaylistArtwork(
                            action: isHotChart ? .hotSongs : .dailySongs,
                            style: isHotChart ? .meshGradient : dailyBackdropStyle,
                            palette: isHotChart ? nil : dailyPalette,
                            backdrop: effectiveBackdrop
                        )
                            .padding(.top, -120)
                            .padding(.bottom, -78)
                            .padding(.leading, -horizontalSafeArea.leading)
                            .padding(.trailing, -horizontalSafeArea.trailing)
                    }
            } else if usesImmersiveHeader {
                ImmersiveCollectionHeaderArtwork(
                    pageBackground: pageBackground,
                    isZoomAlignmentTarget: true,
                    horizontalBleed: horizontalSafeArea
                ) {
                    immersivePlaylistArtwork(playlist)
                }
                .modifier(RootArtworkName(title: chrome?.isRoot == true ? playlist.title : nil))
            } else {
                let coverSide = stackedCoverSide
                LibraryArtworkSurface(content: Group {
                    if matchingPreview?.usesPlaceholderCover == true {
                        Rectangle().fill(.white.opacity(0.14))
                            .overlay { Image(systemName: "music.note.list").font(.system(size: 48)).foregroundStyle(.white.opacity(0.8)) }
                            .clipShape(.rect(cornerRadius: DesignTokens.Radius.detailCover))
                    } else if let externalArtwork {
                        externalArtwork.clipShape(.rect(cornerRadius: DesignTokens.Radius.detailCover))
                    } else {
                        detailArtwork(playlist)
                    }
                }.environment(\.nativeArtworkSurfaceEnabled, false), cornerRadius: DesignTokens.Radius.detailCover, isZoomAlignmentTarget: true)
                    .frame(width: coverSide, height: coverSide)
                    .detailCoverShadow(on: pageBackground, coverSize: externalArtwork == nil ? coverSize : nil)
                    .padding(.top, Self.coverTopInset)
                    .padding(.bottom, 22)
                    .modifier(RootArtworkName(title: chrome?.isRoot == true ? playlist.title : nil))
            }
            VStack(spacing: 0) {
                if hasFeaturedHeader || chrome?.isRoot != true {
                    Text(isHotChart ? HomeQuickAction.hotSongs.title : playlist.title).font(.title2.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                }
                Text(featuredStyle?.byline ?? featuredByline ?? playlist.subtitle ?? (isHotChart ? musicAppName : pageText("我"))).font(.title3).padding(.top, 4)
                if let featuredStyle {
                    if let caption = featuredStyle.updateCaption {
                        Text(caption)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.secondaryColor)
                            .padding(.top, 4)
                    } else if let updatedAt = playlist.updatedAt {
                        if featuredStyle.usesRelativeUpdateDate {
                            Text("更新于 \(updatedAt, format: .relative(presentation: .named))")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.secondaryColor)
                                .padding(.top, 4 + 1.0 / 3)
                        } else {
                            Text(DailyRecommendationDate.caption(updatedAt))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.secondaryColor)
                                .padding(.top, 4)
                        }
                    }
                    if let accessory = featuredStyle.headerAccessory {
                        accessory.padding(.top, 10)
                    }
                } else if hasFeaturedHeader {
                    let dateCaption = isHotChart
                        ? playlist.updatedAt.map { DailyRecommendationDate.caption($0) }
                        : playlist.subtitle.map { DailyRecommendationDate.caption($0) }
                    if let dateCaption {
                        Text(dateCaption).font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.secondaryColor).padding(.top, 4)
                    }
                } else if externalActions == nil, let updatedAt = playlist.updatedAt {
                    Text("更新于 \(updatedAt, format: .relative(presentation: .named))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(palette.secondaryColor)
                        .padding(.top, 4 + 1.0 / 3)
                }
                if hasFeaturedHeader || !tracks.isEmpty || library.canCollectPreview(playlist) {
                    let actionsLayout = textSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: 14))
                        : AnyLayout(HStackLayout(spacing: 14))
                    actionsLayout {
                        Button {
                            guard !self.tracks.isEmpty else { return }
                            pendingPlayback = nil
                            collectionActions.play(route, true)
                        } label: {
                            Label(pageText("随机播放"), systemImage: "shuffle").labelStyle(.iconOnly)
                        }
                        .buttonStyle(CollectionCircleButtonStyle().preparingFeedback { LibraryHaptics.prepareImpact() })
                        .disabled(tracks.isEmpty)
                        Button {
                            guard !self.tracks.isEmpty else { return }
                            playFromHeader(playlist, input: input, displayed: displayed)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "play.fill").font(.system(size: 18, weight: .semibold))
                                Text(pageText("播放"))
                            }
                                .font(.headline)
                                .foregroundStyle(palette.playForeground)
                                .padding(.vertical, textSize.isAccessibilitySize ? 10 : 0)
                                .padding(.horizontal, textSize.isAccessibilitySize ? 20 : 0)
                                .frame(width: textSize.isAccessibilitySize ? nil : 160)
                                .frame(minHeight: 48)
                                .background(Color.primary, in: .capsule)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(PlainButtonStyle().preparingFeedback { LibraryHaptics.prepareImpact() })
                        .disabled(tracks.isEmpty)
                        if hasFeaturedHeader, featuredStyle?.allowsCollectAndDownload != true, let externalActions {
                            Button(action: externalActions.addSongs) { Image(systemName: "plus") }
                                .buttonStyle(CollectionCircleButtonStyle())
                                .accessibilityLabel(pageText("添加到播放列表"))
                                .disabled(tracks.isEmpty)
                        } else if library.canCollectPreview(playlist) {
                            Button {
                                externalActions?.collect?()
                            } label: {
                                Image(systemName: "plus")
                            }
                            .buttonStyle(CollectionCircleButtonStyle().preparingFeedback { LibraryHaptics.prepareSuccess() })
                            .accessibilityLabel(pageText("收藏歌单"))
                        } else {
                            CollectionDownloadButton(route: route, songs: tracks).foregroundStyle(.primary)
                        }
                    }
                    .padding(.top, 15)
                    if (!hasFeaturedHeader || featuredStyle?.allowsCollectAndDownload == true) && !library.canCollectPreview(playlist) {
                        CollectionDownloadSummary(route: route)
                    }
                }
            }
            .padding(.horizontal, (hasFeaturedHeader || usesImmersiveHeader) ? 20 : 0)
        }
        .frame(maxWidth: .infinity)
    }

    private func artworkContentID(for playlist: LibraryPlaylistItem) -> String {
        matchingPreview?.contentID ?? "\(playlist.sourceOwnerID ?? "local"):\(route)"
    }

    @ViewBuilder private func immersivePlaylistArtwork(_ playlist: LibraryPlaylistItem) -> some View {
        if matchingPreview?.usesPlaceholderCover == true {
            Rectangle().fill(.white.opacity(0.14))
                .overlay { Image(systemName: "music.note.list").font(.system(size: 48)).foregroundStyle(.white.opacity(0.8)) }
        } else if let externalArtwork {
            externalArtwork
        } else {
            let visibleArtwork = backgroundArtwork
            let fallbackPreview = matchingPreview?.artwork
            if case .playlist = visibleArtwork, fallbackPreview == nil || fallbackPreview == .playlist {
                Rectangle()
                    .fill(Color(.systemGray5))
                    .overlay {
                        Image(systemName: "music.note.list")
                            .font(.system(size: Self.coverSize * 0.391))
                            .foregroundStyle(Color(.systemGray2))
                    }
            } else {
                ArtworkView(
                    artwork: visibleArtwork,
                    contentID: artworkContentID(for: playlist),
                    previewArtwork: fallbackPreview,
                    cornerRadius: 0,
                    hidesLoadingPlaceholder: true,
                    showsBorder: false,
                    fillsSlot: true
                )
                .environment(\.nativeArtworkSurfaceEnabled, false)
            }
        }
    }

    @ViewBuilder private func detailArtwork(_ playlist: LibraryPlaylistItem) -> some View {
        let visibleArtwork = backgroundArtwork
        let fallbackPreview = matchingPreview?.artwork
        if case .playlist = visibleArtwork, fallbackPreview == nil || fallbackPreview == .playlist {
            RoundedRectangle(cornerRadius: DesignTokens.Radius.detailCover)
                .fill(Color(.systemGray5))
                .overlay {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 266 * 0.391))
                        .foregroundStyle(Color(.systemGray2))
                }
                .overlay { RoundedRectangle(cornerRadius: DesignTokens.Radius.detailCover).strokeBorder(Color(.separator), lineWidth: 1 / displayScale) }
                .accessibilityHidden(true)
        } else {
            ArtworkView(artwork: visibleArtwork,
                        contentID: artworkContentID(for: playlist),
                        previewArtwork: fallbackPreview, cornerRadius: DesignTokens.Radius.detailCover,
                        onCoverSize: { coverSize = $0 })
        }
    }

    private func totalDuration(of tracks: [LibrarySongItem]) -> Int {
        durationProjection.value(for: tracks) { tracks.reduce(0) { $0 + $1.duration } }
    }

    private func playFromHeader(_ playlist: LibraryPlaylistItem,
                                input: TrackFilterProjectionInput,
                                displayed: TrackFilterProjectionResult) {
        if input.followsPlaylistOrder {
            pendingPlayback = nil
            collectionActions.play(route, false)
            return
        }
        LibraryHaptics.impact()
        if (isDownloadedScope || LibraryNetworkAccess.isOffline || !hasMore),
           projection.isResolved(for: input, fastPath: TrackFilterProjection.fastPath) {
            pendingPlayback = nil
            guard !displayed.tracks.isEmpty else { return }
            finishPlayback(.ready(displayed.tracks, index: 0), acknowledged: true)
            return
        }
        pendingPlayback = PlaylistTrackSelection(
            playlistID: playlistID,
            ownerID: playlist.sourceOwnerID,
            songID: "",
            query: query,
            sort: sort,
            startsAtFirstTrack: true
        )
        AccessibilityNotification.Announcement(pageText("正在准备播放")).post()
    }

    private func requestPlayback(at index: Int, in playlist: LibraryPlaylistItem, displayed: TrackFilterProjectionResult) {
        guard displayed.tracks.indices.contains(index) else { return }
        if isDownloadedScope || LibraryNetworkAccess.isOffline || !hasMore {
            pendingPlayback = nil
            finishPlayback(.ready(displayed.tracks, index: index))
            return
        }
        let position = displayed.rowPositions[index]
        pendingPlayback = PlaylistTrackSelection(playlistID: playlistID, ownerID: playlist.sourceOwnerID,
                                                songID: position.songID, query: query, sort: sort,
                                                occurrence: position.occurrence)
        AccessibilityNotification.Announcement(pageText("正在准备播放")).post()
    }

    private func finishPlayback(_ result: PlaylistTrackSelection.Outcome, acknowledged: Bool = false) {
        switch result {
        case .ready(let tracks, let index):
            guard let playlist else { return }
            let play = acknowledged ? songActions.playAfterPreparation ?? songActions.play : songActions.play
            play(tracks, index, playlist.title)
        case .failed(let error):
            songActions.notify(.error(error))
        case .cancelled:
            break
        }
    }

    @ViewBuilder private func detailMenu(_ playlist: LibraryPlaylistItem) -> some View {
        if let actions = externalActions {
            externalMenu(playlist, actions: actions)
        } else {
            libraryMenu(playlist)
        }
        if collectionActions.canRemoveDownload(route) {
            Section {
                Button(pageText("移除下载"), systemImage: "xmark.circle") { collectionActions.removeDownload(route) }
            }
        }
    }

    @ViewBuilder private func collectionDownloadMenuAction() -> some View {
        let state = downloads?.collectionState(of: route)
        if state?.isActive == true {
            Button(pageText("停止下载"), systemImage: "stop.circle.fill") {
                collectionActions.stopDownload(route)
            }
        } else if isDownloadedScope || state?.isComplete == true {
            Button(pageText("已下载"), systemImage: "checkmark.circle.fill") {}.disabled(true)
        } else {
            Button((state?.failedCount ?? 0) > 0 ? pageText("重试下载") : pageText("下载"), systemImage: "arrow.down.circle.fill") {
                collectionActions.download(route)
            }
            .disabled(!collectionActions.canDownload(route))
        }
    }

    @ViewBuilder private func externalMenu(_ playlist: LibraryPlaylistItem, actions: ExternalPlaylistActions) -> some View {
        let canOrganize = !library.canCollectPreview(playlist) && (actions.canOrganize?() ?? playlist.isSubscribed)
        if library.canCollectPreview(playlist), let collect = actions.collect {
            Button(pageText("加入资料库"), systemImage: "plus", action: collect)
        } else {
            collectionDownloadMenuAction()
        }
        if canOrganize, let togglePin = actions.togglePin {
            Button(playlist.isPinned ? pageText("取消置顶播放列表") : pageText("置顶播放列表"), systemImage: playlist.isPinned ? "pin.slash" : "pin") {
                togglePin()
            }
        }
        Button(pageText("添加到播放列表"), systemImage: "text.badge.plus", action: actions.addSongs).disabled(tracks.isEmpty)
        if canOrganize, let moveToFolder = actions.moveToFolder {
            Button(pageText("移到文件夹"), systemImage: "folder", action: moveToFolder)
        }
        DetailSortMenu(sort: $sort)
        LibraryMenuContents(sections: [
            collectionActions.queueItems(route, isDisabled: tracks.isEmpty)
        ], firstSectionIsRow: false)
        if playlist.isSubscribed { Section {
            Button(pageText("从资料库删除"), systemImage: "trash", role: .destructive) { library.pendingDeletion = playlist }
        } }
    }

    @ViewBuilder private func libraryMenu(_ playlist: LibraryPlaylistItem) -> some View {
        ControlGroup {
            collectionDownloadMenuAction()
            Button(pageText("共享"), systemImage: "square.and.arrow.up.fill") {}.disabled(true)
        }
        Section {
            Button(playlist.isPinned ? pageText("取消置顶播放列表") : pageText("置顶播放列表"), systemImage: playlist.isPinned ? "pin.slash" : "pin") {
                let previous = playlist.isPinned
                library.togglePin(playlistID)
                guard library.playlist(playlistID)?.isPinned == !previous else { return }
                LibraryHaptics.success()
                collectionActions.notify(previous ? .unpinned : .pinned)
            }
            Button(pageText("添加到播放列表"), systemImage: "text.badge.plus") {
                if let prepareAddition { prepareAddition { pendingAddition = .init(songs: $0) } }
                else { pendingAddition = .init(songs: tracks) }
            }.disabled(tracks.isEmpty)
        }
        Section {
            if playlist.canEditTracks { Button(pageText("编辑"), systemImage: "pencil") { showsEditor = true } }
            Button(pageText("开始协作"), systemImage: "person.badge.plus") {}.disabled(true)
            DetailSortMenu(sort: $sort)
            if !isDownloadedScope { Menu(pageText("移到文件夹"), systemImage: "folder") {
                Button { library.move(playlistID: playlistID, to: nil) } label: {
                    Label(pageText("播放列表"), systemImage: library.folderID(of: playlistID) == nil ? "checkmark" : "music.note.list")
                }
                ForEach(library.folders) { folder in
                    Button { library.move(playlistID: playlistID, to: folder.id) } label: {
                        Label(folder.name, systemImage: library.folderID(of: playlistID) == folder.id ? "checkmark" : "folder")
                    }
                }
            }
            .disabled(library.folders.isEmpty) }
        }
        LibraryMenuContents(sections: [
            collectionActions.queueItems(route, isDisabled: tracks.isEmpty)
        ], firstSectionIsRow: false)
        if playlist.canEditTracks || playlist.isSubscribed
            || (playlist.isDownloadedSnapshot && !isDownloadedScope && collectionActions.canDelete(route)) { Section {
            Button(pageText("从资料库删除"), systemImage: "trash", role: .destructive) { library.pendingDeletion = playlist }
        } }
    }

    public init(playlistID: String,
                library: any FrontAMPlaylistSource,
                songs: [LibrarySongItem],
                availableSongs: (@MainActor () -> [LibrarySongItem])? = nil,
                externalActions: ExternalPlaylistActions? = nil,
                externalArtwork: AnyView? = nil,
                recentlyPlayedSongs: [LibrarySongItem] = [],
                prepareAddition: ((@escaping @MainActor ([LibrarySongItem]) -> Void) -> Void)? = nil,
                loadsOnlineDetailOnAppearance: Bool = true,
                downloadedTracks: [LibrarySongItem]? = nil) {
        self.downloadedTracks = downloadedTracks
        self.loadsOnlineDetailOnAppearance = loadsOnlineDetailOnAppearance
        self.prepareAddition = prepareAddition
        self.playlistID = playlistID
        self.library = library
        self.songs = songs
        self.availableSongs = availableSongs
        self.externalActions = externalActions
        self.externalArtwork = externalArtwork
        self.recentlyPlayedSongs = recentlyPlayedSongs
    }

    @MainActor
    static func removeSongFromEditablePlaylist(
        _ song: LibrarySongItem,
        playlist: LibraryPlaylistItem,
        playlistID: String,
        in library: any FrontAMPlaylistSource,
        submission: PlaylistSubmission,
        animateLocalRemoval: Bool = true
    ) {
        guard playlist.canEditTracks else { return }
        if playlist.isAccountEditable {
            guard let writer = library.accountWriter else { return }
            submission.perform { try await writer.apply(.remove(song.id), to: playlistID, draft: submission.draft) }
        } else {
            withAnimation(animateLocalRemoval ? .default : nil) {
                let ids = library.songs(in: playlistID).map(\.id)
                guard let index = ids.firstIndex(of: song.id), ids.lastIndex(of: song.id) == index else { return }
                _ = library.removeSong(at: index, from: playlistID, expectedSongIDs: ids)
            }
        }
    }
}

public struct PlaylistTrackSelection: Equatable {
    public let id = UUID()
    public let playlistID: String
    public let ownerID: String?
    public let songID: String
    public let occurrence: Int
    public let query: String
    public let sort: DetailSort
    public let startsAtFirstTrack: Bool

    public enum Outcome {
        case ready([LibrarySongItem], index: Int)
        case failed(String)
        case cancelled
    }

    @MainActor
    public func prepare(
        in library: any FrontAMPlaylistSource,
        projection: AsyncListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>
    ) async -> Outcome {
        guard isCurrent(in: library) else { return .cancelled }
        let complete = await library.prepareCompleteCollection(playlistID)
        guard isCurrent(in: library) else { return .cancelled }
        guard complete else {
            return .failed(library.onlineErrors[playlistID] ?? pageText("播放列表尚未完整加载，请重试"))
        }

        let input = TrackFilterProjectionInput(tracks: library.songs(in: playlistID),
                                               query: query, sort: sort)
        if input.followsPlaylistOrder {
            if startsAtFirstTrack {
                return input.tracks.isEmpty ? .failed(pageText("歌曲已不在当前播放列表，请重试")) : .ready(input.tracks, index: 0)
            }
            return outcome(in: input.tracks)
        }
        let result: TrackFilterProjectionResult
        if let immediate = projection.resolvedValue(for: input) ?? TrackFilterProjection.fastPath(input) {
            result = immediate
        } else {
            guard let loaded = await TrackFilterProjection.result(for: input),
                  isCurrent(in: library) else { return .cancelled }
            result = loaded
        }
        if startsAtFirstTrack {
            return result.tracks.isEmpty ? .failed(pageText("歌曲已不在当前播放列表，请重试")) : .ready(result.tracks, index: 0)
        }
        let key = PlaylistTrackPosition(songID: songID, occurrence: occurrence)
        guard let index = result.rowPositions.firstIndex(of: key) else {
            return .failed(pageText("歌曲已不在当前播放列表，请重试"))
        }
        return .ready(result.tracks, index: index)
    }

    @MainActor
    private func isCurrent(in library: any FrontAMPlaylistSource) -> Bool {
        guard !Task.isCancelled, let playlist = library.playlist(playlistID) else { return false }
        return playlist.sourceOwnerID == ownerID
    }

    @MainActor
    public func availableTracks(
        for input: TrackFilterProjectionInput,
        projection: AsyncListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>
    ) -> [LibrarySongItem]? {
        if input.followsPlaylistOrder { return input.tracks }
        return projection.resolvedValue(for: input)?.tracks ?? TrackFilterProjection.fastPath(input)?.tracks
    }

    public func outcome(in tracks: [LibrarySongItem]) -> Outcome {
        var matches = 0
        for (index, track) in tracks.enumerated() where track.id == songID {
            if matches == occurrence { return .ready(tracks, index: index) }
            matches += 1
        }
        return .failed(pageText("歌曲已不在当前播放列表，请重试"))
    }

    public init(playlistID: String,
                ownerID: String? = nil,
                songID: String,
                query: String,
                sort: DetailSort,
                occurrence: Int = 0,
                startsAtFirstTrack: Bool = false) {
        self.occurrence = occurrence
        self.playlistID = playlistID
        self.ownerID = ownerID
        self.songID = songID
        self.query = query
        self.sort = sort
        self.startsAtFirstTrack = startsAtFirstTrack
    }
}

private struct PlaylistDetailSearch: ViewModifier {
    @Binding var query: String
    let enabled: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass
    func body(content: Content) -> some View {
        content
            .librarySearchable(text: $query, prompt: pageText("搜索"), enabled: enabled && sizeClass != .regular)
            .onChange(of: sizeClass) { _, current in
                if current == .regular && !query.isEmpty { query = "" }
            }
    }
}

extension View {
    public func playlistEditSheet(_ library: any FrontAMPlaylistSource,
                                  songs: @escaping @MainActor () -> [LibrarySongItem],
                                  colorScheme: ColorScheme? = nil) -> some View {
        modifier(PlaylistEditSheet(library: library, songs: songs, colorScheme: colorScheme))
    }

    public func playlistCoverCustomization(_ library: any FrontAMPlaylistSource,
                                           colorScheme: ColorScheme? = nil) -> some View {
        modifier(PlaylistCoverCustomization(library: library, colorScheme: colorScheme))
    }
}

private struct PlaylistCoverCustomization: ViewModifier {
    let library: any FrontAMPlaylistSource
    let colorScheme: ColorScheme?
    @State private var selection = PlaylistCoverSelection()
    @State private var activePlaylistID: String?

    func body(content: Content) -> some View {
        let pendingReset = library.pendingCoverReset
        return content
            .modifier(PlaylistCoverPicker(selection: selection))
            .onChange(of: library.pendingCoverEdit?.id) { _, _ in
                guard let request = library.pendingCoverEdit else { return }
                library.pendingCoverEdit = nil
                activePlaylistID = request.playlistID
                selection.onConfirmCrop = { cropped in
                    guard let playlistID = activePlaylistID else { return }
                    activePlaylistID = nil
                    LibraryHaptics.success()
                    library.setPlaylistArtwork(playlistID, artwork: .image(Image(uiImage: cropped)))
                }
                selection.start(request.source)
            }
            .nativeAlert(
                pageText("恢复默认封面？"),
                message: pageText("将移除当前的自定义封面，并恢复为默认样式。"),
                isPresented: Binding(
                    get: { library.pendingCoverReset != nil },
                    set: {
                        if !$0, pendingReset?.id == library.pendingCoverReset?.id {
                            library.pendingCoverReset = nil
                        }
                    }
                ),
                colorScheme: colorScheme,
                actions: [
                    NativeAlertAction(pageText("恢复默认封面"), style: .destructive) {
                        guard let playlist = pendingReset else { return }
                        LibraryHaptics.success()
                        library.resetPlaylistArtwork(playlist.id)
                    },
                    NativeAlertAction(pageText("取消"), style: .cancel),
                ]
            )
    }
}

private struct PlaylistEditSheet: ViewModifier {
    let library: any FrontAMPlaylistSource
    let songs: @MainActor () -> [LibrarySongItem]
    let colorScheme: ColorScheme?

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { library.pendingEdit }, set: { library.pendingEdit = $0 })) { playlist in
            PlaylistEditorContent(playlistID: playlist.id, library: library, songs: songs)
                .preferredColorScheme(colorScheme)
        }
    }
}

private struct PlaylistEditorContent: View {
    let playlistID: String
    let library: any FrontAMPlaylistSource
    let songs: @MainActor () -> [LibrarySongItem]

    var body: some View {
        PlaylistEditor(playlistID: playlistID, library: library, availableSongs: songs())
    }
}

private struct PlaylistAddMusicContent: View {
    @State private var draft = AccountPlaylistDraft()
    let playlistID: String
    let library: any FrontAMPlaylistSource
    let songs: @MainActor () -> [LibrarySongItem]
    let recentlyPlayedSongs: [LibrarySongItem]

    var body: some View {
        AddPlaylistMusicView(
            title: library.playlist(playlistID)?.title ?? pageText("播放列表"),
            songs: songs(),
            playlists: library.playlists,
            existingIDs: Set(library.songs(in: playlistID).map(\.id)),
            playlistLibrary: library,
            recentlyPlayedSongs: recentlyPlayedSongs
        ) { selected in
            _ = try await library.insertTracks(selected, into: playlistID, draft: draft)
        }
    }
}
