import FrontAMCore
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

public struct PlaylistDraftSnapshot: Equatable {
    public let title: String
    public let description: String
    public let songIDs: [String]

    public init(title: String = "", description: String = "", songIDs: [String] = []) {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.description = description
        self.songIDs = songIDs
    }

    public func hasChanges(title: String, description: String = "", songIDs: [String] = [], hasCoverChange: Bool = false) -> Bool {
        hasCoverChange || self != Self(title: title, description: description, songIDs: songIDs)
    }
}

extension EnvironmentValues {
    @Entry public var frontAMPlaylistEditorInitialText: (title: String, description: String)? = nil
}

@MainActor @Observable
final class PlaylistEditingDraft {
    private(set) var original: PlaylistDraftSnapshot?
    struct Row: Identifiable {
        let id = UUID()
        let song: LibrarySongItem
    }

    var rows: [Row] = []
    var tracks: [LibrarySongItem] { rows.map(\.song) }
    var isReady: Bool { original != nil }

    func load(_ id: String, from library: any FrontAMPlaylistSource,
              initialText: (title: String, description: String)?) async throws -> LibraryPlaylistItem? {
        guard !isReady, let playlist = library.playlist(id) else { return nil }
        let loadedTracks: [LibrarySongItem]
        if playlist.isAccountEditable, let writer = library.accountWriter {
            loadedTracks = try await writer.editingTracks(in: id)
        } else {
            loadedTracks = library.songs(in: id)
        }
        try Task.checkCancellation()
        guard !isReady, let loaded = library.playlist(id) else { return nil }
        rows = loadedTracks.map { Row(song: $0) }
        original = PlaylistDraftSnapshot(title: initialText?.title ?? loaded.title,
                                         description: initialText?.description ?? loaded.description,
                                         songIDs: loadedTracks.map(\.id))
        return loaded
    }

    func add(_ songs: [LibrarySongItem], prepend: Bool) {
        guard isReady else { return }
        var known = Set(tracks.map(\.id))
        let added = songs.filter { known.insert($0.id).inserted }.map { Row(song: $0) }
        if prepend { rows.insert(contentsOf: added, at: 0) }
        else { rows.append(contentsOf: added) }
    }
}

public struct PlaylistEditor: View {
    public let playlistID: String
    public let library: any FrontAMPlaylistSource
    public let availableSongs: [LibrarySongItem]
    @Environment(\.frontAMPlaylistEditorInitialText) private var initialText
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var description = ""
    @State private var showsOnProfile = true
    @State private var submission = PlaylistSubmission()
    @State private var confirmsPublish = false
    @State private var savedCover: UIImage?
    @State private var draft = PlaylistEditingDraft()
    @State private var selectedTracks: Set<UUID> = []
    @State private var loadError: String?
    @State private var loadAttempt = 0
    @State private var artwork: Artwork = .playlist
    @State private var removesCover = false
    @State private var coverSelection: PlaylistCoverSelection
    @State private var showsDiscard = false
    @State private var showsMusic = false

    public init(playlistID: String, library: any FrontAMPlaylistSource, availableSongs: [LibrarySongItem],
         coverSelection: PlaylistCoverSelection? = nil) {
        self.playlistID = playlistID
        self.library = library
        self.availableSongs = availableSongs
        _coverSelection = State(initialValue: coverSelection ?? PlaylistCoverSelection())
    }

    private var hasCoverChange: Bool {
        coverSelection.image != nil || (removesCover && artwork != .playlist)
    }

    private var hasChanges: Bool {
        draft.original?.hasChanges(title: title, description: description, songIDs: draft.tracks.map(\.id),
                                 hasCoverChange: hasCoverChange) ?? false
    }

    private var coverResetOption: (title: String, action: () -> Void)? {
        let isAccountEditable = library.playlist(playlistID)?.isAccountEditable == true
        if isAccountEditable {
            guard coverSelection.image != nil else { return nil }
            return (pageText("恢复原封面"), {
                coverSelection.image = nil
            })
        }
        guard coverSelection.image != nil || (!removesCover && artwork != .playlist) else { return nil }
        return (pageText("恢复默认封面"), {
            coverSelection.image = nil
            removesCover = true
        })
    }

