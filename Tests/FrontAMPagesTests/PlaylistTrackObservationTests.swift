import FrontAMCore
@testable import FrontAMPages
import Observation
import SwiftUI
import Synchronization
import XCTest

final class PlaylistTrackObservationTests: XCTestCase {
    @MainActor func testCollectionSnapshotAndCancelledSelectionUseUniqueItemIDs() {
        func list(_ ids: [String]) -> GenericCollectionList<PlaylistEntry> {
            .init(items: ids.map { .playlist(.init(id: $0, title: "Same", artwork: .playlist)) },
                  menu: { _ in UIMenu() }, open: { _, _ in }, shelfItem: \.shelfItem, route: \.route)
        }
        let controller = PlaylistListController(collectionViewLayout: UICollectionViewFlowLayout())
        controller.loadViewIfNeeded()
        let initial = list(["a", "b", "b", "c"])
        let coordinator = initial.makeCoordinator()
        coordinator.attach(to: controller.collectionView, initial: initial, environment: EnvironmentValues())
        XCTAssertEqual(controller.collectionView.numberOfItems(inSection: 0), 3)
        let original = IndexPath(item: 1, section: 0)
        controller.collectionView.selectItem(at: original, animated: false, scrollPosition: [])
        let captured = controller.selectedRows()
        XCTAssertEqual(captured, [.item("b")])
        controller.updateSelection(of: captured, selected: false, animated: false)
        coordinator.update(with: list(["new", "a", "b", "b", "c"]), environment: EnvironmentValues())
        controller.updateSelection(of: captured, selected: true, animated: false)
        XCTAssertEqual(controller.collectionView.indexPathsForSelectedItems, [IndexPath(item: 2, section: 0)])
        controller.updateSelection(of: captured, selected: false, animated: false)
        coordinator.update(with: list(["new", "a", "c"]), environment: EnvironmentValues())
        controller.updateSelection(of: captured, selected: true, animated: false)
        XCTAssertTrue(controller.selectedRows().isEmpty)
    }

    @MainActor func testSmallListProjectsOnceIncludingEmptyResultsAndRebindsNewArtwork() async {
        let projection = AsyncListProjection<LibraryPlaylistItem, [String]> { $0 == $1 && $0.$artwork === $1.$artwork }
        var calls = 0
        func calculate(_ item: LibraryPlaylistItem) -> [String]? {
            calls += 1
            return item.title.isEmpty ? [] : [item.title]
        }
        var item = LibraryPlaylistItem(id: "one", title: "", artwork: .missing)
        for title in ["", "Hit"] {
            item.title = title
            let expected = title.isEmpty ? [] : [title]
            XCTAssertEqual(projection.currentValue(for: item, fastPath: calculate, placeholder: { _ in ["loading"] }), expected)
            XCTAssertTrue(projection.isResolved(for: item, fastPath: calculate))
            await projection.computeIfNeeded(for: item, fastPath: calculate,
                background: { XCTFail("Unexpected background projection"); return [String]() }, finish: { $0 })
            XCTAssertEqual(projection.committedOutput, expected)
        }
        XCTAssertEqual(calls, 2)
        item.artwork = .missing
        _ = projection.currentValue(for: item, fastPath: calculate, placeholder: { _ in [] })
        XCTAssertEqual(calls, 3, "A replacement artwork handle must be observed by the new rows.")
    }

