@testable import FrontAMNavigation
import SwiftUI
import UIKit
import XCTest

final class TabOrderTests: XCTestCase {
    private let order = FrontAMTabOrder(fixed: ["search"], reorderable: ["home", "library"],
                                        fallback: "home", maxVisible: 2, decode: { $0 }, encode: { $0 })

    @MainActor func testSearchRefreshPreservesMarkedTextUntilCommitted() throws {
        var value = ""
        var changes: [String] = []
        let binding = Binding(get: { value }, set: { value = $0; changes.append($0) })
        let presentation = FrontAMSearchPresentation(query: binding, prompt: "", isSearching: { true },
            isSubmitted: { false }, onPresent: {}, onDismiss: {}, onSubmit: {}, onResumeEditing: {})
        let chrome = FrontAMNavigationChrome(isRoot: true, title: "", mode: .never)
        let controller = UIViewController()
        chrome.attach(controller)
        chrome.setSearchPage(presentation)
        let search = try XCTUnwrap(controller.navigationItem.searchController)
        let field = search.searchBar.searchTextField
        field.setMarkedText("bei", selectedRange: NSRange(location: 3, length: 0))
        XCTAssertNotNil(field.markedTextRange)
        chrome.updateSearchResults(for: search)
        chrome.setSearchPage(presentation)
        XCTAssertEqual(field.text, "bei")
        XCTAssertNotNil(field.markedTextRange)
        XCTAssertTrue(changes.isEmpty)
        field.setMarkedText("北", selectedRange: NSRange(location: 1, length: 0))
        field.unmarkText()
        chrome.updateSearchResults(for: search)
        chrome.setSearchPage(presentation)
        XCTAssertEqual(value, "北")
        XCTAssertEqual(changes, ["北"])
    }

    @MainActor func testHiddenTabsAreLazyAndReinsertingVisitedTabPreservesItsNativeStack() throws {
        var visible = ["library"]
        let library = FrontAMTabItem(id: "library", identifier: "library", title: "Library",
                                     makeController: { UIViewController() })
        var opened = 0
        let candidates = (0..<1000).map { n in
            FrontAMTabItem(id: String(n), identifier: String(n), title: "Playlist \(n)", makeController: {
                opened += 1
                return UINavigationController(rootViewController: UIViewController())
            })
        }
        let tabs = FrontAMTabs(selection: .constant("library"), order: { visible }) { _ in [library] + candidates }
        let coordinator = tabs.makeCoordinator()
        let controller = UITabBarController()
        coordinator.updateItems([library] + candidates, retaining: { _ in false })
        coordinator.apply(visible, to: controller, animated: false)
        XCTAssertEqual(Array(coordinator.builtTabs.keys), ["library"])
        XCTAssertEqual(opened, 0)
        visible = ["library", "42"]
        coordinator.updateItems([library, candidates[42]], retaining: { $0 == "42" })
        coordinator.apply(visible, to: controller, animated: false)
        let original = try XCTUnwrap(controller.tabs.last)
        let stack = try XCTUnwrap(original.viewController as? UINavigationController)
        let detail = UIViewController()
        stack.pushViewController(detail, animated: false)
        visible = ["library"]
        coordinator.updateItems([library], retaining: { $0 == "42" })
        coordinator.apply(visible, to: controller, animated: false)
        visible = ["library", "42"]
        coordinator.updateItems([library, candidates[42]], retaining: { _ in false })
        coordinator.apply(visible, to: controller, animated: false)
        XCTAssertTrue(controller.tabs.last === original)
        XCTAssertTrue((controller.tabs.last?.viewController as? UINavigationController)?.topViewController === detail)
        XCTAssertEqual(opened, 1)
        visible = ["library"]
        coordinator.updateItems([library], retaining: { _ in false })
        coordinator.apply(visible, to: controller, animated: false)
        XCTAssertNil(coordinator.builtTabs["42"])
    }

