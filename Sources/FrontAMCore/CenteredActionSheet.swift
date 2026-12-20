import SwiftUI
import UIKit

@MainActor
public enum CenteredActionSheet {
    public struct Action {
        public let title: String
        public var isDestructive = false
        public let handler: () -> Void
    }

    public static func present(message: String, actions: [Action], colorScheme: ColorScheme? = nil,
                               from source: UIView? = nil) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        for action in actions {
            alert.addAction(UIAlertAction(title: action.title, style: action.isDestructive ? .destructive : .default) { _ in
                action.handler()
            })
        }
        alert.addAction(UIAlertAction(title: coreText("取消"), style: .cancel))
        Task { @MainActor [weak source] in
            let presenter = source.flatMap { NativePresentation.presenters(for: $0)?.visible } ?? topController
            guard let presenter, !(presenter is UIAlertController), !presenter.isBeingDismissed else { return }
            alert.overrideUserInterfaceStyle = NativePresentation.style(colorScheme, at: presenter)
            presenter.present(alert, animated: true)
        }
    }

    public static func confirmRemoveFromLiked(colorScheme: ColorScheme? = nil, from source: UIView? = nil,
                                              _ perform: @escaping () -> Void) {
        LibraryHaptics.prepareSuccess()
        present(message: coreText("确定要从喜欢歌曲中移除这首歌吗？"), actions: [
            .init(title: coreText("从喜欢歌曲移除"), isDestructive: true) {
                perform()
            }
        ], colorScheme: colorScheme, from: source)
    }

    public static func confirmRemoveFromPlaylist(colorScheme: ColorScheme? = nil, from source: UIView? = nil,
                                                 _ perform: @escaping () -> Void) {
        present(message: coreText("确定要从该播放列表中移除这首歌吗？"), actions: [
            .init(title: coreText("移除"), isDestructive: true) {
                LibraryHaptics.lightImpact()
                perform()
            }
        ], colorScheme: colorScheme, from: source)
    }

    private static var topController: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScenes = scenes.filter { $0.activationState == .foregroundActive }
        let orderedScenes = activeScenes.isEmpty ? scenes.filter { $0.activationState == .foregroundInactive } : activeScenes
        let window = orderedScenes.compactMap(\.keyWindow).first { $0.isKeyWindow && $0.rootViewController != nil }
            ?? orderedScenes.flatMap(\.windows).first { $0.isKeyWindow && $0.rootViewController != nil }
            ?? orderedScenes.compactMap(\.keyWindow).first { $0.rootViewController != nil }
            ?? orderedScenes.flatMap(\.windows).first { !$0.isHidden && $0.rootViewController != nil }
        guard let root = window?.rootViewController else { return nil }
        return NativePresentation.presenters(for: root.view)?.visible ?? root
    }
}
