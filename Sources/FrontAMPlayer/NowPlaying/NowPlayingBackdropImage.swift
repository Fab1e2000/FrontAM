import SwiftUI
import UIKit

public struct NowPlayingBackdropImage: View {
    let image: UIImage
    let animated: Bool
    public init(image: UIImage, animated: Bool = true) { self.image = image; self.animated = animated }
    public var body: some View { BackdropImageSurface(image: image, animated: animated) }
}

struct BackdropImageSurface: UIViewRepresentable {
    let image: UIImage
    var animated = true

    func makeUIView(context: Context) -> CrossfadeView { CrossfadeView() }
    func updateUIView(_ view: CrossfadeView, context: Context) {
        view.setImage(image, animated: animated)
    }
    static func dismantleUIView(_ view: CrossfadeView, coordinator: ()) { view.stop() }

    final class CrossfadeView: UIView {
        private let base = UIImageView()
        private let overlay = UIImageView()
        private var target: UIImage?
        private var animator: UIViewPropertyAnimator?

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            clipsToBounds = true
            for imageView in [base, overlay] {
                imageView.contentMode = .scaleToFill
                imageView.clipsToBounds = true
                imageView.layer.cornerCurve = .continuous
                addSubview(imageView)
            }
            overlay.alpha = 0
        }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() {
            super.layoutSubviews()
            place(base)
            place(overlay)
        }

        /// The bar's slot stays square; a non-square cover sits centered at its own ratio with its own corners.
        private func place(_ view: UIImageView) {
            guard let size = view.image?.size, size.width > 0, size.height > 0 else { view.frame = bounds; return }
            view.frame = Self.fit(size, in: bounds)
            view.layer.cornerRadius = view.frame.size == bounds.size ? 0 : Self.coverRadius
        }

        private static let coverRadius: CGFloat = 5

        private static func fit(_ size: CGSize, in slot: CGRect) -> CGRect {
            let scale = min(slot.width / size.width, slot.height / size.height)
            let fitted = CGSize(width: size.width * scale, height: size.height * scale)
            return CGRect(x: slot.midX - fitted.width / 2, y: slot.midY - fitted.height / 2,
                          width: fitted.width, height: fitted.height)
        }

        func setImage(_ image: UIImage, animated: Bool) {
            if target === image {
                if !animated { settle(image) }
                return
            }
            let visible = currentComposite()
            stop()
            target = image
            guard animated, let visible else {
                settle(image)
                return
            }
            base.image = visible
            base.alpha = 1
            overlay.image = image
            overlay.alpha = 0
            place(base)
            place(overlay)
            // Where shapes differ, the old cover would otherwise stay visible around the new one until the end.
            let reshapes = base.frame != overlay.frame
            let transition = UIViewPropertyAnimator(duration: 0.6, curve: .easeInOut) {
                self.overlay.alpha = 1
                if reshapes { self.base.alpha = 0 }
            }
            transition.addCompletion { [weak self] position in
                guard let self, position == .end, self.target === image else { return }
                self.settle(image)
            }
            animator = transition
            transition.startAnimation()
        }

        private func currentComposite() -> UIImage? {
            guard let bottom = base.image else { return nil }
            guard animator != nil, let top = overlay.image, !bounds.isEmpty else { return bottom }
            func opacity(_ view: UIView) -> CGFloat {
                CGFloat(view.layer.presentation()?.opacity ?? Float(view.alpha))
            }
            let slot = CGRect(origin: .zero, size: bounds.size)
            let format = UIGraphicsImageRendererFormat()
            format.scale = max(1, traitCollection.displayScale)
            return UIGraphicsImageRenderer(size: slot.size, format: format).image { renderer in
                for (image, alpha) in [(bottom, opacity(base)), (top, opacity(overlay))] {
                    let rect = Self.fit(image.size, in: slot)
                    renderer.cgContext.saveGState()
                    if rect.size != slot.size { UIBezierPath(roundedRect: rect, cornerRadius: Self.coverRadius).addClip() }
                    image.draw(in: rect, blendMode: .normal, alpha: alpha)
                    renderer.cgContext.restoreGState()
                }
            }
        }

        private func settle(_ image: UIImage) {
            stop()
            base.image = image
            base.alpha = 1
            overlay.image = nil
            overlay.alpha = 0
            place(base)
        }

        func stop() {
            animator?.stopAnimation(true)
            animator = nil
        }
    }
}
