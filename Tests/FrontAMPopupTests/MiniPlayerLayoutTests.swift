import LNPopupController
import SwiftUI
import Testing
import UIKit
@testable import FrontAMPopup

@Suite("MiniPlayer layout mode and popup bar recovery")
@MainActor
struct MiniPlayerLayoutTests {
    @Test("Compact horizontal size class always uses phone compact layout")
    func compactHorizontalSizeClass() {
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .compact,
            idiom: .phone,
            isInline: false,
            effectiveContentWidth: 360,
            fallbackBarWidth: 393
        ) == .phoneCompact)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .compact,
            idiom: .phone,
            isInline: true,
            effectiveContentWidth: 240,
            fallbackBarWidth: 466
        ) == .phoneCompact)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .compact,
            idiom: .pad,
            isInline: false,
            effectiveContentWidth: 400,
            fallbackBarWidth: 420
        ) == .phoneCompact)
    }

    @Test("Inline minimized regular bar always downgrades to phone compact")
    func inlineMinimizedRegularBar() {
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .phone,
            isInline: true,
            effectiveContentWidth: 275,
            fallbackBarWidth: 669
        ) == .phoneCompact)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .phone,
            isInline: true,
            effectiveContentWidth: 600,
            fallbackBarWidth: 669
        ) == .phoneCompact)
    }

    @Test("Effective capsule width chooses phoneCompact, padNarrow, and padWide")
    func effectiveContentWidthThresholds() {
        // Duo inner portrait above bottom tab bar (~400pt effective capsule in 669pt screen)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .phone,
            isInline: false,
            effectiveContentWidth: 400,
            fallbackBarWidth: 669
        ) == .phoneCompact)

        // Medium split window (460..<560pt)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .pad,
            isInline: false,
            effectiveContentWidth: 500,
            fallbackBarWidth: 540
        ) == .padNarrow)

        // Duo inner landscape (~770pt capsule) and iPad wide (~700pt capsule)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .phone,
            isInline: false,
            effectiveContentWidth: 770,
            fallbackBarWidth: 951
        ) == .padWide)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .pad,
            isInline: false,
            effectiveContentWidth: 700,
            fallbackBarWidth: 1194
        ) == .padWide)
    }

    @Test("Pre-layout fallback avoids wide flash on Duo inner portrait while keeping iPad and Duo landscape wide")
    func preLayoutFallback() {
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .phone,
            isInline: false,
            effectiveContentWidth: 0,
            fallbackBarWidth: 669
        ) == .phoneCompact)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .phone,
            isInline: false,
            effectiveContentWidth: 0,
            fallbackBarWidth: 951
        ) == .padWide)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .pad,
            isInline: false,
            effectiveContentWidth: 0,
            fallbackBarWidth: 1194
        ) == .padWide)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .pad,
            isInline: false,
            effectiveContentWidth: 0,
            fallbackBarWidth: 500
        ) == .padNarrow)
    }

    @Test("LNPopupBar re-attaches trailing bar button custom views detached by an off-screen host")
    func popupBarRecoversDetachedTrailingButton() {
        let host = UIViewController()
        let content = UIViewController()
        let window = UIWindow()
        window.frame = CGRect(x: 0, y: 0, width: 951, height: 669)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()

        let leadingView = UIView(frame: CGRect(x: 0, y: 0, width: 120, height: 40))
        let trailingView = UIView(frame: CGRect(x: 0, y: 0, width: 110, height: 40))
        let leadingItem = UIBarButtonItem(customView: leadingView)
        let trailingItem = UIBarButtonItem(customView: trailingView)
        content.popupItem.title = "Lemon"
        content.popupItem.leadingBarButtonItems = [leadingItem]
        content.popupItem.trailingBarButtonItems = [trailingItem]

        host.popupBar.barStyle = .floating
        host.presentPopupBar(with: content, animated: false)
        host.view.layoutIfNeeded()
        host.popupBar.layoutIfNeeded()
        #expect(trailingView.isDescendant(of: host.popupBar))

        // Simulate an off-screen hidden toolbar stealing the shared UIBarButtonItem custom view on rotation.
        let offscreenHost = UIView(frame: CGRect(x: 4000, y: 0, width: 400, height: 400))
        window.addSubview(offscreenHost)
        offscreenHost.addSubview(trailingView)
        #expect(!trailingView.isDescendant(of: host.popupBar))

        host.popupBar.setNeedsLayout()
        host.popupBar.layoutIfNeeded()
        #expect(trailingView.isDescendant(of: host.popupBar))

        host.dismissPopupBar(animated: false)
        offscreenHost.removeFromSuperview()
    }

    @Test("LNPopupBar artwork alpha recovers after widening from a narrow open/close transition")
    func popupBarArtworkAlphaRecoversAfterNarrowTransition() async {
        let host = UIViewController()
        let content = UIViewController()
        let window = UIWindow()
        window.frame = CGRect(x: 0, y: 0, width: 320, height: 669)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()

        let leadingView = UIView()
        leadingView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingView.widthAnchor.constraint(equalToConstant: 190),
            leadingView.heightAnchor.constraint(equalToConstant: 40),
        ])
        let trailingView = UIView()
        trailingView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            trailingView.widthAnchor.constraint(equalToConstant: 112),
            trailingView.heightAnchor.constraint(equalToConstant: 40),
        ])
        content.popupItem.title = "Lemon"
        content.popupItem.image = UIImage(systemName: "music.note")
        content.popupItem.leadingBarButtonItems = [UIBarButtonItem(customView: leadingView)]
        content.popupItem.trailingBarButtonItems = [UIBarButtonItem(customView: trailingView)]

        host.popupBar.barStyle = .floating
        host.presentPopupBar(with: content, animated: false)
        host.view.layoutIfNeeded()
        host.popupBar.layoutIfNeeded()

        // Too narrow for leading + trailing + artwork -> LNPopupBar clamps allowedAlpha to 0.
        #expect(host.popupBar.imageView.alpha == 0)

        // Open and close the popup with transition animator while narrow; requestedAlpha must remain 1.
        await withCheckedContinuation { continuation in
            host.openPopup(animated: true) {
                continuation.resume()
            }
        }
        await withCheckedContinuation { continuation in
            host.closePopup(animated: true) {
                continuation.resume()
            }
        }

        // Widen back to Duo inner landscape width -> artwork must reappear.
        window.frame = CGRect(x: 0, y: 0, width: 951, height: 669)
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        host.popupBar.setNeedsLayout()
        host.popupBar.layoutIfNeeded()

        #expect(host.popupBar.imageView.alpha == 1)

        host.dismissPopupBar(animated: false)
    }

    @Test("iPad regular window ignores stale inline flag from prior compact minimization")
    func iPadRegularIgnoresStaleInlineFlag() {
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .pad,
            isInline: true,
            effectiveContentWidth: 700,
            fallbackBarWidth: 1024
        ) == .padWide)
        #expect(MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: .regular,
            idiom: .pad,
            isInline: true,
            effectiveContentWidth: 500,
            fallbackBarWidth: 680
        ) == .padNarrow)
    }

    @Test("PopupBarLayoutMetrics ignores effectiveContentWidth measured under a different horizontalSizeClass")
    func layoutMetricsIgnoresStaleSizeClassWidth() {
        let metrics = PopupBarLayoutMetrics()
        metrics.effectiveContentWidth = 340
        metrics.effectiveContentWidthSizeClass = .compact

        #expect(metrics.effectiveContentWidth(for: .compact) == 340)
        #expect(metrics.effectiveContentWidth(for: .regular) == 0)

        metrics.effectiveContentWidth = 700
        metrics.effectiveContentWidthSizeClass = .regular
        #expect(metrics.effectiveContentWidth(for: .regular) == 700)
        #expect(metrics.effectiveContentWidth(for: .compact) == 0)
    }

    @Test("LNPopupBar resets inline environment trait when iPad tab bar widens from compact to regular")
    func popupBarResetsInlineEnvironmentOnPadWidening() {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let tabs = UITabBarController()
        tabs.mode = .tabSidebar
        tabs.setTabs([
            UITab(title: "Home", image: UIImage(systemName: "house"), identifier: "home") { _ in UIViewController() },
        ], animated: false)
        tabs.traitOverrides.horizontalSizeClass = .compact

        let content = UIViewController()
        content.popupItem.title = "Song"

        let window = UIWindow()
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        tabs.view.layoutIfNeeded()

        tabs.presentPopupBar(with: content, animated: false)
        tabs.view.layoutIfNeeded()
        tabs.popupBar.traitOverrides[LNPopupBar.EnvironmentTrait.self] = .inline
        content.traitOverrides[LNPopupBar.EnvironmentTrait.self] = .inline
        tabs.popupBar.layoutIfNeeded()
        #expect(tabs.popupBar.traitCollection.popupBarEnvironment == .inline)

        window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        tabs.traitOverrides.horizontalSizeClass = .regular
        tabs.view.frame = window.bounds
        tabs.view.setNeedsLayout()
        tabs.view.layoutIfNeeded()
        tabs.popupBar.setNeedsLayout()
        tabs.popupBar.layoutIfNeeded()

        #expect(tabs.popupBar.traitCollection.popupBarEnvironment == .regular)

        tabs.dismissPopupBar(animated: false)
    }
}
