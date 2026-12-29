import SwiftUI
import UIKit

struct NowPlayingAudioQualityControl: View {
    let quality: PlayerAudioQuality?
    var openAudioQualitySettings: (() -> Void)?
    @Environment(PlayerState.self) private var player: PlayerState?
    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @State private var presenter = PlayerQualityPresentationController()
    @State private var displayedQuality: PlayerAudioQuality?

    private struct BadgeIdentity: Hashable {
        let title: String
        let kind: PlayerAudioQuality.Kind

        init(_ quality: PlayerAudioQuality) {
            title = quality.title
            kind = quality.kind
        }
    }

    init(quality: PlayerAudioQuality?, openAudioQualitySettings: (() -> Void)?) {
        self.quality = quality
        self.openAudioQualitySettings = openAudioQualitySettings
        _displayedQuality = State(initialValue: quality)
    }

    var body: some View {
        Button {
            guard let quality else { return }
            presenter.show(quality: quality, colorScheme: geometry?.presentationColorScheme ?? .dark,
                           openSettings: quality.allowsSettings ? openAudioQualitySettings : nil)
        } label: {
            ZStack {
                if let displayedQuality {
                    NowPlayingAudioQualityBadge(quality: displayedQuality)
                        .transition(.opacity)
                }
            }
            .frame(minWidth: 64, minHeight: 36)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(quality != nil)
        .accessibilityHidden(quality == nil)
        .accessibilityLabel("音频质量，\(quality?.title ?? displayedQuality?.title ?? "")")
        .accessibilityValue(quality?.detail ?? "")
        .accessibilityHint(playerText("显示当前播放资源的音频质量"))
        .background { NowPlayingQualityPresentation(controller: presenter) }
        .onChange(of: quality) { _, newQuality in
            updateDisplayedQuality(with: newQuality)
            if let newQuality {
                presenter.update(quality: newQuality,
                                 openSettings: newQuality.allowsSettings ? openAudioQualitySettings : nil)
            } else if player?.isLoading != true {
                clearDisplayedQuality()
                presenter.dismissIfNeeded()
            }
        }
        .onChange(of: player?.currentTrackTransitionKey) { _, _ in
            presenter.dismissIfNeeded()
            if quality == nil, player?.isLoading != true {
                clearDisplayedQuality()
            }
        }
        .onChange(of: player?.isLoading) { _, isLoading in
            if isLoading != true, quality == nil {
                clearDisplayedQuality()
                presenter.dismissIfNeeded()
            }
        }
    }

    private func clearDisplayedQuality() {
        guard displayedQuality != nil else { return }
        withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.2)) {
            displayedQuality = nil
        }
    }

    private func updateDisplayedQuality(with newQuality: PlayerAudioQuality?) {
        guard let newQuality else { return }
        let changed: Bool
        if let displayedQuality {
            changed = BadgeIdentity(displayedQuality) != BadgeIdentity(newQuality)
        } else {
            changed = true
        }
        guard changed else {
            displayedQuality = newQuality
            return
        }
        withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.25)) {
            displayedQuality = newQuality
        }
    }
}

private struct NowPlayingQualityPresentation: UIViewControllerRepresentable {
    let controller: PlayerQualityPresentationController

    func makeUIViewController(context: Context) -> PlayerQualityPresentationController { controller }

    func updateUIViewController(_ controller: PlayerQualityPresentationController, context: Context) {}

    static func dismantleUIViewController(_ controller: PlayerQualityPresentationController, coordinator: ()) {
        controller.presentedViewController?.dismiss(animated: false)
    }
}

private final class PlayerQualityPresentationController: UIViewController, UIViewControllerTransitioningDelegate {
    func dismissIfNeeded() {
        guard presentedViewController != nil else { return }
        dismiss(animated: true)
    }

    func show(quality: PlayerAudioQuality, colorScheme: ColorScheme, openSettings: (() -> Void)?) {
        guard presentedViewController == nil, let window = view.window else { return }
        let host = UIHostingController(rootView: information(quality: quality, openSettings: openSettings))
        host.overrideUserInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        host.view.backgroundColor = .clear
        host.modalPresentationStyle = .custom
        host.transitioningDelegate = self
        host.sizingOptions = [.preferredContentSize]
        host.preferredContentSize = host.sizeThatFits(in: CGSize(width: 320, height: window.bounds.height))
        present(host, animated: true)
    }

