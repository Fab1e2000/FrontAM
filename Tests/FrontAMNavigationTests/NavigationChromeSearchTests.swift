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
}
