import FrontAMCore
import SwiftUI

public struct ExternalPlaylistActions {
    public var togglePin: (() -> Void)? = nil
    public var addSongs: () -> Void
    public var moveToFolder: (() -> Void)? = nil
    public var collect: (() -> Void)? = nil
    public var canOrganize: (@MainActor () -> Bool)? = nil

    public init(togglePin: (() -> Void)? = nil,
                addSongs: @escaping () -> Void,
                moveToFolder: (() -> Void)? = nil,
                collect: (() -> Void)? = nil,
                canOrganize: (@MainActor () -> Bool)? = nil) {
        self.togglePin = togglePin
        self.addSongs = addSongs
        self.moveToFolder = moveToFolder
        self.collect = collect
        self.canOrganize = canOrganize
    }
}

public struct HomeCollectionDetailView: View {
    public let playlistID: String
    public let library: any FrontAMPlaylistSource
    public let actions: ExternalPlaylistActions
    public var artwork: AnyView? = nil
    public var onAppear: () -> Void = {}
    public var onDisappear: () -> Void = {}
    public var loadsOnlineDetailOnAppearance = true

    public var body: some View {
        PlaylistDetailView(playlistID: playlistID, library: library, songs: [], externalActions: actions, externalArtwork: artwork,
                           loadsOnlineDetailOnAppearance: loadsOnlineDetailOnAppearance)
            .onAppear(perform: onAppear)
            .onDisappear(perform: onDisappear)
    }

    public init(playlistID: String,
                library: any FrontAMPlaylistSource,
                actions: ExternalPlaylistActions,
                artwork: AnyView? = nil,
                onAppear: @escaping () -> Void = {},
                onDisappear: @escaping () -> Void = {},
                loadsOnlineDetailOnAppearance: Bool = true) {
        self.playlistID = playlistID
        self.library = library
        self.actions = actions
        self.artwork = artwork
        self.onAppear = onAppear
        self.onDisappear = onDisappear
        self.loadsOnlineDetailOnAppearance = loadsOnlineDetailOnAppearance
    }
}
