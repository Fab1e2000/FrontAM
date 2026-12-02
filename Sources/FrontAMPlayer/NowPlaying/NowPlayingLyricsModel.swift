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
    struct ImportFailure: Equatable {
        let id: UUID
        let message: String
        let dismiss: @MainActor () -> Void

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    }

    struct Failure: Equatable {
        let read: String?
        let failedImport: ImportFailure?
    }

    private var loadError: String?
    private(set) var importError: ImportFailure?
    var error: Failure? {
        guard loadError != nil || importError != nil else { return nil }
        return Failure(read: loadError, failedImport: importError)
    }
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
        if currentTrackID != trackID { importError = nil }
        currentTrackID = trackID
        availability = .loading
        lyrics = nil
        loadError = nil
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
            loadError = error.localizedDescription
            availability = .failed
        }
    }

    func retry(trackID: String) {
        guard availability(for: trackID) == .failed else { return }
        revision += 1
    }

    func reportImportFailure(_ error: Error, trackID: String) {
        guard currentTrackID == trackID else { return }
        let id = UUID()
        importError = ImportFailure(id: id, message: error.localizedDescription) { [weak self] in
            guard self?.importError?.id == id else { return }
            self?.importError = nil
        }
    }

    func importFile(_ url: URL, trackID: String, reader: PlayerLyricsSource) async {
        let generation = loadGeneration
        if currentTrackID == trackID { importError = nil }
        do {
            try await reader.importFile(url, trackID: trackID)
            try Task.checkCancellation()
            if currentTrackID == trackID { revision += 1 }
        }
        catch is CancellationError { }
        catch {
            if !Task.isCancelled, loadGeneration == generation {
                reportImportFailure(error, trackID: trackID)
            }
        }
    }
}