    @MainActor func testLargeSongProjectionRebindsEqualReplacementArtwork() async throws {
        let songs = (0..<128).map { index in
            LibrarySongItem(id: String(index), title: "Track \(index)", artist: "Artist", album: "Album",
                            albumArtist: "Artist", trackNumber: index + 1, artwork: .missing, displaySource: .init())
        }
        var inputSongs = songs
        let initial = SongsListView.ProjectionInput(songs: songs, query: "", filter: .all, sort: .name)
        let projection = AsyncListProjection<SongsListView.ProjectionInput, SongsListView.Projection>()
        await initial.project(using: projection)
        let first = try XCTUnwrap(projection.resolvedValue(for: initial))

        inputSongs[0].artwork = .missing
        let replacement = SongsListView.ProjectionInput(songs: inputSongs, query: "", filter: .all, sort: .name)
        XCTAssertEqual(inputSongs, songs)
        XCTAssertNotEqual(replacement, initial)
        XCTAssertNil(projection.resolvedValue(for: replacement))
        await replacement.project(using: projection)
        let current = try XCTUnwrap(projection.resolvedValue(for: replacement))
        XCTAssertEqual(first.ordered.map(\.id), current.ordered.map(\.id))
        XCTAssertEqual(first.indexedSections, current.indexedSections)
        let row = try XCTUnwrap(current.ordered.first { $0.id == inputSongs[0].id })
        XCTAssertEqual(row.artworkIdentity, inputSongs[0].artworkIdentity)

        var artworkUpdate = inputSongs[0]
        artworkUpdate.artwork = .file(URL(fileURLWithPath: "/covers/latest.jpg"))
        XCTAssertTrue(inputSongs[0].publishArtwork(from: artworkUpdate))
        XCTAssertEqual(row.artwork, artworkUpdate.artwork)
        XCTAssertEqual(songs[0].artwork, .missing)
        XCTAssertEqual(replacement, .init(songs: Array(inputSongs.reversed().reversed()), query: "", filter: .all, sort: .name))
    }

    @MainActor func testOnlyUnresolvedBackgroundProjectionPreparesSortEntries() async {
        let projection = AsyncListProjection<String, String>(cachingFastPathWith: ==)
        var prepared: [String] = []

        @MainActor func project(_ input: String) async {
            await projection.computeIfNeeded(for: input, fastPath: { $0 == "fast" ? "cached fast path" : nil },
                prepareBackground: {
                    prepared.append(input)
                    return { input.uppercased() }
                }, finish: { $0 })
        }

        let initial = projection.currentValue(for: "initial", fastPath: { _ in nil },
                                              synchronousInitial: { _ in "initial result" })
        XCTAssertEqual(initial, "initial result")
        await project("initial")
        XCTAssertEqual(projection.committedOutput, "initial result")

        await project("fast")
        XCTAssertEqual(projection.committedOutput, "cached fast path")

        await project("background")
        XCTAssertEqual(projection.committedOutput, "BACKGROUND")
        await project("background")

        let cancelled = Task { await project("cancelled") }
        cancelled.cancel()
        await cancelled.value
        XCTAssertEqual(projection.committedOutput, "BACKGROUND")
        XCTAssertEqual(prepared, ["background"])
    }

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

    @MainActor func testPlaylistOrderProjectionUsesReplacementArtworkHandle() throws {
        let original = LibrarySongItem(id: "song", title: "Track", artist: "Artist", album: "Album",
                                       albumArtist: "Artist", trackNumber: 1, artwork: .missing,
                                       displaySource: .init())
        var replacement = original
        replacement.artwork = .missing
        XCTAssertEqual(replacement, original)

        let projection = LibraryListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>()
        let initial = TrackFilterProjectionInput(tracks: [original], query: "")
        let first = projection.value(for: initial, calculate: initial.calculate)
        let input = TrackFilterProjectionInput(tracks: [replacement], query: "")
        let current = projection.value(for: input, calculate: input.calculate)
        XCTAssertEqual(current.rowPositions, first.rowPositions)
        let row = try XCTUnwrap(current.tracks.first)

        var updated = replacement
        updated.artwork = .file(URL(fileURLWithPath: "/covers/playlist.jpg"))
        replacement.publishArtwork(from: updated)
        XCTAssertEqual(row.artwork, updated.artwork)
        XCTAssertEqual(first.tracks.first?.artwork, .missing)
    }