    func update(quality: PlayerAudioQuality, openSettings: (() -> Void)?) {
        guard let host = presentedViewController as? UIHostingController<PlayerQualityInformation> else { return }
        host.rootView = information(quality: quality, openSettings: openSettings)
    }

    private func information(quality: PlayerAudioQuality, openSettings: (() -> Void)?) -> PlayerQualityInformation {
        PlayerQualityInformation(quality: quality, canOpenSettings: openSettings != nil,
            openSettings: { [weak self] in self?.dismiss(animated: true, completion: openSettings) },
            done: { [weak self] in self?.dismiss(animated: true) })
    }

    func presentationController(forPresented presented: UIViewController, presenting: UIViewController?,
                                source: UIViewController) -> UIPresentationController? {
        QualityCardPresentation(presentedViewController: presented, presenting: presenting)
    }
    func animationController(forPresented presented: UIViewController, presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        QualityCardTransition(isPresenting: true)
    }
    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        QualityCardTransition(isPresenting: false)
    }
}

private final class QualityCardPresentation: UIPresentationController {
    private let dimming = UIControl()

    override var frameOfPresentedViewInContainerView: CGRect {
        guard let containerView else { return .zero }
        let safe = containerView.bounds.inset(by: containerView.safeAreaInsets)
        let size = presentedViewController.preferredContentSize
        let width = min(size.width, safe.width - 32)
        let height = min(size.height, safe.height - 32)
        return CGRect(x: safe.midX - width / 2, y: safe.midY - height / 2, width: width, height: height)
    }
    override func presentationTransitionWillBegin() {
        guard let containerView else { return }
        dimming.frame = containerView.bounds
        dimming.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dimming.backgroundColor = UIColor.black.withAlphaComponent(0.18)
        dimming.alpha = 0
        dimming.addTarget(self, action: #selector(close), for: .touchUpInside)
        dimming.accessibilityLabel = playerText("关闭音频信息")
        containerView.insertSubview(dimming, at: 0)
        presentedViewController.transitionCoordinator?.animate(alongsideTransition: { _ in
            self.dimming.alpha = 1
        })
    }
    override func dismissalTransitionWillBegin() {
        presentedViewController.transitionCoordinator?.animate(alongsideTransition: { _ in
            self.dimming.alpha = 0
        })
    }
    override func presentationTransitionDidEnd(_ completed: Bool) {
        if !completed { dimming.removeFromSuperview() }
    }
    override func dismissalTransitionDidEnd(_ completed: Bool) {
        if completed { dimming.removeFromSuperview() }
    }
    override func containerViewWillLayoutSubviews() {
        presentedView?.bounds.size = frameOfPresentedViewInContainerView.size
        presentedView?.center = CGPoint(x: frameOfPresentedViewInContainerView.midX,
                                        y: frameOfPresentedViewInContainerView.midY)
    }
    @objc private func close() { presentedViewController.dismiss(animated: true) }
}

private final class QualityCardTransition: NSObject, UIViewControllerAnimatedTransitioning {
    let isPresenting: Bool
    init(isPresenting: Bool) { self.isPresenting = isPresenting }
    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0.2 : (isPresenting ? 0.3 : 0.25)
    }
    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let key: UITransitionContextViewControllerKey = isPresenting ? .to : .from
        guard let controller = context.viewController(forKey: key),
              let view = context.view(forKey: isPresenting ? .to : .from) else {
            context.completeTransition(false); return
        }
        let scale = UIAccessibility.isReduceMotionEnabled ? 1.0 : 1.08
        if isPresenting {
            context.containerView.addSubview(view)
            view.frame = context.finalFrame(for: controller)
            view.alpha = 0
            view.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
        UIView.animate(withDuration: transitionDuration(using: context), delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState]) {
            view.alpha = self.isPresenting ? 1 : 0
            view.transform = self.isPresenting ? .identity : CGAffineTransform(scaleX: scale, y: scale)
        } completion: { _ in
            let completed = !context.transitionWasCancelled
            if !completed || !self.isPresenting { view.alpha = 1; view.transform = .identity }
            context.completeTransition(completed)
        }
    }
}

private struct PlayerQualityInformation: View {
    let quality: PlayerAudioQuality
    let canOpenSettings: Bool
    let openSettings: () -> Void
    let done: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var titleSize = 17
    @ScaledMetric(relativeTo: .body) private var symbolWidth = 66

