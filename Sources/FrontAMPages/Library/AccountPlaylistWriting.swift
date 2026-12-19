import FrontAMCore
import Foundation
import SwiftUI

/// The host owns account identity, persistence and remote operations.
@MainActor public protocol AccountPlaylistWriting: AnyObject {
    var accountDeletionMessage: String { get }
    var isSignedInForPlaylists: Bool { get }
    func createAccountPlaylist(title: String, isPublic: Bool, folderID: String?) async throws -> String
    func editingTracks(in id: String) async throws -> [LibrarySongItem]
    @discardableResult func apply(_ change: AccountPlaylistEdit, to id: String) async throws -> Int
    @discardableResult func apply(_ change: AccountPlaylistEdit, to id: String, draft: AccountPlaylistDraft) async throws -> Int
}

/// Identity shared by retries while the editing form is open.
public final class AccountPlaylistDraft: NSObject {}

public extension AccountPlaylistWriting {
    @discardableResult func apply(_ change: AccountPlaylistEdit, to id: String, draft: AccountPlaylistDraft) async throws -> Int {
        try await apply(change, to: id)
    }
}

/// A write may have reached the server even though its identifier was lost.
public struct UnconfirmedPlaylistCreation: LocalizedError {
    public init() {}
    public var errorDescription: String? { pageText("未能确认歌单是否已创建。请返回播放列表核对后再新建。") }
}

public enum AccountPlaylistEdit {
    case confirmCreation(isPublic: Bool)
    case title(String), description(String), coverJPEG(Data), publish, delete
    case add([LibrarySongItem]), remove(String)
    case order(original: [String], tracks: [LibrarySongItem])
}

private struct PlaylistSignInDestination {
    let build: @MainActor () -> AnyView
}

extension EnvironmentValues {
    @Entry private var playlistSignInDestination: PlaylistSignInDestination?

    public var playlistSignInPage: (@MainActor () -> AnyView)? {
        get { playlistSignInDestination?.build }
        set { playlistSignInDestination = newValue.map(PlaylistSignInDestination.init(build:)) }
    }
}

extension FrontAMPlaylistSource {
    public var accountWriter: (any AccountPlaylistWriting)? { nil }

    @discardableResult
    func insertTracks(_ tracks: [LibrarySongItem], into id: String, draft: AccountPlaylistDraft) async throws -> Int {
        if playlist(id)?.isAccountEditable == true, let accountWriter {
            return try await accountWriter.apply(.add(tracks), to: id, draft: draft)
        }
        return addSongs(tracks, to: id)
    }
}

/// Keeps a single submission active per form and leaves failed drafts open.
@MainActor @Observable
final class PlaylistSubmission {
    let draft = AccountPlaylistDraft()
    var busy = false
    var message: String?

    func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await operation() }
            catch is CancellationError { }
            catch { message = error.localizedDescription }
        }
    }
}

extension View {
    func playlistSubmission(_ submission: PlaylistSubmission, colorScheme: ColorScheme? = nil) -> some View {
        disabled(submission.busy)
            .nativeAlert(pageText("操作未完成"), message: submission.message, isPresented: Binding(
                get: { submission.message != nil },
                set: { if !$0 { submission.message = nil } }
            ), colorScheme: colorScheme, actions: [NativeAlertAction(pageText("好"))])
    }
}
