import FrontAMCore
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

public indirect enum FrontAMTabNode<Tab: Hashable> {
    case tab(Tab)
    case group(FrontAMTabGroup<Tab>)

    public var allTabs: [Tab] {
        switch self {
        case .tab(let id): [id]
        case .group(let group): group.allTabs
        }
    }
}

public struct FrontAMTabSidebarAction {
    public let identifier: String
    public let title: String
    public let image: UIImage?
    public let handler: @MainActor () -> Void

    public init(identifier: String, title: String, image: UIImage? = nil, handler: @escaping @MainActor () -> Void) {
        self.identifier = identifier
        self.title = title
        self.image = image
        self.handler = handler
    }
}

public struct FrontAMTabGroup<Tab: Hashable> {
    public let identifier: String
    public let title: String
    public let image: UIImage?
    public let replacesTopTab: Tab?
    public let destinationTab: Tab?
    public let collapsedByDefault: Bool
    public let nodes: [FrontAMTabNode<Tab>]
    public let sidebarOnly: Bool
    public let allowsReordering: Bool
    public let sidebarActions: [FrontAMTabSidebarAction]

    public var allTabs: [Tab] {
        (destinationTab.map { [$0] } ?? []) + nodes.flatMap(\.allTabs)
    }

    public var children: [Tab] { allTabs }

    public init(identifier: String, title: String, image: UIImage? = nil,
                replacesTopTab: Tab? = nil, children: [Tab],
                sidebarOnly: Bool = true, allowsReordering: Bool = true,
                sidebarActions: [FrontAMTabSidebarAction] = []) {
        self.init(identifier: identifier, title: title, image: image,
                  replacesTopTab: replacesTopTab, destinationTab: nil,
                  collapsedByDefault: false,
                  nodes: children.map(FrontAMTabNode.tab),
                  sidebarOnly: sidebarOnly, allowsReordering: allowsReordering,
                  sidebarActions: sidebarActions)
    }

    public init(identifier: String, title: String, image: UIImage? = nil,
                replacesTopTab: Tab? = nil, destinationTab: Tab? = nil,
                collapsedByDefault: Bool = false,
                nodes: [FrontAMTabNode<Tab>],
                sidebarOnly: Bool = true, allowsReordering: Bool = true,
                sidebarActions: [FrontAMTabSidebarAction] = []) {
        self.identifier = identifier
        self.title = title
        self.image = image
        self.replacesTopTab = replacesTopTab
        self.destinationTab = destinationTab
        self.collapsedByDefault = collapsedByDefault
        self.nodes = nodes
        self.sidebarOnly = sidebarOnly
        self.allowsReordering = allowsReordering
        self.sidebarActions = sidebarActions
    }
}

private final class FrontAMTabGroupContainerController: UIViewController, FrontAMContentScrollViewSink {
    private var activeChild: UIViewController?
    var activeNavigationController: UINavigationController? {
        if let nav = activeChild as? UINavigationController { return nav }
        if let split = activeChild as? UISplitViewController {
            let column: UISplitViewController.Column = split.isCollapsed ? .compact : .secondary
            return split.viewController(for: column) as? UINavigationController
        }
        return nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
    }

    func syncContentScrollView(_ scrollView: UIScrollView?) {
        if contentScrollView(for: .top) !== scrollView || contentScrollView(for: .bottom) !== scrollView {
            setContentScrollView(scrollView, for: [.top, .bottom])
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let scroll = activeNavigationController?.topViewController?.contentScrollView(for: .bottom)
            ?? activeChild?.contentScrollView(for: .bottom)
        if let scroll {
            syncContentScrollView(scroll)
        }
    }

    func show(_ child: UIViewController) {
        guard activeChild !== child else { return }
        if let current = activeChild {
            current.willMove(toParent: nil)
            current.view.removeFromSuperview()
            current.removeFromParent()
        }
        addChild(child)
        child.view.frame = view.bounds
        child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(child.view)
        child.didMove(toParent: self)
        activeChild = child
        let scroll = activeNavigationController?.topViewController?.contentScrollView(for: .bottom)
            ?? child.contentScrollView(for: .bottom)
        syncContentScrollView(scroll)
    }
}

extension EnvironmentValues {
    @Entry public var frontAMSidebarVisible: Bool = false
}

public struct FrontAMTabs<Tab: Hashable>: View {
    @Environment(\.songPlaybackIndicatorsActive) private var songPlaybackIndicatorsActive
    @Environment(\.scenePhase) private var scenePhase
    @Binding private var selection: Tab
    private let colorScheme: ColorScheme?
    private let orderStore: FrontAMTabStorage?
    private let customizationIdentifier: String?
    private let order: () -> [Tab]
    private let sidebarGroups: () -> [FrontAMTabGroup<Tab>]
    private let retainsHiddenTab: (Tab) -> Bool
    private let sidebarBottomView: ((EnvironmentValues) -> AnyView)?
    private let sidebarContextMenu: ((Tab) -> UIMenu?)?
    private let onSidebarVisibilityChange: ((Bool) -> Void)?
    private let items: (EnvironmentValues) -> [FrontAMTabItem<Tab>]

    public init(selection: Binding<Tab>, colorScheme: ColorScheme? = nil, orderStore: FrontAMTabStorage? = nil,
                customizationIdentifier: String? = nil,
                order: @escaping () -> [Tab],
                sidebarGroups: @escaping () -> [FrontAMTabGroup<Tab>] = { [] },
                retainsHiddenTab: @escaping (Tab) -> Bool = { _ in false },
                sidebarBottomView: ((EnvironmentValues) -> AnyView)? = nil,
                sidebarContextMenu: ((Tab) -> UIMenu?)? = nil,
                onSidebarVisibilityChange: ((Bool) -> Void)? = nil,
                items: @escaping (EnvironmentValues) -> [FrontAMTabItem<Tab>]) {
        _selection = selection
        self.colorScheme = colorScheme
        self.orderStore = orderStore
        self.customizationIdentifier = customizationIdentifier
        self.order = order
        self.sidebarGroups = sidebarGroups
        self.retainsHiddenTab = retainsHiddenTab
        self.sidebarBottomView = sidebarBottomView
        self.sidebarContextMenu = sidebarContextMenu
        self.onSidebarVisibilityChange = onSidebarVisibilityChange
        self.items = items
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(selection: $selection, order: order, sidebarGroups: sidebarGroups,
                    sidebarContextMenu: sidebarContextMenu,
                    onSidebarVisibilityChange: onSidebarVisibilityChange)
    }

