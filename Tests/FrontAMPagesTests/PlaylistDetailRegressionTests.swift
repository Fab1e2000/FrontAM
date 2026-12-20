import FrontAMCore
@testable import FrontAMPages
import Observation
import SwiftUI
import UIKit
import XCTest

final class PlaylistDetailRegressionTests: XCTestCase {
    @MainActor func testLocalUserCreatedPlaylistSwipeToDeleteRemovesTrackWithoutAccountWriter() {
        let first = makeSong("song-1", title: "First")
        let second = makeSong("song-2", title: "Second")
        let localPlaylist = LibraryPlaylistItem(id: "local-1", title: "My Mix", artwork: .playlist)
        XCTAssertTrue(localPlaylist.canEditTracks)
        XCTAssertFalse(localPlaylist.isAccountEditable)

        let source = EditableTestPlaylistSource(playlist: localPlaylist, tracks: [first, second])
        let submission = PlaylistSubmission()

        PlaylistDetailView.removeSongFromEditablePlaylist(
            first,
            playlist: localPlaylist,
            playlistID: localPlaylist.id,
            in: source,
            submission: submission,
            animateLocalRemoval: false
        )

        XCTAssertEqual(source.songs(in: localPlaylist.id).map(\.id), ["song-2"])
        XCTAssertFalse(submission.busy)
    }

    @MainActor func testAccountPlaylistWithoutWriterDoesNotFallBackToLocalRemoval() {
        let song = makeSong("song-1", title: "First")
        var playlist = LibraryPlaylistItem(id: "account-1", title: "Cloud Mix", artwork: .playlist, sourceOwnerID: "u1")
        playlist.isAccountEditable = true
        let source = EditableTestPlaylistSource(playlist: playlist, tracks: [song])

        PlaylistDetailView.removeSongFromEditablePlaylist(
            song, playlist: playlist, playlistID: playlist.id, in: source,
            submission: PlaylistSubmission(), animateLocalRemoval: false
        )

        XCTAssertEqual(source.songs(in: playlist.id).map(\.id), ["song-1"])
    }

    @MainActor func testAccountEditablePlaylistSwipeToDeleteRoutesThroughAccountWriter() async {
        let first = makeSong("song-1", title: "First")
        var accountPlaylist = LibraryPlaylistItem(id: "account-1", title: "Cloud Mix", artwork: .playlist, sourceOwnerID: "u1")
        accountPlaylist.isAccountEditable = true
        let writer = RecordingAccountWriter()
        let source = EditableTestPlaylistSource(playlist: accountPlaylist, tracks: [first], writer: writer)
        let submission = PlaylistSubmission()
        let applied = expectation(description: "Account writer received remove")
        writer.onApply = { applied.fulfill() }

        PlaylistDetailView.removeSongFromEditablePlaylist(
            first,
            playlist: accountPlaylist,
            playlistID: accountPlaylist.id,
            in: source,
            submission: submission,
            animateLocalRemoval: false
        )

        await fulfillment(of: [applied], timeout: 2)
        XCTAssertEqual(writer.removedSongIDs, ["song-1"])
        XCTAssertEqual(source.songs(in: accountPlaylist.id).map(\.id), ["song-1"],
                       "Account-editable removal must not mutate local playlist storage directly")
    }

