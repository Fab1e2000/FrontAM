import FrontAMCore
import SwiftUI
import UIKit

@MainActor @Observable
public final class FrontAMNavigationStack<Route: Hashable, Preview>: NSObject, UINavigationControllerDelegate {
    public var depth: Int { max(0, (activeNavigationController?.viewControllers.count ?? 1) - 1) }
    public var topRoute: Route? {
        (activeNavigationController?.topViewController as? FrontAMNavigationPage<Route>)?.route
    }
    public private(set) var colorScheme: ColorScheme?
    public private(set) var navigationBarColorScheme: ColorScheme?
    public private(set) var displayedChrome: FrontAMNavigationChrome?
    @ObservationIgnored public private(set) weak var navigationController: UINavigationController?
    @ObservationIgnored private weak var splitHostController: UIViewController?
    @ObservationIgnored private weak var splitViewController: UISplitViewController?
    @ObservationIgnored private weak var primaryNavigationController: UINavigationController?
    @ObservationIgnored private weak var secondaryNavigationController: UINavigationController?
    @ObservationIgnored private weak var compactNavigationController: UINavigationController?
    @ObservationIgnored private var environment = EnvironmentValues()
    @ObservationIgnored public private(set) var destination: ((Route) -> AnyView)?

    private var activeNavigationController: UINavigationController? {
        navigationController
    }

    private let defaultRootTitle: String
    private let previewRoute: (Preview) -> Route
    private let initialChrome: (Route) -> (String, UINavigationItem.LargeTitleDisplayMode, ColorScheme?)
    private let preparePage: (FrontAMNavigationPage<Route>, Preview?, EnvironmentValues) -> Void
    private let decoratePage: (AnyView, EnvironmentValues, FrontAMNavigationStack, FrontAMNavigationPage<Route>, Preview?) -> AnyView
    private let zoomAlignment: (Route) -> ((UIView) -> CGRect?)?
    private let onNavigationCreated: (UINavigationController) -> Void
    private let onRouteEvent: (String, Route) -> Void
    private let onPageAppeared: () -> Void

    public init(
        rootTitle: String = "",
        previewRoute: @escaping (Preview) -> Route,
        initialChrome: @escaping (Route) -> (String, UINavigationItem.LargeTitleDisplayMode, ColorScheme?) = { _ in ("", .never, nil) },
        preparePage: @escaping (FrontAMNavigationPage<Route>, Preview?, EnvironmentValues) -> Void = { _, _, _ in },
        decoratePage: @escaping (AnyView, EnvironmentValues, FrontAMNavigationStack, FrontAMNavigationPage<Route>, Preview?) -> AnyView = { content, _, _, _, _ in content },
        zoomAlignment: @escaping (Route) -> ((UIView) -> CGRect?)? = { _ in nil },
        onNavigationCreated: @escaping (UINavigationController) -> Void = { _ in },
        onRouteEvent: @escaping (String, Route) -> Void = { _, _ in },
        onPageAppeared: @escaping () -> Void = {}
    ) {
        defaultRootTitle = rootTitle
        self.previewRoute = previewRoute
        self.initialChrome = initialChrome
        self.preparePage = preparePage
        self.decoratePage = decoratePage
        self.zoomAlignment = zoomAlignment
        self.onNavigationCreated = onNavigationCreated
        self.onRouteEvent = onRouteEvent
        self.onPageAppeared = onPageAppeared
    }

    public func configure(environment: EnvironmentValues, destination: @escaping (Route) -> AnyView) {
        self.environment = environment
        self.destination = destination
        let navs = [navigationController, primaryNavigationController, secondaryNavigationController, compactNavigationController].compactMap { $0 }
        for nav in navs {
            let pages = nav.viewControllers.compactMap { $0 as? FrontAMNavigationPage<Route> }
            let topPage = nav.topViewController as? FrontAMNavigationPage<Route>
            let insideTabBar = nav.tabBarController != nil
            let stackVisible = !insideTabBar || nav.viewIfLoaded?.window != nil
            for page in pages {
                let isVisible = page.chrome.isActive && (!insideTabBar || page.viewIfLoaded?.window != nil)
                if isVisible || (page === topPage && stackVisible) {
                    page.applyEnvironmentIfNeeded(environment)
                } else {
                    page.pendingEnvironment = environment
                }
            }
        }
    }

