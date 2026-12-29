import FrontAMCore
import PhotosUI
import SwiftUI

public struct NewPlaylistView: View {
    public let library: any FrontAMPlaylistSource
    public var folderID: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var title = ""
    @State private var coverSelection = PlaylistCoverSelection()
    @State private var showsDiscard = false
    public var initialSongs: [LibrarySongItem] = []
    public var didCreate: ((String, Int) -> Void)?
    @State private var isPublic = false
    @State private var createdID: String?
    @State private var creationUnconfirmed = false
    @State private var confirmedCreation = false
    @State private var savedCover = false
    @State private var showsLogin = false
    @State private var submission = PlaylistSubmission()
    @Environment(\.playlistSignInPage) private var signInPage
    @FocusState private var isTitleFocused: Bool

    private var canCreate: Bool {
        !creationUnconfirmed && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !coverSelection.isLoading
    }

    private var hasChanges: Bool {
        isPublic || PlaylistDraftSnapshot().hasChanges(title: title, hasCoverChange: coverSelection.image != nil)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    PlaylistFormCover(selection: coverSelection, accessibilityLabel: pageText("添加播放列表封面"), bottomSpacing: 64,
                                      resetTitle: coverSelection.image != nil ? pageText("恢复默认封面") : nil,
                                      onReset: coverSelection.image != nil ? { coverSelection.image = nil } : nil)
                        .disabled(createdID != nil)

                    TextField(pageText("播放列表标题"), text: $title)
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .focused($isTitleFocused)
                        .submitLabel(.done)
                        .disabled(createdID != nil)
                        .onSubmit { isTitleFocused = false }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    Divider()
                    Toggle(pageText("在个人资料页和搜索中显示"), isOn: $isPublic)
                        .font(.subheadline)
                        .tint(.green)
                        .frame(minHeight: 40)
                        .disabled(library.accountWriter == nil || createdID != nil)
                }
                .padding(.horizontal, 20)
            }
            .background(Color(.systemBackground))
            .navigationTitle(pageText("新建播放列表"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(pageText("取消"), systemImage: "xmark", action: requestDismiss)
                        .tint(.primary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if let writer = library.accountWriter, !writer.isSignedInForPlaylists, signInPage != nil {
                            showsLogin = true
                        } else {
                            submission.perform { try await submit() }
                        }
                    } label: {
                        Image(systemName: "checkmark")
                            .foregroundStyle(canCreate ? Color.white : Color(.secondaryLabel))
                    }
                    .accessibilityLabel(pageText("创建"))
                    .buttonStyle(.glassProminent)
                    .tint(canCreate ? Color.accentColor : Color(.systemGray4))
                    .disabled(!canCreate)
                }
            }
            .playlistSubmission(submission)
            .sheet(isPresented: $showsLogin) {
                signInPage?().preferredColorScheme(colorScheme)
            }
            .task {
                // Wait for the sheet presentation transition to settle so iPadOS does not reject first responder.
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled, createdID == nil else { return }
                isTitleFocused = true
            }
            .modifier(PlaylistCoverPicker(selection: coverSelection))
            .interactiveDismissDisabled(hasChanges || submission.busy)
            .onSheetDismissAttempt(requestDismiss)
            .alert("", isPresented: $showsDiscard) {
                Button(pageText("放弃更改"), role: .destructive, action: close)
                Button(pageText("取消"), role: .cancel) {}
            } message: {
                Text(pageText("确定要放弃更改吗？"))
            }
        }
    }

    static func create(unconfirmed: Binding<Bool>, using write: () async throws -> String) async throws -> String {
        guard !unconfirmed.wrappedValue else { throw UnconfirmedPlaylistCreation() }
        do { return try await write() }
        catch let error as UnconfirmedPlaylistCreation {
            unconfirmed.wrappedValue = true
            throw error
        }
    }

    private func submit() async throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let writer = library.accountWriter {
            let id: String
            if let createdID { id = createdID }
            else {
                id = try await Self.create(unconfirmed: $creationUnconfirmed) {
                    try await writer.createAccountPlaylist(title: name, isPublic: isPublic, folderID: folderID)
                }
                createdID = id
            }
            if !confirmedCreation {
                try await writer.apply(.confirmCreation(isPublic: isPublic), to: id)
                confirmedCreation = true
            }
            if !savedCover, let image = coverSelection.image {
                do {
                    let data = try await PlaylistCoverSelection.encodeJPEG(image)
                    try Task.checkCancellation()
                    try await writer.apply(.coverJPEG(data), to: id)
                    savedCover = true
                } catch is CancellationError { throw CancellationError() }
                catch {
                    throw NSError(domain: "Playlist", code: 1, userInfo: [NSLocalizedDescriptionKey: pageText("歌单已创建，封面未保存。") + error.localizedDescription])
                }
            }
            var count = 0
            if !initialSongs.isEmpty {
                do { count = try await writer.apply(.add(initialSongs), to: id, draft: submission.draft) }
                catch { throw NSError(domain: "Playlist", code: 2, userInfo: [NSLocalizedDescriptionKey: pageText("歌单已创建，添加歌曲未完成。") + error.localizedDescription]) }
            }
            dismiss()
            didCreate?(id, count)
        } else {
            let artwork = coverSelection.image.map { Artwork.image(Image(uiImage: $0)) } ?? .playlist
            if let item = library.createPlaylist(named: name, artwork: artwork, in: folderID) {
                let count = library.addSongs(initialSongs, to: item.id)
                dismiss()
                didCreate?(item.id, count)
            }
        }
    }

    private func requestDismiss() {
        guard !submission.busy else { return }
        if hasChanges && createdID == nil && !creationUnconfirmed { showsDiscard = true } else { close() }
    }

    private func close() {
        coverSelection.cancelPendingLoad()
        dismiss()
    }

    public init(library: any FrontAMPlaylistSource,
                folderID: String? = nil, initialSongs: [LibrarySongItem] = [], didCreate: ((String, Int) -> Void)? = nil) {
        self.library = library
        self.folderID = folderID
        self.initialSongs = initialSongs
        self.didCreate = didCreate
    }
}