    @MainActor func testLargePlaylistFilterProjectionUsesReplacementArtworkHandle() async throws {
        let tracks = (0...TrackFilterProjection.fastPathThreshold).map { index in
            LibrarySongItem(id: String(index), title: index == 0 ? "Target" : "Other", artist: "Artist",
                            album: "Album", albumArtist: "Artist", trackNumber: index + 1,
                            artwork: .missing, displaySource: .init())
        }
        var replacements = tracks
        replacements[0].artwork = .missing
        XCTAssertEqual(replacements, tracks)

        let projection = AsyncListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>()
        let initial = TrackFilterProjectionInput(tracks: tracks, query: "Target", sort: .title)
        await TrackFilterProjection.update(projection, for: initial)
        let first = try XCTUnwrap(projection.resolvedValue(for: initial))
        let input = TrackFilterProjectionInput(tracks: replacements, query: "Target", sort: .title)
        await TrackFilterProjection.update(projection, for: input)
        let current = try XCTUnwrap(projection.resolvedValue(for: input))
        XCTAssertEqual(current.rowPositions, first.rowPositions)
        let row = try XCTUnwrap(current.tracks.first)

        var updated = replacements[0]
        updated.artwork = .file(URL(fileURLWithPath: "/covers/filtered-playlist.jpg"))
        replacements[0].publishArtwork(from: updated)
        XCTAssertEqual(row.artwork, updated.artwork)
        XCTAssertEqual(first.tracks.first?.artwork, .missing)
    }

