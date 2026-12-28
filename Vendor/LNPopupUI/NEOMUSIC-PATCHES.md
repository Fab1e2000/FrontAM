# LNPopupUI source baseline

Upstream: https://github.com/LeoNatan/LNPopupUI.git
Version: 4.0.6 (`d289b7042cdd62984bdaf99903b83672a54fc96d`).

Only `Sources`, `Package.swift`, and `LICENSE` are vendored from the upstream revision, not a wholesale copy of NeoDizzy's fork.

Runtime patches extracted from NeoDizzy: `PopupItemViewImage` and its image-host adapter (`createOrUpdateCustomImageAdapter`) retain custom mini artwork; `pendingNativeOpenState` synchronizes interactive native open/close with SwiftUI binding updates; `popupTransitionTarget(isEnabled:)` gates transition target lookup when the artwork target is hidden or outside its viewport; `popupStatusBarStyle(_:)` and `LNPopupProxyViewController.childForStatusBarStyle` forward status bar style updates while the popup is open without altering the host window color scheme.

The container forwards SwiftUI's `Transaction.disablesAnimations` to native popup
presentation and dismissal. Restoring a paused queue can present the bar without
an entrance animation while user-driven popup transitions retain native animation.
The local LNPopupController owns the synchronous presentation layout and floating
bar ordering for this immediate path.

The local LNPopupController package uses upstream 4.6.7, LNSwiftUIUtils 1.1.5, and
LNSystemMarqueeLabel 0.1.2; the checked-in
`../../Examples/FrontAMShowcase/FrontAMShowcase.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`
records their revisions.

Custom-title `PopupItem` values (both trailing-only and leading+trailing button
initializers) accept optional accessibility labels and hints. Type erasure
preserves these values and each native update assigns them through
`LNPopupItem.accessibilityLabel` and `accessibilityHint`, including clearing prior
metadata when the new item supplies `nil`. Existing initializers default to `nil`.
NeoMusic uses this public metadata path for Chinese mini-player announcements.

Package-level target inlining and iOS 27 compatibility:
- `Sources/LNPopupUI/LNPopupContentHostingController.swift` calls
  `layerBasedTransitionViewForPopupTransition` directly because `FrontAM` targets
  iOS 26.0+ (where the legacy `< iOS 26` view-based helper is obsoleted).
- `Sources/LNPopupUI/Private/LNPopupProxyViewController.swift` routes bar shine
  through `floatingBackgroundEffect` (`UIGlassEffect.shiny`) and omits the
  deprecated pre-iOS 26 safe-area bar extension property so iOS 26+ / iOS 27 SDK
  builds compile without deprecation warnings.
- `Sources/LNPopupUI/Private/Utils.swift` triggers a popup bar layout pass if an
  off-screen `LNPopupBarItemAdapter` (iOS 27+) or `LNPopupBarItemLegacyAdapter`
  (iOS 26) re-parents shared `UIBarButtonItem` views out of `LNPopupBar` during
  rotation or layout.
