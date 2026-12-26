import SwiftUI
import UIKit

enum LyricsTranslationPreference {
    static let storageKey = "frontam.lyrics.showsTranslation"

    static func value(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: storageKey) != nil else { return true }
        return defaults.bool(forKey: storageKey)
    }

    static func set(_ showsTranslation: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(showsTranslation, forKey: storageKey)
    }
}

struct NowPlayingLyricsOptionsButton: View {
    @Environment(\.nowPlayingControlScale) private var controlScale
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    let showsTranslation: Bool
    let onToggleTranslation: () -> Void
    var onMenuVisibilityChange: ((Bool) -> Void)? = nil

    static let visualDiameter: CGFloat = 38
    static let hitDiameter: CGFloat = 44

    var body: some View {
        let visualSize = Self.visualDiameter * controlScale
        LyricsOptionsMenuControl(
            showsTranslation: showsTranslation,
            visualDiameter: visualSize,
            hitDiameter: Self.hitDiameter * controlScale,
            controlScale: controlScale,
            reducesMotion: reducesMotion,
            onToggleTranslation: onToggleTranslation,
            onMenuVisibilityChange: onMenuVisibilityChange
        )
        .frame(width: visualSize, height: visualSize)
    }
}

enum LyricsOptionsMenuFactory {
    static let pronunciationActionID = UIAction.Identifier("frontam.lyrics.pronunciation")
    static let translationActionID = UIAction.Identifier("frontam.lyrics.translation")

    @MainActor
    static func makeMenu(
        showsTranslation: Bool,
        displayScale: CGFloat = 3,
        onToggleTranslation: @escaping () -> Void
    ) -> UIMenu {
        let pronunciation = UIAction(
            title: playerText("显示发音"),
            image: UIImage(systemName: "ellipsis.bubble"),
            identifier: pronunciationActionID,
            attributes: [.disabled]
        ) { _ in }

        let translationTitle = showsTranslation ? playerText("隐藏翻译") : playerText("显示翻译")
        let translationImage = showsTranslation
            ? Self.slashedSymbolImage(systemName: "character.bubble", displayScale: displayScale)
            : UIImage(systemName: "character.bubble")
        let translation = UIAction(
            title: translationTitle,
            image: translationImage,
            identifier: translationActionID
        ) { _ in
            onToggleTranslation()
        }

        return UIMenu(options: .displayInline, children: [pronunciation, translation])
    }

    static func slashedSymbolImage(systemName: String, displayScale: CGFloat = 3) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        guard let base = UIImage(systemName: systemName, withConfiguration: config)?
            .withRenderingMode(.alwaysTemplate) else {
            return UIImage(systemName: systemName)
        }
        let padding: CGFloat = 2
        let size = CGSize(width: base.size.width + padding * 2, height: base.size.height + padding * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(displayScale, 1)
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { context in
            let cg = context.cgContext
            let drawRect = CGRect(x: padding, y: padding, width: base.size.width, height: base.size.height)
            base.draw(in: drawRect)

            let start = CGPoint(x: padding + base.size.width * 0.14, y: padding + base.size.height * 0.10)
            let end = CGPoint(x: padding + base.size.width * 0.86, y: padding + base.size.height * 0.88)

            cg.saveGState()
            cg.setLineCap(.round)
            cg.setBlendMode(.clear)
            cg.setLineWidth(3.6)
            cg.move(to: start)
            cg.addLine(to: end)
            cg.strokePath()
            cg.restoreGState()

            cg.saveGState()
            cg.setLineCap(.round)
            UIColor.label.setStroke()
            cg.setLineWidth(1.5)
            cg.move(to: start)
            cg.addLine(to: end)
            cg.strokePath()
            cg.restoreGState()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// Renders a luminous translucent white circle with the symbol knocked out (`destinationOut`),
    /// matching Apple Music's selected circular button so the blurred backdrop tints the glyph.
    static func activeCutoutCircleImage(
        diameter: CGFloat,
        symbolName: String,
        symbolPointSize: CGFloat,
        fillAlpha: CGFloat = 0.84,
        displayScale: CGFloat = 3
    ) -> UIImage {
        let size = CGSize(width: max(diameter, 1), height: max(diameter, 1))
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(displayScale, 1)
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let rect = CGRect(origin: .zero, size: size)
            UIColor.white.withAlphaComponent(fillAlpha).setFill()
            cg.fillEllipse(in: rect)

            let symbolConfig = UIImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .semibold)
            if let symbol = UIImage(systemName: symbolName, withConfiguration: symbolConfig)?
                .withRenderingMode(.alwaysTemplate) {
                let drawSize = symbol.size
                let origin = CGPoint(
                    x: (size.width - drawSize.width) / 2,
                    y: (size.height - drawSize.height) / 2
                )
                symbol.draw(in: CGRect(origin: origin, size: drawSize), blendMode: .destinationOut, alpha: 1)
            }
        }
    }
}