    @MainActor func testPlaylistProjectionReusesRowPositionsAndRetainsFilteredOccurrences() {
        let songs = [
            ("repeated", "Hidden"),
            ("repeated", "Target B"),
            ("other", "Target A"),
            ("repeated", "Target C"),
        ].map { id, title in
            LibrarySongItem(id: id, title: title, artist: "", album: "", albumArtist: "",
                            trackNumber: 0, artwork: .missing, displaySource: .init())
        }
        let result = TrackFilterProjectionInput(tracks: songs, query: "Target", sort: .title).calculate()
        let reads = (0..<8).map { _ in result.rowPositions }
        let buffers = withExtendedLifetime(reads) {
            Set(reads.map { positions in positions.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) } })
        }

        XCTAssertEqual(buffers.count, 1)
        XCTAssertEqual(result.rowPositions, [
            .init(songID: "other", occurrence: 0),
            .init(songID: "repeated", occurrence: 1),
            .init(songID: "repeated", occurrence: 2),
        ])
        XCTAssertEqual(result.sourceIndices, [2, 1, 3])
        XCTAssertEqual(result.sourceSongIDs, songs.map(\.id))
        XCTAssertEqual(result.sourcePositions, [
            .init(songID: "repeated", occurrence: 0),
            .init(songID: "repeated", occurrence: 1),
            .init(songID: "other", occurrence: 0),
            .init(songID: "repeated", occurrence: 2),
        ])

        let ordered = TrackFilterProjectionInput(tracks: songs, query: "").calculate()
        XCTAssertEqual(ordered.rowPositions, ordered.sourcePositions)
        ordered.sourcePositions.withUnsafeBufferPointer { source in
            ordered.rowPositions.withUnsafeBufferPointer { rows in
                XCTAssertEqual(source.baseAddress, rows.baseAddress)
            }
        }
    }

    @MainActor func testCompletedPlaylistSelectsAnExactOccurrenceInOriginalOrder() async {
        let library = SummaryPlaylistSource()
        let first = library.tracks[0]
        var repeated = first
        repeated.unavailabilityReason = "Unavailable"
        let tracks = [first] + (1...128).map { index in
            LibrarySongItem(id: "filler-\(index)", title: "Filler \(index)", artist: "", album: "", albumArtist: "",
                            trackNumber: index, artwork: .missing, displaySource: .init())
        } + [repeated]
        library.tracks = tracks
        library.onlineHasMore.removeAll()
        let projection = AsyncListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>()
        let secondOccurrence = PlaylistTrackSelection(playlistID: library.item.id, ownerID: library.item.sourceOwnerID,
                                                       songID: first.id, query: "", sort: .order, occurrence: 1)
        guard case let .ready(queue, index) = await secondOccurrence.prepare(in: library, projection: projection) else {
            return XCTFail("Expected to select the second occurrence")
        }
        XCTAssertEqual(queue, tracks)
        XCTAssertEqual(index, tracks.count - 1)

        let missingOccurrence = PlaylistTrackSelection(playlistID: library.item.id, ownerID: library.item.sourceOwnerID,
                                                        songID: first.id, query: "", sort: .order, occurrence: 2)
        guard case .failed = await missingOccurrence.prepare(in: library, projection: projection) else {
            return XCTFail("Expected the missing occurrence to fail")
        }
    }

    @MainActor func testPlaylistTrackSelectionStartsAtFirstTrackInSortedOrder() async {
        let library = SummaryPlaylistSource()
        library.tracks = [
            LibrarySongItem(id: "c", title: "Charlie", artist: "Z", album: "C", albumArtist: "Z",
                            trackNumber: 1, artwork: .missing, displaySource: .init()),
            LibrarySongItem(id: "a", title: "Alpha", artist: "M", album: "A", albumArtist: "M",
                            trackNumber: 2, artwork: .missing, displaySource: .init()),
            LibrarySongItem(id: "b", title: "Bravo", artist: "A", album: "B", albumArtist: "A",
                            trackNumber: 3, artwork: .missing, displaySource: .init()),
        ]
        library.onlineHasMore.removeAll()
        let projection = AsyncListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>()

        let headerPlay = PlaylistTrackSelection(
            playlistID: library.item.id,
            ownerID: library.item.sourceOwnerID,
            songID: "",
            query: "",
            sort: .title,
            startsAtFirstTrack: true
        )
        guard case let .ready(queue, index) = await headerPlay.prepare(in: library, projection: projection) else {
            return XCTFail("Expected sorted header play to succeed")
        }
        XCTAssertEqual(queue.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(index, 0)

        let artistPlay = PlaylistTrackSelection(
            playlistID: library.item.id,
            ownerID: library.item.sourceOwnerID,
            songID: "",
            query: "",
            sort: .artist,
            startsAtFirstTrack: true
        )
        guard case let .ready(artistQueue, artistIndex) = await artistPlay.prepare(in: library, projection: projection) else {
            return XCTFail("Expected artist-sorted header play to succeed")
        }
        XCTAssertEqual(artistQueue.map(\.id), ["b", "a", "c"])
        XCTAssertEqual(artistIndex, 0)
    }

    @MainActor func testTrackMetadataUpdatePreservesCellsAndDuplicateSelectionAcrossSections() throws {
        var songs = [("a", "First"), ("b", "Other"), ("a", "Duplicate")].map { id, title in
            LibrarySongItem(id: id, title: title, artist: "Artist", album: "", albumArtist: "",
                            trackNumber: 0, artwork: .missing, displaySource: .init())
        }
        let controller = PlaylistTracksController()
        var selections: [Int] = []
        func update(sections: [NativeTrackSection]? = nil) {
            controller.update(.init(songs: songs, title: "Playlist", showsAddMusicRow: false,
                                    pageColor: .systemBackground, scheme: .light, indexedSections: sections,
                                    onPlaySong: { _, index in selections.append(index) }),
                              environment: EnvironmentValues())
            controller.view.frame = CGRect(x: 0, y: 0, width: 393, height: 820)
            controller.view.layoutIfNeeded()
        }

        update()
        let collection = try XCTUnwrap(controller.collectionView)
        let path = IndexPath(item: 2, section: 0)
        let original = try XCTUnwrap(collection.cellForItem(at: path))
        songs[2].isFavorite = true
        update()
        XCTAssertTrue(collection.cellForItem(at: path) === original)
        XCTAssertEqual(original.accessibilityLabel, CollectionTrackUI.songAccessibilityLabel(for: songs[2]))
        controller.collectionView(collection, didSelectItemAt: path)

        let sections = [NativeTrackSection(title: "A", songIDs: ["a"]), .init(title: "B", songIDs: ["b"])]
        update(sections: sections)
        let indexedPath = IndexPath(item: 2, section: 1)
        let indexed = try XCTUnwrap(collection.cellForItem(at: indexedPath))
        songs[2].isFavorite = false
        update(sections: sections)
        XCTAssertTrue(collection.cellForItem(at: indexedPath) === indexed)
        XCTAssertEqual(indexed.accessibilityLabel, CollectionTrackUI.songAccessibilityLabel(for: songs[2]))
        controller.collectionView(collection, didSelectItemAt: indexedPath)

        songs.swapAt(1, 2)
        update(sections: sections)
        controller.collectionView(collection, didSelectItemAt: indexedPath)
        XCTAssertEqual(selections, [2, 2, 1])
        XCTAssertEqual(collection.dataSource?.indexTitles?(for: collection), ["A", "B"])
    }

    @MainActor func testTrackMetadataUpdateStopsAndResumesCoveredPlaybackIndicator() throws {
        var song = LibrarySongItem(id: "current", title: "Current", artist: "Artist", album: "Album",
                                   albumArtist: "Artist", trackNumber: 1, artwork: .missing, displaySource: .init())
        let controller = PlaylistTracksController()
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 393, height: 820)) as! UIWindow
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        var environment = EnvironmentValues()
        environment.songRowPlayback = PlayingTrack()
        environment.scenePhase = .active
        let path = IndexPath(item: 0, section: 0)

        func update(indicatorsActive: Bool) {
            environment.songPlaybackIndicatorsActive = indicatorsActive
            controller.update(.init(songs: [song], title: "Playlist", showsAddMusicRow: false,
                                    pageColor: .systemBackground, scheme: .light, onPlaySong: { _, _ in }),
                              environment: environment)
            controller.view.layoutIfNeeded()
        }

        func indicator(in view: UIView) -> SpectrumBarsView? {
            if let indicator = view as? SpectrumBarsView { return indicator }
            return view.subviews.lazy.compactMap { indicator(in: $0) }.first
        }

        update(indicatorsActive: true)
        let cell = try XCTUnwrap(controller.collectionView.cellForItem(at: path))
        let spectrum = try XCTUnwrap(indicator(in: cell))
        XCTAssertTrue(spectrum.hasActiveDisplayLink)

        song.isFavorite = true
        update(indicatorsActive: false)
        XCTAssertTrue(controller.collectionView.cellForItem(at: path) === cell)
        XCTAssertEqual(cell.accessibilityLabel, CollectionTrackUI.songAccessibilityLabel(for: song))
        XCTAssertFalse(spectrum.hasActiveDisplayLink)

        song.isFavorite = false
        update(indicatorsActive: true)
        XCTAssertTrue(controller.collectionView.cellForItem(at: path) === cell)
        XCTAssertEqual(cell.accessibilityLabel, CollectionTrackUI.songAccessibilityLabel(for: song))
        XCTAssertTrue(spectrum.hasActiveDisplayLink)
        XCTAssertTrue(environment.songRowPlayback?.isPlaying == true)
    }

    @MainActor func testPlaylistDetailStopsSpectrumDisplayLinkWhenIndicatorsBecomeInactiveThroughSwiftUIEnvironment() async throws {
        let library = SummaryPlaylistSource()
        let playback = PlayingTrack(songID: library.tracks.first?.id)
        func makeRoot(active: Bool) -> AnyView {
            AnyView(
                PlaylistDetailView(
                    playlistID: library.item.id,
                    library: library,
                    songs: library.tracks,
                    loadsOnlineDetailOnAppearance: false
                )
                .environment(\.songRowPlayback, playback)
                .environment(\.scenePhase, .active)
                .environment(\.songPlaybackIndicatorsActive, active)
            )
        }
        let host = UIHostingController(rootView: makeRoot(active: true))
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 393, height: 1_000)) as! UIWindow
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func findSpectrum(in view: UIView) -> SpectrumBarsView? {
            if let s = view as? SpectrumBarsView, s.hasActiveDisplayLink { return s }
            for sub in view.subviews {
                if let found = findSpectrum(in: sub) { return found }
            }
            return nil
        }

        let deadline = ContinuousClock.now + .seconds(2)
        var activeSpectrum: SpectrumBarsView?
        while activeSpectrum == nil && ContinuousClock.now < deadline {
            window.layoutIfNeeded()
            host.view.layoutIfNeeded()
            activeSpectrum = findSpectrum(in: host.view)
            if activeSpectrum == nil { try await Task.sleep(for: .milliseconds(15)) }
        }
        let spectrum = try XCTUnwrap(activeSpectrum, "Expected active SpectrumBarsView while playing")
        XCTAssertTrue(spectrum.hasActiveDisplayLink)

        // Flip only the SwiftUI environment flag (same as PlayerPopup opening full-screen player).
        host.rootView = makeRoot(active: false)
        let stopDeadline = ContinuousClock.now + .seconds(2)
        while spectrum.hasActiveDisplayLink && ContinuousClock.now < stopDeadline {
            window.layoutIfNeeded()
            host.view.layoutIfNeeded()
            if spectrum.hasActiveDisplayLink { try await Task.sleep(for: .milliseconds(15)) }
        }
        XCTAssertFalse(spectrum.hasActiveDisplayLink, "Spectrum displayLink must stop when songPlaybackIndicatorsActive becomes false")

        // Flip back to true (closing full-screen player) and confirm it resumes cleanly.
        host.rootView = makeRoot(active: true)
        let resumeDeadline = ContinuousClock.now + .seconds(2)
        while !spectrum.hasActiveDisplayLink && ContinuousClock.now < resumeDeadline {
            window.layoutIfNeeded()
            host.view.layoutIfNeeded()
            if !spectrum.hasActiveDisplayLink { try await Task.sleep(for: .milliseconds(15)) }
        }
        XCTAssertTrue(spectrum.hasActiveDisplayLink, "Spectrum displayLink must resume when songPlaybackIndicatorsActive becomes true")
    }

    @MainActor func testPlaylistDetailUpdatesOnlyFooterWhenSummaryChanges() async throws {
        let library = SummaryPlaylistSource()
        let host = UIHostingController(rootView: PlaylistDetailView(
            playlistID: library.item.id, library: library, songs: library.tracks,
            loadsOnlineDetailOnAppearance: false))
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 393, height: 1_000)) as! UIWindow
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func findCollection(in view: UIView) -> UICollectionView? {
            (view as? UICollectionView) ?? view.subviews.lazy.compactMap { findCollection(in: $0) }.first
        }

        func waitFor<Value>(_ message: String, _ condition: () -> Value?) async throws -> Value {
            let deadline = ContinuousClock.now + .seconds(2)
            repeat {
                window.layoutIfNeeded()
                host.view.layoutIfNeeded()
                if let value = condition() { return value }
                try await Task.sleep(for: .milliseconds(10))
            } while ContinuousClock.now < deadline
            return try XCTUnwrap(condition(), message)
        }

        let firstPath = IndexPath(item: 1, section: 0)
        let secondPath = IndexPath(item: 2, section: 0)
        let footerPath = IndexPath(item: 3, section: 0)
        let collection = try await waitFor("Playlist list is installed") { findCollection(in: host.view) }
        let first = try await waitFor("First track is visible") { collection.cellForItem(at: firstPath) }
        let second = try await waitFor("Second track is visible") { collection.cellForItem(at: secondPath) }
        _ = try await waitFor("Initial footer is visible") { collection.cellForItem(at: footerPath) }
        let marker = UIListContentConfiguration.cell()

        func markFooter() throws {
            let footer = try XCTUnwrap(collection.cellForItem(at: footerPath))
            footer.contentConfiguration = nil
            footer.contentConfiguration = marker
        }

        let changes: [(String, () -> Void)] = [
            ("New server total", { library.onlineTrackCounts[library.item.id] = 4 }),
            ("Completed pagination", { library.onlineHasMore.removeAll() }),
            ("New duration in minutes", { library.tracks[0].duration = 120 })
        ]
        for (message, change) in changes {
            try markFooter()
            change()
            _ = try await waitFor(message) { () -> UICollectionViewCell? in
                guard let current = collection.cellForItem(at: footerPath),
                      let configuration = current.contentConfiguration,
                      !(configuration is UIListContentConfiguration) else { return nil }
                return current
            }
            XCTAssertEqual(collection.numberOfItems(inSection: 0), 4)
            XCTAssertTrue(collection.cellForItem(at: firstPath) === first)
            XCTAssertTrue(collection.cellForItem(at: secondPath) === second)
        }

        try markFooter()
        library.tracks[0].isFavorite = true
        let expected = CollectionTrackUI.songAccessibilityLabel(for: library.tracks[0])
        _ = try await waitFor("Track reconfigures when favorite status changes") {
            first.accessibilityLabel == expected ? first : nil
        }
        XCTAssertTrue(collection.cellForItem(at: footerPath)?.contentConfiguration is UIListContentConfiguration)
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

    @MainActor func testSongsListArtistSortOrdersAlphabeticallyAscending() {
        let songs = [
            ("b", "Song B", "Beta"),
            ("n", "Song N", "123 Band"),
            ("a", "Song A", "Alpha"),
        ].map { id, title, artist in
            LibrarySongItem(id: id, title: title, artist: artist, album: "Album", albumArtist: artist,
                            trackNumber: 1, artwork: .missing, displaySource: .init())
        }
        let result = SongsListView.ProjectionInput(songs: songs, query: "", filter: .all, sort: .artist).calculate()
        XCTAssertEqual(result.sections.map(\.letter), ["A", "B", "#"])
        XCTAssertEqual(result.ordered.map(\.id), ["a", "b", "n"])
    }

    @MainActor func testPlaylistTracksControllerForwardsCollectionPagePaletteToArtworkHeaders() async throws {
        struct PaletteProbe: View {
            @Environment(\.collectionPagePalette) var palette
            let onRead: (CollectionPagePalette?) -> Void
            var body: some View {
                Color.clear
                    .frame(height: 44)
                    .onChange(of: palette, initial: true) { _, value in onRead(value) }
            }
        }

        let expected = CollectionPagePalette(background: UIColor(red: 0.85, green: 0.25, blue: 0.45, alpha: 1), isDark: true)
        var observed: CollectionPagePalette?
        let controller = PlaylistTracksController()
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 393, height: 820)) as! UIWindow
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        var environment = EnvironmentValues()
        environment.collectionPagePalette = expected
        controller.update(
            .init(songs: [], title: "Playlist",
                  header: AnyView(PaletteProbe { observed = $0 }),
                  showsAddMusicRow: false, pageColor: expected.background, scheme: .dark,
                  rowStyle: .artwork, onPlaySong: { _, _ in }),
            environment: environment
        )
        for _ in 0..<5 {
            window.layoutIfNeeded()
            controller.view.layoutIfNeeded()
            if observed == expected { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(observed, expected)
    }
}

