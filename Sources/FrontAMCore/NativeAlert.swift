import SwiftUI
import UIKit

public struct NativeAlertAction {
    let title: String
    let style: UIAlertAction.Style
    let perform: @MainActor () -> Void

    public init(_ title: String, style: UIAlertAction.Style = .default, perform: @escaping @MainActor () -> Void = {}) {
        self.title = title
        self.style = style
        self.perform = perform
    }
}

extension View {
    /// Set the style on the alert itself when a locally themed page is hosted in a differently themed window.
    public func nativeAlert(
        _ title: String? = nil,
        message: String?,
        isPresented: Binding<Bool>,
        colorScheme: ColorScheme?,
        actions: [NativeAlertAction]
    ) -> some View {
        background {
            NativeAlertAnchor(title: title, message: message, isPresented: isPresented,
                              colorScheme: colorScheme, actions: actions, input: nil)
        }
    }

    package func nativeTextInputAlert(
        _ title: String,
        message: String? = nil,
        isPresented: Binding<Bool>,
        colorScheme: ColorScheme? = nil,
        text: String = "",
        placeholder: String,
        cancelTitle: String,
        submitTitle: String,
        onSubmit: @escaping @MainActor (String) -> Void
    ) -> some View {
        background {
            NativeAlertAnchor(title: title, message: message, isPresented: isPresented, colorScheme: colorScheme,
                              actions: [NativeAlertAction(cancelTitle, style: .cancel)],
                              input: NativeAlertInput(text: text, placeholder: placeholder,
                                                      submitTitle: submitTitle, onSubmit: onSubmit))
        }
    }
}

@MainActor
package enum NativePresentation {
    package static func presenters(for source: UIView) -> (owner: UIViewController, visible: UIViewController)? {
        guard let window = source.window,
              let owner = sequence(first: source as UIResponder, next: { $0.next })
                .compactMap({ $0 as? UIViewController }).first else { return nil }
        var visible = owner
        // UIKit may handle presentation higher in the containment hierarchy.
        for container in sequence(first: owner, next: { $0.parent }) {
            if let presented = container.presentedViewController,
               presented !== visible, presented.viewIfLoaded?.window === window {
                visible = presented
            }
        }
        while let presented = visible.presentedViewController, presented.viewIfLoaded?.window === window {
            visible = presented
        }
        return (owner, visible)
    }

    package static func style(_ scheme: ColorScheme?, at controller: UIViewController) -> UIUserInterfaceStyle {
        scheme.map(UIUserInterfaceStyle.init) ?? controller.traitCollection.userInterfaceStyle
    }
}

private struct NativeAlertInput {
    let text: String
    let placeholder: String
    let submitTitle: String
    let onSubmit: @MainActor (String) -> Void

    func trimmed(_ text: String?) -> String { (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
}

private struct NativeAlertAnchor: UIViewRepresentable {
    let title: String?
    let message: String?
    @Binding var isPresented: Bool
    let colorScheme: ColorScheme?
    let actions: [NativeAlertAction]
    let input: NativeAlertInput?

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ view: Anchor, context: Context) {
        view.configuration = self
        view.updatePresentation()
    }

    static func dismantleUIView(_ view: Anchor, coordinator: ()) {
        view.configuration = nil
        view.alert?.dismiss(animated: false)
    }

    final class Anchor: UIView {
        var configuration: NativeAlertAnchor?
        weak var alert: UIAlertController?
        private weak var observedTransition: AnyObject?
        private var actionSelected = false

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            updatePresentation()
        }

        func updatePresentation() {
            guard let configuration else { return }
            guard configuration.isPresented else {
                if let alert, !actionSelected, !alert.isBeingDismissed { alert.dismiss(animated: true) }
                return
            }
            guard alert == nil, let (owner, presenter) = NativePresentation.presenters(for: self) else { return }
            if let transition = presenter.transitionCoordinator {
                if observedTransition !== transition {
                    observedTransition = transition
                    if transition.animate(alongsideTransition: nil, completion: { [weak self] _ in
                        self?.observedTransition = nil
                        self?.updatePresentation()
                    }) { return }
                    observedTransition = nil
                } else {
                    return
                }
            }
            guard !(presenter is UIAlertController), !presenter.isBeingDismissed else { return }

            let alert = UIAlertController(title: configuration.title, message: configuration.message, preferredStyle: .alert)
            alert.overrideUserInterfaceStyle = NativePresentation.style(
                owner === presenter ? configuration.colorScheme : nil, at: presenter
            )
            let isPresented = configuration.$isPresented
            for action in configuration.actions {
                alert.addAction(UIAlertAction(title: action.title, style: action.style) { [weak self] _ in
                    self?.actionSelected = true
                    action.perform()
                    isPresented.wrappedValue = false
                })
            }
            if let input = configuration.input {
                alert.addTextField { field in
                    field.placeholder = input.placeholder
                    field.text = input.text
                    field.returnKeyType = .done
                    field.enablesReturnKeyAutomatically = true
                }
                if let field = alert.textFields?.first {
                    let submit = UIAlertAction(title: input.submitTitle, style: .default) { [weak self, weak field] _ in
                        self?.actionSelected = true
                        let text = input.trimmed(field?.text)
                        if !text.isEmpty { input.onSubmit(text) }
                        isPresented.wrappedValue = false
                    }
                    submit.isEnabled = !input.trimmed(field.text).isEmpty
                    field.addAction(UIAction { [weak submit, weak field] _ in
                        submit?.isEnabled = !input.trimmed(field?.text).isEmpty
                    }, for: .editingChanged)
                    alert.addAction(submit)
                    alert.preferredAction = submit
                }
            }
            actionSelected = false
            self.alert = alert
            presenter.present(alert, animated: true)
        }
    }
}