    static func preferredTabBarMinimizeBehavior(
        for idiom: UIUserInterfaceIdiom,
        horizontalSizeClass: UIUserInterfaceSizeClass = .unspecified
    ) -> UITabBarController.MinimizeBehavior {
        idiom == .pad && horizontalSizeClass != .compact ? .never : .onScrollDown
    }

    public var body: some View {
        FrontAMTabsRepresentable(
            selection: $selection,
            colorScheme: colorScheme,
            orderStore: orderStore,
            customizationIdentifier: customizationIdentifier,
            order: order,
            sidebarGroups: sidebarGroups,
            retainsHiddenTab: retainsHiddenTab,
            sidebarBottomView: sidebarBottomView,
            sidebarContextMenu: sidebarContextMenu,
            onSidebarVisibilityChange: onSidebarVisibilityChange,
            items: items,
            songPlaybackIndicatorsActive: songPlaybackIndicatorsActive,
            scenePhase: scenePhase
        )
    }
}

private struct FrontAMTabsRepresentable<Tab: Hashable>: UIViewControllerRepresentable {
    @Binding var selection: Tab
    let colorScheme: ColorScheme?
    let orderStore: FrontAMTabStorage?
    let customizationIdentifier: String?
    let order: () -> [Tab]
    let sidebarGroups: () -> [FrontAMTabGroup<Tab>]
    let retainsHiddenTab: (Tab) -> Bool
    let sidebarBottomView: ((EnvironmentValues) -> AnyView)?
    let sidebarContextMenu: ((Tab) -> UIMenu?)?
    let onSidebarVisibilityChange: ((Bool) -> Void)?
    let items: (EnvironmentValues) -> [FrontAMTabItem<Tab>]
    let songPlaybackIndicatorsActive: Bool
    let scenePhase: ScenePhase

    func makeCoordinator() -> FrontAMTabs<Tab>.Coordinator {
        FrontAMTabs<Tab>.Coordinator(selection: $selection, order: order, sidebarGroups: sidebarGroups,
                                     sidebarContextMenu: sidebarContextMenu,
                                     onSidebarVisibilityChange: onSidebarVisibilityChange)
    }

    static func preferredTabBarMinimizeBehavior(
        for idiom: UIUserInterfaceIdiom,
        horizontalSizeClass: UIUserInterfaceSizeClass = .unspecified
    ) -> UITabBarController.MinimizeBehavior {
        FrontAMTabs<Tab>.preferredTabBarMinimizeBehavior(for: idiom, horizontalSizeClass: horizontalSizeClass)
    }

