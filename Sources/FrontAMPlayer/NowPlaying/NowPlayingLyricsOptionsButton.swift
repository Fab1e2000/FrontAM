import SwiftUI
import UIKit

enum LyricsTranslationPreference {
    static let storageKey = "frontam.lyrics.showsTranslation"
}

struct LyricOptions {
    var language: LyricLanguage?
    var showsPronunciation = false
    var hasTranslation = true
    var toggle: (() -> Void)?
    var activeLanguage: LyricLanguage? { showsPronunciation ? language : nil }
}

extension EnvironmentValues {
    @Entry var lyricOptions = LyricOptions()
}

struct NowPlayingLyricsOptionsButton: View {
    @Environment(\.lyricOptions) private var options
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
            options: options,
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
        options: LyricOptions = LyricOptions(),
        displayScale: CGFloat = 3,
        onToggleTranslation: @escaping () -> Void
    ) -> UIMenu {
        let pronunciation = UIAction(
            title: options.activeLanguage == nil ? playerText("显示发音") : playerText("隐藏发音"),
            image: options.activeLanguage == nil ? UIImage(systemName: "ellipsis.bubble")
                : slashedSymbolImage(systemName: "ellipsis.bubble", displayScale: displayScale),
            identifier: pronunciationActionID,
            attributes: options.language == nil ? [.disabled] : []
        ) { _ in options.toggle?() }

        let translationTitle = showsTranslation ? playerText("隐藏翻译") : playerText("显示翻译")
        let translationImage = showsTranslation
            ? Self.slashedSymbolImage(systemName: "character.bubble", displayScale: displayScale)
            : UIImage(systemName: "character.bubble")
        let translation = UIAction(
            title: translationTitle,
            image: translationImage,
            identifier: translationActionID,
            attributes: options.hasTranslation ? [] : [.disabled]
        ) { _ in
            onToggleTranslation()
        }

        return UIMenu(options: .displayInline, children: [pronunciation, translation])
    }

    @MainActor private static var slashedSymbolCache: [String: UIImage] = [:]

    @MainActor static func slashedSymbolImage(systemName: String, displayScale: CGFloat = 3) -> UIImage? {
        let scale = max(displayScale, 1)
        let cacheKey = "\(systemName)@\(scale)"
        if let cached = slashedSymbolCache[cacheKey] {
            return cached
        }
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        guard let base = UIImage(systemName: systemName, withConfiguration: config)?
            .withRenderingMode(.alwaysTemplate) else {
            return UIImage(systemName: systemName)
        }
        let padding: CGFloat = 2
        let size = CGSize(width: base.size.width + padding * 2, height: base.size.height + padding * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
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
        let result = image.withRenderingMode(.alwaysTemplate)
        slashedSymbolCache[cacheKey] = result
        return result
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
    var options = LyricOptions() {
        didSet {
            if isMenuCurrentlyVisible && oldValue.activeLanguage != options.activeLanguage {
                pronunciationChanged = true
            }
        }
    }
    private var pronunciationChanged = false
    var onToggleTranslation: (() -> Void)?
    var onMenuVisibilityChange: ((Bool) -> Void)?
    var minimumHitDiameter: CGFloat = NowPlayingLyricsOptionsButton.hitDiameter

    private let glassView: UIVisualEffectView
    private let inactiveIconView = UIImageView()
    private let activeCutoutView = UIImageView()

    private var isMenuCurrentlyVisible = false
    private(set) var currentShowsTranslation = false
    private(set) var currentIsActive = false
    private var deferredShowsTranslation: Bool?
    private var deferredIsPronunciationActive: Bool?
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

    required init?(coder: NSCoder) { nil }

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
        deferredShowsTranslation = showsTranslation
    }

    func preparePendingPronunciationToggle() {
        guard isMenuCurrentlyVisible, options.language != nil else { return }
        let currentPronunciation = deferredIsPronunciationActive ?? (options.activeLanguage != nil)
        deferredIsPronunciationActive = !currentPronunciation
        pronunciationChanged = true
    }

    fileprivate func buildMenu() -> UIMenu {
        let current = deferredShowsTranslation ?? currentShowsTranslation
        let currentPronunciation = deferredIsPronunciationActive ?? (options.activeLanguage != nil)
        var menuOptions = options
        menuOptions.showsPronunciation = currentPronunciation
        if let originalToggle = options.toggle {
            menuOptions.toggle = { [weak self] in
                self?.preparePendingPronunciationToggle()
                originalToggle()
            }
        }
        return LyricsOptionsMenuFactory.makeMenu(
            showsTranslation: current,
            options: menuOptions,
            displayScale: max(traitCollection.displayScale, 1),
            onToggleTranslation: { [weak self] in
                guard let self else { return }
                self.preparePendingToggleState(showsTranslation: !current)
                self.onToggleTranslation?()
            }
        )
    }

    func applyState(
        showsTranslation: Bool,
        visualDiameter: CGFloat,
        hitDiameter: CGFloat,
        controlScale: CGFloat,
        animated: Bool,
        reducesMotion: Bool = false
    ) {
        minimumHitDiameter = hitDiameter
        currentReducesMotion = reducesMotion
        updateRenderedImagesIfNeeded(visualDiameter: visualDiameter, controlScale: controlScale)
        let nextPronunciationActive = options.activeLanguage != nil
        let nextIsActive = showsTranslation || nextPronunciationActive
        if isMenuCurrentlyVisible && animated && (currentShowsTranslation != showsTranslation || currentIsActive != nextIsActive) {
            // Wait until UIKit collapses the menu glass back into the circle so the new state
            // blooms directly out of the shrinking glass instead of crossfading underneath it.
            deferredShowsTranslation = showsTranslation
            deferredIsPronunciationActive = nextPronunciationActive
            return
        }
        deferredShowsTranslation = nil
        deferredIsPronunciationActive = nil
        commitTranslationState(showsTranslation, pronunciationActive: nextPronunciationActive, animated: animated)
    }

    private func updateRenderedImagesIfNeeded(visualDiameter: CGFloat, controlScale: CGFloat) {
        let displayScale = max(traitCollection.displayScale, 1)
        let renderKey = RenderKey(
            diameter: Int((visualDiameter * 10).rounded()),
            scale: Int((controlScale * 100).rounded()),
            displayScale: Int((displayScale * 10).rounded())
        )
        guard lastRenderedKey != renderKey else { return }
        lastRenderedKey = renderKey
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

    private func commitTranslationState(_ showsTranslation: Bool, pronunciationActive: Bool, animated: Bool) {
        let active = showsTranslation || pronunciationActive
        let stateChanged = currentShowsTranslation != showsTranslation || currentIsActive != active
        currentShowsTranslation = showsTranslation
        currentIsActive = active
        accessibilityValue = [
            options.language == nil ? nil : (pronunciationActive ? playerText("显示发音") : playerText("隐藏发音")),
            options.hasTranslation ? (showsTranslation ? playerText("显示翻译") : playerText("隐藏翻译")) : nil
        ].compactMap { $0 }.joined(separator: ", ")

        let applyAlpha = { [weak self] in
            guard let self else { return }
            self.inactiveIconView.alpha = active ? 0 : 1
            self.activeCutoutView.alpha = active ? 1 : 0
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
        let didChangeState = deferredShowsTranslation != nil || deferredIsPronunciationActive != nil || pronunciationChanged
        pronunciationChanged = false
        if didChangeState {
            let nextShowsTranslation = deferredShowsTranslation ?? currentShowsTranslation
            let nextPronunciationActive = deferredIsPronunciationActive ?? (options.activeLanguage != nil)
            deferredShowsTranslation = nil
            deferredIsPronunciationActive = nil
            // Switch the icon layers immediately while the glass is still collapsed/hidden.
            commitTranslationState(nextShowsTranslation, pronunciationActive: nextPronunciationActive, animated: false)
        }

        if didChangeState && !currentReducesMotion {
            glassView.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
            glassView.alpha = 0
            let bloomCircle = { [weak self] in
                guard let self else { return }
                self.glassView.transform = .identity
                self.glassView.alpha = 1
            }
            if animator != nil {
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

    let options: LyricOptions
    let showsTranslation: Bool
    let visualDiameter: CGFloat
    let hitDiameter: CGFloat
    let controlScale: CGFloat
    let reducesMotion: Bool
    let onToggleTranslation: () -> Void
    let onMenuVisibilityChange: ((Bool) -> Void)?

    func makeUIView(context: Context) -> LyricsOptionsMenuButton {
        let button = LyricsOptionsMenuButton(frame: CGRect(x: 0, y: 0, width: visualDiameter, height: visualDiameter))
        button.options = options
        button.geometry = geometry
        button.onToggleTranslation = onToggleTranslation
        button.onMenuVisibilityChange = onMenuVisibilityChange
        button.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak button] completion in
                guard let button else { completion([]); return }
                completion([button.buildMenu()])
            }
        ])
        button.accessibilityLabel = playerText("歌词显示选项")
        button.accessibilityIdentifier = "player.lyrics.options"
        button.applyState(
            showsTranslation: options.hasTranslation && showsTranslation,
            visualDiameter: visualDiameter,
            hitDiameter: hitDiameter,
            controlScale: controlScale,
            animated: false,
            reducesMotion: reducesMotion
        )
        return button
    }

    func updateUIView(_ button: LyricsOptionsMenuButton, context: Context) {
        let nextShowsTranslation = options.hasTranslation && showsTranslation
        let nextIsActive = nextShowsTranslation || options.activeLanguage != nil
        let stateChanged = button.currentShowsTranslation != nextShowsTranslation || button.currentIsActive != nextIsActive
        button.options = options
        button.geometry = geometry
        button.onToggleTranslation = onToggleTranslation
        button.onMenuVisibilityChange = onMenuVisibilityChange
        button.applyState(
            showsTranslation: nextShowsTranslation,
            visualDiameter: visualDiameter,
            hitDiameter: hitDiameter,
            controlScale: controlScale,
            animated: stateChanged && !reducesMotion,
            reducesMotion: reducesMotion
        )
    }

    static func dismantleUIView(_ button: LyricsOptionsMenuButton, coordinator: ()) {
        let onVisibilityChange = button.onMenuVisibilityChange
        button.onMenuVisibilityChange = nil
        button.options = LyricOptions()
        button.onToggleTranslation = nil
        onVisibilityChange?(false)
    }
}