final class LyricsOptionsMenuButton: PlayerBackdropMenuButton {
    var onMenuVisibilityChange: ((Bool) -> Void)?
    var minimumHitDiameter: CGFloat = NowPlayingLyricsOptionsButton.hitDiameter

    private let glassView: UIVisualEffectView
    private let inactiveIconView = UIImageView()
    private let activeCutoutView = UIImageView()

    private var isMenuCurrentlyVisible = false
    private var currentShowsTranslation = false
    private var hasDeferredMenuState = false
    private var deferredShowsTranslation = false
    private var deferredVisualDiameter: CGFloat = NowPlayingLyricsOptionsButton.visualDiameter
    private var deferredHitDiameter: CGFloat = NowPlayingLyricsOptionsButton.hitDiameter
    private var deferredControlScale: CGFloat = 1
    private var currentVisualDiameter: CGFloat = NowPlayingLyricsOptionsButton.visualDiameter
    private var currentControlScale: CGFloat = 1
    private var currentReducesMotion = false
    private var lastRenderedKey: RenderKey?

    private struct RenderKey: Equatable {
        let diameter: Int
        let scale: Int
        let displayScale: Int
    }

    override init(frame: CGRect) {
        let glassEffect = UIGlassEffect(style: .regular)
        glassEffect.isInteractive = true
        glassView = UIVisualEffectView(effect: glassEffect)
        super.init(frame: frame)
        configureViews()
    }

    required init?(coder: NSCoder) {
        let glassEffect = UIGlassEffect(style: .regular)
        glassEffect.isInteractive = true
        glassView = UIVisualEffectView(effect: glassEffect)
        super.init(coder: coder)
        configureViews()
    }

    private func configureViews() {
        backgroundColor = .clear
        clipsToBounds = false
        showsMenuAsPrimaryAction = true
        preferredMenuElementOrder = .fixed
        overrideUserInterfaceStyle = .dark

        glassView.isUserInteractionEnabled = false
        glassView.overrideUserInterfaceStyle = .dark
        glassView.cornerConfiguration = .capsule()
        glassView.contentView.cornerConfiguration = .capsule()
        glassView.contentView.clipsToBounds = true
        addSubview(glassView)

        inactiveIconView.contentMode = .center
        inactiveIconView.tintColor = .white.withAlphaComponent(0.94)
        inactiveIconView.isUserInteractionEnabled = false
        glassView.contentView.addSubview(inactiveIconView)

        activeCutoutView.contentMode = .scaleToFill
        activeCutoutView.isUserInteractionEnabled = false
        activeCutoutView.alpha = 0
        glassView.contentView.addSubview(activeCutoutView)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glassView.frame = bounds
        inactiveIconView.frame = glassView.contentView.bounds
        activeCutoutView.frame = glassView.contentView.bounds
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let extraX = max(0, (minimumHitDiameter - bounds.width) / 2)
        let extraY = max(0, (minimumHitDiameter - bounds.height) / 2)
        let hitBounds = bounds.insetBy(dx: -extraX, dy: -extraY)
        return hitBounds.contains(point)
    }

    func preparePendingToggleState(showsTranslation: Bool) {
        guard isMenuCurrentlyVisible, currentShowsTranslation != showsTranslation else { return }
        hasDeferredMenuState = true
        deferredShowsTranslation = showsTranslation
        deferredVisualDiameter = currentVisualDiameter
        deferredHitDiameter = minimumHitDiameter
        deferredControlScale = currentControlScale
    }