    public func makeSplitViewController(
        primary: AnyView,
        primaryTitle: String,
        secondary: AnyView,
        compact: AnyView,
        primaryColumnWidth: CGFloat = 310
    ) -> UINavigationController {
        let split = UISplitViewController(style: .doubleColumn)
        split.preferredDisplayMode = .oneBesideSecondary
        split.preferredSplitBehavior = .tile
        split.presentsWithGesture = false
        split.displayModeButtonVisibility = .never
        split.primaryBackgroundStyle = .none
        split.minimumPrimaryColumnWidth = 280
        split.maximumPrimaryColumnWidth = 340
        split.preferredPrimaryColumnWidth = primaryColumnWidth

        let primaryPage = makePage(primary, route: nil)
        primaryPage.chrome.title = primaryTitle
        primaryPage.chrome.locksLargeTitleOnRoot = true
        primaryPage.chrome.apply()
        let primaryNav = UINavigationController(rootViewController: primaryPage)
        primaryNav.navigationBar.prefersLargeTitles = true
        primaryNavigationController = primaryNav

        let secondaryPage = makePage(secondary, route: nil)
        secondaryPage.chrome.title = ""
        secondaryPage.chrome.apply()
        let secondaryNav = UINavigationController(rootViewController: secondaryPage)
        secondaryNav.navigationBar.prefersLargeTitles = true
        secondaryNavigationController = secondaryNav

        let compactPage = makePage(compact, route: nil)
        compactPage.chrome.title = primaryTitle
        compactPage.chrome.apply()
        let compactNav = UINavigationController(rootViewController: compactPage)
        compactNav.navigationBar.prefersLargeTitles = true
        compactNavigationController = compactNav

        split.setViewController(primaryNav, for: .primary)
        split.setViewController(secondaryNav, for: .secondary)
        split.setViewController(compactNav, for: .compact)
        splitViewController = split

        let host = FrontAMSplitHostController(splitViewController: split)
        host.title = primaryTitle
        host.navigationItem.backButtonTitle = primaryTitle
        splitHostController = host

        let outerNav = UINavigationController(rootViewController: host)
        outerNav.navigationBar.prefersLargeTitles = true
        outerNav.setNavigationBarHidden(true, animated: false)
        navigationController = outerNav
        displayedChrome = nil
        updateColorScheme(nil)
        outerNav.delegate = self
        onNavigationCreated(outerNav)
        return outerNav
    }

    public func popSecondaryToRoot(animated: Bool = false) {
        guard let nav = navigationController, nav.viewControllers.count > 1 else { return }
        nav.popToRootViewController(animated: animated)
    }

    public func makeNavigationController(root: AnyView, initialPath: [Route] = [], rootTitle: String? = nil, rootColorScheme: ColorScheme? = nil) -> UINavigationController {
        let page = makePage(root, route: nil)
        page.chrome.title = rootTitle ?? defaultRootTitle
        page.chrome.setColorScheme(rootColorScheme)
        let nav = UINavigationController(rootViewController: page)
        nav.navigationBar.prefersLargeTitles = true
        navigationController = nav
        displayedChrome = page.chrome
        updateColorScheme(page.chrome)
        nav.delegate = self
        onNavigationCreated(nav)
        for route in initialPath { open(route, animated: false) }
        return nav
    }

