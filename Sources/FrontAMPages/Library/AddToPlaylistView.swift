import FrontAMCore
import SwiftUI

extension View {
    public func addToPlaylistSheet(_ library: any FrontAMPlaylistSource, toasts: LibraryToastCenter,
                                   colorScheme: ColorScheme? = nil) -> some View {
        modifier(AddToPlaylistSheet(library: library, toasts: toasts, colorScheme: colorScheme))
    }
}

private struct AddToPlaylistSheet: ViewModifier {
    let library: any FrontAMPlaylistSource
    let toasts: LibraryToastCenter
    let colorScheme: ColorScheme?
    @State private var pendingToast: LibraryToast?

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { library.pendingAddition }, set: { library.pendingAddition = $0 }), onDismiss: {
            if let toast = pendingToast { toasts.show(toast) }
            pendingToast = nil
        }) { addition in
            AddToPlaylistView(library: library, songs: addition.songs) { pendingToast = $0 }
                .presentationDetents([.large])
                .preferredColorScheme(colorScheme)
        }
    }
}

public struct AddToPlaylistView: View {
    public let library: any FrontAMPlaylistSource
    public let songs: [LibrarySongItem]
    public let added: (LibraryToast) -> Void
    @State private var draft = AccountPlaylistDraft()
    @State private var sort = PlaylistSort.type
    @State private var selection: Set<String>?

    public var body: some View {
        NavigationStack {
            AddToPlaylistList(library: library, songs: songs, added: added, draft: draft, folderID: nil,
                              sort: $sort, selection: $selection)
                .navigationDestination(for: String.self) { folderID in
                    AddToPlaylistList(library: library, songs: songs, added: added, draft: draft, folderID: folderID,
                                      sort: $sort, selection: $selection)
                }
        }
    }
}

private struct AddToPlaylistList: View {
    let library: any FrontAMPlaylistSource
    let songs: [LibrarySongItem]
    let added: (LibraryToast) -> Void
    let draft: AccountPlaylistDraft
    let folderID: String?
    @Binding var sort: PlaylistSort
    @Binding var selection: Set<String>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var submission = PlaylistSubmission()
    @State private var query = ""
    @State private var isCreatingPlaylist = false
    @State private var isNamingFolder = false

    private var recent: [LibraryPlaylistItem] {
        Array(library.playlists.filter { !$0.isSystem && $0.canEditTracks && ($0.lastPlayedAt != nil || $0.lastPlayedOrder > 0) }
            .map(PlaylistEntry.playlist).sorted(by: .lastPlayed).prefix(3).compactMap {
                if case .playlist(let item) = $0 { return item }
                return nil
            })
    }