    func applyState(
        showsTranslation: Bool,
        visualDiameter: CGFloat,
        hitDiameter: CGFloat,
        controlScale: CGFloat,
        animated: Bool,
        reducesMotion: Bool = false
    ) {
        currentReducesMotion = reducesMotion
        if isMenuCurrentlyVisible && animated && currentShowsTranslation != showsTranslation {
            // Wait until UIKit collapses the menu glass back into the circle so the new state
            // blooms directly out of the shrinking glass instead of crossfading underneath it.
            hasDeferredMenuState = true
            deferredShowsTranslation = showsTranslation
            deferredVisualDiameter = visualDiameter
            deferredHitDiameter = hitDiameter
            deferredControlScale = controlScale
            return
        }
        hasDeferredMenuState = false
        commitVisualState(
            showsTranslation: showsTranslation,
            visualDiameter: visualDiameter,
            hitDiameter: hitDiameter,
            controlScale: controlScale,
            animated: animated
        )
    }

    private func commitVisualState(
        showsTranslation: Bool,
        visualDiameter: CGFloat,
        hitDiameter: CGFloat,
        controlScale: CGFloat,
        animated: Bool
    ) {
        minimumHitDiameter = hitDiameter
        let displayScale = max(traitCollection.displayScale, 1)
        let renderKey = RenderKey(
            diameter: Int((visualDiameter * 10).rounded()),
            scale: Int((controlScale * 100).rounded()),
            displayScale: Int((displayScale * 10).rounded())
        )
        if lastRenderedKey != renderKey {
            lastRenderedKey = renderKey
            currentVisualDiameter = visualDiameter
            currentControlScale = controlScale
            let symbolPointSize = 16.5 * controlScale
            let config = UIImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .semibold)
            inactiveIconView.image = UIImage(systemName: "translate", withConfiguration: config)?
                .withRenderingMode(.alwaysTemplate)
            activeCutoutView.image = LyricsOptionsMenuFactory.activeCutoutCircleImage(
                diameter: visualDiameter,
                symbolName: "translate",
                symbolPointSize: symbolPointSize,
                fillAlpha: 0.84,
                displayScale: displayScale
            )
        }

        let stateChanged = currentShowsTranslation != showsTranslation
        currentShowsTranslation = showsTranslation
        accessibilityValue = showsTranslation ? playerText("显示翻译") : playerText("隐藏翻译")

        let applyAlpha = { [weak self] in
            guard let self else { return }
            self.inactiveIconView.alpha = showsTranslation ? 0 : 1
            self.activeCutoutView.alpha = showsTranslation ? 1 : 0
        }

        if animated && stateChanged {
            UIView.animate(
                withDuration: 0.22,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut],
                animations: applyAlpha
            )
        } else {
            applyAlpha()
        }
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        if !isMenuCurrentlyVisible {
            isMenuCurrentlyVisible = true
            onMenuVisibilityChange?(true)
        }
        // Hide the underlying circle while the menu glass is expanded so both act as one glass body.
        let hideCircle: () -> Void = { [weak self] in
            self?.glassView.alpha = 0
        }
        if let animator {
            animator.addAnimations(hideCircle)
        } else {
            hideCircle()
        }
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        let didChangeState = hasDeferredMenuState
        if hasDeferredMenuState {
            let nextShowsTranslation = deferredShowsTranslation
            let nextVisualDiameter = deferredVisualDiameter
            let nextHitDiameter = deferredHitDiameter
            let nextControlScale = deferredControlScale
            hasDeferredMenuState = false
            // Switch the icon layers immediately while the glass is still collapsed/hidden.
            commitVisualState(
                showsTranslation: nextShowsTranslation,
                visualDiameter: nextVisualDiameter,
                hitDiameter: nextHitDiameter,
                controlScale: nextControlScale,
                animated: false
            )
        }

        if didChangeState && !currentReducesMotion {
            glassView.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
            glassView.alpha = 0
            let bloomCircle = { [weak self] in
                guard let self else { return }
                self.glassView.transform = .identity
                self.glassView.alpha = 1
            }
            if let animator {
                // Delay the bloom slightly so the new state emerges as the shrinking glass reaches circle size.
                UIView.animate(
                    withDuration: 0.24,
                    delay: 0.09,
                    usingSpringWithDamping: 0.86,
                    initialSpringVelocity: 0,
                    options: [.beginFromCurrentState, .allowUserInteraction],
                    animations: bloomCircle
                )
            } else {
                bloomCircle()
            }
        } else {
            let restoreCircle = { [weak self] in
                guard let self else { return }
                self.glassView.transform = .identity
                self.glassView.alpha = 1
            }
            if let animator {
                animator.addAnimations(restoreCircle)
            } else {
                restoreCircle()
            }
        }

        if isMenuCurrentlyVisible {
            isMenuCurrentlyVisible = false
            onMenuVisibilityChange?(false)
        }
    }

    override func removeFromSuperview() {
        if isMenuCurrentlyVisible {
            isMenuCurrentlyVisible = false
            onMenuVisibilityChange?(false)
        }
        super.removeFromSuperview()
    }
}

