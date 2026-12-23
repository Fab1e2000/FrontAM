import FrontAMCore
import SwiftUI

public enum DetailSort: String, CaseIterable, Identifiable, Sendable {
    case order = "播放列表顺序", title = "标题", artist = "艺人", album = "专辑"
    public var id: Self { self }
    public var title: String { pageText(.init(stringLiteral: rawValue)) }
}

public struct DetailSortMenu: View {
    @Binding public var sort: DetailSort

    public init(sort: Binding<DetailSort>) {
        self._sort = sort
    }

    public var body: some View {
        Menu(pageText("排序方式"), systemImage: "arrow.up.arrow.down") {
            Picker(pageText("排序方式"), selection: $sort) {
                ForEach(DetailSort.allCases) { value in Text(value.title).tag(value) }
            }
        }
    }
}

public struct TrackFilterProjectionInput: Equatable {
    public let tracks: [LibrarySongItem]
    public let query: String
    public let sort: DetailSort
    public var followsPlaylistOrder: Bool { query.isEmpty && sort == .order }

    public init(tracks: [LibrarySongItem], query: String, sort: DetailSort = .order) {
        self.tracks = tracks
        self.query = query
        self.sort = sort
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.query == rhs.query && lhs.sort == rhs.sort && lhs.tracks.matchesTrackProjection(rhs.tracks)
    }

    public func calculate() -> TrackFilterProjectionResult {
        TrackFilterProjection.calculateSync(self)
    }
}

struct PlaylistTrackPosition: Hashable {
    let songID: String
    let occurrence: Int

    static func positions(for songs: [LibrarySongItem]) -> [Self] {
        var counts: [String: Int] = [:]
        return songs.map { song in
            let occurrence = counts[song.id, default: 0]
            counts[song.id] = occurrence + 1
            return Self(songID: song.id, occurrence: occurrence)
        }
    }
}

public struct TrackFilterProjectionResult {
    public let tracks: [LibrarySongItem]
    public let totalDuration: Int

    let sourceIndices: [Int]
    let sourcePositions: [PlaylistTrackPosition]
    let rowPositions: [PlaylistTrackPosition]
    let sourceSongIDs: [String]

    init(input: [LibrarySongItem], indices: [Int]? = nil, totalDuration: Int) {
        self.totalDuration = totalDuration
        let sourcePositions = PlaylistTrackPosition.positions(for: input)
        self.sourcePositions = sourcePositions
        if let indices {
            tracks = indices.map { input[$0] }
            sourceIndices = indices
            rowPositions = indices.map { sourcePositions[$0] }
        } else {
            tracks = input
            sourceIndices = Array(input.indices)
            rowPositions = sourcePositions
        }
        sourceSongIDs = input.map(\.id)
    }

    public static var empty: Self { Self(input: [], totalDuration: 0) }
}

public enum TrackFilterProjection {
    public static let fastPathThreshold = 120

    private struct Entry: Sendable {
        let index: Int
        let title: String
        let artist: String
        let album: String
        let duration: Int
    }

    private struct IndexedResult: Sendable {
        let indices: [Int]
        let totalDuration: Int
    }

    public static func fastPath(_ input: TrackFilterProjectionInput) -> TrackFilterProjectionResult? {
        guard input.followsPlaylistOrder || input.tracks.count <= fastPathThreshold else { return nil }
        return calculateSync(input)
    }

    public static func calculateSync(_ input: TrackFilterProjectionInput) -> TrackFilterProjectionResult {
        if input.followsPlaylistOrder {
            return TrackFilterProjectionResult(
                input: input.tracks,
                totalDuration: input.tracks.reduce(0) { $0 + $1.duration }
            )
        }
        let matching = input.tracks.indices.filter { index in
            let song = input.tracks[index]
            return input.query.isEmpty || song.title.localizedStandardContains(input.query)
                || song.artist.localizedStandardContains(input.query)
                || song.album.localizedStandardContains(input.query)
        }
        let ordered: [Int]
        switch input.sort {
        case .order: ordered = matching
        case .title: ordered = matching.sorted(byName: { input.tracks[$0].title })
        case .artist: ordered = matching.sorted(byName: { input.tracks[$0].artist })
        case .album: ordered = matching.sorted(byName: { input.tracks[$0].album })
        }
        return TrackFilterProjectionResult(
            input: input.tracks, indices: ordered,
            totalDuration: input.tracks.reduce(0) { $0 + $1.duration }
        )
    }

    @MainActor
    public static func update(
        _ projection: AsyncListProjection<TrackFilterProjectionInput, TrackFilterProjectionResult>,
        for input: TrackFilterProjectionInput
    ) async {
        guard !input.followsPlaylistOrder, input.tracks.count > fastPathThreshold else { return }
        await projection.computeIfNeeded(for: input) { await result(for: input) }
    }

    @MainActor
    public static func result(for input: TrackFilterProjectionInput) async -> TrackFilterProjectionResult? {
        guard !Task.isCancelled else { return nil }
        if let immediate = fastPath(input) { return immediate }

        let entries = input.tracks.enumerated().map { index, track in
            Entry(index: index, title: track.title, artist: track.artist,
                  album: track.album, duration: track.duration)
        }
        guard let result = await computeIndices(entries: entries, query: input.query, sort: input.sort),
              !Task.isCancelled else { return nil }
        return TrackFilterProjectionResult(
            input: input.tracks, indices: result.indices,
            totalDuration: result.totalDuration
        )
    }

    @concurrent
    private static func computeIndices(
        entries: [Entry],
        query: String,
        sort: DetailSort
    ) async -> IndexedResult? {
        var filtered: [Entry] = []
        var totalDuration = 0
        for entry in entries {
            guard !Task.isCancelled else { return nil }
            totalDuration += entry.duration
            if query.isEmpty || entry.title.localizedStandardContains(query)
                || entry.artist.localizedStandardContains(query) || entry.album.localizedStandardContains(query) {
                filtered.append(entry)
            }
        }
        let ordered: [Entry]
        switch sort {
        case .order: ordered = filtered
        case .title: ordered = filtered.sorted(byName: \.title)
        case .artist: ordered = filtered.sorted(byName: \.artist)
        case .album: ordered = filtered.sorted(byName: \.album)
        }
        guard !Task.isCancelled else { return nil }
        return IndexedResult(indices: ordered.map(\.index), totalDuration: totalDuration)
    }
}

@MainActor public enum CollectionBackdropResolver {
    public static func resolve(artwork: Artwork, loadArtwork: ArtworkLoadAction) async -> AlbumArtworkBackdrop? {
        if let cached = loadArtwork.provider.cachedBackdrop(for: artwork) { return cached }
        switch artwork {
        case .file(let url):
            return await loadArtwork.provider.loadBackdrop(for: url)
        case .deferred(let id, _):
            if let resolved = loadArtwork.provider.resolvedURL(for: id) {
                return await loadArtwork.provider.loadBackdrop(for: resolved)
            }
            guard let url = await loadArtwork.resolve?(id), !Task.isCancelled else { return nil }
            loadArtwork.provider.registerResolvedArtwork(id, url: url)
            return await loadArtwork.provider.loadBackdrop(for: url)
        case .image(let image):
            let renderer = ImageRenderer(content: image.resizable().scaledToFill().frame(width: 128, height: 128).clipped())
            guard let cgImage = renderer.cgImage else { return nil }
            return await Task.detached(priority: .utility) {
                AlbumArtworkBackdrop.extract(from: cgImage)
            }.value
        default:
            return nil
        }
    }
}