    func testOrdersKnownTabsAndKeepsSearchFixed() {
        XCTAssertEqual(order.displayed(order: "unknown,search,library,library", hidden: nil),
                       ["library", "home", "search"])
        XCTAssertEqual(order.displayed(order: "home,library", hidden: "search,library"), ["home", "search"])
        XCTAssertEqual(order.displayed(order: "", hidden: "home,library"), ["home", "search"])
        XCTAssertEqual(order.displayed(order: "mix,home", hidden: nil, additional: ["mix", "other"]),
                       ["mix", "home", "search"])
    }

    func testStorageHonorsIndependentKeys() throws {
        let suite = "frontam.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = FrontAMTabStorage(orderKey: "first-order", hiddenKey: "first-hidden", defaults: defaults)
        let second = FrontAMTabStorage(orderKey: "second-order", hiddenKey: "second-hidden", defaults: defaults)

        defaults.set(order.raw(["library", "home"]), forKey: first.orderKey)
        defaults.set("home", forKey: first.hiddenKey)
        XCTAssertEqual(first.order, "library,home")
        XCTAssertEqual(first.hidden, "home")
        XCTAssertNil(second.order)
        XCTAssertNil(second.hidden)
    }

    @MainActor func testStaleSwiftUIRenderDuringNativeTabSwitchDoesNotSnapBack() throws {
        var selection = "home"
        let order = ["home", "library", "search"]
        let binding = Binding(get: { selection }, set: { selection = $0 })
        let items = [
            FrontAMTabItem(id: "home", identifier: "home", title: "Home", makeController: { UIViewController() }),
            FrontAMTabItem(id: "library", identifier: "library", title: "Library", makeController: { UIViewController() }),
            FrontAMTabItem(id: "search", identifier: "search", title: "Search", isSearch: true, makeController: { UIViewController() }),
        ]
        let tabs = FrontAMTabs(selection: binding, order: { order }) { _ in items }
        let coordinator = tabs.makeCoordinator()
        let controller = UITabBarController()
        controller.delegate = coordinator
        coordinator.updateItems(items, retaining: { _ in true })
        coordinator.apply(order, to: controller, animated: false)
        coordinator.syncSelection("home", desired: order, in: controller)

        let homeTab = try XCTUnwrap(coordinator.builtTabs["home"])
        let libraryTab = try XCTUnwrap(coordinator.builtTabs["library"])
        let searchTab = try XCTUnwrap(coordinator.builtTabs["search"])
        XCTAssertTrue(controller.selectedTab === homeTab)

        // User taps Library natively; UIKit updates selectedTab and notifies delegate.
        controller.selectedTab = libraryTab
        coordinator.tabBarController(controller, didSelectTab: libraryTab, previousTab: homeTab)
        XCTAssertEqual(selection, "library")

        // Stale SwiftUI render arrives carrying pre-tap "home" selection: must NOT snap back.
        coordinator.syncSelection("home", desired: order, in: controller)
        XCTAssertTrue(controller.selectedTab === libraryTab)
        XCTAssertEqual(selection, "library")

        // Rapid second tap to Search before SwiftUI delivers "library".
        controller.selectedTab = searchTab
        coordinator.tabBarController(controller, didSelectTab: searchTab, previousTab: libraryTab)
        XCTAssertEqual(selection, "search")

        // Stale intermediate renders ("home" and "library") must NOT snap back from Search.
        coordinator.syncSelection("home", desired: order, in: controller)
        XCTAssertTrue(controller.selectedTab === searchTab)
        coordinator.syncSelection("library", desired: order, in: controller)
        XCTAssertTrue(controller.selectedTab === searchTab)

        // Once SwiftUI catches up to "search", subsequent programmatic changes work normally.
        coordinator.syncSelection("search", desired: order, in: controller)
        XCTAssertTrue(controller.selectedTab === searchTab)

        selection = "home"
        coordinator.syncSelection("home", desired: order, in: controller)
        XCTAssertTrue(controller.selectedTab === homeTab)
        XCTAssertEqual(selection, "home")
    }