    func makeUIViewController(context: Context) -> UITabBarController {
        var environment = context.environment
        environment.songPlaybackIndicatorsActive = songPlaybackIndicatorsActive
        environment.scenePhase = scenePhase
        let coordinator = context.coordinator
        coordinator.updateItems(items(environment), retaining: retainsHiddenTab)
        let controller = UITabBarController()
        controller.delegate = coordinator
        controller.mode = .tabSidebar
        controller.sidebar.delegate = coordinator
        coordinator.updateTabBarMinimizeBehavior(for: controller)
        if let customizationIdentifier {
            controller.customizationIdentifier = customizationIdentifier
        }
        if UIDevice.current.userInterfaceIdiom == .pad, let sidebarBottomView {
            coordinator.installSidebarBottomView(sidebarBottomView(environment), in: controller)
        }
        coordinator.controller = controller
        coordinator.observeOrder(in: orderStore?.defaults)
        UIView.performWithoutAnimation {
            coordinator.performControllerUpdate {
                let order = order()
                let groups = sidebarGroups()
                let resolved = coordinator.buildControllerTabs(order: order, groups: groups)
                controller.setTabs(resolved, animated: false)
                coordinator.appliedOrder = order
                coordinator.appliedGroups = FrontAMTabs<Tab>.Coordinator.groupSignature(groups)
                coordinator.lastAppliedHorizontalSizeClass = controller.traitCollection.horizontalSizeClass
                let allTabs = FrontAMTabs<Tab>.Coordinator.flattenSelectableTabs(controller.tabs)
                if let target = coordinator.builtTabs[selection],
                   allTabs.contains(where: { $0 === target && !$0.isHidden }) {
                    controller.selectedTab = target
                    coordinator.activateGroupContainerIfNeeded(for: selection)
                } else if let fallback = coordinator.fallback(in: order),
                          let tab = coordinator.builtTabs[fallback] {
                    controller.selectedTab = tab
                    coordinator.activateGroupContainerIfNeeded(for: fallback)
                }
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
        controller.registerForTraitChanges([UITraitHorizontalSizeClass.self]) { [weak coordinator] (controller: UITabBarController, _) in
            coordinator?.updateTabBarMinimizeBehavior(for: controller)
            DispatchQueue.main.async { [weak coordinator, weak controller] in
                guard let coordinator, let controller else { return }
                coordinator.reportSidebarVisibility(of: controller)
                coordinator.handleCompactFallbackIfNeeded(in: controller)
            }
        }
        updateAppearance(of: controller, coordinator: coordinator)
        DispatchQueue.main.async { [weak coordinator, weak controller] in
            guard let coordinator, let controller else { return }
            coordinator.updateTabBarMinimizeBehavior(for: controller)
            coordinator.reportSidebarVisibility(of: controller)
            coordinator.handleCompactFallbackIfNeeded(in: controller)
        }
        return controller
    }

    func updateUIViewController(_ controller: UITabBarController, context: Context) {
        var environment = context.environment
        environment.songPlaybackIndicatorsActive = songPlaybackIndicatorsActive
        environment.scenePhase = scenePhase
        let coordinator = context.coordinator
        coordinator.selection = $selection
        coordinator.order = order
        coordinator.sidebarGroups = sidebarGroups
        coordinator.sidebarContextMenu = sidebarContextMenu
        coordinator.onSidebarVisibilityChange = onSidebarVisibilityChange
        coordinator.updateTabBarMinimizeBehavior(for: controller)
        if UIDevice.current.userInterfaceIdiom == .pad, let sidebarBottomView {
            coordinator.installSidebarBottomView(sidebarBottomView(environment), in: controller)
        }
        coordinator.updateItems(items(environment), retaining: retainsHiddenTab)
        coordinator.observeOrder(in: orderStore?.defaults)
        let desired = order()
        let desiredGroups = sidebarGroups()
        let currentSizeClass = controller.traitCollection.horizontalSizeClass
        let sizeClassChanged = coordinator.lastAppliedHorizontalSizeClass != .unspecified
            && coordinator.lastAppliedHorizontalSizeClass != currentSizeClass
        coordinator.apply(desired, groups: desiredGroups, to: controller, animated: !coordinator.appliedOrder.isEmpty && !sizeClassChanged)
        coordinator.lastAppliedHorizontalSizeClass = currentSizeClass
        coordinator.syncSelection(selection, desired: desired, in: controller)
        coordinator.handleCompactFallbackIfNeeded(in: controller, asyncSelectionUpdate: true)
        updateAppearance(of: controller, coordinator: coordinator)
        coordinator.reportSidebarVisibility(of: controller, asyncUpdate: true)
    }

    private func updateAppearance(of controller: UITabBarController, coordinator: FrontAMTabs<Tab>.Coordinator) {
        coordinator.updateNavigationAppearance(systemStyle: controller.traitCollection.userInterfaceStyle)
        Self.updatePageInheritance(in: controller)
        let style = colorScheme.map { UIUserInterfaceStyle($0) } ?? controller.traitCollection.userInterfaceStyle
        Self.applySelectedItemAppearance(style, to: controller.tabBar)
        if let colorScheme {
            controller.view.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            coordinator.sidebarBottomHostingController?.overrideUserInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        } else {
            controller.view.traitOverrides.remove(UITraitUserInterfaceStyle.self)
            coordinator.sidebarBottomHostingController?.overrideUserInterfaceStyle = .unspecified
        }
    }

    private static func applySelectedItemAppearance(_ style: UIUserInterfaceStyle, to bar: UITabBar) {
        // UIKit consults the selected item's edge appearance while zooming over scrolling content.
        if bar.overrideUserInterfaceStyle != style { bar.overrideUserInterfaceStyle = style }
        if #available(iOS 27.0, *) {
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
    }

    private static func applyInterfaceStyle(_ style: UIUserInterfaceStyle, to child: UIViewController) {
        if let nav = child as? UINavigationController {
            nav.traitOverrides.userInterfaceStyle = style
            if let host = nav.viewControllers.first as? FrontAMSplitHostController {
                applyInterfaceStyle(style, to: host.splitController)
            }
        } else if let split = child as? UISplitViewController {
            split.traitOverrides.userInterfaceStyle = style
            for case let nav as UINavigationController in split.viewControllers {
                nav.traitOverrides.userInterfaceStyle = style
            }
        } else if let container = child as? FrontAMTabGroupContainerController {
            for containerChild in container.children {
                applyInterfaceStyle(style, to: containerChild)
            }
        }
    }

    private static func updatePageInheritance(in controller: UITabBarController) {
        // Each navigation stack retains page appearance when UIKit animates the chrome.
        let style = controller.traitCollection.userInterfaceStyle
        for child in controller.children {
            applyInterfaceStyle(style, to: child)
        }
    }
}

extension FrontAMTabs {
    @MainActor public final class Coordinator: NSObject, UITabBarControllerDelegate, UITabBarController.Sidebar.Delegate {
        indirect enum NodeSignature: Equatable {
            case tab(Tab)
            case group(GroupSignature)

            var allTabs: [Tab] {
                switch self {
                case .tab(let id): [id]
                case .group(let group): group.allTabs
                }
            }
        }

        struct GroupSignature: Equatable {
            let identifier: String
            let title: String
            let replacesTopTab: Tab?
            let destinationTab: Tab?
            let collapsedByDefault: Bool
            let nodes: [NodeSignature]
            let sidebarOnly: Bool
            let actionIDs: [String]

            var allTabs: [Tab] {
                (destinationTab.map { [$0] } ?? []) + nodes.flatMap(\.allTabs)
            }
        }

        fileprivate var selection: Binding<Tab>
        fileprivate var order: () -> [Tab]
        fileprivate var sidebarGroups: () -> [FrontAMTabGroup<Tab>]
        fileprivate var sidebarContextMenu: ((Tab) -> UIMenu?)?
        fileprivate var onSidebarVisibilityChange: ((Bool) -> Void)?
        private var sidebarActionHandlers: [String: @MainActor () -> Void] = [:]
        private(set) var builtTabs: [Tab: UITab] = [:]
        private var builtGroups: [String: UITabGroup] = [:]
        private var groupContainers: [String: FrontAMTabGroupContainerController] = [:]
        private var tabToGroupID: [Tab: String] = [:]
        private var cachedGroupChildControllers: [Tab: UIViewController] = [:]
        var sidebarBottomHostingController: UIHostingController<AnyView>?
        private var lastReportedSidebarVisible: Bool?
        fileprivate var appliedOrder: [Tab] = []
        fileprivate var appliedGroups: [GroupSignature] = []
        fileprivate var lastAppliedHorizontalSizeClass: UIUserInterfaceSizeClass = .unspecified
        fileprivate weak var controller: UITabBarController?
        fileprivate var lastSyncedSelection: Tab?
        fileprivate var pendingNativeSelection: Tab?
        fileprivate var staleSelectionsBeforePending: Set<Tab> = []
        private var isUpdatingController = false
        private var items: [Tab: FrontAMTabItem<Tab>] = [:]
        private var observedDefaults: UserDefaults?

        fileprivate init(selection: Binding<Tab>, order: @escaping () -> [Tab],
                         sidebarGroups: @escaping () -> [FrontAMTabGroup<Tab>],
                         sidebarContextMenu: ((Tab) -> UIMenu?)?,
                         onSidebarVisibilityChange: ((Bool) -> Void)?) {
            self.selection = selection
            self.order = order
            self.sidebarGroups = sidebarGroups
            self.sidebarContextMenu = sidebarContextMenu
            self.onSidebarVisibilityChange = onSidebarVisibilityChange
        }

        func installSidebarBottomView(_ view: AnyView, in controller: UITabBarController) {
            if let existing = sidebarBottomHostingController {
                existing.rootView = view
                if controller.sidebar.bottomBarView !== existing.view {
                    controller.sidebar.bottomBarView = existing.view
                }
                return
            }
            let host = UIHostingController(rootView: view)
            host.view.backgroundColor = .clear
            host.safeAreaRegions = []
            host.sizingOptions = [.intrinsicContentSize]
            sidebarBottomHostingController = host
            controller.sidebar.bottomBarView = host.view
        }

        fileprivate func updateTabBarMinimizeBehavior(for controller: UITabBarController) {
            let desired = FrontAMTabs<Tab>.preferredTabBarMinimizeBehavior(
                for: UIDevice.current.userInterfaceIdiom,
                horizontalSizeClass: controller.traitCollection.horizontalSizeClass
            )
            if controller.tabBarMinimizeBehavior != desired {
                controller.tabBarMinimizeBehavior = desired
            }
        }

        fileprivate func reportSidebarVisibility(of controller: UITabBarController, asyncUpdate: Bool = false) {
            let sidebarAvailable: Bool
            if #available(iOS 27.0, *) {
                sidebarAvailable = controller.sidebar.isAvailable
            } else {
                sidebarAvailable = controller.traitCollection.horizontalSizeClass == .regular
            }
            let visible = UIDevice.current.userInterfaceIdiom == .pad
                && sidebarAvailable
                && !controller.sidebar.isHidden
            guard lastReportedSidebarVisible != visible else { return }
            lastReportedSidebarVisible = visible
            if asyncUpdate {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.lastReportedSidebarVisible == visible else { return }
                    self.onSidebarVisibilityChange?(visible)
                }
            } else {
                onSidebarVisibilityChange?(visible)
            }
        }

        fileprivate static func groupSignature(_ groups: [FrontAMTabGroup<Tab>]) -> [GroupSignature] {
            groups.map(singleGroupSignature)
        }

        private static func singleGroupSignature(_ spec: FrontAMTabGroup<Tab>) -> GroupSignature {
            GroupSignature(
                identifier: spec.identifier,
                title: spec.title,
                replacesTopTab: spec.replacesTopTab,
                destinationTab: spec.destinationTab,
                collapsedByDefault: spec.collapsedByDefault,
                nodes: spec.nodes.map { node in
                    switch node {
                    case .tab(let id): .tab(id)
                    case .group(let child): .group(singleGroupSignature(child))
                    }
                },
                sidebarOnly: spec.sidebarOnly,
                actionIDs: spec.sidebarActions.map(\.identifier)
            )
        }

        fileprivate static func flattenSelectableTabs(_ tabs: [UITab]) -> [UITab] {
            var result: [UITab] = []
            func visit(_ tab: UITab) {
                if let group = tab as? UITabGroup {
                    if group.isSidebarDestination {
                        result.append(group)
                    }
                    for child in group.children {
                        visit(child)
                    }
                } else {
                    result.append(tab)
                }
            }
            for tab in tabs { visit(tab) }
            return result
        }

        fileprivate static func resolvedSelectedTab(_ tab: UITab?) -> UITab? {
            var current = tab
            while let group = current as? UITabGroup, !group.isSidebarDestination {
                guard let child = group.selectedChild, child !== group else { break }
                current = child
            }
            return current
        }

        fileprivate func performControllerUpdate(_ body: () -> Void) {
            let wasUpdating = isUpdatingController
            isUpdatingController = true
            defer { isUpdatingController = wasUpdating }
            body()
        }

        fileprivate func groupChildController(for id: Tab) -> UIViewController? {
            if let cached = cachedGroupChildControllers[id] { return cached }
            guard let item = items[id] else { return nil }
            let controller = item.makeController()
            cachedGroupChildControllers[id] = controller
            return controller
        }

        fileprivate func activateGroupContainerIfNeeded(for id: Tab) {
            if let tab = builtTabs[id] {
                if let destinationGroup = tab as? UITabGroup, destinationGroup.isSidebarDestination,
                   destinationGroup.selectedChild != nil {
                    destinationGroup.selectedChild = nil
                }
                var current: UITab = tab
                while let parentGroup = current.parent {
                    if parentGroup.selectedChild !== current {
                        parentGroup.selectedChild = current
                    }
                    current = parentGroup
                }
            }
            guard let groupID = tabToGroupID[id],
                  let container = groupContainers[groupID],
                  let childVC = groupChildController(for: id) else { return }
            if let group = builtGroups[groupID],
               let tab = builtTabs[id],
               group.children.contains(where: { $0 === tab }),
               group.selectedChild !== tab {
                group.selectedChild = tab
            }
            container.show(childVC)
        }

        private func isCompactPad(_ controller: UITabBarController) -> Bool {
            UIDevice.current.userInterfaceIdiom == .pad
                && controller.traitCollection.horizontalSizeClass == .compact
        }

        private func primaryTopTab(forGroupIdentifier identifier: String, groups: [FrontAMTabGroup<Tab>]) -> Tab? {
            guard let spec = groups.first(where: { $0.identifier == identifier }),
                  let primary = spec.replacesTopTab,
                  appliedOrder.contains(primary) else { return nil }
            return primary
        }

        private func compactFallbackTab(for id: Tab, groups: [FrontAMTabGroup<Tab>], desired: [Tab]) -> Tab? {
            if let groupID = tabToGroupID[id],
               let spec = groups.first(where: { $0.identifier == groupID }),
               let primary = spec.replacesTopTab,
               desired.contains(primary) {
                return primary
            }
            if let primary = groups.compactMap(\.replacesTopTab).first(where: { desired.contains($0) }) {
                return primary
            }
            return fallback(in: desired)
        }

        private func navigationController(for id: Tab, tab: UITab) -> UINavigationController? {
            let candidate = cachedGroupChildControllers[id] ?? tab.viewController
            if let nav = candidate as? UINavigationController {
                return nav
            }
            if let split = candidate as? UISplitViewController {
                let column: UISplitViewController.Column = split.isCollapsed ? .compact : .secondary
                return split.viewController(for: column) as? UINavigationController
            }
            return nil
        }

        private func scrollRootControllerToTop(_ vc: UIViewController?) -> Bool {
            guard let scroll = vc?.contentScrollView(for: .top),
                  scroll.isScrollEnabled else { return false }
            if scroll.isDragging || scroll.isDecelerating || scroll.isScrollAnimating {
                scroll.stopScrollingAndZooming()
            }
            let top = -scroll.adjustedContentInset.top
            guard scroll.contentOffset.y > top else { return false }
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top),
                                    animated: scroll.window != nil && !UIAccessibility.isReduceMotionEnabled)
            return true
        }

