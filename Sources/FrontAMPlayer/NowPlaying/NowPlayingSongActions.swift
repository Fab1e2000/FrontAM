// Direct source port from MeloX (GPL-3.0), b8bc60f.
import SwiftUI
import UIKit

struct NowPlayingSongActions: View {
    let track: PlayerTrack
    var onImportLyrics: (() -> Void)? = nil
    @Environment(\.nowPlayingControlScale) private var controlScale
    var body: some View {
        SongMenuHost(track: track, extras: extras) { configuration in
            HStack(spacing: ReferenceNowPlayingLayout.actionSpacing * controlScale) {
                FavoriteButton(track: track, playerStyle: true)
                NowPlayingMenuButton(track: track) { configuration.nativeItems }
                    .frame(width: 44 * controlScale, height: 44 * controlScale)
            }
        }
    }
    private var extras: [SongRowAction] {
        guard let onImportLyrics else { return [] }
        return [.init(id: "lyrics", title: "导入本地歌词", systemImage: "square.and.arrow.down", perform: onImportLyrics)]
    }
}

class PlayerBackdropMenuButton: UIButton {
    weak var geometry: NowPlayingGeometry?

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        overrideUserInterfaceStyle = UIUserInterfaceStyle(geometry?.menuScheme(at: self) ?? .dark)
        return super.contextMenuInteraction(interaction, configurationForMenuAtLocation: location)
    }
}

struct NowPlayingMenuButton: UIViewRepresentable {
    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?
    @Environment(\.nowPlayingControlScale) private var controlScale
    var track: PlayerTrack? = nil
    var iconColor: UIColor = NowPlayingVisualHierarchy.primaryUIColor
    @Environment(PlayerActions.self) private var actions
    var items: () -> [UIMenuElement]

    final class Coordinator {
        var items: () -> [UIMenuElement]
        let artists = PlayerArtistMenuController()
        init(items: @escaping () -> [UIMenuElement]) { self.items = items }
    }

    func makeCoordinator() -> Coordinator { Coordinator(items: items) }

    func makeUIView(context: Context) -> PlayerBackdropMenuButton {
        let button = PlayerBackdropMenuButton(type: .system)
        button.setImage(
            UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16 * controlScale, weight: .semibold)),
            for: .normal
        )
        button.tintColor = iconColor
        button.backgroundColor = .clear
        button.layer.cornerRadius = 22 * controlScale
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = String(localized: "更多")
        context.coordinator.artists.bind(track: track, actions: actions)
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak coordinator = context.coordinator] completion in
            guard let coordinator else { completion([]); return }
            completion(coordinator.items())
        }])
        return button
    }

    func updateUIView(_ button: PlayerBackdropMenuButton, context: Context) {
        button.geometry = geometry
        button.tintColor = iconColor
        button.setImage(
            UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16 * controlScale, weight: .semibold)),
            for: .normal
        )
        button.layer.cornerRadius = 22 * controlScale
        context.coordinator.items = items
        if context.coordinator.artists.bind(track: track, actions: actions) {
            button.contextMenuInteraction?.dismissMenu()
        }
    }

    static func dismantleUIView(_ uiView: PlayerBackdropMenuButton, coordinator: Coordinator) {
        coordinator.artists.cancel()
    }
}