@MainActor @Observable private final class SummaryPlaylistSource: FrontAMPlaylistSource {
    let item = LibraryPlaylistItem(id: "summary", title: "Summary", artwork: .missing, sourceOwnerID: "owner")
    var tracks = (1...2).map {
        LibrarySongItem(id: "track-\($0)", title: "Track \($0)", artist: "Artist", album: "Album",
                        albumArtist: "Artist", trackNumber: $0, artwork: .missing, duration: 60,
                        displaySource: .init())
    }
    var onlineHasMore: Set<String> = ["summary"]
    var onlineTrackCounts = ["summary": 3]
    var playlists: [LibraryPlaylistItem] { [item] }
    let folders: [PlaylistFolder] = []
    let placement: [String: String] = [:]
    let recentMove: FrontAMRecentPlaylistMove? = nil
    var pendingDeletion: LibraryPlaylistItem?
    var pendingMove: LibraryPlaylistItem?
    var pendingEdit: LibraryPlaylistItem?
    var pendingAddition: FrontAMPendingPlaylistAddition?
    let onlineErrors: [String: String] = [:]
    let onlineStatus: String? = nil
    let isRefreshingOnline = false
    let loadOnlinePlaylist: (@MainActor (String) async -> Void)? = nil
    let loadMoreOnlinePlaylist: (@MainActor (String) async -> Void)? = nil
    let retryOnline: (@MainActor () async -> Void)? = nil