        private func scrollReselectedRootToTop(_ tab: UITab, id: Tab) -> Bool {
            guard let nav = navigationController(for: id, tab: tab),
                  nav.transitionCoordinator == nil else { return false }
            if nav.viewControllers.count > 1 {
                // UIKit handles the native iPhone pop on reselection.
                if UIDevice.current.userInterfaceIdiom == .pad {
                    nav.popToRootViewController(
                        animated: nav.viewIfLoaded?.window != nil && !UIAccessibility.isReduceMotionEnabled
                    )
                }
                return false
            }
            if let host = nav.topViewController as? FrontAMSplitHostController {
                var didScroll = false
                for columnNav in host.visibleColumnNavigationControllers() {
                    if columnNav.viewControllers.count > 1 {
                        columnNav.popToRootViewController(
                            animated: columnNav.viewIfLoaded?.window != nil && !UIAccessibility.isReduceMotionEnabled
                        )
                    } else if scrollRootControllerToTop(columnNav.topViewController) {
                        didScroll = true
                    }
                }
                return didScroll
            }
            return scrollRootControllerToTop(nav.topViewController)
        }

        fileprivate func handleCompactFallbackIfNeeded(in controller: UITabBarController, asyncSelectionUpdate: Bool = false) {
            guard isCompactPad(controller) else { return }
            let groups = sidebarGroups()
            for spec in groups {
                guard let primaryID = spec.replacesTopTab,
                      appliedOrder.contains(primaryID),
                      let group = builtGroups[spec.identifier],
                      let primaryTab = builtTabs[primaryID] else { continue }
                if group.selectedChild !== primaryTab {
                    group.selectedChild = primaryTab
                }
                if let vc = groupChildController(for: primaryID) {
                    groupContainers[spec.identifier]?.show(vc)
                }
            }
            let activeTab = Self.resolvedSelectedTab(controller.selectedTab)
            let activeID = activeTab.flatMap { tab in
                builtTabs.first(where: { $0.value === tab || $0.value.identifier == tab.identifier })?.key
            } ?? selection.wrappedValue
            guard !appliedOrder.contains(activeID),
                  let targetID = compactFallbackTab(for: activeID, groups: groups, desired: appliedOrder),
                  let targetTab = builtTabs[targetID] else { return }
            performControllerUpdate {
                if controller.selectedTab !== targetTab {
                    controller.selectedTab = targetTab
                }
                activateGroupContainerIfNeeded(for: targetID)
                pendingNativeSelection = nil
                staleSelectionsBeforePending.removeAll()
                lastSyncedSelection = targetID
            }
            if selection.wrappedValue != targetID {
                if asyncSelectionUpdate {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, let target = self.lastSyncedSelection,
                              self.selection.wrappedValue != target else { return }
                        self.selection.wrappedValue = target
                    }
                } else {
                    selection.wrappedValue = targetID
                }
            }
        }

        func syncSelection(_ selection: Tab, desired: [Tab], in controller: UITabBarController) {
            let allTabs = Self.flattenSelectableTabs(controller.tabs)
            let resolvedSelection: Tab
            if isCompactPad(controller), !desired.contains(selection),
               let redirected = compactFallbackTab(for: selection, groups: sidebarGroups(), desired: desired) {
                resolvedSelection = redirected
            } else {
                resolvedSelection = selection
            }
            if let pending = pendingNativeSelection {
                if resolvedSelection == pending {
                    pendingNativeSelection = nil
                    staleSelectionsBeforePending.removeAll()
                    lastSyncedSelection = resolvedSelection
                } else if resolvedSelection == lastSyncedSelection || staleSelectionsBeforePending.contains(resolvedSelection) {
                    if let current = controller.selectedTab,
                       allTabs.contains(where: { $0 === current && !$0.isHidden }) {
                        return
                    }
                    pendingNativeSelection = nil
                    staleSelectionsBeforePending.removeAll()
                } else {
                    pendingNativeSelection = nil
                    staleSelectionsBeforePending.removeAll()
                }
            } else if resolvedSelection == lastSyncedSelection,
                      let current = controller.selectedTab,
                      allTabs.contains(where: { $0 === current && !$0.isHidden }) {
                if resolvedSelection != selection {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, let target = self.lastSyncedSelection,
                              self.selection.wrappedValue != target else { return }
                        self.selection.wrappedValue = target
                    }
                }
                return
            }

            performControllerUpdate {
                // Guard against iPadOS 27 crash when selecting a user-hidden tab.
                if let tab = builtTabs[resolvedSelection],
                   allTabs.contains(where: { $0 === tab && !$0.isHidden }) {
                    if controller.selectedTab !== tab { controller.selectedTab = tab }
                    activateGroupContainerIfNeeded(for: resolvedSelection)
                    lastSyncedSelection = resolvedSelection
                    if resolvedSelection != selection {
                        DispatchQueue.main.async { [weak self] in
                            guard let self, let target = self.lastSyncedSelection,
                                  self.selection.wrappedValue != target else { return }
                            self.selection.wrappedValue = target
                        }
                    }
                } else if let fallback = fallback(in: desired),
                          let tab = allTabs.first(where: { $0 === builtTabs[fallback] && !$0.isHidden })
                              ?? allTabs.first(where: { !$0.isHidden }) {
                    if controller.selectedTab !== tab { controller.selectedTab = tab }
                    activateGroupContainerIfNeeded(for: fallback)
                    lastSyncedSelection = fallback
                    if self.selection.wrappedValue != fallback { self.selection.wrappedValue = fallback }
                }
            }
        }

        func updateItems(_ items: [FrontAMTabItem<Tab>], retaining: (Tab) -> Bool) {
            self.items = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            builtTabs = builtTabs.filter { self.items[$0.key] != nil || retaining($0.key) }
            cachedGroupChildControllers = cachedGroupChildControllers.filter { self.items[$0.key] != nil || retaining($0.key) }
            for (id, tab) in builtTabs {
                if let item = self.items[id] {
                    var changed = false
                    if tab.title != item.title {
                        tab.title = item.title
                        changed = true
                    }
                    let resolvedImage = item.isSearch ? (item.image ?? UIImage(systemName: "magnifyingglass")) : item.image
                    if tab.image != resolvedImage {
                        tab.image = resolvedImage
                        changed = true
                    }
                    if changed {
                        controller?.sidebar.reconfigureItem(for: tab)
                    }
                }
            }
        }

        private func ensureLeafTab(for id: Tab, isSidebarChild: Bool) -> UITab? {
            guard let item = items[id] else { return nil }
            let resolvedImage = item.isSearch ? (item.image ?? UIImage(systemName: "magnifyingglass")) : item.image
            if let existing = builtTabs[id] {
                if existing.title != item.title { existing.title = item.title }
                if existing.image !== resolvedImage { existing.image = resolvedImage }
                return existing
            }
            if item.isSearch {
                let tab = UISearchTab { _ in item.makeController() }
                tab.title = item.title
                tab.image = resolvedImage
                tab.preferredPlacement = .pinned
                tab.automaticallyActivatesSearch = false
                builtTabs[id] = tab
                return tab
            }
            let tab = UITab(title: item.title, image: item.image, identifier: item.identifier) { [weak self] _ in
                if isSidebarChild, let vc = self?.groupChildController(for: id) {
                    return vc
                }
                return item.makeController()
            }
            tab.preferredPlacement = isSidebarChild ? .optional : .movable
            builtTabs[id] = tab
            return tab
        }

        private func buildGroupNodes(_ nodes: [FrontAMTabNode<Tab>],
                                     rootGroupID: String,
                                     usedIDs: inout Set<Tab>,
                                     activeGroupIDs: inout Set<String>) -> (tabs: [UITab], firstID: Tab?) {
            var childTabs: [UITab] = []
            var firstID: Tab?
            for node in nodes {
                switch node {
                case .tab(let id):
                    guard usedIDs.insert(id).inserted,
                          let leaf = ensureLeafTab(for: id, isSidebarChild: true) else { continue }
                    tabToGroupID[id] = rootGroupID
                    if firstID == nil { firstID = id }
                    childTabs.append(leaf)
                case .group(let subSpec):
                    if let subfolder = ensureDestinationSubgroup(for: subSpec, rootGroupID: rootGroupID,
                                                                 usedIDs: &usedIDs, activeGroupIDs: &activeGroupIDs) {
                        if firstID == nil, let dest = subSpec.destinationTab { firstID = dest }
                        childTabs.append(subfolder)
                    }
                }
            }
            return (childTabs, firstID)
        }

        private func buildSidebarActions(for actions: [FrontAMTabSidebarAction]) -> [UIAction] {
            actions.map { action in
                sidebarActionHandlers[action.identifier] = action.handler
                let identifier = action.identifier
                return UIAction(title: action.title, image: action.image,
                                identifier: UIAction.Identifier(identifier)) { [weak self] _ in
                    self?.sidebarActionHandlers[identifier]?()
                }
            }
        }

        private func ensureDestinationSubgroup(for spec: FrontAMTabGroup<Tab>,
                                               rootGroupID: String,
                                               usedIDs: inout Set<Tab>,
                                               activeGroupIDs: inout Set<String>) -> UITabGroup? {
            guard let destID = spec.destinationTab,
                  usedIDs.insert(destID).inserted,
                  let destItem = items[destID] else { return nil }
            activeGroupIDs.insert(spec.identifier)
            tabToGroupID[destID] = rootGroupID
            let builtChildren = buildGroupNodes(spec.nodes, rootGroupID: rootGroupID,
                                                usedIDs: &usedIDs, activeGroupIDs: &activeGroupIDs)
            let childTabs = builtChildren.tabs
            let title = destItem.title
            let image = destItem.image ?? spec.image

            if let existing = builtGroups[spec.identifier] {
                if existing.title != title { existing.title = title }
                if existing.image !== image { existing.image = image }
                existing.children = childTabs
                if let selectedChild = existing.selectedChild,
                   !childTabs.contains(where: { $0 === selectedChild }) {
                    existing.selectedChild = nil
                }
                existing.isSidebarDestination = true
                existing.preferredPlacement = spec.sidebarOnly ? .sidebarOnly : .optional
                existing.allowsReordering = spec.allowsReordering
                builtTabs[destID] = existing
                return existing
            }

            let group = UITabGroup(title: title, image: image, identifier: destItem.identifier, children: childTabs) { [weak self] _ in
                if let vc = self?.groupChildController(for: destID) {
                    return vc
                }
                return destItem.makeController()
            }
            group.isSidebarDestination = true
            if #available(iOS 26.1, *) {
                group.isCollapsedByDefault = spec.collapsedByDefault
            }
            group.preferredPlacement = spec.sidebarOnly ? .sidebarOnly : .optional
            group.allowsReordering = spec.allowsReordering
            builtGroups[spec.identifier] = group
            builtTabs[destID] = group
            return group
        }

        private func ensureRootGroup(for spec: FrontAMTabGroup<Tab>,
                                     usedIDs: inout Set<Tab>,
                                     activeGroupIDs: inout Set<String>) -> UITabGroup? {
            let builtChildren = buildGroupNodes(spec.nodes, rootGroupID: spec.identifier,
                                                usedIDs: &usedIDs, activeGroupIDs: &activeGroupIDs)
            let childTabs = builtChildren.tabs
            guard let firstID = builtChildren.firstID, let firstChild = childTabs.first else { return nil }
            activeGroupIDs.insert(spec.identifier)

            let container: FrontAMTabGroupContainerController
            if let existingContainer = groupContainers[spec.identifier] {
                container = existingContainer
            } else {
                let created = FrontAMTabGroupContainerController()
                groupContainers[spec.identifier] = created
                container = created
            }

            if let existing = builtGroups[spec.identifier] {
                if existing.title != spec.title { existing.title = spec.title }
                existing.children = childTabs
                if existing.selectedChild == nil || !childTabs.contains(where: { $0 === existing.selectedChild }) {
                    existing.selectedChild = firstChild
                    if let vc = groupChildController(for: firstID) { container.show(vc) }
                }
                existing.preferredPlacement = spec.sidebarOnly ? .sidebarOnly : .movable
                existing.allowsReordering = spec.allowsReordering
                existing.sidebarActions = buildSidebarActions(for: spec.sidebarActions)
                return existing
            }

            let group = UITabGroup(title: spec.title, image: spec.image, identifier: spec.identifier, children: childTabs) { [weak self] tab in
                let activeID: Tab
                var deepest: UITab? = (tab as? UITabGroup)?.selectedChild
                while let subGroup = deepest as? UITabGroup, let child = subGroup.selectedChild, child !== subGroup {
                    deepest = child
                }
                if let selected = deepest,
                   let match = self?.builtTabs.first(where: { $0.value === selected || $0.value.identifier == selected.identifier })?.key {
                    activeID = match
                } else {
                    activeID = firstID
                }
                if let vc = self?.groupChildController(for: activeID) {
                    container.show(vc)
                }
                return container
            }
            group.selectedChild = firstChild
            group.preferredPlacement = spec.sidebarOnly ? .sidebarOnly : .movable
            group.allowsReordering = spec.allowsReordering
            group.sidebarActions = buildSidebarActions(for: spec.sidebarActions)
            builtGroups[spec.identifier] = group
            return group
        }

        fileprivate func buildControllerTabs(order: [Tab], groups: [FrontAMTabGroup<Tab>]) -> [UITab] {
            tabToGroupID.removeAll()
            guard UIDevice.current.userInterfaceIdiom == .pad, !groups.isEmpty else {
                builtGroups.removeAll()
                groupContainers.removeAll()
                return order.compactMap { ensureLeafTab(for: $0, isSidebarChild: false) }
            }

            let groupByReplaced = Dictionary(uniqueKeysWithValues: groups.compactMap { spec in
                spec.replacesTopTab.map { ($0, spec) }
            })
            var usedIDs = Set<Tab>()
            var placedGroupIDs = Set<String>()
            var activeGroupIDs = Set<String>()
            var result: [UITab] = []

            for id in order {
                if let spec = groupByReplaced[id] {
                    placedGroupIDs.insert(spec.identifier)
                    if let group = ensureRootGroup(for: spec, usedIDs: &usedIDs, activeGroupIDs: &activeGroupIDs) {
                        result.append(group)
                    } else if usedIDs.insert(id).inserted, let leaf = ensureLeafTab(for: id, isSidebarChild: false) {
                        result.append(leaf)
                    }
                } else if usedIDs.insert(id).inserted, let leaf = ensureLeafTab(for: id, isSidebarChild: false) {
                    result.append(leaf)
                }
            }

            for spec in groups where !placedGroupIDs.contains(spec.identifier) {
                if let group = ensureRootGroup(for: spec, usedIDs: &usedIDs, activeGroupIDs: &activeGroupIDs) {
                    result.append(group)
                }
            }

            // On iPad sidebar, place Search at the top (matching Apple Music); in compact bottom bars
            // UISearchTab's `.pinned` placement still docks it to the trailing detached bubble.
            if let searchIndex = result.firstIndex(where: { $0 is UISearchTab }), searchIndex > 0 {
                let searchTab = result.remove(at: searchIndex)
                result.insert(searchTab, at: 0)
            }

            builtGroups = builtGroups.filter { activeGroupIDs.contains($0.key) }
            groupContainers = groupContainers.filter { activeGroupIDs.contains($0.key) }

            return result
        }

        fileprivate func updateNavigationAppearance(systemStyle: UIUserInterfaceStyle) {
            let extra = appliedGroups.flatMap(\.allTabs)
            for id in appliedOrder + extra { items[id]?.updateNavigationAppearance?(systemStyle) }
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
                apply(order(), groups: sidebarGroups(), to: controller, animated: true)
            }
        }

        fileprivate func fallback(in order: [Tab]) -> Tab? {
            order.first { builtTabs[$0] != nil && !(builtTabs[$0] is UISearchTab) } ?? order.first
        }

        func apply(_ order: [Tab], groups: [FrontAMTabGroup<Tab>] = [], to controller: UITabBarController, animated: Bool) {
            let nextGroups = Self.groupSignature(groups)
            guard appliedOrder != order || appliedGroups != nextGroups else { return }
            let selectedID = Self.resolvedSelectedTab(controller.selectedTab)?.identifier
            let next = buildControllerTabs(order: order, groups: groups)
            guard order.compactMap({ builtTabs[$0] }).count == order.count else { return }
            let applyTabs = {
                self.performControllerUpdate {
                    controller.setTabs(next, animated: animated)
                    self.appliedOrder = order
                    self.appliedGroups = nextGroups
                    let allTabs = Self.flattenSelectableTabs(next)
                    if let selectedID, let kept = allTabs.first(where: { $0.identifier == selectedID && !$0.isHidden }) {
                        if controller.selectedTab !== kept { controller.selectedTab = kept }
                        if let key = self.builtTabs.first(where: { $0.value === kept })?.key {
                            self.activateGroupContainerIfNeeded(for: key)
                        }
                    } else if let fallback = self.fallback(in: order) {
                        controller.selectedTab = self.builtTabs[fallback]
                        self.activateGroupContainerIfNeeded(for: fallback)
                        self.pendingNativeSelection = nil
                        self.staleSelectionsBeforePending.removeAll()
                        self.lastSyncedSelection = fallback
                        if self.selection.wrappedValue != fallback { self.selection.wrappedValue = fallback }
                    }
                }
            }
            if animated {
                applyTabs()
            } else {
                UIView.performWithoutAnimation(applyTabs)
            }
        }

        deinit { NotificationCenter.default.removeObserver(self) }

        public func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
            guard !isUpdatingController else { return true }
            let current = Self.resolvedSelectedTab(tabBarController.selectedTab)
            if UIDevice.current.userInterfaceIdiom == .pad,
               let group = tab as? UITabGroup,
               !group.isSidebarDestination,
               let primaryID = primaryTopTab(forGroupIdentifier: group.identifier, groups: sidebarGroups()),
               let primaryTab = builtTabs[primaryID],
               group.selectedChild !== primaryTab {
                group.selectedChild = primaryTab
                if let vc = groupChildController(for: primaryID) {
                    groupContainers[group.identifier]?.show(vc)
                }
            }
            let target = Self.resolvedSelectedTab(tab) ?? tab
            if current?.identifier == target.identifier,
               let match = builtTabs.first(where: { $0.value.identifier == target.identifier }),
               scrollReselectedRootToTop(match.value, id: match.key) {
                // Keep UIKit from reselecting the container during the scroll animation.
                return false
            }
            return true
        }

        public func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
            guard !isUpdatingController else { return }
            if UIDevice.current.userInterfaceIdiom == .pad,
               let group = selectedTab as? UITabGroup,
               !group.isSidebarDestination,
               let primaryID = primaryTopTab(forGroupIdentifier: group.identifier, groups: sidebarGroups()),
               let primaryTab = builtTabs[primaryID],
               group.selectedChild !== primaryTab {
                group.selectedChild = primaryTab
            }
            let effectiveTab = Self.resolvedSelectedTab(selectedTab) ?? selectedTab
            guard let id = builtTabs.first(where: { $0.value.identifier == effectiveTab.identifier })?.key else { return }
            activateGroupContainerIfNeeded(for: id)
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

        // MARK: - UITabBarController.Sidebar.Delegate

        public func tabBarController(_ tabBarController: UITabBarController,
                                     sidebarAvailabilityDidChange sidebar: UITabBarController.Sidebar) {
            reportSidebarVisibility(of: tabBarController)
            handleCompactFallbackIfNeeded(in: tabBarController)
        }

        public func tabBarController(_ tabBarController: UITabBarController,
                                     sidebarVisibilityWillChange sidebar: UITabBarController.Sidebar,
                                     animator: any UITabBarController.Sidebar.Animating) {
            reportSidebarVisibility(of: tabBarController)
            animator.addCompletion { [weak self, weak tabBarController] in
                guard let self, let tabBarController else { return }
                self.reportSidebarVisibility(of: tabBarController)
            }
        }

        public func tabBarController(_ tabBarController: UITabBarController,
                                     sidebar: UITabBarController.Sidebar,
                                     itemFor request: UITabSidebarItem.Request) -> UITabSidebarItem {
            let item = UITabSidebarItem(request: request)
            configureSidebarItem(item, in: tabBarController)
            return item
        }

        public func tabBarController(_ tabBarController: UITabBarController,
                                     sidebar: UITabBarController.Sidebar,
                                     update item: UITabSidebarItem) {
            configureSidebarItem(item, in: tabBarController)
        }

        public func tabBarController(_ tabBarController: UITabBarController,
                                     sidebar: UITabBarController.Sidebar,
                                     contextMenuConfigurationFor tab: UITab) -> UIContextMenuConfiguration? {
            guard let sidebarContextMenu,
                  let id = builtTabs.first(where: { $0.value === tab || $0.value.identifier == tab.identifier })?.key,
                  let menu = sidebarContextMenu(id) else { return nil }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in menu }
        }

        private func configureSidebarItem(_ item: UITabSidebarItem, in tabBarController: UITabBarController) {
            var content = item.defaultContentConfiguration()
            var background = item.defaultBackgroundConfiguration()
            if case .action = item.content {
                content.textProperties.color = tabBarController.view.tintColor
                content.imageProperties.tintColor = tabBarController.view.tintColor
                content.imageProperties.reservedLayoutSize = CGSize(
                    width: UIListContentConfiguration.ImageProperties.standardDimension,
                    height: 0
                )
                item.contentConfiguration = content
                item.backgroundConfiguration = background
                return
            }
            let itemTab: UITab?
            if case .tab(let tab) = item.content {
                itemTab = tab
            } else {
                itemTab = nil
            }
            if itemTab is UISearchTab, content.image == nil {
                content.image = UIImage(systemName: "magnifyingglass")
            }
            let isSectionHeaderGroup: Bool
            if let group = itemTab as? UITabGroup {
                isSectionHeaderGroup = !group.isSidebarDestination
            } else {
                isSectionHeaderGroup = false
            }
            if !isSectionHeaderGroup {
                if let image = content.image, !image.isSymbolImage {
                    content.imageProperties.maximumSize = CGSize(width: 22, height: 22)
                    content.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 22)
                } else {
                    content.imageProperties.reservedLayoutSize = CGSize(
                        width: UIListContentConfiguration.ImageProperties.standardDimension,
                        height: 0
                    )
                }
            }
            let isSelected = item.configurationState.isSelected && !isSectionHeaderGroup
            if isSelected {
                background.backgroundColor = UIColor { traits in
                    traits.userInterfaceStyle == .dark
                        ? UIColor.white.withAlphaComponent(0.14)
                        : UIColor.label.withAlphaComponent(0.08)
                }
                content.textProperties.color = .label
                if itemTab?.image?.renderingMode != .alwaysOriginal {
                    content.imageProperties.tintColor = tabBarController.view.tintColor
                }
            }
            item.contentConfiguration = content
            item.backgroundConfiguration = background
        }
    }
}