    public func makePage(_ content: AnyView, route: Route?, preview: Preview? = nil) -> FrontAMNavigationPage<Route> {
        let initial = route.map(initialChrome) ?? (defaultRootTitle, .inline, nil)
        let chrome = FrontAMNavigationChrome(isRoot: route == nil, title: initial.0, mode: initial.1)
        let page = FrontAMNavigationPage(chrome: chrome, route: route)
        chrome.onColorSchemeChange = { [weak self] in self?.updateColorScheme($0) }
        chrome.onPushPage = { [weak self] child, title, mode in
            self?.push(child, title: title, largeTitleDisplayMode: mode)
        }
        if let scheme = initial.2 { chrome.setColorScheme(scheme) }
        page.onPageAppeared = onPageAppeared
        page.updateEnvironment = { [weak self, weak page] environment in
            guard let self, let page else { return }
            page.rootView = AnyView(decoratePage(content, environment, self, page, preview)
                .environment(\.libraryNavigationChrome, chrome)
                .environment(\.immersiveCollectionDetailEnabled, environment.immersiveCollectionDetailEnabled)
                .environment(\.libraryZoomNamespace, nil))
        }
        page.updateEnvironment?(environment)
        preparePage(page, preview, environment)
        return page
    }

    public func open(_ route: Route, source: UIView? = nil, animated: Bool = true,
              sourceProvider: (() -> UIView?)? = nil, preview: Preview? = nil) {
        onRouteEvent("openRequested", route)
        guard let nav = activeNavigationController, let destination else { return }
        let page = makePage(destination(route), route: route, preview: preview.flatMap { previewRoute($0) == route ? $0 : nil })
        if let alignment = zoomAlignment(route), sourceProvider != nil || source != nil {
            let options = UIViewController.Transition.ZoomOptions()
            options.alignmentRectProvider = { context in
                let view = context.zoomedViewController.view!
                view.layoutIfNeeded()
                return alignment(view)
            }
            page.preferredTransition = .zoom(options: options) { [weak source] _ in
                let current = sourceProvider.map { $0() } ?? source
                guard let current, current.window != nil else { return nil }
                return current
            }
        }
        onRouteEvent("push", route)
        nav.pushViewController(page, animated: animated)
    }

    public func push(
        _ content: AnyView,
        title: String = "",
        largeTitleDisplayMode: UINavigationItem.LargeTitleDisplayMode = .never,
        animated: Bool = true
    ) {
        guard let nav = activeNavigationController else { return }
        let chrome = FrontAMNavigationChrome(isRoot: false, title: title, mode: largeTitleDisplayMode)
        let page = FrontAMNavigationPage<Route>(chrome: chrome, route: nil)
        page.view.backgroundColor = .systemBackground
        chrome.onColorSchemeChange = { [weak self] in self?.updateColorScheme($0) }
        chrome.onPushPage = { [weak self] child, childTitle, childMode in
            self?.push(child, title: childTitle, largeTitleDisplayMode: childMode)
        }
        page.onPageAppeared = onPageAppeared
        page.updateEnvironment = { [weak self, weak page] environment in
            guard let self, let page else { return }
            page.rootView = AnyView(decoratePage(content, environment, self, page, nil)
                .environment(\.libraryNavigationChrome, chrome)
                .environment(\.immersiveCollectionDetailEnabled, environment.immersiveCollectionDetailEnabled)
                .environment(\.libraryZoomNamespace, nil))
        }
        page.updateEnvironment?(environment)
        nav.pushViewController(page, animated: animated)
    }

