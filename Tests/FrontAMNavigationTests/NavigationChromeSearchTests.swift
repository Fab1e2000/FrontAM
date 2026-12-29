@testable import FrontAMNavigation
import SwiftUI
import Testing
import UIKit

@Suite("Navigation chrome search")
@MainActor
struct NavigationChromeSearchTests {
    @Test("setSearch reuses UISearchController across nil and non-nil toggles")
    func setSearchReusesSearchControllerAcrossNilToggles() {
        let chrome = FrontAMNavigationChrome(isRoot: false, title: "Playlist", mode: .never)
        let controller = UIViewController()
        chrome.attach(controller)

        var text = ""
        let binding = Binding(get: { text }, set: { text = $0 })

        chrome.setSearch(binding, prompt: "搜索")
        let firstController = controller.navigationItem.searchController
        #expect(firstController != nil)
        #expect(firstController?.searchBar.placeholder == "搜索")

        chrome.setSearch(nil, prompt: "搜索")
        #expect(controller.navigationItem.searchController == nil)

        chrome.setSearch(nil, prompt: "搜索")
        #expect(controller.navigationItem.searchController == nil)

        chrome.setSearch(binding, prompt: "搜索")
        #expect(controller.navigationItem.searchController === firstController)
    }

    @Test("Stale mounted owner cannot clobber a newer owner's search state")
    func staleOwnerCannotClobberNewerOwner() {
        let chrome = FrontAMNavigationChrome(isRoot: false, title: "Playlist", mode: .never)
        let controller = UIViewController()
        chrome.attach(controller)

        var textA = ""
        var textB = ""
        let bindingA = Binding(get: { textA }, set: { textA = $0 })
        let bindingB = Binding(get: { textB }, set: { textB = $0 })
        let ownerA = UUID()
        let ownerB = UUID()

        chrome.claimSearchOwner(ownerA)
        chrome.setSearch(bindingA, prompt: "旧页面", owner: ownerA)
        let allocated = controller.navigationItem.searchController
        #expect(allocated != nil)
        #expect(allocated?.searchBar.placeholder == "旧页面")

        chrome.claimSearchOwner(ownerB)
        chrome.setSearch(nil, prompt: "新页面", owner: ownerB)
        #expect(controller.navigationItem.searchController == nil)

        // Outgoing stale owner firing updateUIView must not reattach search.
        chrome.setSearch(bindingA, prompt: "旧页面", owner: ownerA)
        #expect(controller.navigationItem.searchController == nil)

        // Newer owner enabling search reuses the existing UISearchController and cannot be cleared by stale owner.
        chrome.setSearch(bindingB, prompt: "新页面", owner: ownerB)
        #expect(controller.navigationItem.searchController === allocated)
        #expect(controller.navigationItem.searchController?.searchBar.placeholder == "新页面")

        chrome.setSearch(nil, prompt: "旧页面", owner: ownerA)
        chrome.releaseSearch(owner: ownerA)
        #expect(controller.navigationItem.searchController === allocated)
        #expect(controller.navigationItem.searchController?.searchBar.placeholder == "新页面")

        // Dismantling the active owner cleanly detaches search.
        chrome.releaseSearch(owner: ownerB)
        #expect(controller.navigationItem.searchController == nil)
    }

    @Test("alwaysVisible keeps UISearchController visible while scrolling with stacked placement")
    func alwaysVisibleConfiguresPersistentStackedSearch() {
        let chrome = FrontAMNavigationChrome(isRoot: true, title: "专辑", mode: .always)
        let controller = UIViewController()
        chrome.attach(controller)

        var text = ""
        let binding = Binding(get: { text }, set: { text = $0 })

        chrome.setSearch(binding, prompt: "搜索专辑", usesStackedPlacement: true, alwaysVisible: true)
        #expect(controller.navigationItem.hidesSearchBarWhenScrolling == false)
        #expect(controller.navigationItem.preferredSearchBarPlacement == .stacked)

        chrome.setSearch(binding, prompt: "搜索专辑", usesStackedPlacement: false, alwaysVisible: false)
        #expect(controller.navigationItem.hidesSearchBarWhenScrolling == true)
        #expect(controller.navigationItem.preferredSearchBarPlacement == .automatic)
    }

    @Test("makeSplitViewController builds native double-column split with secondary navigation")
    func makeSplitViewControllerBuildsNativeDoubleColumnSplit() throws {
        let stack = FrontAMNavigationStack<String, String>(previewRoute: { $0 })
        stack.configure(environment: EnvironmentValues(), destination: { route in
            AnyView(Text(route))
        })
        let outerNav = stack.makeSplitViewController(
            primary: AnyView(Text("Primary")),
            primaryTitle: "艺人",
            secondary: AnyView(Text("Secondary")),
            compact: AnyView(Text("Compact"))
        )

        #expect(outerNav === stack.navigationController)
        #expect(outerNav.isNavigationBarHidden == true)
        let host = try #require(outerNav.viewControllers.first)
        host.loadViewIfNeeded()
        let split = try #require(host.children.first as? UISplitViewController)
        #expect(split.style == .doubleColumn)
        #expect(split.preferredDisplayMode == .oneBesideSecondary)
        #expect(split.preferredSplitBehavior == .tile)
        #expect(split.displayModeButtonVisibility == .never)
        #expect(split.viewController(for: .primary) is UINavigationController)
        #expect(split.viewController(for: .secondary) is UINavigationController)
        #expect(split.viewController(for: .compact) is UINavigationController)

        stack.open("album-1", animated: false)
        #expect(outerNav.viewControllers.count == 2)
        stack.popSecondaryToRoot(animated: false)
        #expect(outerNav.viewControllers.count == 1)
    }
}