    public var body: some View {
        NavigationStack {
            List(selection: $selectedTracks) {
                PlaylistEditorFields(title: $title, description: $description,
                                     artwork: removesCover ? .playlist : artwork,
                                     coverSelection: coverSelection,
                                     resetCoverTitle: coverResetOption?.title,
                                     onResetCover: coverResetOption?.action,
                                     privacy: privacyField)
                    .disabled(!draft.isReady)
                    .selectionDisabled(true)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 10, trailing: 16))
                    .listRowSeparator(.hidden)
                if let loadError, !draft.isReady {
                    ContentUnavailableView {
                        Label(pageText("暂时无法读取"), systemImage: "exclamationmark.circle")
                    } description: { Text(loadError) } actions: {
                        Button(pageText("重试")) { loadAttempt += 1 }
                    }
                    .selectionDisabled(true)
                }
                ForEach(draft.rows) { row in
                    let song = row.song
                    HStack(spacing: 8) {
                        PlaylistSongArtwork(song: song, cornerRadius: DesignTokens.Radius.songRowCover)
                            .frame(width: DesignTokens.Artwork.rowCoverSize, height: DesignTokens.Artwork.rowCoverSize)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title).font(.body)
                                .foregroundStyle(song.unavailabilityReason == nil ? .primary : .secondary)
                            Text(song.unavailabilityReason ?? song.artist).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .tag(row.id)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
                .onMove { draft.rows.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.plain)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color(.systemBackground))
            .environment(\.editMode, .constant(.active))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(pageText("取消"), systemImage: "xmark", action: requestDismiss).tint(.primary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(pageText("完成"), systemImage: "checkmark") {
                        submission.perform { try await save() }
                    }
                    .buttonStyle(.glassProminent).tint(.blue)
                    .disabled(!draft.isReady || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || coverSelection.isLoading)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(pageText("移除所选歌曲"), systemImage: "trash") {
                        draft.rows.removeAll { selectedTracks.contains($0.id) }
                        selectedTracks.removeAll()
                    }.disabled(selectedTracks.isEmpty)
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button(pageText("添加音乐"), systemImage: "plus") { showsMusic = true }
                        .disabled(!draft.isReady)
                }
            }
            .sheet(isPresented: $showsMusic) {
                AddPlaylistMusicView(
                    title: title,
                    songs: availableSongs,
                    playlists: library.playlists,
                    existingIDs: Set(draft.tracks.map(\.id)),
                    playlistLibrary: library
                ) { selected in
                    draft.add(selected, prepend: library.playlist(playlistID)?.isAccountEditable == true)
                }
                .preferredColorScheme(colorScheme)
            }
            .modifier(PlaylistCoverPicker(selection: coverSelection))
            .onChange(of: coverSelection.image) { _, image in
                if image != nil { removesCover = false }
            }
            .interactiveDismissDisabled(hasChanges || submission.busy)
            .onSheetDismissAttempt(requestDismiss)
            .alert("", isPresented: $showsDiscard) {
                Button(pageText("放弃更改"), role: .destructive, action: close)
                Button(pageText("取消"), role: .cancel) {}
            } message: {
                Text(pageText("确定要放弃更改吗？"))
            }
            .playlistSubmission(submission)
            .alert(pageText("公开这张歌单？"), isPresented: $confirmsPublish) {
                Button(pageText("转为公开")) {
                    submission.perform {
                        try await library.accountWriter?.apply(.publish, to: playlistID)
                        showsOnProfile = true
                    }
                }
                Button(pageText("取消"), role: .cancel) {}
            } message: { Text(pageText("公开后，其他人可以看到这张歌单。")) }
            .task(id: [playlistID, String(loadAttempt)]) {
                loadError = nil
                do {
                    guard let loaded = try await draft.load(playlistID, from: library, initialText: initialText) else { return }
                    title = initialText?.title ?? loaded.title
                    description = initialText?.description ?? loaded.description
                    showsOnProfile = loaded.showsOnProfile
                    artwork = loaded.artwork
                    removesCover = false
                } catch is CancellationError {
                } catch {
                    if !Task.isCancelled { loadError = error.localizedDescription }
                }
            }
        }
    }

    private var privacyField: AnyView? {
        guard let item = library.playlist(playlistID), item.isAccountEditable else { return nil }
        return AnyView(HStack {
            Text(pageText("公开范围"))
            Spacer()
            if !item.accountPrivacyIsKnown { Text(pageText("未知")).foregroundStyle(.secondary) }
            else if item.showsOnProfile { Text(pageText("公开")).foregroundStyle(.secondary) }
            else { Button(pageText("私密 · 转为公开")) { confirmsPublish = true } }
        }.frame(minHeight: 40))
    }

    private func save() async throws {
        guard let item = library.playlist(playlistID), let original = draft.original else { throw CancellationError() }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if item.isAccountEditable, let writer = library.accountWriter {
            if name != original.title, name != item.title { try await writer.apply(.title(name), to: playlistID) }
            if description != original.description, description != item.description { try await writer.apply(.description(description), to: playlistID) }
            if let image = coverSelection.image, image !== savedCover {
                let data = try await PlaylistCoverSelection.encodeJPEG(image)
                try Task.checkCancellation()
                try await writer.apply(.coverJPEG(data), to: playlistID)
                savedCover = image
            }
            if draft.tracks.map(\.id) != original.songIDs {
                try await writer.apply(.order(original: original.songIDs, tracks: draft.tracks), to: playlistID, draft: submission.draft)
            }
        } else {
            let result: Artwork = if let image = coverSelection.image {
                .image(Image(uiImage: image))
            } else if removesCover {
                .playlist
            } else {
                artwork
            }
            library.savePlaylist(playlistID, title: name, description: description, showsOnProfile: showsOnProfile, artwork: result, songs: draft.tracks)
        }
        dismiss()
    }

    private func requestDismiss() {
        guard !submission.busy else { return }
        if hasChanges { showsDiscard = true } else { close() }
    }

    private func close() {
        coverSelection.cancelPendingLoad()
        dismiss()
    }
}