    @MainActor func testFavoriteToggleSuppressesSuccessFeedbackOnUnchangedOrFailedSave() async {
        let playlist = LibraryPlaylistItem(id: "local-fav", title: "Favorites Target", artwork: .playlist)
        let source = EditableTestPlaylistSource(playlist: playlist, tracks: [])
        var haptics = 0
        var toasts: [LibraryToast] = []

        // 1. Successful save triggers haptic + favorited toast.
        await PlaylistDetailView.performFavoriteToggle(
            playlistID: playlist.id,
            previous: false,
            in: source,
            onSuccess: { haptics += 1 },
            notify: { toasts.append($0) }
        )
        XCTAssertEqual(source.playlist(playlist.id)?.isFavorite, true)
        XCTAssertEqual(haptics, 1)
        XCTAssertEqual(toasts.map(\.title), [LibraryToast.favorited.title])

        // 2. Rejected mutation (unchanged state) must not emit false haptic or toast.
        source.rejectFavoriteChanges = true
        await PlaylistDetailView.performFavoriteToggle(
            playlistID: playlist.id,
            previous: true,
            in: source,
            onSuccess: { haptics += 1 },
            notify: { toasts.append($0) }
        )
        XCTAssertEqual(source.playlist(playlist.id)?.isFavorite, true)
        XCTAssertEqual(haptics, 1)
        XCTAssertEqual(toasts.map(\.title), [LibraryToast.favorited.title])

        // 3. Async persistence failure rolls back state and emits error toast without success haptic.
        source.rejectFavoriteChanges = false
        source.favoriteSaveError = NSError(
            domain: "PlaylistTest",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "磁盘写入失败"]
        )
        await PlaylistDetailView.performFavoriteToggle(
            playlistID: playlist.id,
            previous: true,
            in: source,
            onSuccess: { haptics += 1 },
            notify: { toasts.append($0) }
        )
        XCTAssertEqual(source.playlist(playlist.id)?.isFavorite, true)
        XCTAssertEqual(haptics, 1)
        XCTAssertEqual(toasts.map(\.title), [LibraryToast.favorited.title, "磁盘写入失败"])
    }

    @MainActor func testLibraryComponentsUseInjectedArtworkProviderInsteadOfSharedSingleton() {
        let injected = StubArtworkProvider()
        let resolvedURL = URL(fileURLWithPath: "/injected/cover.jpg")
        let expectedBackdrop = AlbumArtworkBackdrop(red: 0.18, green: 0.24, blue: 0.42)
        let squareImage = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        let deferredID = "isolated-\(UUID().uuidString)"
        injected.urls[deferredID] = resolvedURL
        injected.backdrops[resolvedURL] = expectedBackdrop
        injected.images[resolvedURL] = squareImage

        XCTAssertNil(FrontAMLocalArtworkProvider.shared.resolvedURL(for: deferredID))

        let deferredPreview = LibraryNavigationPreview(
            route: .playlist("p1"),
            ownerID: nil,
            title: "Playlist",
            artwork: .deferred(id: deferredID, placeholder: .playlist),
            artworkProvider: injected
        )
        XCTAssertEqual(deferredPreview.backdropFile, resolvedURL)
        XCTAssertEqual(deferredPreview.albumBackdrop, expectedBackdrop)

        var capturedPreview: LibraryNavigationPreview?
        var environment = EnvironmentValues()
        environment.artworkLoadAction = ArtworkLoadAction(artworkProvider: injected)
        environment.openLibraryRoute = OpenLibraryRouteAction(
            handler: { _ in },
            previewSourceHandler: { _, preview, _ in capturedPreview = preview }
        )
        let shelfItem = LibraryShelfItem(
            id: "a1",
            title: "Album",
            artwork: .file(resolvedURL),
            route: .album("a1")
        )
        environment.openLibraryRoute(shelfItem) { nil }

        XCTAssertEqual(capturedPreview?.albumBackdrop, expectedBackdrop)
        XCTAssertEqual(capturedPreview?.backdropFile, resolvedURL)
        if case .image = capturedPreview?.artwork {
            // Injected square UIImage was promoted to .image for zoom handoff.
        } else {
            XCTFail("Expected OpenLibraryRouteAction to promote cached square cover from injected provider")
        }
    }

    func testCollectionDownloadAnimationTrackerDoesNotReplayOnFailedOrExternalSync() {
        var tracker = CollectionDownloadAnimationTracker()
        XCTAssertFalse(tracker.animatesCompletion)

        // Failed download after tap must clear latch so later external sync does not animate.
        tracker.beginTap(isOffline: false)
        tracker.observe(active: true, completed: false, failed: false)
        XCTAssertEqual(tracker.phase, .downloadingHere)
        tracker.observe(active: false, completed: false, failed: true)
        XCTAssertEqual(tracker.phase, .idle)
        tracker.observe(active: false, completed: true, failed: false)
        XCTAssertFalse(tracker.animatesCompletion)

        // Offline tap never arms completion animation.
        tracker.beginTap(isOffline: true)
        tracker.observe(active: false, completed: true, failed: false)
        XCTAssertFalse(tracker.animatesCompletion)

        // Unstarted tap expiring before entering active download also clears latch.
        tracker.beginTap(isOffline: false)
        tracker.expireUnstartedRequest()
        tracker.observe(active: false, completed: true, failed: false)
        XCTAssertFalse(tracker.animatesCompletion)

        // Genuine in-view download transitioning active -> completed animates checkmark.
        tracker.beginTap(isOffline: false)
        tracker.observe(active: true, completed: false, failed: false)
        tracker.observe(active: false, completed: true, failed: false)
        XCTAssertTrue(tracker.animatesCompletion)
    }

    private func makeSong(_ id: String, title: String) -> LibrarySongItem {
        LibrarySongItem(
            id: id,
            title: title,
            artist: "Artist",
            album: "Album",
            albumArtist: "Artist",
            trackNumber: 1,
            artwork: .missing,
            duration: 180,
            displaySource: .init()
        )
    }
}

@MainActor private final class StubArtworkProvider: FrontAMArtworkProvider {
    var images: [URL: UIImage] = [:]
    var urls: [String: URL] = [:]
    var backdrops: [URL: AlbumArtworkBackdrop] = [:]

    func cached(_ url: URL, pixels: Int) -> UIImage? { images[url] }
    func load(_ url: URL, pixels: Int) async -> UIImage? { images[url] }
    func resolvedURL(for id: String) -> URL? { urls[id] }
    func registerResolvedArtwork(_ id: String, url: URL) { urls[id] = url }
    func cachedBackdrop(for artwork: Artwork) -> AlbumArtworkBackdrop? {
        artwork.resolvedFileURL(using: self).flatMap { backdrops[$0] }
    }
    func loadBackdrop(for url: URL) async -> AlbumArtworkBackdrop? { backdrops[url] }
}