private struct LyricsOptionsMenuControl: UIViewRepresentable {
    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?

    let showsTranslation: Bool
    let visualDiameter: CGFloat
    let hitDiameter: CGFloat
    let controlScale: CGFloat
    let reducesMotion: Bool
    let onToggleTranslation: () -> Void
    let onMenuVisibilityChange: ((Bool) -> Void)?

    final class Coordinator {
        weak var button: LyricsOptionsMenuButton?
        var showsTranslation: Bool
        var onToggleTranslation: () -> Void
        var onMenuVisibilityChange: ((Bool) -> Void)?

        init(
            showsTranslation: Bool,
            onToggleTranslation: @escaping () -> Void,
            onMenuVisibilityChange: ((Bool) -> Void)?
        ) {
            self.showsTranslation = showsTranslation
            self.onToggleTranslation = onToggleTranslation
            self.onMenuVisibilityChange = onMenuVisibilityChange
        }

        @MainActor
        func buildMenu(displayScale: CGFloat) -> UIMenu {
            let current = showsTranslation
            return LyricsOptionsMenuFactory.makeMenu(
                showsTranslation: current,
                displayScale: displayScale,
                onToggleTranslation: { [weak self] in
                    guard let self else { return }
                    self.button?.preparePendingToggleState(showsTranslation: !current)
                    self.onToggleTranslation()
                }
            )
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            showsTranslation: showsTranslation,
            onToggleTranslation: onToggleTranslation,
            onMenuVisibilityChange: onMenuVisibilityChange
        )
    }

    func makeUIView(context: Context) -> LyricsOptionsMenuButton {
        let button = LyricsOptionsMenuButton(frame: CGRect(x: 0, y: 0, width: visualDiameter, height: visualDiameter))
        context.coordinator.button = button
        button.geometry = geometry
        button.onMenuVisibilityChange = { [weak coordinator = context.coordinator] visible in
            coordinator?.onMenuVisibilityChange?(visible)
        }
        button.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak coordinator = context.coordinator, weak button] completion in
                guard let coordinator else { completion([]); return }
                let scale = button?.traitCollection.displayScale ?? 3
                completion([coordinator.buildMenu(displayScale: scale)])
            }
        ])
        button.accessibilityLabel = playerText("歌词显示选项")
        button.accessibilityIdentifier = "player.lyrics.options"
        button.applyState(
            showsTranslation: showsTranslation,
            visualDiameter: visualDiameter,
            hitDiameter: hitDiameter,
            controlScale: controlScale,
            animated: false,
            reducesMotion: reducesMotion
        )
        return button
    }

    func updateUIView(_ button: LyricsOptionsMenuButton, context: Context) {
        let coordinator = context.coordinator
        let stateChanged = coordinator.showsTranslation != showsTranslation
        coordinator.showsTranslation = showsTranslation
        coordinator.onToggleTranslation = onToggleTranslation
        coordinator.onMenuVisibilityChange = onMenuVisibilityChange
        button.geometry = geometry
        button.applyState(
            showsTranslation: showsTranslation,
            visualDiameter: visualDiameter,
            hitDiameter: hitDiameter,
            controlScale: controlScale,
            animated: stateChanged && !reducesMotion,
            reducesMotion: reducesMotion
        )
    }

    static func dismantleUIView(_ button: LyricsOptionsMenuButton, coordinator: Coordinator) {
        button.onMenuVisibilityChange = nil
        coordinator.onMenuVisibilityChange?(false)
    }
}
