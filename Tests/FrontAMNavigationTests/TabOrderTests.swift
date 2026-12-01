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
}
