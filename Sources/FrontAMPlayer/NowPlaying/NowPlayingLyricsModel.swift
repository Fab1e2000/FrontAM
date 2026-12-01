import Foundation
import Observation

@MainActor @Observable final class NowPlayingLyricsModel {
    struct LoadKey: Equatable {
        let trackID: String
        let library: ObjectIdentifier
        let libraryRevision: Int
        let importRevision: Int
    }

    private(set) var lyrics: PlayerLyrics?
    private(set) var error: String?
    private(set) var revision = 0
    enum Availability: Equatable {
        case loading, available, empty, failed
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
            let hasText: Bool
            if result.isTimed {
                let credits = LyricsCreditFilter.creditLineIndices(in: result.lines)
                hasText = result.lines.enumerated().contains { index, line in
                    !credits.contains(index) && !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
            } else {
                hasText = !result.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            availability = hasText ? .available : .empty
            resolvedKey = key
        } catch is CancellationError { }
        catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            self.error = error.localizedDescription
            availability = .failed
        }
    }
    func importFile(_ url: URL, trackID: String, reader: PlayerLyricsSource) async {
        do {
            try await reader.importFile(url, trackID: trackID)
            if currentTrackID == trackID { revision += 1 }
        }
        catch { if currentTrackID == trackID { self.error = error.localizedDescription } }
    }
}
