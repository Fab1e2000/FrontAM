import FrontAMCore
import SwiftUI
import UIKit

extension CollectionPagePalette {
    func rowPalette(for state: UICellConfigurationState) -> Self {
        let fill = state.isSwiped ? swiped : (state.isSelected ? highlight : background)
        return Self(background: fill, isDark: isDark)
    }
}

@MainActor @Observable
public final class PlaylistScrollDistance {
    public var distance: CGFloat = 0
    public var searchBarClearance: CGFloat = 0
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

public struct NativePlaylistTrackList: View {
    @Environment(\.songPlaybackIndicatorsActive) private var songPlaybackIndicatorsActive
    @Environment(\.scenePhase) private var scenePhase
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

    public var body: some View {
        NativePlaylistTrackListRepresentable(
            model: self,
            songPlaybackIndicatorsActive: songPlaybackIndicatorsActive,
            scenePhase: scenePhase
        )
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

private struct NativePlaylistTrackListRepresentable: UIViewControllerRepresentable {
    let model: NativePlaylistTrackList
    let songPlaybackIndicatorsActive: Bool
    let scenePhase: ScenePhase

    func makeUIViewController(context: Context) -> PlaylistTracksController {
        PlaylistTracksController()
    }

    func updateUIViewController(_ controller: PlaylistTracksController, context: Context) {
        var environment = context.environment
        environment.songPlaybackIndicatorsActive = songPlaybackIndicatorsActive
        environment.scenePhase = scenePhase
        controller.update(model, environment: environment)
    }
}
