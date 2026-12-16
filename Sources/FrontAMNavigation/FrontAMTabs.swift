import SwiftUI
import UIKit

public struct FrontAMTabItem<Tab: Hashable> {
    public let id: Tab
    public let identifier: String
    public let title: String
    public let image: UIImage?
    public let isSearch: Bool
    let makeController: @MainActor () -> UIViewController
    let updateNavigationAppearance: ((UIUserInterfaceStyle) -> Void)?

    public init(id: Tab, identifier: String, title: String, image: UIImage? = nil, isSearch: Bool = false,
                makeController: @escaping @MainActor () -> UIViewController,
                updateNavigationAppearance: ((UIUserInterfaceStyle) -> Void)? = nil) {
        self.id = id
        self.identifier = identifier
        self.title = title
        self.image = image
        self.isSearch = isSearch
        self.makeController = makeController
        self.updateNavigationAppearance = updateNavigationAppearance
    }
}

public struct FrontAMTabs<Tab: Hashable>: UIViewControllerRepresentable {
    @Binding private var selection: Tab
    private let colorScheme: ColorScheme?
    private let orderStore: FrontAMTabStorage?
    private let order: () -> [Tab]
    private let retainsHiddenTab: (Tab) -> Bool
    private let items: (EnvironmentValues) -> [FrontAMTabItem<Tab>]

    public init(selection: Binding<Tab>, colorScheme: ColorScheme? = nil, orderStore: FrontAMTabStorage? = nil,
                order: @escaping () -> [Tab], retainsHiddenTab: @escaping (Tab) -> Bool = { _ in false },
                items: @escaping (EnvironmentValues) -> [FrontAMTabItem<Tab>]) {
        _selection = selection
        self.colorScheme = colorScheme
        self.orderStore = orderStore
        self.order = order
        self.retainsHiddenTab = retainsHiddenTab
        self.items = items
    }

    public func makeCoordinator() -> Coordinator { Coordinator(selection: $selection, order: order) }

