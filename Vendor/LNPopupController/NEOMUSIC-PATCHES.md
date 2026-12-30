# LNPopupController baseline and minimal patches

Upstream 4.6.7, commit `96410b2498fabf227ea494bf09963a79c505e892`.
Source and `LICENSE` copied from upstream; no NeoDizzy project/configuration imported.

Runtime modifications extracted from NeoDizzy current source:
- `LNPopupController/LNPopupController/Private/Titles/_LNPopupTitlesController.m`: custom SwiftUI titles fill available title slot so height and hit testing are correct.
- `LNPopupController/LNPopupController/Private/Titles/_LNPopupTitlesPagingController.m`: disable inactive paging scroll gestures while preserving custom title interaction; restore interaction after cancelled/short drag.

Local presentation correction:
- `LNPopupController/LNPopupController/Private/LNPopupController.mm`: execute nonanimated presentation inside UIKit's
  `performWithoutAnimation` scope so hosted-title and tab-bar layout share its
  animation policy. Complete floating-bar ordering for both animated and immediate
  presentation using the existing native layout operation. The open and close
  animator keeps touch delivery enabled. A new pull that starts while the player
  is still springing back stops that animator where it is and continues the drag,
  so the screen corners stay on and the pan is not rebound under the finger. Attach the dismiss pan to opening content before starting the spring so a new downward gesture can interrupt it. Keep screen corners off while open unless a dismiss drag or open/close animation is actively running, and clear them if a non-dismiss gesture ends without transitioning. Synchronize `LNPopupBarEnvironmentTrait` back to `Regular` on trait changes and suppress `Inline` minimization when hosting a floating iPad tab bar so widening from a minimized compact window restores the pad bar layout.
- `LNPopupController/LNPopupController/Private/TransitionAnimators/_LNPopupTransitionAnimator.mm`, `LNPopupController/LNPopupController/Private/LNPopupImageView+Private.h`, and `LNPopupController/LNPopupController/Private/LNPopupImageView.mm`: carry the mini-player's resolved interface style
  into the sibling glass transition wrapper, so opening and closing retain the
  endpoint appearance even when the page overrides the system style. Preserve `LNPopupBarImageView.requestedAlpha` instead of the clamped `alpha` across open/close transitions so artwork does not remain permanently hidden after a narrow-bar transition.
- `LNPopupController/LNPopupController/Private/LNPopupBar.mm`: extend the compact custom-title viewport to the artwork edge; the SwiftUI title preserves its resting inset and owns swipe fading. Forward the bar placement trait to the detached SwiftUI toolbar
  hosts at attachment and on trait changes. Buttons can adapt locally without
  resubmitting the popup item or rebuilding the full-screen content. Detect bar button items re-parented back into the off-screen SwiftUI toolbar hosts (for example during rotation) and re-attach them to `_toolbar`.
- `LNPopupController/LNPopupController/Private/UIViewController+LNPopupSupport.mm`: the transition lock no longer drops hits
  or disables the window. Opening and closing still animate and still lock rotation.

iOS 27 SDK deprecation cleanup (preserving runtime behavior on iOS 27+ floating glass bars):
- Migrate trait observers from `traitCollectionDidChange:` to `registerForTraitChanges:` in `LNPopupController/LNPopupController/Private/LNPopupBar.mm`, `LNPopupController/LNPopupController/Private/LNPopupImageView.mm`, `LNPopupController/LNPopupController/Private/_LNPopupBackgroundShadowView.mm`, and `LNPopupController/LNPopupController/Private/TransitionAnimators/_LNPopupTransitionView.mm`.
- Resolve screen refresh rate, scale, and interface orientation from the active `UIWindowScene` / `traitCollection` instead of `UIScreen.mainScreen` and `windowScene.interfaceOrientation` in `LNPopupController/LNPopupController/Private/Appearance/LNPopupBarAppearance.mm`, `LNPopupController/LNPopupController/Private/LNPopupBar.mm`, `LNPopupController/LNPopupController/Private/LNPopupCloseButton.mm`, `LNPopupController/LNPopupController/Private/LNPopupController.mm`, `LNPopupController/LNPopupController/Private/Minimization/UIToolbar+LNPopupInheritedBarMetricsSupport.mm`, `LNPopupController/LNPopupController/Private/Titles/MarqueeLabel.mm`, `LNPopupController/LNPopupController/Private/Titles/_LNPopupTitleLabelWrapper.m`, and `LNPopupController/LNPopupController/Private/_LNPopupBarBackgroundMaskView.mm`.
- Normalize legacy bar/close-button raw values and remove pre-iOS 26 non-floating docking/shine branches in `LNPopupController/LNPopupController/Private/LNPopupBar.mm`, `LNPopupController/LNPopupController/Private/LNPopupCloseButton+Private.h`, `LNPopupController/LNPopupController/Private/LNPopupCloseButton.mm`, `LNPopupController/LNPopupController/Private/LNPopupContentView.mm`, `LNPopupController/LNPopupController/Private/LNPopupController.mm`, `LNPopupController/LNPopupController/Private/Titles/_LNPopupTitlesController.m`, and `LNPopupController/LNPopupController/Private/UIViewController+LNPopupSupportPrivate.mm`.

Package-only adjustment: omit unused Xcode project from vendor tree and manifest exclude list. No external-accessory portal API, global-hook-disable build flag or obsolete native presentation fork is included.