    public func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        if navigationController === self.navigationController, let host = splitHostController {
            let hidesBar = viewController === host
            if navigationController.isNavigationBarHidden != hidesBar {
                navigationController.setNavigationBarHidden(hidesBar, animated: animated)
            }
        }
        updateColorScheme((viewController as? FrontAMNavigationPage<Route>)?.chrome)
        guard let coordinator = navigationController.transitionCoordinator else { return }
        coordinator.notifyWhenInteractionChanges { [weak self, weak navigationController] context in
            guard context.isCancelled, let navigationController else { return }
            let targetVC = context.viewController(forKey: .from) ?? navigationController.topViewController
            if let host = self?.splitHostController {
                navigationController.setNavigationBarHidden(targetVC === host, animated: false)
            }
            let active = targetVC as? FrontAMNavigationPage<Route>
            self?.updateColorScheme(active?.chrome)
        }
        coordinator.animate(alongsideTransition: nil) { [weak self, weak navigationController] context in
            guard context.isCancelled, let navigationController else { return }
            if let host = self?.splitHostController {
                let hidesBar = navigationController.topViewController === host
                if navigationController.isNavigationBarHidden != hidesBar {
                    navigationController.setNavigationBarHidden(hidesBar, animated: false)
                }
            }
            self?.updateColorScheme((navigationController.topViewController as? FrontAMNavigationPage<Route>)?.chrome)
        }
    }

    public func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        if navigationController === self.navigationController, let host = splitHostController {
            let hidesBar = viewController === host
            if navigationController.isNavigationBarHidden != hidesBar {
                navigationController.setNavigationBarHidden(hidesBar, animated: false)
            }
        }
        updateColorScheme((viewController as? FrontAMNavigationPage<Route>)?.chrome)
        // An interrupted zoom can finish its incoming transition while UIKit is starting the pop.
        // Resolve the displayed page after this navigation callback has unwound.
        Task { @MainActor [weak self, weak navigationController, weak viewController] in
            guard let navigationController, let viewController,
                  navigationController.topViewController === viewController else { return }
            if let destination = navigationController.transitionCoordinator?.viewController(forKey: .to),
               destination !== viewController,
               navigationController.viewControllers.contains(where: { $0 === destination }) { return }
            self?.displayedChrome = (viewController as? FrontAMNavigationPage<Route>)?.chrome
        }
        for case let page as FrontAMNavigationPage<Route> in navigationController.viewControllers {
            page.chrome.isActive = page === viewController
        }
    }

    private func updateColorScheme(_ chrome: FrontAMNavigationChrome?) {
        let barScheme = chrome?.navigationBarScheme
        navigationController?.navigationBar.overrideUserInterfaceStyle = barScheme.map(UIUserInterfaceStyle.init) ?? .unspecified
        if navigationBarColorScheme != barScheme { navigationBarColorScheme = barScheme }
        if colorScheme != chrome?.colorScheme { colorScheme = chrome?.colorScheme }
    }
}

protocol FrontAMContentScrollViewSink: AnyObject {
    @MainActor func syncContentScrollView(_ scrollView: UIScrollView?)
}

final class FrontAMSplitHostController: UIViewController {
    let splitController: UISplitViewController

    init(splitViewController: UISplitViewController) {
        self.splitController = splitViewController
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        addChild(splitController)
        splitController.view.frame = view.bounds
        splitController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(splitController.view)
        splitController.didMove(toParent: self)
    }

    override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? {
        if splitController.isCollapsed {
            let compactNav = splitController.viewController(for: .compact) as? UINavigationController
            return compactNav?.contentScrollView(for: edge)
                ?? compactNav?.topViewController?.contentScrollView(for: edge)
        }
        return splitController.contentScrollView(for: edge)
    }

    func visibleColumnNavigationControllers() -> [UINavigationController] {
        if splitController.isCollapsed {
            return [splitController.viewController(for: .compact) as? UINavigationController].compactMap { $0 }
        }
        return [
            splitController.viewController(for: .primary) as? UINavigationController,
            splitController.viewController(for: .secondary) as? UINavigationController
        ].compactMap { $0 }
    }
}