    private var entries: [PlaylistEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            let scope = folderID == nil ? library.playlists : library.playlists(in: folderID)
            return scope.filter { !$0.isSystem && $0.canEditTracks && $0.title.localizedStandardContains(trimmed) }
                .map(PlaylistEntry.playlist).sorted(by: sort)
        }
        let folders = library.folders(in: folderID).map { PlaylistEntry.folder($0, playlists: library.playlists(in: $0.id).filter { $0.canEditTracks && !$0.isSystem }) }
        let playlists = library.playlists(in: folderID).filter { !$0.isSystem && $0.canEditTracks }.map(PlaylistEntry.playlist)
        return (folders + playlists).sorted(by: sort)
    }

    private var title: String {
        guard let selection else { return folderID.flatMap { library.folder($0)?.name } ?? pageText("添加到播放列表") }
        return selection.isEmpty ? pageText("添加到…") : pageText("添加到\(selection.count)个播放列表")
    }

    var body: some View {
        List {
            if folderID == nil, query.isEmpty, !recent.isEmpty {
                header(pageText("最近播放"))
                ForEach(recent) { row(.playlist($0)) }
            }
            if query.isEmpty { header(pageText("所有播放列表")) }
            ForEach(entries) { row($0) }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: folderID == nil ? pageText("在播放列表中查找") : pageText("在文件夹中查找"))
        .searchDictationBehavior(.inline(activation: .onLook))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if folderID == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button(pageText("关闭"), systemImage: "xmark", role: .close) { dismiss() }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let selection {
                    Button(pageText("添加"), systemImage: "checkmark", role: .confirm) { addToSelection(selection) }
                        .disabled(selection.isEmpty)
                } else {
                    Menu {
                        Picker(pageText("排序方式"), selection: $sort) {
                            ForEach(PlaylistSort.options) { Text($0.title).tag($0.sort) }
                        }
                    } label: {
                        Label(pageText("排序方式"), systemImage: "arrow.up.arrow.down")
                    }
                }
            }
            if selection == nil {
                ToolbarItem(placement: .bottomBar) {
                    Menu(pageText("新建"), systemImage: "plus") {
                        Button(pageText("新建文件夹"), systemImage: "folder.badge.plus") {
                            isNamingFolder = true
                        }
                        Button(pageText("新建播放列表"), systemImage: "text.badge.plus") { isCreatingPlaylist = true }
                    }
                }
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                if selection == nil {
                    Button(pageText("选择"), systemImage: "checklist") { withAnimation { selection = [] } }
                } else {
                    Button(pageText("取消选择"), systemImage: "xmark") { withAnimation { selection = nil } }
                }
            }
        }
        .playlistSubmission(submission)
        .interactiveDismissDisabled(submission.busy)
        .sheet(isPresented: $isCreatingPlaylist) {
            NewPlaylistView(library: library, folderID: folderID, initialSongs: songs) { id, count in
                if let item = library.playlist(id) {
                    added(.addedToPlaylist(count: count, title: item.title, artwork: library.displayArtwork(of: item), playlistID: id))
                }
                library.pendingAddition = nil
            }
            .preferredColorScheme(colorScheme)
        }
        .createFolderAlert(isPresented: $isNamingFolder) { name in
            library.createFolder(named: name, in: folderID)
        }
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.bold))
            .accessibilityAddTraits(.isHeader)
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 8, trailing: 16))
            .listRowSeparator(.hidden)
    }

    private func row(_ entry: PlaylistEntry) -> some View {
        let isSelected = if case .playlist(let playlist) = entry { selection?.contains(playlist.id) == true } else { false }
        return rowContent(entry)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(isSelected ? Color(.systemGray4) : nil)
    }

    @ViewBuilder private func rowContent(_ entry: PlaylistEntry) -> some View {
        switch entry {
        case .folder(let folder, _):
            NavigationLink(value: folder.id) { label(entry) }
                .disabled(selection != nil)
        case .playlist(let playlist):
            Button {
                if var current = selection {
                    if current.remove(playlist.id) == nil { current.insert(playlist.id) }
                    selection = current
                } else {
                    submission.perform {
                        let count = try await library.insertTracks(songs, into: playlist.id, draft: draft)
                        added(.addedToPlaylist(count: count, title: playlist.title,
                                               artwork: library.displayArtwork(of: playlist), playlistID: playlist.id))
                        library.pendingAddition = nil
                    }
                }
            } label: {
                label(entry)
            }
            .foregroundStyle(.primary)
        }
    }

    private func label(_ entry: PlaylistEntry) -> some View {
        let separatorInset: CGFloat = selection != nil && !entry.isFolder ? 102 : 60
        return HStack(spacing: 12) {
            if let selection {
                switch entry {
                case .playlist(let playlist):
                    SelectionMark(isSelected: selection.contains(playlist.id))
                case .folder:
                    EmptyView()
                }
            }
            ArtworkView(artwork: artwork(entry), cornerRadius: 6)
                .frame(width: 48)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title).font(.body)
                if let note = containedNote(entry) {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
        }
        .frame(minHeight: 48)
        .alignmentGuide(.listRowSeparatorLeading) { dimensions in
            dimensions[.leading] + separatorInset
        }
    }

    private func containedNote(_ entry: PlaylistEntry) -> String? {
        guard case .playlist(let playlist) = entry else { return nil }
        let existing = Set(library.songs(in: playlist.id).map(\.id))
        let count = songs.filter { existing.contains($0.id) }.count
        if count == 0 { return nil }
        return count == songs.count ? pageText("歌曲已在播放列表中") : pageText("\(count)首歌曲已在播放列表中")
    }

    private func addToSelection(_ ids: Set<String>) {
        let targets = library.playlists.filter { ids.contains($0.id) && !$0.isSystem && $0.canEditTracks }
        submission.perform {
            var count = 0
            for target in targets {
                count += try await library.insertTracks(songs, into: target.id, draft: draft)
                selection?.remove(target.id)
            }
            added(.addedToPlaylists(count: count, playlistCount: targets.count))
            library.pendingAddition = nil
        }
    }
}

private struct SelectionMark: View {
    let isSelected: Bool

    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title2)
            .symbolRenderingMode(.palette)
            .foregroundStyle(isSelected ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(.tertiary),
                             isSelected ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .frame(width: 30)
            .accessibilityLabel(isSelected ? pageText("已选择") : pageText("未选择"))
    }
}

private extension AddToPlaylistList {
    func artwork(_ entry: PlaylistEntry) -> Artwork {
        switch entry {
        case .folder(_, let playlists): .folder(playlists.prefix(4).map(library.displayArtwork))
        case .playlist(let playlist): library.displayArtwork(of: playlist)
        }
    }
}

private extension PlaylistEntry {
    var isFolder: Bool { if case .folder = self { true } else { false } }
}