public struct PlaylistFormCover: View {
    public let selection: PlaylistCoverSelection
    public var artwork: Artwork = .playlist
    public let accessibilityLabel: String
    public let bottomSpacing: CGFloat
    public var resetTitle: String? = nil
    public var onReset: (() -> Void)? = nil

    public var body: some View {
        ZStack {
            Color(.tertiarySystemFill)
            if let image = selection.image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if case .playlist = artwork { Color.clear } else {
                ArtworkView(artwork: artwork, cornerRadius: DesignTokens.Radius.songRowCover)
            }
            PlaylistCoverMenu(selection: selection, accessibilityLabel: accessibilityLabel,
                              resetTitle: resetTitle, onReset: onReset)
        }
        .frame(width: 180, height: 180)
        .clipShape(.rect(cornerRadius: DesignTokens.Radius.songRowCover))
        .overlay { RoundedRectangle(cornerRadius: DesignTokens.Radius.songRowCover).strokeBorder(.black.opacity(0.04)) }
        .padding(.top, 20)
        .padding(.bottom, bottomSpacing)
    }
}

private struct PlaylistEditorFields: View {
    @Binding var title: String
    @Binding var description: String
    var artwork: Artwork = .playlist
    let coverSelection: PlaylistCoverSelection
    var resetCoverTitle: String? = nil
    var onResetCover: (() -> Void)? = nil
    let privacy: AnyView?
    @ScaledMetric(relativeTo: .title3) private var titleSize: CGFloat = DesignTokens.Typography.sectionHeadingSize
    @ScaledMetric(relativeTo: .subheadline) private var descriptionSize: CGFloat = 15
    @ScaledMetric(relativeTo: .subheadline) private var descriptionHeight: CGFloat = 58

    var body: some View {
        VStack(spacing: 0) {
            PlaylistFormCover(selection: coverSelection, artwork: artwork,
                              accessibilityLabel: pageText("编辑播放列表封面"), bottomSpacing: 58 + 2.0 / 3,
                              resetTitle: resetCoverTitle, onReset: onResetCover)
            TextField(pageText("播放列表标题"), text: $title)
                .font(.system(size: titleSize, weight: .semibold)).multilineTextAlignment(.center).submitLabel(.done)
                .frame(minHeight: 44)
            Divider()
            ZStack(alignment: .topLeading) {
                if description.isEmpty {
                    Text(pageText("描述")).font(.system(size: descriptionSize)).foregroundStyle(Color(.placeholderText))
                        .padding(.top, 10).allowsHitTesting(false)
                }
                PlaylistDescriptionTextView(text: $description)
            }
            .frame(height: descriptionHeight)
            Divider()
            if let privacy { privacy } else {
                Toggle(pageText("在个人资料页和搜索中显示"), isOn: .constant(false))
                .font(.subheadline).tint(.green).frame(minHeight: 40)
                .disabled(true)
                .accessibilityHint(pageText("本地播放列表暂不支持公开显示"))
            }
            Divider()
        }
        .frame(maxWidth: .infinity)
    }
}