    @MainActor func testRoundTripTabSwitchesWithPendingNavigationEnvironmentStaySelected() async throws {
        struct TabSwitchHost: View {
            @State var selection = "library"
            let homeNav = FrontAMNavigationStack<String, String>(previewRoute: { $0 })
            let libraryNav = FrontAMNavigationStack<String, String>(previewRoute: { $0 })
            let searchNav = FrontAMNavigationStack<String, String>(previewRoute: { $0 })

            var body: some View {
                FrontAMTabs(
                    selection: $selection,
                    order: { ["home", "library", "search"] }
                ) { env in
                    homeNav.configure(environment: env, destination: { _ in AnyView(Color.red) })
                    libraryNav.configure(environment: env, destination: { _ in AnyView(Color.blue) })
                    searchNav.configure(environment: env, destination: { _ in AnyView(Color.green) })
                    return [
                        FrontAMTabItem(id: "home", identifier: "home", title: "Home", makeController: {
                            homeNav.makeNavigationController(root: AnyView(Text("Home")), rootTitle: "Home")
                        }),
                        FrontAMTabItem(id: "library", identifier: "library", title: "Library", makeController: {
                            libraryNav.makeNavigationController(root: AnyView(Text("Library")), rootTitle: "Library")
                        }),
                        FrontAMTabItem(id: "search", identifier: "search", title: "Search", isSearch: true, makeController: {
                            searchNav.makeNavigationController(root: AnyView(Text("Search")), rootTitle: "Search")
                        }),
                    ]
                }
            }
        }

        let host = UIHostingController(rootView: TabSwitchHost())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = host
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))

        func findTabBarController(in vc: UIViewController?) -> UITabBarController? {
            if let tbc = vc as? UITabBarController { return tbc }
            for child in vc?.children ?? [] {
                if let found = findTabBarController(in: child) { return found }
            }
            return nil
        }

        let tbc = try XCTUnwrap(findTabBarController(in: host))
        var tabButtons: [UIControl] = []
        func collectButtons(in view: UIView) {
            if let control = view as? UIControl,
               String(describing: type(of: view)).contains("TabButton"),
               view.bounds.width > 60 {
                tabButtons.append(control)
            }
            for subview in view.subviews { collectButtons(in: subview) }
        }
        collectButtons(in: tbc.tabBar)
        XCTAssertGreaterThanOrEqual(tabButtons.count, 3)

        let sequence: [(Int, String)] = [
            (0, "home"),
            (1, "library"),
            (2, "com.apple.UIKit.Search"),
            (1, "library"),
            (0, "home"),
        ]
        for (index, expectedID) in sequence {
            tabButtons[index].sendActions(for: .primaryActionTriggered)
            try await Task.sleep(for: .milliseconds(250))
            XCTAssertEqual(tbc.selectedTab?.identifier, expectedID)
        }
    }

    @MainActor func testSidebarGroupSelectionKeepsSelectedChild() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        var selection = "home"
        let order = ["home", "search"]
        let groups = [
            FrontAMTabGroup(identifier: "sidebar.playlists", title: "播放列表",
                            children: ["playlists", "favorites", "pl-1"], sidebarOnly: true),
        ]
        let binding = Binding(get: { selection }, set: { selection = $0 })
        let items: [FrontAMTabItem<String>] = [
            FrontAMTabItem(id: "home", identifier: "home", title: "Home", makeController: { UIViewController() }),
            FrontAMTabItem(id: "search", identifier: "search", title: "Search", isSearch: true, makeController: { UIViewController() }),
            FrontAMTabItem(id: "playlists", identifier: "playlists", title: "All Playlists", makeController: {
                let vc = UIViewController(); vc.title = "playlists"; return vc
            }),
            FrontAMTabItem(id: "favorites", identifier: "favorites", title: "Favorites", makeController: {
                let vc = UIViewController(); vc.title = "favorites"; return vc
            }),
            FrontAMTabItem(id: "pl-1", identifier: "pl-1", title: "My Playlist", makeController: {
                let vc = UIViewController(); vc.title = "pl-1"; return vc
            }),
        ]
        let tabs = FrontAMTabs(selection: binding, order: { order }, sidebarGroups: { groups }) { _ in items }
        let coordinator = tabs.makeCoordinator()
        let controller = UITabBarController()
        controller.delegate = coordinator
        coordinator.updateItems(items, retaining: { _ in true })
        coordinator.apply(order, groups: groups, to: controller, animated: false)

        let playlistTab = try XCTUnwrap(coordinator.builtTabs["pl-1"])
        let group = try XCTUnwrap(controller.tabs.compactMap { $0 as? UITabGroup }.first)
        group.selectedChild = playlistTab

        coordinator.syncSelection("pl-1", desired: order, in: controller)
        XCTAssertTrue(controller.selectedTab === playlistTab)
        XCTAssertTrue(group.selectedChild === playlistTab)

        let container = try XCTUnwrap(group.viewController)
        container.loadViewIfNeeded()
        XCTAssertEqual(container.children.first?.title, "pl-1")
    }

    @MainActor func testSearchTabKeepsImageAfterSidebarGroupUpdate() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        var selection = "home"
        let order = ["home", "search"]
        let initialGroups = [
            FrontAMTabGroup(identifier: "sidebar.playlists", title: "播放列表",
                            children: ["playlists"], sidebarOnly: true),
        ]
        let updatedGroups = [
            FrontAMTabGroup(identifier: "sidebar.playlists", title: "播放列表",
                            children: ["playlists", "pl-1"], sidebarOnly: true),
        ]
        let binding = Binding(get: { selection }, set: { selection = $0 })
        let items: [FrontAMTabItem<String>] = [
            FrontAMTabItem(id: "home", identifier: "home", title: "Home", makeController: { UIViewController() }),
            FrontAMTabItem(id: "search", identifier: "search", title: "Search", isSearch: true, makeController: { UIViewController() }),
            FrontAMTabItem(id: "playlists", identifier: "playlists", title: "All Playlists", makeController: { UIViewController() }),
            FrontAMTabItem(id: "pl-1", identifier: "pl-1", title: "My Playlist", makeController: { UIViewController() }),
        ]
        let tabs = FrontAMTabs(selection: binding, order: { order }, sidebarGroups: { initialGroups }) { _ in items }
        let coordinator = tabs.makeCoordinator()
        let controller = UITabBarController()
        controller.delegate = coordinator
        coordinator.updateItems(items, retaining: { _ in true })
        coordinator.apply(order, groups: initialGroups, to: controller, animated: false)
        coordinator.apply(order, groups: updatedGroups, to: controller, animated: false)

        let searchTab = try XCTUnwrap(coordinator.builtTabs["search"] as? UISearchTab)
        XCTAssertNotNil(searchTab.image)
    }

    @MainActor func testPadDisablesNavigationAndTabBarScrollMinimization() {
        let chrome = FrontAMNavigationChrome(isRoot: true, title: "主页", mode: .always)
        let controller = UIViewController()
        chrome.attach(controller)
        chrome.apply()

        let minimization = controller.navigationItem.navigationBarMinimization
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertEqual(minimization.minimizationBehavior, .never)
            XCTAssertEqual(minimization.restorationBehavior, .automatic)
            XCTAssertEqual(minimization.safeAreaAdjustment, .automatic)
        } else {
            XCTAssertEqual(minimization.minimizationBehavior, .onScrollDown)
            XCTAssertEqual(minimization.restorationBehavior, .atScrollEdge)
            XCTAssertEqual(minimization.safeAreaAdjustment, .disabled)
        }

        XCTAssertEqual(FrontAMTabs<String>.preferredTabBarMinimizeBehavior(for: .pad), .never)
        XCTAssertEqual(FrontAMTabs<String>.preferredTabBarMinimizeBehavior(for: .phone), .onScrollDown)
    }
}
