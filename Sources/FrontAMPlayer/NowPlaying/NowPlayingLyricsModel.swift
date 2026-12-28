import Foundation
import Observation

@MainActor @Observable final class NowPlayingLyricsModel {
    struct LoadKey: Equatable {
        let trackID: String
        let library: ObjectIdentifier
        let libraryRevision: Int
        let refreshRevision: Int
    }

    private(set) var lyrics: PlayerLyrics?
    private(set) var error: String?
    private(set) var revision = 0
    enum Availability: Equatable {
        case loading, available, empty, failed

        var canOpenPage: Bool { self == .available || self == .failed }
    }

    private var currentTrackID: String?
    private var loadGeneration = 0
    private var availability: Availability = .loading
    @ObservationIgnored private var resolvedKey: LoadKey?
    func availability(for trackID: String?) -> Availability {
        guard let trackID, currentTrackID == trackID else { return .loading }
        return availability
    }

    func load(key: LoadKey, library: PlayerLyricsSource) async {
        guard !Task.isCancelled, resolvedKey != key else { return }
        await load(trackID: key.trackID, key: key) {
            try await library.load(trackID: key.trackID)
        }
    }

    func load(trackID: String, key: LoadKey? = nil, resolve: () async throws -> PlayerLyrics) async {
        guard !Task.isCancelled else { return }
        loadGeneration += 1
        let generation = loadGeneration
        resolvedKey = nil
        currentTrackID = trackID
        availability = .loading
        lyrics = nil
        error = nil
        do {
            let result = try await resolve()
            try Task.checkCancellation()
            guard generation == loadGeneration else { return }
            lyrics = result
            availability = result.hasDisplayableText ? .available : .empty
            resolvedKey = key
        } catch is CancellationError { }
        catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            self.error = error.localizedDescription
            availability = .failed
        }
    }

    func retry(trackID: String) {
        guard availability(for: trackID) == .failed else { return }
        revision += 1
    }
}