    public func makeUIViewController(context: Context) -> UITabBarController {
        let coordinator = context.coordinator
        coordinator.updateItems(items(context.environment), retaining: retainsHiddenTab)
        let controller = UITabBarController()
        controller.delegate = coordinator
        controller.tabBarMinimizeBehavior = .onScrollDown
        coordinator.controller = controller
        coordinator.observeOrder(in: orderStore?.defaults)
        UIView.performWithoutAnimation {
            coordinator.performControllerUpdate {
                let order = order()
                controller.setTabs(order.compactMap { coordinator.builtTabs[$0] }, animated: false)
                coordinator.appliedOrder = order
                controller.selectedTab = controller.tabs.first { $0 === coordinator.builtTabs[selection] }
                coordinator.lastSyncedSelection = selection
                coordinator.pendingNativeSelection = nil
                coordinator.staleSelectionsBeforePending.removeAll()
            }
        }
        controller.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak coordinator] (controller: UITabBarController, _) in
            coordinator?.updateNavigationAppearance(systemStyle: controller.traitCollection.userInterfaceStyle)
            Self.updatePageInheritance(in: controller)
            let overrides = controller.view.traitOverrides
            let style = overrides.contains(UITraitUserInterfaceStyle.self)
                ? overrides.userInterfaceStyle : controller.traitCollection.userInterfaceStyle
            Self.applySelectedItemAppearance(style, to: controller.tabBar)
        }
        updateAppearance(of: controller, coordinator: coordinator)
        return controller
    }

    public func updateUIViewController(_ controller: UITabBarController, context: Context) {
        let coordinator = context.coordinator
        coordinator.selection = $selection
        coordinator.order = order
        coordinator.updateItems(items(context.environment), retaining: retainsHiddenTab)
        coordinator.observeOrder(in: orderStore?.defaults)
        let desired = order()
        coordinator.apply(desired, to: controller, animated: !coordinator.appliedOrder.isEmpty)
        coordinator.syncSelection(selection, desired: desired, in: controller)
        updateAppearance(of: controller, coordinator: coordinator)
    }

    private func updateAppearance(of controller: UITabBarController, coordinator: Coordinator) {
        coordinator.updateNavigationAppearance(systemStyle: controller.traitCollection.userInterfaceStyle)
        Self.updatePageInheritance(in: controller)
        let style = colorScheme.map { UIUserInterfaceStyle($0) } ?? controller.traitCollection.userInterfaceStyle
        Self.applySelectedItemAppearance(style, to: controller.tabBar)
        if let colorScheme {
            controller.view.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        } else {
            controller.view.traitOverrides.remove(UITraitUserInterfaceStyle.self)
        }
    }

    private static func applySelectedItemAppearance(_ style: UIUserInterfaceStyle, to bar: UITabBar) {
        // UIKit consults the selected item's edge appearance while zooming over scrolling content.
        if bar.overrideUserInterfaceStyle != style { bar.overrideUserInterfaceStyle = style }
        guard let item = bar.selectedItem else { return }
        let standard = item.standardAppearance ?? bar.standardAppearance
        if item.standardAppearance?.overrideUserInterfaceStyle != style {
            let appearance = standard.copy()
            appearance.overrideUserInterfaceStyle = style
            item.standardAppearance = appearance
        }
        if item.scrollEdgeAppearance?.overrideUserInterfaceStyle != style {
            let appearance = (item.scrollEdgeAppearance ?? bar.scrollEdgeAppearance ?? standard).copy()
            appearance.overrideUserInterfaceStyle = style
            item.scrollEdgeAppearance = appearance
        }
    }

    private static func updatePageInheritance(in controller: UITabBarController) {
        // Each navigation stack retains page appearance when UIKit animates the chrome.
        for case let nav as UINavigationController in controller.children {
            nav.traitOverrides.userInterfaceStyle = controller.traitCollection.userInterfaceStyle
        }
    }

    @MainActor public final class Coordinator: NSObject, UITabBarControllerDelegate {
        fileprivate var selection: Binding<Tab>
        fileprivate var order: () -> [Tab]
        private(set) var builtTabs: [Tab: UITab] = [:]
        fileprivate var appliedOrder: [Tab] = []
        fileprivate weak var controller: UITabBarController?
        fileprivate var lastSyncedSelection: Tab?
        fileprivate var pendingNativeSelection: Tab?
        fileprivate var staleSelectionsBeforePending: Set<Tab> = []
        private var isUpdatingController = false
        private var items: [Tab: FrontAMTabItem<Tab>] = [:]
        private var observedDefaults: UserDefaults?

        fileprivate init(selection: Binding<Tab>, order: @escaping () -> [Tab]) {
            self.selection = selection
            self.order = order
        }

        fileprivate func performControllerUpdate(_ body: () -> Void) {
            let wasUpdating = isUpdatingController
            isUpdatingController = true
            defer { isUpdatingController = wasUpdating }
            body()
        }

        func syncSelection(_ selection: Tab, desired: [Tab], in controller: UITabBarController) {
            if let pending = pendingNativeSelection {
                if selection == pending {
                    pendingNativeSelection = nil
                    staleSelectionsBeforePending.removeAll()
                    lastSyncedSelection = selection
                } else if selection == lastSyncedSelection || staleSelectionsBeforePending.contains(selection) {
                    if let current = controller.selectedTab, controller.tabs.contains(where: { $0 === current }) {
                        return
                    }
                    pendingNativeSelection = nil
                    staleSelectionsBeforePending.removeAll()
                } else {
                    pendingNativeSelection = nil
                    staleSelectionsBeforePending.removeAll()
                }
            } else if selection == lastSyncedSelection,
                      let current = controller.selectedTab,
                      controller.tabs.contains(where: { $0 === current }) {
                return
            }

            performControllerUpdate {
                if let tab = builtTabs[selection], controller.tabs.contains(where: { $0 === tab }) {
                    if controller.selectedTab !== tab { controller.selectedTab = tab }
                    lastSyncedSelection = selection
                } else if let fallback = fallback(in: desired),
                          let tab = controller.tabs.first(where: { $0 === builtTabs[fallback] }) {
                    if controller.selectedTab !== tab { controller.selectedTab = tab }
                    lastSyncedSelection = fallback
                    if self.selection.wrappedValue != fallback { self.selection.wrappedValue = fallback }
                }
            }
        }

        func updateItems(_ items: [FrontAMTabItem<Tab>], retaining: (Tab) -> Bool) {
            self.items = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            builtTabs = builtTabs.filter { self.items[$0.key] != nil || retaining($0.key) }
            prepare(order())
        }

        private func prepare(_ visible: [Tab]) {
            for id in visible {
                guard let item = items[id] else { continue }
                if let tab = builtTabs[item.id] {
                    if tab.title != item.title { tab.title = item.title }
                } else if item.isSearch {
                    let tab = UISearchTab { _ in item.makeController() }
                    tab.title = item.title
                    tab.preferredPlacement = .pinned
                    tab.automaticallyActivatesSearch = false
                    builtTabs[item.id] = tab
                } else {
                    let tab = UITab(title: item.title, image: item.image, identifier: item.identifier) { _ in item.makeController() }
                    tab.preferredPlacement = .movable
                    builtTabs[item.id] = tab
                }
            }
        }

        fileprivate func updateNavigationAppearance(systemStyle: UIUserInterfaceStyle) {
            for id in appliedOrder { items[id]?.updateNavigationAppearance?(systemStyle) }
        }

        fileprivate func observeOrder(in defaults: UserDefaults?) {
            guard observedDefaults !== defaults else { return }
            if let observedDefaults {
                NotificationCenter.default.removeObserver(self, name: UserDefaults.didChangeNotification, object: observedDefaults)
            }
            observedDefaults = defaults
            if let defaults {
                NotificationCenter.default.addObserver(self, selector: #selector(storedOrderChanged),
                                                        name: UserDefaults.didChangeNotification, object: defaults)
            }
        }

        @objc private func storedOrderChanged() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let controller else { return }
                apply(order(), to: controller, animated: true)
            }
        }

        fileprivate func fallback(in order: [Tab]) -> Tab? {
            order.first { builtTabs[$0] != nil && !(builtTabs[$0] is UISearchTab) } ?? order.first
        }

        func apply(_ order: [Tab], to controller: UITabBarController, animated: Bool) {
            guard appliedOrder != order else { return }
            prepare(order)
            let next = order.compactMap { builtTabs[$0] }
            guard next.count == order.count else { return }
            let selectedID = controller.selectedTab?.identifier
            performControllerUpdate {
                controller.setTabs(next, animated: animated)
                appliedOrder = order
                if let selectedID, let kept = next.first(where: { $0.identifier == selectedID }) {
                    if controller.selectedTab !== kept { controller.selectedTab = kept }
                } else if let fallback = fallback(in: order) {
                    controller.selectedTab = builtTabs[fallback]
                    pendingNativeSelection = nil
                    staleSelectionsBeforePending.removeAll()
                    lastSyncedSelection = fallback
                    if selection.wrappedValue != fallback { selection.wrappedValue = fallback }
                }
            }
        }

        deinit { NotificationCenter.default.removeObserver(self) }

        public func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
            guard !isUpdatingController else { return }
            guard let id = builtTabs.first(where: { $0.value.identifier == selectedTab.identifier })?.key else { return }
            if selection.wrappedValue != id {
                if let previous = pendingNativeSelection ?? lastSyncedSelection, previous != id {
                    staleSelectionsBeforePending.insert(previous)
                }
                pendingNativeSelection = id
                selection.wrappedValue = id
            } else if let previous = pendingNativeSelection, previous != id {
                pendingNativeSelection = nil
                staleSelectionsBeforePending.removeAll()
                lastSyncedSelection = id
            }
        }
    }
}
