import FrontAMCore
import FrontAMNavigation
import SwiftUI
import Testing
import UIKit

@Suite("Immersive zoom transition")
@MainActor
struct ImmersiveZoomTransitionTests {
    private enum Route: Hashable { case album, featured }

    @Test("Zoom transition stays enabled in both standard and immersive modes")
    func zoomTransitionRemainsEnabledInImmersiveMode() {
        for immersive in [false, true] {
            let stack = FrontAMNavigationStack<Route, Route>(
                previewRoute: { $0 },
                zoomAlignment: { _ in { $0.libraryArtworkAlignmentRect() } }
            )
            var environment = EnvironmentValues()
            environment.immersiveCollectionDetailEnabled = immersive
            stack.configure(environment: environment) { _ in AnyView(Color.clear) }
            let nav = stack.makeNavigationController(root: AnyView(Color.clear))
            let source = UIView(frame: CGRect(x: 0, y: 0, width: 120, height: 120))

            stack.open(.album, source: source, animated: false)
            #expect(nav.topViewController?.preferredTransition != nil)

            stack.open(.featured, source: source, animated: false)
            #expect(nav.topViewController?.preferredTransition != nil)
        }
    }

    @Test("Alignment rect respects zoom target flag and expands to centered filled square when enabled")
    func alignmentRectRespectsZoomTargetAndFilledSquareFlags() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let rect = CGRect(x: 0, y: 0, width: 402, height: 540)
        let surface = LibraryArtworkSurfaceView(frame: rect)
        container.addSubview(surface)

        surface.isZoomAlignmentTarget = false
        #expect(container.libraryArtworkAlignmentRect() == nil)

        surface.isZoomAlignmentTarget = true
        surface.alignsZoomToFilledSquare = false
        #expect(container.libraryArtworkAlignmentRect() == rect)

        surface.alignsZoomToFilledSquare = true
        let expectedSide: CGFloat = 540
        let expected = CGRect(
            x: rect.midX - expectedSide / 2,
            y: rect.midY - expectedSide / 2,
            width: expectedSide,
            height: expectedSide
        )
        #expect(container.libraryArtworkAlignmentRect() == expected)
    }
}