public struct PlaylistDescriptionTextView: UIViewRepresentable {
    @Binding public var text: String
    public func makeCoordinator() -> Coordinator { Coordinator(self) }
    public func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 10, left: 0, bottom: 6, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = true
        view.delegate = context.coordinator
        view.accessibilityLabel = pageText("描述")
        updateTextAndStyle(view)
        return view
    }
    public func updateUIView(_ view: UITextView, context: Context) {
        updateTextAndStyle(view)
    }

    public func updateTextAndStyle(_ view: UITextView) {
        let font = UIFontMetrics(forTextStyle: .subheadline)
            .scaledFont(for: .systemFont(ofSize: 15), compatibleWith: view.traitCollection)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: UIColor.label, .paragraphStyle: paragraph
        ]
        if view.text != text {
            view.attributedText = NSAttributedString(string: text, attributes: attributes)
        } else if view.font != font {
            view.textStorage.addAttributes(attributes, range: NSRange(location: 0, length: view.textStorage.length))
        }
        view.font = font
        view.typingAttributes = attributes
        view.adjustsFontForContentSizeCategory = true
    }
    public final class Coordinator: NSObject, UITextViewDelegate {
        public let parent: PlaylistDescriptionTextView
        public init(_ parent: PlaylistDescriptionTextView) { self.parent = parent }
        public func textViewDidChange(_ textView: UITextView) { parent.text = textView.text }
    }

    public init(text: Binding<String>) {
        self._text = text
    }
}

@MainActor @Observable
public final class PlaylistCoverSelection {
    public struct PendingCrop: Identifiable {
        public let id = UUID()
        public let image: UIImage
    }

    public var image: UIImage?
    public var pendingCrop: PendingCrop?
    public var isLoading = false
    public var photo: PhotosPickerItem?
    public var showsCamera = false
    public var showsPhotoPicker = false
    public var showsFilePicker = false
    public var photoError = false
    @ObservationIgnored public var onConfirmCrop: ((UIImage) -> Void)?
    @ObservationIgnored private var stagedCameraImage: UIImage?
    private(set) var generation = 0

    public init() {}

    public func start(_ source: PlaylistCoverSource) {
        prepareForSelection()
        switch source {
        case .camera: showsCamera = true
        case .photoLibrary: showsPhotoPicker = true
        case .files: showsFilePicker = true
        }
    }

    public func prepareForSelection() {
        cancelPendingLoad()
    }

    public func cancelPendingLoad() {
        generation += 1
        photo = nil
        pendingCrop = nil
        stagedCameraImage = nil
        isLoading = false
        photoError = false
    }

    public func stageCameraImage(_ image: UIImage) {
        stagedCameraImage = image
    }

    public func presentStagedCameraCropIfNeeded() {
        guard let image = stagedCameraImage else { return }
        stagedCameraImage = nil
        pendingCrop = PendingCrop(image: image)
    }

    public func confirmCrop(_ cropped: UIImage) {
        pendingCrop = nil
        image = cropped
        onConfirmCrop?(cropped)
    }

    public func cancelCrop() {
        pendingCrop = nil
    }

    public func loadPhoto(using loader: @MainActor () async throws -> Data?) async {
        await loadImage {
            guard let data = try await loader() else { return nil }
            return try await Self.decodePhotoData(data)
        }
    }

    public func importFile(_ result: Result<URL, Error>) async {
        await loadImage {
            try await Self.decodeFile(try result.get())
        }
    }

    private func loadImage(using loader: @MainActor () async throws -> UIImage?) async {
        guard !Task.isCancelled else { return }
        generation += 1
        let requestGeneration = generation
        isLoading = true
        photoError = false
        defer {
            if generation == requestGeneration { isLoading = false }
        }
        do {
            let loaded = try await loader()
            try Task.checkCancellation()
            guard generation == requestGeneration else { return }
            guard let loaded else { photoError = true; return }
            pendingCrop = PendingCrop(image: loaded)
        } catch {
            if generation == requestGeneration, !Task.isCancelled, !Self.isCancellation(error) {
                photoError = true
            }
        }
    }

    @concurrent static func encodeJPEG(_ image: UIImage,
        encode: @Sendable (UIImage) -> Data? = { $0.jpegData(compressionQuality: 0.85) }
    ) async throws -> Data {
        try Task.checkCancellation()
        guard let data = encode(image) else { throw CocoaError(.fileWriteUnknown) }
        try Task.checkCancellation()
        return data
    }

    @concurrent private static func decodePhotoData(_ data: Data) async throws -> UIImage? {
        try Task.checkCancellation()
        if let cgImage = ImageSourceThumbnail.image(data, maxPixels: 2048) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(data: data)
    }

    @concurrent private static func decodeFile(_ url: URL) async throws -> UIImage? {
        try Task.checkCancellation()
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return ImageSourceThumbnail.image(at: url, maxPixels: 2048).map { UIImage(cgImage: $0) }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError
    }
}

