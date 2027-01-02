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

    @MainActor func testReselectScrollsOnlyCurrentRootToAdjustedTop() throws {
        final class ScrollProbe: UIScrollView {
            var simulatedDrag = false
            var simulatedDeceleration = false
            override var isDragging: Bool { simulatedDrag }
            override var isDecelerating: Bool { simulatedDeceleration }
            override func stopScrollingAndZooming() {
                simulatedDrag = false
                simulatedDeceleration = false
                super.stopScrollingAndZooming()
            }
        }

        let root = UIViewController()
        let scroll = ScrollProbe(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        scroll.contentSize = CGSize(width: 320, height: 1800)
        scroll.contentInset.top = 72
        root.view.addSubview(scroll)
        root.setContentScrollView(scroll, for: .top)
        let nav = UINavigationController(rootViewController: root)
        let items = [
            FrontAMTabItem(id: "home", identifier: "home", title: "Home", makeController: { nav }),
            FrontAMTabItem(id: "library", identifier: "library", title: "Library", makeController: { UIViewController() })
        ]
        let order = ["home", "library"]
        let coordinator = FrontAMTabs(selection: .constant("home"), order: { order }) { _ in items }.makeCoordinator()
        let controller = UITabBarController()
        coordinator.updateItems(items, retaining: { _ in true })
        coordinator.apply(order, to: controller, animated: false)
        let home = try XCTUnwrap(coordinator.builtTabs["home"])
        let library = try XCTUnwrap(coordinator.builtTabs["library"])
        controller.selectedTab = home
        controller.loadViewIfNeeded()
        for motion in [\ScrollProbe.simulatedDrag, \ScrollProbe.simulatedDeceleration] {
            scroll.contentOffset.y = 420
            scroll[keyPath: motion] = true
            _ = coordinator.tabBarController(controller, shouldSelectTab: library)
            XCTAssertTrue(scroll[keyPath: motion])
            XCTAssertEqual(scroll.contentOffset.y, 420)
            XCTAssertFalse(coordinator.tabBarController(controller, shouldSelectTab: home))
            XCTAssertFalse(scroll[keyPath: motion])
            XCTAssertEqual(scroll.contentOffset.y, -scroll.adjustedContentInset.top)
        }
        scroll.contentOffset.y = 420
        _ = coordinator.tabBarController(controller, shouldSelectTab: home)
        XCTAssertEqual(scroll.contentOffset.y, -scroll.adjustedContentInset.top)
        XCTAssertTrue(controller.selectedTab === home)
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

    @MainActor func testCompactPlaylistGroupOpensAllPlaylistsAndKeepsSelectionOnResize() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        var selection = "home"
        let binding = Binding(get: { selection }, set: { selection = $0 })
        let order = ["home", "search", "playlists"]
        let children = ["playlists", "favorites"]
        let groups = [FrontAMTabGroup(identifier: "sidebar.playlists", title: "播放列表",
                                      replacesTopTab: "playlists", children: children, sidebarOnly: false)]
        let items = (order + ["favorites"]).map { id in
            FrontAMTabItem(id: id, identifier: id, title: id, makeController: { UIViewController() })
        }
        let tabs = FrontAMTabs(selection: binding, order: { order }, sidebarGroups: { groups }) { _ in items }
        let coordinator = tabs.makeCoordinator()
        let controller = UITabBarController()
        controller.traitOverrides.horizontalSizeClass = .compact
        controller.loadViewIfNeeded()
        coordinator.updateItems(items, retaining: { _ in true })
        coordinator.apply(order, groups: groups, to: controller, animated: false)
        let group = try XCTUnwrap(controller.tabs.last as? UITabGroup)
        let home = try XCTUnwrap(coordinator.builtTabs["home"])
        controller.selectedTab = home
        group.selectedChild = coordinator.builtTabs["favorites"]
        XCTAssertTrue(coordinator.tabBarController(controller, shouldSelectTab: group))
        controller.selectedTab = group
        coordinator.tabBarController(controller, didSelectTab: group, previousTab: home)
        coordinator.syncSelection(selection, desired: order, in: controller)
        XCTAssertEqual(selection, "playlists")
        XCTAssertTrue(group.selectedChild === coordinator.builtTabs["playlists"])
        controller.traitOverrides.horizontalSizeClass = .regular
        let wide = FrontAMTabGroup(identifier: "sidebar.playlists", title: "播放列表", children: children)
        coordinator.apply(["home", "search"], groups: [wide], to: controller, animated: false)
        XCTAssertEqual(selection, "playlists")
        XCTAssertTrue(group.selectedChild === coordinator.builtTabs["playlists"])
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

        if #available(iOS 27, *) {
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
        }

        XCTAssertEqual(FrontAMTabs<String>.preferredTabBarMinimizeBehavior(for: .pad), .never)
        XCTAssertEqual(FrontAMTabs<String>.preferredTabBarMinimizeBehavior(for: .pad, horizontalSizeClass: .regular), .never)
        XCTAssertEqual(FrontAMTabs<String>.preferredTabBarMinimizeBehavior(for: .pad, horizontalSizeClass: .compact), .onScrollDown)
        XCTAssertEqual(FrontAMTabs<String>.preferredTabBarMinimizeBehavior(for: .phone), .onScrollDown)
    }

    @MainActor func testNestedSidebarDestinationFolderGroupsDisplayAndSelectCorrectly() async throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }

        struct Host: View {
            @State var selection = "home"
            let homeVC: UIViewController
            let folderVC: UIViewController
            let emptyFolderVC: UIViewController
            let childPlaylistVC: UIViewController
            let rootPlaylistVC: UIViewController

            var body: some View {
                let groups = [
                    FrontAMTabGroup(
                        identifier: "sidebar.playlists",
                        title: "播放列表",
                        nodes: [
                            .tab("all_playlists"),
                            .tab("favorites"),
                            .group(FrontAMTabGroup(
                                identifier: "sidebar.folder.f1",
                                title: "test",
                                image: UIImage(systemName: "folder"),
                                destinationTab: "folder:f1",
                                collapsedByDefault: true,
                                nodes: [.tab("pl:child")],
                                sidebarOnly: true,
                                allowsReordering: false
                            )),
                            .group(FrontAMTabGroup(
                                identifier: "sidebar.folder.empty",
                                title: "empty",
                                image: UIImage(systemName: "folder"),
                                destinationTab: "folder:empty",
                                collapsedByDefault: true,
                                nodes: [],
                                sidebarOnly: true,
                                allowsReordering: false
                            )),
                            .tab("pl:preloaded"),
                            .tab("pl:root"),
                        ],
                        sidebarOnly: true
                    ),
                ]
                let fixedBadge: UIImage = {
                    let s = CGSize(width: 22, height: 22)
                    return UIGraphicsImageRenderer(size: s).image { _ in
                        UIColor.blue.setFill()
                        UIBezierPath(roundedRect: CGRect(origin: .zero, size: s), cornerRadius: 5).fill()
                    }.withRenderingMode(.alwaysOriginal)
                }()
                FrontAMTabs(selection: $selection, order: { ["home"] }, sidebarGroups: { groups }) { _ in
                    [
                        FrontAMTabItem(id: "home", identifier: "home", title: "Home", makeController: { homeVC }),
                        FrontAMTabItem(id: "all_playlists", identifier: "all_playlists", title: "所有播放列表",
                                       image: UIImage(systemName: "square.grid.2x2"), makeController: { UIViewController() }),
                        FrontAMTabItem(id: "favorites", identifier: "favorites", title: "喜爱歌曲",
                                       image: fixedBadge, makeController: { UIViewController() }),
                        FrontAMTabItem(id: "folder:f1", identifier: "folder:f1", title: "test",
                                       image: UIImage(systemName: "folder"), makeController: { folderVC }),
                        FrontAMTabItem(id: "folder:empty", identifier: "folder:empty", title: "empty",
                                       image: UIImage(systemName: "folder"), makeController: { emptyFolderVC }),
                        FrontAMTabItem(id: "pl:child", identifier: "pl:child", title: "Child Playlist",
                                       makeController: { childPlaylistVC }),
                        FrontAMTabItem(id: "pl:preloaded", identifier: "pl:preloaded", title: "神作",
                                       image: fixedBadge, makeController: { UIViewController() }),
                        FrontAMTabItem(id: "pl:root", identifier: "pl:root", title: "Root Playlist",
                                       image: {
                                           let s = CGSize(width: 22, height: 22)
                                           let asset = UIImageAsset()
                                           for scale: CGFloat in [1, 2, 3] {
                                               let fmt = UIGraphicsImageRendererFormat()
                                               fmt.scale = scale
                                               let l = UIGraphicsImageRenderer(size: s, format: fmt).image { _ in UIColor.gray.setFill(); UIBezierPath(roundedRect: CGRect(origin: .zero, size: s), cornerRadius: 5).fill() }.withRenderingMode(.alwaysOriginal)
                                               let d = UIGraphicsImageRenderer(size: s, format: fmt).image { _ in UIColor.darkGray.setFill(); UIBezierPath(roundedRect: CGRect(origin: .zero, size: s), cornerRadius: 5).fill() }.withRenderingMode(.alwaysOriginal)
                                               asset.register(l, with: UITraitCollection { $0.userInterfaceStyle = .light; $0.displayScale = scale })
                                               asset.register(d, with: UITraitCollection { $0.userInterfaceStyle = .dark; $0.displayScale = scale })
                                           }
                                           return asset.image(with: UITraitCollection { $0.userInterfaceStyle = .light; $0.displayScale = 2 }).withRenderingMode(.alwaysOriginal)
                                       }(),
                                       makeController: { rootPlaylistVC }),
                    ]
                }
            }
        }

        let homeVC = UIViewController(); homeVC.title = "home"
        let folderVC = UIViewController(); folderVC.title = "folder:f1"
        let emptyFolderVC = UIViewController(); emptyFolderVC.title = "folder:empty"
        let childPlaylistVC = UIViewController(); childPlaylistVC.title = "pl:child"
        let rootPlaylistVC = UIViewController(); rootPlaylistVC.title = "pl:root"

        let host = UIHostingController(rootView: Host(
            homeVC: homeVC,
            folderVC: folderVC,
            emptyFolderVC: emptyFolderVC,
            childPlaylistVC: childPlaylistVC,
            rootPlaylistVC: rootPlaylistVC
        ))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1210, height: 834))
        window.rootViewController = host
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))

        func findTabBarController(in vc: UIViewController?) -> UITabBarController? {
            if let tbc = vc as? UITabBarController { return tbc }
            for child in vc?.children ?? [] {
                if let found = findTabBarController(in: child) { return found }
            }
            return nil
        }

        let tbc = try XCTUnwrap(findTabBarController(in: host))
        let playlistsRoot = try XCTUnwrap(tbc.tabs.compactMap { $0 as? UITabGroup }.first)
        XCTAssertEqual(playlistsRoot.children.count, 6)

        let folderGroup = try XCTUnwrap(playlistsRoot.children[2] as? UITabGroup)
        XCTAssertTrue(folderGroup.isSidebarDestination)
        if #available(iOS 26.1, *) { XCTAssertTrue(folderGroup.isCollapsedByDefault) }
        XCTAssertEqual(folderGroup.children.count, 1)
        let childTab = try XCTUnwrap(folderGroup.children.first)

        let emptyGroup = try XCTUnwrap(playlistsRoot.children[3] as? UITabGroup)
        XCTAssertTrue(emptyGroup.isSidebarDestination)

        func makeBadge(color: UIColor) -> UIImage {
            let size = CGSize(width: 22, height: 22)
            let renderer = UIGraphicsImageRenderer(size: size)
            return renderer.image { _ in
                color.setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 5).fill()
            }.withRenderingMode(.alwaysOriginal)
        }
        let rootPlTab = try XCTUnwrap(playlistsRoot.children[5])
        func assertSidebarAlignment() {
            var expectedRows: [String: (labelX: CGFloat, iconCenterX: CGFloat)] = [:]
            func visit(_ view: UIView) {
                if let cell = view as? UICollectionViewCell {
                    var imgs: [CGRect] = []
                    var lbls: [(String, CGRect)] = []
                    func sub(_ v: UIView) {
                        if let iv = v as? UIImageView, !iv.isHidden, iv.image != nil {
                            imgs.append(iv.convert(iv.bounds, to: window))
                        } else if let l = v as? UILabel, !l.isHidden, let t = l.text, !t.isEmpty {
                            lbls.append((t, l.convert(l.bounds, to: window)))
                        }
                        for c in v.subviews { sub(c) }
                    }
                    sub(cell)
                    if let firstLabel = lbls.first, let firstImg = imgs.first,
                       ["所有播放列表", "喜爱歌曲", "test", "empty", "神作", "Root Playlist"].contains(firstLabel.0) {
                        expectedRows[firstLabel.0] = (firstLabel.1.minX, firstImg.midX)
                    }
                }
                for c in view.subviews { visit(c) }
            }
            visit(tbc.view)
            let reference = expectedRows["所有播放列表"]
            XCTAssertNotNil(reference)
            if let reference {
                for (rowTitle, metrics) in expectedRows {
                    XCTAssertEqual(metrics.labelX, reference.labelX, accuracy: 0.5,
                                   "Sidebar title misaligned for \(rowTitle)")
                    XCTAssertEqual(metrics.iconCenterX, reference.iconCenterX, accuracy: 0.5,
                                   "Sidebar icon center misaligned for \(rowTitle)")
                }
            }
        }
        assertSidebarAlignment()
        rootPlTab.image = makeBadge(color: .red)
        tbc.sidebar.reconfigureItem(for: rootPlTab)
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        assertSidebarAlignment()

        // 1. Select folder destination itself -> folderVC must be visible in window
        tbc.selectedTab = folderGroup
        tbc.delegate?.tabBarController?(tbc, didSelectTab: folderGroup, previousTab: tbc.tabs.first)
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNotNil(folderVC.view.window, "Folder destination VC should be mounted in window")

        // 2. Select child playlist inside folder -> childPlaylistVC must be visible in window
        tbc.selectedTab = childTab
        tbc.delegate?.tabBarController?(tbc, didSelectTab: childTab, previousTab: folderGroup)
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNotNil(childPlaylistVC.view.window, "Child playlist VC inside folder should be mounted in window")

        // 3. Re-select folder destination after child was selected -> folderVC must become visible again
        tbc.selectedTab = folderGroup
        tbc.delegate?.tabBarController?(tbc, didSelectTab: folderGroup, previousTab: childTab)
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNotNil(folderVC.view.window, "Re-selecting folder after child should mount folderVC again")

        // 4. Select empty folder -> emptyFolderVC must be visible in window
        tbc.selectedTab = emptyGroup
        tbc.delegate?.tabBarController?(tbc, didSelectTab: emptyGroup, previousTab: folderGroup)
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNotNil(emptyFolderVC.view.window, "Empty folder destination VC should be mounted in window")
    }

    @MainActor func testPadSidebarPlacesSearchFirstAndWiresActionsAndContextMenus() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }

        var createCount = 0
        var contextMenuRequests: [String] = []

        let home = FrontAMTabItem(id: "home", identifier: "home", title: "主页",
                                  makeController: { UIViewController() })
        let search = FrontAMTabItem(id: "search", identifier: "search", title: "搜索",
                                    isSearch: true, makeController: { UIViewController() })
        let playlist = FrontAMTabItem(id: "pl1", identifier: "pl1", title: "我的歌单",
                                      makeController: { UIViewController() })
        let group = FrontAMTabGroup(
            identifier: "sidebar.playlists",
            title: "播放列表",
            children: ["pl1"],
            sidebarActions: [
                FrontAMTabSidebarAction(
                    identifier: "sidebar.new-playlist",
                    title: "新建播放列表",
                    image: UIImage(systemName: "plus")
                ) {
                    createCount += 1
                }
            ]
        )

        let tabs = FrontAMTabs(
            selection: .constant("home"),
            order: { ["home", "search"] },
            sidebarGroups: { [group] },
            sidebarContextMenu: { tabID in
                contextMenuRequests.append(tabID)
                guard tabID == "pl1" else { return nil }
                return UIMenu(children: [UIAction(title: "播放") { _ in }])
            },
            items: { _ in [home, search, playlist] }
        )

        let coordinator = tabs.makeCoordinator()
        let controller = UITabBarController()
        controller.mode = .tabSidebar
        coordinator.updateItems([home, search, playlist], retaining: { _ in false })
        coordinator.apply(["home", "search"], groups: [group], to: controller, animated: false)

        // Search tab must appear before Home in iPad sidebar mode.
        XCTAssertTrue(controller.tabs.first is UISearchTab)
        XCTAssertEqual(controller.tabs.dropFirst().first?.identifier, "home")

        // Sidebar action is attached natively to the playlists UITabGroup.
        let playlistsGroup = try XCTUnwrap(controller.tabs.compactMap { $0 as? UITabGroup }.first(where: { $0.identifier == "sidebar.playlists" }))
        XCTAssertEqual(playlistsGroup.sidebarActions.count, 1)
        XCTAssertEqual(playlistsGroup.sidebarActions.first?.title, "新建播放列表")
        playlistsGroup.sidebarActions.first?.performWithSender(nil, target: nil)
        XCTAssertEqual(createCount, 1)

        // Sidebar context menu delegate returns menu for playlist and nil for home.
        let playlistTab = try XCTUnwrap(playlistsGroup.children.first)
        let playlistConfig = coordinator.tabBarController(controller, sidebar: controller.sidebar, contextMenuConfigurationFor: playlistTab)
        XCTAssertNotNil(playlistConfig)
        let homeTab = try XCTUnwrap(controller.tabs.first(where: { $0.identifier == "home" }))
        let homeConfig = coordinator.tabBarController(controller, sidebar: controller.sidebar, contextMenuConfigurationFor: homeTab)
        XCTAssertNil(homeConfig)
        XCTAssertEqual(contextMenuRequests, ["pl1", "home"])
    }

    @MainActor func testSidebarBottomViewIgnoresSafeAreaRegionsAndKeepsStableHeight() throws {
        let home = FrontAMTabItem(id: "home", identifier: "home", title: "主页",
                                  makeController: { UIViewController() })
        let tabs = FrontAMTabs(selection: .constant("home"), order: { ["home"] }) { _ in [home] }
        let coordinator = tabs.makeCoordinator()
        let controller = UITabBarController()
        controller.mode = .tabSidebar

        let footer = AnyView(
            Color.clear
                .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56)
        )
        coordinator.installSidebarBottomView(footer, in: controller)

        let host = try XCTUnwrap(coordinator.sidebarBottomHostingController)
        XCTAssertTrue(controller.sidebar.bottomBarView === host.view)
        XCTAssertEqual(host.safeAreaRegions, [])

        host.view.frame = CGRect(x: 0, y: 0, width: 280, height: 56)
        host.view.layoutIfNeeded()
        let baselineHeight = host.view.intrinsicContentSize.height

        host.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 320, right: 0)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let heightWithKeyboardSafeArea = host.view.intrinsicContentSize.height

        XCTAssertEqual(baselineHeight, 56, accuracy: 1)
        XCTAssertEqual(heightWithKeyboardSafeArea, baselineHeight, accuracy: 1)
    }

    @MainActor func testPadLibraryGroupSelectsPrimaryTabFromSiblingChildAndPreservesReselectPop() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }

        var selection = "library"
        let binding = Binding(get: { selection }, set: { selection = $0 })
        let order = ["home", "library", "search"]
        let groups = [
            FrontAMTabGroup(
                identifier: "sidebar.library",
                title: "资料库",
                replacesTopTab: "library",
                children: ["library", "artists", "albums", "songs", "downloaded"],
                sidebarOnly: false
            ),
            FrontAMTabGroup(
                identifier: "sidebar.playlists",
                title: "播放列表",
                children: ["playlists", "favorites"],
                sidebarOnly: true
            ),
        ]

        let libraryRoot = UIViewController()
        libraryRoot.title = "library-root"
        let libraryNav = UINavigationController(rootViewController: libraryRoot)
        let albumsRoot = UIViewController()
        albumsRoot.title = "albums-root"
        let albumsNav = UINavigationController(rootViewController: albumsRoot)

        let items: [FrontAMTabItem<String>] = [
            FrontAMTabItem(id: "home", identifier: "home", title: "主页", makeController: { UIViewController() }),
            FrontAMTabItem(id: "library", identifier: "library", title: "最近添加", makeController: { libraryNav }),
            FrontAMTabItem(id: "artists", identifier: "artists", title: "艺人", makeController: { UIViewController() }),
            FrontAMTabItem(id: "albums", identifier: "albums", title: "专辑", makeController: { albumsNav }),
            FrontAMTabItem(id: "songs", identifier: "songs", title: "歌曲", makeController: { UIViewController() }),
            FrontAMTabItem(id: "downloaded", identifier: "downloaded", title: "已下载", makeController: { UIViewController() }),
            FrontAMTabItem(id: "playlists", identifier: "playlists", title: "所有播放列表", makeController: { UIViewController() }),
            FrontAMTabItem(id: "favorites", identifier: "favorites", title: "喜爱歌曲", makeController: { UIViewController() }),
            FrontAMTabItem(id: "search", identifier: "search", title: "搜索", isSearch: true, makeController: { UIViewController() }),
        ]

        let tabs = FrontAMTabs(selection: binding, order: { order }, sidebarGroups: { groups }) { _ in items }
        let coordinator = tabs.makeCoordinator()
        let controller = UITabBarController()
        controller.mode = .tabSidebar
        controller.traitOverrides.horizontalSizeClass = .regular
        controller.delegate = coordinator
        controller.loadViewIfNeeded()

        coordinator.updateItems(items, retaining: { _ in true })
        coordinator.apply(order, groups: groups, to: controller, animated: false)
        coordinator.syncSelection("library", desired: order, in: controller)

        let libraryGroup = try XCTUnwrap(
            controller.tabs.compactMap { $0 as? UITabGroup }.first(where: { $0.identifier == "sidebar.library" })
        )
        let homeTab = try XCTUnwrap(coordinator.builtTabs["home"])
        let libraryTab = try XCTUnwrap(coordinator.builtTabs["library"])
        let albumsTab = try XCTUnwrap(coordinator.builtTabs["albums"])

        let libraryDetail = UIViewController()
        libraryNav.pushViewController(libraryDetail, animated: false)
        XCTAssertEqual(libraryNav.viewControllers.count, 2)

        XCTAssertTrue(coordinator.tabBarController(controller, shouldSelectTab: albumsTab))
        controller.selectedTab = albumsTab
        coordinator.tabBarController(controller, didSelectTab: albumsTab, previousTab: libraryTab)
        coordinator.syncSelection(selection, desired: order, in: controller)
        XCTAssertEqual(selection, "albums")
        XCTAssertTrue(libraryGroup.selectedChild === albumsTab)
        let container = try XCTUnwrap(libraryGroup.viewController)
        container.loadViewIfNeeded()
        XCTAssertTrue(container.children.first === albumsNav)

        XCTAssertTrue(coordinator.tabBarController(controller, shouldSelectTab: libraryGroup))
        controller.selectedTab = libraryTab
        coordinator.tabBarController(controller, didSelectTab: libraryGroup, previousTab: albumsTab)
        coordinator.syncSelection(selection, desired: order, in: controller)
        XCTAssertEqual(selection, "library")
        XCTAssertTrue(libraryGroup.selectedChild === libraryTab)
        XCTAssertTrue(container.children.first === libraryNav)
        XCTAssertEqual(libraryNav.viewControllers.count, 2)

        XCTAssertTrue(coordinator.tabBarController(controller, shouldSelectTab: libraryGroup))
        XCTAssertEqual(libraryNav.viewControllers.count, 1)

        XCTAssertTrue(coordinator.tabBarController(controller, shouldSelectTab: albumsTab))
        controller.selectedTab = albumsTab
        coordinator.tabBarController(controller, didSelectTab: albumsTab, previousTab: libraryTab)
        XCTAssertEqual(selection, "albums")

        XCTAssertTrue(coordinator.tabBarController(controller, shouldSelectTab: homeTab))
        controller.selectedTab = homeTab
        coordinator.tabBarController(controller, didSelectTab: homeTab, previousTab: albumsTab)
        XCTAssertEqual(selection, "home")
        XCTAssertTrue(libraryGroup.selectedChild === albumsTab)

        XCTAssertTrue(coordinator.tabBarController(controller, shouldSelectTab: libraryGroup))
        controller.selectedTab = libraryTab
        coordinator.tabBarController(controller, didSelectTab: libraryGroup, previousTab: homeTab)
        XCTAssertEqual(selection, "library")
        XCTAssertTrue(libraryGroup.selectedChild === libraryTab)
        XCTAssertTrue(container.children.first === libraryNav)
    }
}