@MainActor private final class RecordingAccountWriter: AccountPlaylistWriting {
    var accountDeletionMessage: String { "Delete?" }
    var isSignedInForPlaylists: Bool { true }
    var removedSongIDs: [String] = []
    var onApply: (() -> Void)?

    func createAccountPlaylist(title: String, isPublic: Bool, folderID: String?) async throws -> String { "new" }
    func editingTracks(in id: String) async throws -> [LibrarySongItem] { [] }
    func apply(_ change: AccountPlaylistEdit, to id: String) async throws -> Int {
        if case .remove(let songID) = change { removedSongIDs.append(songID) }
        onApply?()
        return 1
    }
}

@MainActor @Observable private final class EditableTestPlaylistSource: FrontAMPlaylistSource {
    var currentPlaylist: LibraryPlaylistItem
    var tracks: [LibrarySongItem]
    let accountWriter: (any AccountPlaylistWriting)?
    var rejectFavoriteChanges = false
    var favoriteSaveError: Error?

    init(playlist: LibraryPlaylistItem, tracks: [LibrarySongItem], writer: (any AccountPlaylistWriting)? = nil) {
        self.currentPlaylist = playlist
        self.tracks = tracks
        self.accountWriter = writer
    }

    var playlists: [LibraryPlaylistItem] { [currentPlaylist] }
    let folders: [PlaylistFolder] = []
    let placement: [String: String] = [:]
    let recentMove: FrontAMRecentPlaylistMove? = nil
    var pendingDeletion: LibraryPlaylistItem?
    var pendingMove: LibraryPlaylistItem?
    var pendingEdit: LibraryPlaylistItem?
    var pendingAddition: FrontAMPendingPlaylistAddition?
    let onlineHasMore: Set<String> = []
    let onlineTrackCounts: [String: Int] = [:]
    let onlineErrors: [String: String] = [:]
    let onlineStatus: String? = nil
    let isRefreshingOnline = false
    let loadOnlinePlaylist: (@MainActor (String) async -> Void)? = nil
    let loadMoreOnlinePlaylist: (@MainActor (String) async -> Void)? = nil
    let retryOnline: (@MainActor () async -> Void)? = nil

    func isAwaitingInitialOnlineDetail(for item: LibraryPlaylistItem) -> Bool { false }
    func prepareCompleteCollection(_ id: String) async -> Bool { id == currentPlaylist.id }
    func playlist(_ id: String) -> LibraryPlaylistItem? { id == currentPlaylist.id ? currentPlaylist : nil }
    func songs(in id: String) -> [LibrarySongItem] { id == currentPlaylist.id ? tracks : [] }
    func addSongs(_ songs: [LibrarySongItem], to id: String) -> Int { 0 }
    func displayArtwork(of playlist: LibraryPlaylistItem) -> Artwork { playlist.artwork }
    func removeSong(_ songID: String, from id: String) {
        guard id == currentPlaylist.id, !currentPlaylist.isReadOnly else { return }
        tracks.removeAll { $0.id == songID }
    }
    func savePlaylist(_ id: String, title: String, description: String, showsOnProfile: Bool, artwork: Artwork, songs: [LibrarySongItem]) {}
    func toggleFavorite(_ id: String) {
        guard id == currentPlaylist.id, !rejectFavoriteChanges else { return }
        currentPlaylist.isFavorite.toggle()
    }
    func toggleFavoriteSaving(_ id: String) async throws -> Bool {
        guard id == currentPlaylist.id else { return false }
        let before = currentPlaylist.isFavorite
        toggleFavorite(id)
        if let favoriteSaveError {
            currentPlaylist.isFavorite = before
            throw favoriteSaveError
        }
        return currentPlaylist.isFavorite
    }
    func togglePin(_ id: String) {
        guard id == currentPlaylist.id else { return }
        currentPlaylist.isPinned.toggle()
    }
    func folder(_ id: String) -> PlaylistFolder? { nil }
    func folders(in parentID: String?) -> [PlaylistFolder] { [] }
    func playlists(in folderID: String?) -> [LibraryPlaylistItem] { playlists }
    func folderID(of playlistID: String) -> String? { nil }
    func createPlaylist(named name: String, artwork: Artwork, in folderID: String?) -> LibraryPlaylistItem? { nil }
    func createFolder(named name: String, in parentID: String?) -> PlaylistFolder { .init(id: name, name: name, parentID: parentID) }
    func move(playlistID: String, to folderID: String?) {}
    func move(folderID: String, to parentID: String?) {}
    func consumeRecentMove(_ move: FrontAMRecentPlaylistMove) -> PlaylistFolder? { nil }
    func canDelete(_ playlistID: String) -> Bool { playlistID == currentPlaylist.id && !currentPlaylist.isReadOnly }
    func canCollectPreview(_ item: LibraryPlaylistItem) -> Bool { false }
    func canUnsubscribe(_ playlistID: String) -> Bool { false }
    func deletePlaylist(_ id: String) {}
    func deleteFolder(_ id: String) {}
    func renameFolder(_ id: String, to name: String) {}
    func isDescendant(_ id: String, of ancestorID: String) -> Bool { false }
}