    var body: some View {
        ViewThatFits(in: .vertical) {
            details.fixedSize(horizontal: false, vertical: true)
            ScrollView { details }
                .scrollBounceBehavior(.basedOnSize)
        }
        .frame(idealWidth: 320, maxWidth: 320)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 36))
    }

    private var details: some View {
        VStack(spacing: 0) {
            PlayerQualitySymbol()
                .fill(.secondary)
                .frame(width: symbolWidth, height: symbolWidth / PlayerQualitySymbol.aspectRatio)
                .accessibilityHidden(true)
                .padding(.top, 52)
                .padding(.bottom, 39)

            VStack(alignment: .leading, spacing: 8) {
                Text(quality.title).font(.system(size: titleSize, weight: .semibold))
                if let detail = quality.detail {
                    Text(detail).font(.system(size: titleSize, weight: .regular)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 30)
            .padding(.bottom, 20)

            if canOpenSettings {
                if usesVerticalButtons {
                    VStack(spacing: 8) { settingsButton; doneButton }
                        .padding(.horizontal, 16)
                } else {
                    HStack(spacing: 10) { settingsButton; doneButton }
                        .padding(.horizontal, 16)
                }
            } else {
                doneButton
                    .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    private var usesVerticalButtons: Bool {
        dynamicTypeSize.isAccessibilitySize || titleSize * 6 + 16 > 140
    }

    private func buttonHeight(for title: String) -> CGFloat {
        guard usesVerticalButtons else { return 48 }
        let bounds = (title as NSString).boundingRect(with: CGSize(width: 272, height: CGFloat.greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin, attributes: [.font: UIFont.systemFont(ofSize: titleSize, weight: .semibold)],
            context: nil)
        return max(48, ceil(bounds.height) + 16)
    }

    private var settingsButton: some View {
        PlayerQualityDialogButton(title: playerText("音频质量设置"), fontSize: titleSize,
                                  isPrimary: false, isEnabled: canOpenSettings,
                                  allowsWrapping: usesVerticalButtons, action: openSettings)
            .frame(height: buttonHeight(for: playerText("音频质量设置")))
    }

    private var doneButton: some View {
        PlayerQualityDialogButton(title: playerText("好"), fontSize: titleSize,
                                  isPrimary: true, isEnabled: true,
                                  allowsWrapping: usesVerticalButtons, action: done)
            .frame(height: buttonHeight(for: playerText("好")))
    }
}

private struct PlayerQualityDialogButton: UIViewRepresentable {
    let title: String
    let fontSize: CGFloat
    let isPrimary: Bool
    let isEnabled: Bool
    let allowsWrapping: Bool
    let action: () -> Void

    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func activate() { action() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton()
        button.addTarget(context.coordinator, action: #selector(Coordinator.activate), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        context.coordinator.action = action
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        let verticalInset: CGFloat = allowsWrapping ? 8 : 0
        configuration.contentInsets = NSDirectionalEdgeInsets(top: verticalInset, leading: 12,
                                                             bottom: verticalInset, trailing: 12)
        configuration.cornerStyle = .capsule
        configuration.titleLineBreakMode = allowsWrapping ? .byWordWrapping : .byClipping
        let isDark = context.environment.colorScheme == .dark
        let ink: UIColor = isDark ? .white : .black
        let inverseInk: UIColor = isDark ? .black : .white
        configuration.baseForegroundColor = isPrimary ? inverseInk : ink
        configuration.baseBackgroundColor = isPrimary
            ? ink
            : (isDark ? UIColor.white.withAlphaComponent(0.14) : UIColor.black.withAlphaComponent(0.08))
        let buttonFontSize = fontSize
        let buttonWeight: UIFont.Weight = isPrimary ? .semibold : .medium
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = .systemFont(ofSize: buttonFontSize, weight: buttonWeight)
            return attributes
        }
        button.configuration = configuration
        button.titleLabel?.numberOfLines = allowsWrapping ? 0 : 1
        button.isEnabled = isEnabled
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIButton, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 140, height: proposal.height ?? 48)
    }
}

struct NowPlayingAudioQualityBadge: View {
    let quality: PlayerAudioQuality
    @Environment(\.nowPlayingControlScale) private var controlScale
    @ScaledMetric(relativeTo: .caption2) private var fontSize = 11
    @ScaledMetric(relativeTo: .caption2) private var symbolWidth = 15
    @ScaledMetric(relativeTo: .caption2) private var lineHeight = 18.5

    var body: some View {
        let s = controlScale
        HStack(spacing: 4 * s) {
            PlayerQualitySymbol()
                .frame(width: symbolWidth * s, height: symbolWidth * s / PlayerQualitySymbol.aspectRatio)
            Text(quality.title)
                .font(.system(size: fontSize * s, weight: .medium))
                .contentTransition(.opacity)
        }
        .nowPlayingPlusLighter(NowPlayingVisualHierarchy.audioQualityTextOpacity)
        .padding(.horizontal, 7 * s)
        .frame(minHeight: lineHeight * s)
        .background {
            RoundedRectangle(cornerRadius: 4.5 * s)
                .fill(.white.opacity(NowPlayingVisualHierarchy.audioQualityBackgroundOpacity))
                .blendMode(.plusLighter)
        }
        .accessibilityHidden(true)
    }
}

/// 复刻 Apple Music 无损 / 高解析度无损三波交错徽标（196×105 矢量网格，180° 中心对称）。
private struct PlayerQualitySymbol: Shape {
    static let gridWidth: CGFloat = 196
    static let gridHeight: CGFloat = 105
    static let aspectRatio: CGFloat = gridWidth / gridHeight

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let width = Self.gridWidth
        let height = Self.gridHeight

        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x, y: y)
        }
        func rotated(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: width - x, y: height - y)
        }
        func addOuterWave(transform p: (CGFloat, CGFloat) -> CGPoint) {
            path.move(to: p(31.0, 0.0))
            path.addCurve(to: p(69.0, 52.5), control1: p(49.5, 0.0), control2: p(59.5, 24.0))
            path.addCurve(to: p(92.0, 94.5), control1: p(78.5, 80.5), control2: p(84.5, 94.5))
            path.addCurve(to: p(99.6, 92.2), control1: p(95.2, 94.5), control2: p(97.8, 93.8))
            path.addLine(to: p(103.8, 98.5))
            path.addCurve(to: p(89.0, 105.0), control1: p(99.4, 102.8), control2: p(94.8, 105.0))
            path.addCurve(to: p(51.5, 52.5), control1: p(70.5, 105.0), control2: p(61.5, 81.0))
            path.addCurve(to: p(47.0, 42.0), control1: p(49.5, 47.2), control2: p(48.2, 44.2))
            path.addCurve(to: p(44.5, 60.2), control1: p(45.8, 48.0), control2: p(45.0, 54.5))
            path.addCurve(to: p(38.0, 59.8), control1: p(43.9, 63.6), control2: p(38.6, 63.5))
            path.addCurve(to: p(43.5, 29.5), control1: p(39.4, 48.0), control2: p(41.2, 38.0))
            path.addCurve(to: p(28.5, 9.8), control1: p(38.5, 18.0), control2: p(34.5, 9.8))
            path.addCurve(to: p(6.8, 60.2), control1: p(17.5, 9.8), control2: p(10.5, 34.5))
            path.addCurve(to: p(0.0, 59.8), control1: p(6.2, 63.7), control2: p(0.6, 63.6))
            path.addCurve(to: p(31.0, 0.0), control1: p(3.5, 30.5), control2: p(13.0, 0.0))
            path.closeSubpath()
        }

        // 左波（含中波左起笔）
        addOuterWave(transform: point)

        // 中波主体（180° 自对称）
        path.move(to: point(69.0, 0.0))
        path.addCurve(to: point(106.5, 52.5), control1: point(87.5, 0.0), control2: point(97.0, 24.0))
        path.addCurve(to: point(129.5, 94.5), control1: point(116.0, 80.5), control2: point(122.0, 94.5))
        path.addCurve(to: point(137.1, 92.2), control1: point(132.7, 94.5), control2: point(135.3, 93.8))
        path.addLine(to: point(141.3, 98.5))
        path.addCurve(to: point(127.0, 105.0), control1: point(136.9, 102.8), control2: point(132.3, 105.0))
        path.addCurve(to: point(89.5, 52.5), control1: point(108.5, 105.0), control2: point(99.0, 81.0))
        path.addCurve(to: point(66.5, 10.5), control1: point(80.0, 24.5), control2: point(74.0, 10.5))
        path.addCurve(to: point(58.9, 12.8), control1: point(63.3, 10.5), control2: point(60.7, 11.2))
        path.addLine(to: point(54.7, 6.5))
        path.addCurve(to: point(69.0, 0.0), control1: point(59.1, 2.2), control2: point(63.7, 0.0))
        path.closeSubpath()

        // 右波（左波的 180° 中心对称，含中波右收笔）
        addOuterWave(transform: rotated)

        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / width, y: rect.height / height))
    }
}