    func isAwaitingInitialOnlineDetail(for item: LibraryPlaylistItem) -> Bool { false }
    func prepareCompleteCollection(_ id: String) async -> Bool { id == item.id && !onlineHasMore.contains(id) }
    func playlist(_ id: String) -> LibraryPlaylistItem? { id == item.id ? item : nil }
    func songs(in id: String) -> [LibrarySongItem] { id == item.id ? tracks : [] }
    func addSongs(_ songs: [LibrarySongItem], to id: String) -> Int { 0 }
    func displayArtwork(of playlist: LibraryPlaylistItem) -> Artwork { playlist.artwork }
    func removeSong(_ songID: String, from id: String) {}
    func savePlaylist(_ id: String, title: String, description: String, showsOnProfile: Bool, artwork: Artwork, songs: [LibrarySongItem]) {}
    func toggleFavorite(_ id: String) {}
    func togglePin(_ id: String) {}
    func folder(_ id: String) -> PlaylistFolder? { nil }
    func folders(in parentID: String?) -> [PlaylistFolder] { [] }
    func playlists(in folderID: String?) -> [LibraryPlaylistItem] { playlists }
    func folderID(of playlistID: String) -> String? { nil }
    func createPlaylist(named name: String, artwork: Artwork, in folderID: String?) -> LibraryPlaylistItem? { nil }
    func createFolder(named name: String, in parentID: String?) -> PlaylistFolder { .init(id: name, name: name, parentID: parentID) }
    func move(playlistID: String, to folderID: String?) {}
    func move(folderID: String, to parentID: String?) {}
    func consumeRecentMove(_ move: FrontAMRecentPlaylistMove) -> PlaylistFolder? { nil }
    func canDelete(_ playlistID: String) -> Bool { false }
    func canCollectPreview(_ item: LibraryPlaylistItem) -> Bool { false }
    func canUnsubscribe(_ playlistID: String) -> Bool { false }
    func deletePlaylist(_ id: String) {}
    func deleteFolder(_ id: String) {}
    func renameFolder(_ id: String, to name: String) {}
    func isDescendant(_ id: String, of ancestorID: String) -> Bool { false }
}

@MainActor private final class PlayingTrack: FrontAMTrackPlayback {
    let currentSongID: String?
    let isPlaying = true
    let isLoading = false
    let playbackSourceTitle: String? = nil
    let playbackSpectrum: (any FrontAMSpectrumSource)? = nil

    init(songID: String? = "current") {
        self.currentSongID = songID
    }

    func spectrumLevels() -> [Float] { [] }
}
