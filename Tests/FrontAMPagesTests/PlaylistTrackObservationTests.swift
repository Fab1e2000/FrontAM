import FrontAMCore
@testable import FrontAMPages
import Observation
import SwiftUI
import Synchronization
import XCTest

final class PlaylistTrackObservationTests: XCTestCase {
    @MainActor func testVisibleRowObservesReplacementArtworkHandleWithoutReloadingItsCover() async throws {
        let original = LibrarySongItem(id: "first", title: "First", artist: "", album: "", albumArtist: "",
                                       trackNumber: 1, artwork: .deferred(id: "initial", placeholder: .missing),
                                       displaySource: .init())
        var replacement = original
        replacement.artwork = original.artwork
        XCTAssertNotEqual(replacement.artworkIdentity, original.artworkIdentity)
        var other = LibrarySongItem(id: "other", title: "Other", artist: "", album: "", albumArtist: "",
                                    trackNumber: 2, artwork: .missing, displaySource: .init())
        let controller = PlaylistTracksController()
        var environment = EnvironmentValues()
        var requests: [String] = []
        environment.artworkLoadAction = ArtworkLoadAction(handler: { requests.append($0) })
        func update(_ first: LibrarySongItem) {
            controller.update(.init(songs: [first, other], title: "", showsAddMusicRow: false,
                                    pageColor: .systemBackground, scheme: .light, onPlaySong: { _, _ in }),
                              environment: environment)
        }
        update(original)
        controller.view.frame = CGRect(x: 0, y: 0, width: 393, height: 820)
        controller.view.layoutIfNeeded()
        let cell = try XCTUnwrap(controller.collectionView.cellForItem(at: IndexPath(item: 0, section: 0)))
        XCTAssertTrue(controller.collectionView.visibleCells.contains(cell))
        XCTAssertEqual(requests, ["initial"])
        let listInvalidations = Mutex(0)
        other.isFavorite.toggle()
        withObservationTracking {
            update(replacement)
        } onChange: { listInvalidations.withLock { $0 += 1 } }
        cell.updatePropertiesIfNeeded()
        XCTAssertEqual(requests, ["initial"])

        var changed = original
        changed.artwork = .deferred(id: "retired", placeholder: .missing)
        XCTAssertTrue(original.publishArtwork(from: changed))
        changed.artwork = .deferred(id: "current", placeholder: .missing)
        XCTAssertTrue(replacement.publishArtwork(from: changed))
        await Task.yield()
        cell.updatePropertiesIfNeeded()
        XCTAssertEqual(requests, ["initial", "current"])
        XCTAssertEqual(listInvalidations.withLock { $0 }, 0)
    }

    @MainActor func testRepeatedListReadsReuseNativeSectionIDs() throws {
        let songs = (0..<1_024).map { index in
            LibrarySongItem(id: String(index), title: "Song", artist: "Artist", album: "Album",
                            albumArtist: "Artist", trackNumber: index, artwork: .missing, displaySource: .init())
        }
        let input = SongsListView.ProjectionInput(songs: songs, query: "", filter: .all, sort: .name)
        let result = input.calculate()
        // Keep all reads alive to distinguish shared storage from allocator address reuse.
        let reads = try (0..<8).map { _ in try XCTUnwrap(result.indexedSections?.first?.songIDs) }
        let buffers = withExtendedLifetime(reads) {
            Set(reads.map { ids in ids.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) } })
        }
        XCTAssertEqual(buffers.count, 1)
        XCTAssertEqual(reads.first, result.ordered.map(\.id))
    }

    @MainActor func testOffscreenArtworkAfterFavoriteEditsInvalidatesRowsOnly() {
        var songs = (0..<256).map { index in
            LibrarySongItem(id: String(index), title: "Track \(index)", artist: "Artist", album: "Album",
                            albumArtist: "Artist", trackNumber: index + 1, artwork: .missing, displaySource: .init())
        }
        let controller = PlaylistTracksController()
        let environment = EnvironmentValues()
        func update() {
            let model = NativePlaylistTrackList(songs: songs, title: "Playlist", showsAddMusicRow: false,
                                                pageColor: .systemBackground, scheme: .light, onPlaySong: { _, _ in })
            controller.update(model, environment: environment)
        }
        update()
        let listInvalidations = Mutex(0)
        let rowInvalidations = Mutex(0)
        for index in 248..<256 {
            songs[0].isFavorite.toggle()
            withObservationTracking {
                update()
            } onChange: {
                listInvalidations.withLock { $0 += 1 }
            }
            let offscreenSong = songs[index]
            withObservationTracking {
                _ = offscreenSong.artwork
            } onChange: {
                rowInvalidations.withLock { $0 += 1 }
            }
            var replacement = offscreenSong
            replacement.artwork = .file(URL(fileURLWithPath: "/covers/\(index).jpg"))
            XCTAssertTrue(offscreenSong.publishArtwork(from: replacement))
            XCTAssertEqual(offscreenSong.artwork, replacement.artwork)
        }
        XCTAssertEqual(listInvalidations.withLock { $0 }, 0)
        XCTAssertEqual(rowInvalidations.withLock { $0 }, 8)
    }
}