public final class FrontAMNavigationPage<Route: Hashable>: UIHostingController<AnyView> {
    public let chrome: FrontAMNavigationChrome
    public let route: Route?
    var onPageAppeared: () -> Void = {}
    var updateEnvironment: ((EnvironmentValues) -> Void)?
    var pendingEnvironment: EnvironmentValues?
    private weak var registeredScroll: UIScrollView?
    public init(chrome: FrontAMNavigationChrome, route: Route? = nil) {
        self.chrome = chrome
        self.route = route
        super.init(rootView: AnyView(EmptyView()))
        chrome.controller = self
        navigationItem.backButtonDisplayMode = .default
        chrome.apply()
    }
    @MainActor public required dynamic init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func applyEnvironmentIfNeeded(_ environment: EnvironmentValues) {
        pendingEnvironment = nil
        updateEnvironment?(environment)
    }
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let scroll: UIScrollView?
        if chrome.searchResultsScrollIdentifier != nil {
            let searchScroll = chrome.searchResultsScrollView
            scroll = searchScroll?.isDescendant(of: view) == true ? searchScroll : nil
        } else if let registeredScroll, registeredScroll.isDescendant(of: view) {
            scroll = registeredScroll
        } else {
            scroll = firstScroll(in: view)
        }
        registeredScroll = scroll
        if contentScrollView(for: .top) !== scroll || contentScrollView(for: .bottom) !== scroll {
            setContentScrollView(scroll, for: [.top, .bottom])
        }
        syncContentScrollViewToAncestors(scroll)
    }
    private func syncContentScrollViewToAncestors(_ scroll: UIScrollView?) {
        var ancestor = parent
        while let current = ancestor {
            if let sink = current as? FrontAMContentScrollViewSink {
                sink.syncContentScrollView(scroll)
                break
            }
            ancestor = current.parent
        }
    }
    private func firstScroll(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        for child in view.subviews { if let scroll = firstScroll(in: child) { return scroll } }
        return nil
    }
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        chrome.isActive = true
        if let pending = pendingEnvironment {
            pendingEnvironment = nil
            updateEnvironment?(pending)
        }
        chrome.apply()
    }
    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        chrome.isActive = false
    }
    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        chrome.isActive = true
        let scroll = (registeredScroll?.isDescendant(of: view) == true ? registeredScroll : nil) ?? firstScroll(in: view)
        if let scroll {
            registeredScroll = scroll
            if contentScrollView(for: .top) !== scroll || contentScrollView(for: .bottom) !== scroll {
                setContentScrollView(scroll, for: [.top, .bottom])
            }
        }
        syncContentScrollViewToAncestors(scroll)
        chrome.hasAppeared = true
        chrome.activateSearchPageIfNeeded()
        onPageAppeared()
    }
}

public struct FrontAMNavigationContainer<Route: Hashable, Preview, Root: View>: View {
    @Environment(\.songPlaybackIndicatorsActive) private var songPlaybackIndicatorsActive
    @Environment(\.scenePhase) private var scenePhase
    let navigation: FrontAMNavigationStack<Route, Preview>
    let root: Root
    let destination: (Route) -> AnyView
    let initialPath: [Route]

    public init(navigation: FrontAMNavigationStack<Route, Preview>, root: Root,
                destination: @escaping (Route) -> AnyView, initialPath: [Route] = []) {
        self.navigation = navigation
        self.root = root
        self.destination = destination
        self.initialPath = initialPath
    }

    public var body: some View {
        FrontAMNavigationControllerHost(
            navigation: navigation,
            root: root,
            destination: destination,
            initialPath: initialPath,
            songPlaybackIndicatorsActive: songPlaybackIndicatorsActive,
            scenePhase: scenePhase
        )
        .ignoresSafeArea()
    }
}

private struct FrontAMNavigationControllerHost<Route: Hashable, Preview, Root: View>: UIViewControllerRepresentable {
    let navigation: FrontAMNavigationStack<Route, Preview>
    let root: Root
    let destination: (Route) -> AnyView
    var initialPath: [Route] = []
    let songPlaybackIndicatorsActive: Bool
    let scenePhase: ScenePhase

    func makeUIViewController(context: Context) -> UINavigationController {
        var environment = context.environment
        environment.songPlaybackIndicatorsActive = songPlaybackIndicatorsActive
        environment.scenePhase = scenePhase
        navigation.configure(environment: environment, destination: destination)
        return navigation.makeNavigationController(root: AnyView(root), initialPath: initialPath)
    }
    func updateUIViewController(_ controller: UINavigationController, context: Context) {
        var environment = context.environment
        environment.songPlaybackIndicatorsActive = songPlaybackIndicatorsActive
        environment.scenePhase = scenePhase
        navigation.configure(environment: environment, destination: destination)
    }
}
