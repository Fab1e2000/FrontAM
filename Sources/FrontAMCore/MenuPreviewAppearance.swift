import SwiftUI
import UIKit

extension View {
    /// The native action list is presented outside the preview's SwiftUI environment.
    package func menuPreviewAppearance(_ scheme: ColorScheme) -> some View {
        background { MenuPresentationWindow(style: UIUserInterfaceStyle(scheme)).allowsHitTesting(false) }
            .environment(\.colorScheme, scheme)
    }
}

private struct MenuPresentationWindow: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> Marker { Marker(style: style) }
    func updateUIView(_ view: Marker, context: Context) {}
    static func dismantleUIView(_ view: Marker, coordinator: ()) { view.detach() }

    final class Marker: UIView {
        private let style: UIUserInterfaceStyle
        private weak var presentationWindow: UIWindow?
        private static let presentations = NSMapTable<UIWindow, Overrides>.weakToStrongObjects()

        @MainActor private final class Overrides {
            let original: UIUserInterfaceStyle
            var entries: [(owner: ObjectIdentifier, style: UIUserInterfaceStyle)] = []
            init(window: UIWindow) { original = window.overrideUserInterfaceStyle }
        }

        init(style: UIUserInterfaceStyle) {
            self.style = style
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window !== presentationWindow else { return }
            detach()
            guard let window else { return }
            let existing = Self.presentations.object(forKey: window)
            guard existing != nil || window.traitCollection.userInterfaceStyle != style else { return }
            let overrides = existing ?? Overrides(window: window)
            overrides.entries.append((ObjectIdentifier(self), style))
            Self.presentations.setObject(overrides, forKey: window)
            presentationWindow = window
            window.overrideUserInterfaceStyle = style
        }

        func detach() {
            guard let window = presentationWindow,
                  let overrides = Self.presentations.object(forKey: window) else { return }
            presentationWindow = nil
            let last = overrides.entries.last
            overrides.entries.removeAll { $0.owner == ObjectIdentifier(self) }
            if last?.owner == ObjectIdentifier(self), window.overrideUserInterfaceStyle == last?.style {
                window.overrideUserInterfaceStyle = overrides.entries.last?.style ?? overrides.original
            }
            if overrides.entries.isEmpty { Self.presentations.removeObject(forKey: window) }
        }
    }
}