public struct PlaylistCoverMenu: View {
    public let selection: PlaylistCoverSelection
    public let accessibilityLabel: String
    public var resetTitle: String? = nil
    public var onReset: (() -> Void)? = nil

    public var body: some View {
        Menu {
            Button(pageText("拍照"), systemImage: "camera") {
                selection.start(.camera)
            }
            .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
            Button(pageText("选取照片"), systemImage: "photo.on.rectangle.angled") {
                selection.start(.photoLibrary)
            }
            Button(pageText("选取文件"), systemImage: "folder") {
                selection.start(.files)
            }
            if let resetTitle, let onReset {
                Section {
                    Button(resetTitle, systemImage: "arrow.uturn.backward", role: .destructive, action: onReset)
                }
            }
        } label: {
            Group {
                if selection.isLoading {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "photo").font(.system(size: 25, weight: .medium))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 64, height: 64).background(.black, in: .circle)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(selection.isLoading ? pageText("正在读取照片") : accessibilityLabel)
    }
}

public struct PlaylistCoverPicker: ViewModifier {
    @Bindable public var selection: PlaylistCoverSelection
    @Environment(\.colorScheme) private var colorScheme

    public init(selection: PlaylistCoverSelection) {
        self.selection = selection
    }

    public func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $selection.showsCamera) {
                PlaylistCoverSystemImagePicker(sourceType: .camera) { cropped in
                    selection.confirmCrop(cropped)
                }
                .ignoresSafeArea()
                .preferredColorScheme(colorScheme)
            }
            .sheet(isPresented: $selection.showsPhotoPicker) {
                PlaylistCoverSystemImagePicker(sourceType: .photoLibrary) { cropped in
                    selection.confirmCrop(cropped)
                }
                .ignoresSafeArea()
                .preferredColorScheme(colorScheme)
            }
            .sheet(item: $selection.pendingCrop) { pending in
                PlaylistCoverCropperView(
                    image: pending.image,
                    onCancel: { selection.cancelCrop() },
                    onConfirm: { cropped in selection.confirmCrop(cropped) }
                )
                .interactiveDismissDisabled()
            }
            .fileImporter(isPresented: $selection.showsFilePicker, allowedContentTypes: [.image]) { result in
                Task { await selection.importFile(result) }
            }
            .task(id: selection.photo) {
                guard let photo = selection.photo else { return }
                await selection.loadPhoto { try await photo.loadTransferable(type: Data.self) }
                if selection.photo == photo { selection.photo = nil }
            }
            .onDisappear { selection.cancelPendingLoad() }
            .alert(pageText("无法读取图片"), isPresented: $selection.photoError) {
                Button(pageText("好"), role: .cancel) {}
            } message: {
                Text(pageText("请选择其他图片重试。"))
            }
    }
}


public struct PlaylistDestinationPicker: View {
    public let library: any FrontAMPlaylistSource
    public let excluding: String
    public let songs: [LibrarySongItem]
    @Environment(\.dismiss) private var dismiss
    @State private var submission = PlaylistSubmission()
    private var destinations: [LibraryPlaylistItem] { library.playlists.filter { !$0.isSystem && $0.canEditTracks && $0.id != excluding } }
    public var body: some View {
        NavigationStack {
            List(destinations) { playlist in
                Button {
                    submission.perform {
                        _ = try await library.insertTracks(songs, into: playlist.id, draft: submission.draft)
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 12) {
                        ArtworkView(artwork: playlist.artwork)
                            .frame(width: DesignTokens.Artwork.rowCoverSize, height: DesignTokens.Artwork.rowCoverSize)
                        Text(playlist.title).foregroundStyle(.primary)
                    }
                }
            }
            .overlay {
                if destinations.isEmpty { ContentUnavailableView(pageText("没有其他播放列表"), systemImage: "music.note.list") }
            }
            .playlistSubmission(submission)
            .navigationTitle(pageText("添加到播放列表"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(pageText("取消"), systemImage: "xmark") { dismiss() } } }
        }
    }
}

private struct PlaylistCoverSystemImagePicker: UIViewControllerRepresentable {
    let sourceType: UIImagePickerController.SourceType
    let onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = sourceType
        picker.allowsEditing = true
        picker.overrideUserInterfaceStyle = UIUserInterfaceStyle(context.environment.colorScheme)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {
        controller.overrideUserInterfaceStyle = UIUserInterfaceStyle(context.environment.colorScheme)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: PlaylistCoverSystemImagePicker
        init(_ parent: PlaylistCoverSystemImagePicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let cropped = PlaylistCoverCropGeometry.extractEditedImage(from: info) {
                parent.onPick(cropped)
            }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
