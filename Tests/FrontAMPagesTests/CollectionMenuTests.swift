import FrontAMPages
import XCTest

final class CollectionMenuTests: XCTestCase {
    @MainActor func testHostCanSupplyAnOpaqueAlbumIdentity() {
        let track = LibrarySongItem(id: "track", title: "Track", artist: "Artist", album: "opaque-album-key",
                                    albumArtist: "Artist", trackNumber: 1, artwork: .missing,
                                    albumDirectory: "folder", displaySource: .init(), albumIdentity: \.album)
        XCTAssertEqual(track.albumID, "opaque-album-key")
        let legacy = LibrarySongItem(id: "track", title: "Track", artist: "Artist", album: "Album",
                                     albumArtist: "Artist", trackNumber: 1, artwork: .missing,
                                     albumDirectory: "folder", displaySource: .init())
        XCTAssertEqual(legacy.albumID, "folder:folder")
    }

    @MainActor func testPlaylistEditingUsesHostCapabilityWithOpaqueIDs() {
        let route = FrontAMRoute.playlist("opaque-id")
        let item = FrontAMShelfItem(id: "opaque-id", title: "Playlist", artwork: .playlist, route: route)
        var lastMovedID: String?
        var actions = CollectionMenuActions(requestMove: { lastMovedID = $0 }, canDelete: { $0 == route })

        let editable = actions.sections(for: item, route: route).flatMap { $0 }
        XCTAssertTrue(editable.contains { $0.systemImage == "pencil" && !$0.isDisabled })
        XCTAssertTrue(editable.contains { $0.systemImage == "person.badge.plus" })

        actions.showsPlaylistEditingActions = { $0 != "opaque-id" }
        let readOnly = actions.sections(for: item, route: route).flatMap { $0 }
        XCTAssertFalse(readOnly.contains { ["pencil", "person.badge.plus"].contains($0.systemImage) })
        readOnly.first { $0.systemImage == "folder" }?.perform()
        XCTAssertEqual(lastMovedID, "opaque-id")
        XCTAssertTrue(readOnly.contains { $0.systemImage == "trash" })
    }

    @MainActor func testFavoritesCoverCustomizationAppearsInContextAndToolbarMenus() {
        let route = FrontAMRoute.playlist("favorites")
        let item = FrontAMShelfItem(id: "favorites", title: "喜爱歌曲", artwork: .favorites, route: route)
        var hasCustom = false
        var chosenSource: PlaylistCoverSource?
        var resetCount = 0
        let actions = CollectionMenuActions(
            canCustomizeCover: { $0 == route },
            hasCustomCover: { $0 == route && hasCustom },
            customizeCover: { _, source in chosenSource = source },
            requestResetCover: { _ in resetCount += 1 }
        )

        let defaultContext = actions.sections(for: item, route: route).flatMap { $0 }
        XCTAssertFalse(defaultContext.contains { ["pencil", "person.badge.plus"].contains($0.systemImage) })
        let customizeMenu = defaultContext.first { $0.systemImage == "photo" }
        XCTAssertNotNil(customizeMenu)
        XCTAssertEqual(customizeMenu?.children.count, 3)
        XCTAssertFalse(defaultContext.contains { $0.systemImage == "arrow.uturn.backward" })
        customizeMenu?.children.first { $0.systemImage == "photo.on.rectangle.angled" }?.perform()
        XCTAssertEqual(chosenSource, .photoLibrary)

        let defaultToolbar = actions.toolbarSections(for: item, route: route).flatMap { $0 }
        XCTAssertTrue(defaultToolbar.contains { $0.systemImage == "photo" })
        XCTAssertFalse(defaultToolbar.contains { $0.systemImage == "arrow.uturn.backward" })

        hasCustom = true
        let customContext = actions.sections(for: item, route: route).flatMap { $0 }
        let resetItem = customContext.first { $0.systemImage == "arrow.uturn.backward" }
        XCTAssertNotNil(resetItem)
        XCTAssertEqual(resetItem?.isDestructive, true)
        resetItem?.perform()
        XCTAssertEqual(resetCount, 1)

        let customToolbar = actions.toolbarSections(for: item, route: route).flatMap { $0 }
        customToolbar.first { $0.systemImage == "arrow.uturn.backward" }?.perform()
        XCTAssertEqual(resetCount, 2)
    }
}
