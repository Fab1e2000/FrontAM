import FrontAMNavigation
import SwiftUI
import Testing
import UIKit

@Suite("Navigation stack chrome")
@MainActor
struct NavigationStackChromeTests {
    private enum Route: Hashable { case detail }

    @Test("makeNavigationController initializes colorScheme to match rootColorScheme")
    func makeNavigationControllerInitializesRootColorScheme() {
        let stack = FrontAMNavigationStack<Route, Route>(previewRoute: { $0 })
        _ = stack.makeNavigationController(root: AnyView(EmptyView()), rootColorScheme: .dark)
        #expect(stack.displayedChrome?.colorScheme == .dark)
        #expect(stack.colorScheme == .dark)
    }

    @Test("Modal presentation during pop does not block displayedChrome from settling to root")
    func modalPresentationDuringPopDoesNotBlockDisplayedChrome() async throws {
        let stack = FrontAMNavigationStack<Route, Route>(previewRoute: { $0 })
        let nav = stack.makeNavigationController(root: AnyView(Color.white))
        let rootHost = UIViewController()
        rootHost.addChild(nav)
        nav.view.frame = rootHost.view.bounds
        nav.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        rootHost.view.addSubview(nav.view)
        nav.didMove(toParent: rootHost)

        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 874)) as! UIWindow
        window.rootViewController = rootHost
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        let rootPage = try #require(nav.viewControllers.first as? FrontAMNavigationPage<Route>)
        let detail = stack.makePage(AnyView(Color.black), route: .detail)
        detail.chrome.setColorScheme(.dark)
        nav.pushViewController(detail, animated: false)

        let pushDeadline = ContinuousClock.now + .seconds(3)
        while stack.displayedChrome !== detail.chrome && ContinuousClock.now < pushDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(stack.displayedChrome === detail.chrome)
        #expect(stack.displayedChrome?.colorScheme == .dark)

        // Start animated pop, then immediately present a modal sheet on the ancestor while pop is in flight.
        nav.popViewController(animated: true)
        let modal = UIViewController()
        modal.modalPresentationStyle = .pageSheet
        rootHost.present(modal, animated: true)

        let popDeadline = ContinuousClock.now + .seconds(5)
        while (stack.displayedChrome !== rootPage.chrome || stack.colorScheme != nil) && ContinuousClock.now < popDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(nav.topViewController === rootPage)
        #expect(stack.colorScheme == nil)
        #expect(stack.displayedChrome === rootPage.chrome)
        #expect(stack.displayedChrome?.colorScheme == nil)

        modal.dismiss(animated: false)
    }

    @Test("Popping a dark detail page back to split host clears displayedChrome and hides outer nav bar")
    func splitHostPopClearsDisplayedChromeAndRestoresHiddenNavBar() async throws {
        let stack = FrontAMNavigationStack<Route, Route>(previewRoute: { $0 })
        let nav = stack.makeSplitViewController(
            primary: AnyView(Color.white),
            primaryTitle: "艺人",
            secondary: AnyView(Color.white),
            compact: AnyView(Color.white)
        )
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 1024, height: 768)) as! UIWindow
        window.rootViewController = nav
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        let splitHost = try #require(nav.viewControllers.first)
        #expect(splitHost.title == "艺人")
        #expect(nav.isNavigationBarHidden == true)

        let detail = stack.makePage(AnyView(Color.black), route: .detail)
        detail.chrome.setColorScheme(.dark)
        nav.pushViewController(detail, animated: false)

        let pushDeadline = ContinuousClock.now + .seconds(3)
        while stack.displayedChrome !== detail.chrome && ContinuousClock.now < pushDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(stack.displayedChrome === detail.chrome)
        #expect(stack.colorScheme == .dark)
        #expect(nav.isNavigationBarHidden == false)

        nav.popViewController(animated: false)

        let popDeadline = ContinuousClock.now + .seconds(3)
        while (stack.displayedChrome != nil || stack.colorScheme != nil) && ContinuousClock.now < popDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(nav.topViewController === splitHost)
        #expect(stack.displayedChrome == nil)
        #expect(stack.colorScheme == nil)
        #expect(nav.isNavigationBarHidden == true)
    }
}
