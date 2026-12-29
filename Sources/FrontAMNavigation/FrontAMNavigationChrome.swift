import SwiftUI
import UIKit

public struct FrontAMSearchPresentation {
    public let query: Binding<String>
    public let prompt: String
    let isSearching: () -> Bool
    let isSubmitted: () -> Bool
    let onPresent: () -> Void
    let onDismiss: () -> Void
    let onSubmit: () -> Void
    let onResumeEditing: () -> Void
    let resultsScrollIdentifier: String?

    public init(query: Binding<String>, prompt: String, isSearching: @escaping () -> Bool,
                isSubmitted: @escaping () -> Bool, onPresent: @escaping () -> Void,
                onDismiss: @escaping () -> Void, onSubmit: @escaping () -> Void,
                onResumeEditing: @escaping () -> Void, resultsScrollIdentifier: String? = nil) {
        self.query = query
        self.prompt = prompt
        self.isSearching = isSearching
        self.isSubmitted = isSubmitted
        self.onPresent = onPresent
        self.onDismiss = onDismiss
        self.onSubmit = onSubmit
        self.onResumeEditing = onResumeEditing
        self.resultsScrollIdentifier = resultsScrollIdentifier
    }
}

@MainActor @Observable
public final class FrontAMNavigationChrome: NSObject, UISearchResultsUpdating, UISearchBarDelegate, UISearchControllerDelegate {
    public var isActive = false
    public var hasAppeared = false
    @ObservationIgnored public weak var controller: UIViewController?
    @ObservationIgnored public var title = ""
    @ObservationIgnored public var mode: UINavigationItem.LargeTitleDisplayMode
    @ObservationIgnored public let isRoot: Bool
    public private(set) var colorScheme: ColorScheme?
    private(set) var navigationBarScheme: ColorScheme?
    @ObservationIgnored private var search: UISearchController?
    @ObservationIgnored private var query: Binding<String>?
    @ObservationIgnored private var searchPrompt = ""
    @ObservationIgnored private var searchUsesStackedPlacement = false
    @ObservationIgnored private var searchAlwaysVisible = false
    @ObservationIgnored private var searchOwner: UUID?
    @ObservationIgnored private var searchPage: FrontAMSearchPresentation?
    @ObservationIgnored private var searchResultsScrollViews: [String: ScrollViewReference] = [:]
    @ObservationIgnored public var locksLargeTitleOnRoot = false
    @ObservationIgnored private var pendingSearchFocus = false
    @ObservationIgnored var onColorSchemeChange: (FrontAMNavigationChrome) -> Void = { _ in }
    @ObservationIgnored package var onPushPage: ((AnyView, String, UINavigationItem.LargeTitleDisplayMode) -> Void)?
    var searchResultsScrollIdentifier: String? { searchPage?.resultsScrollIdentifier }
    var searchResultsScrollView: UIScrollView? {
        searchResultsScrollIdentifier.flatMap { searchResultsScrollViews[$0]?.view }
    }

    private final class ScrollViewReference {
        weak var view: UIScrollView?
        init(_ view: UIScrollView) { self.view = view }
    }

    public init(isRoot: Bool, title: String, mode: UINavigationItem.LargeTitleDisplayMode) {
        self.isRoot = isRoot
        self.title = title
        self.mode = mode
    }
    public func apply() {
        guard let item = controller?.navigationItem else { return }
        if item.title != title { item.title = title }
        let effectiveMode: UINavigationItem.LargeTitleDisplayMode = (isRoot && locksLargeTitleOnRoot) ? .always : mode
        if item.largeTitleDisplayMode != effectiveMode { item.largeTitleDisplayMode = effectiveMode }
        if #available(iOS 27.0, *) {
            let minimizesOnScroll = isRoot && UIDevice.current.userInterfaceIdiom != .pad
            item.navigationBarMinimization.minimizationBehavior = minimizesOnScroll ? .onScrollDown : .never
            item.navigationBarMinimization.restorationBehavior = minimizesOnScroll ? .atScrollEdge : .automatic
            item.navigationBarMinimization.safeAreaAdjustment = minimizesOnScroll ? .disabled : .automatic
        }
    }
    public func setColorScheme(_ scheme: ColorScheme?) {
        setColorScheme(scheme, navigationBar: scheme)
    }
    public func push<Content: View>(
        _ content: Content,
        title: String = "",
        largeTitleDisplayMode: UINavigationItem.LargeTitleDisplayMode = .never
    ) {
        onPushPage?(AnyView(content), title, largeTitleDisplayMode)
    }
    package func setColorScheme(_ scheme: ColorScheme?, navigationBar: ColorScheme?) {
        colorScheme = scheme
        navigationBarScheme = navigationBar
        controller?.overrideUserInterfaceStyle = scheme.map { UIUserInterfaceStyle($0) } ?? .unspecified
        guard let controller, let navigation = controller.navigationController,
              navigation.topViewController === controller else { return }
        onColorSchemeChange(self)
    }
    public func setBackdrop(color: UIColor?, colorScheme: ColorScheme?, animated: Bool = false) {
        let targetColor = color ?? .systemBackground
        if animated, let view = controller?.view, view.window != nil, view.backgroundColor != targetColor {
            UIView.animate(withDuration: 0.24, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                view.backgroundColor = targetColor
            }
        } else {
            controller?.view.backgroundColor = targetColor
        }
        setColorScheme(colorScheme)
    }
    public func attach(_ controller: UIViewController) {
        guard self.controller !== controller else { return }
        self.controller = controller
        apply()
        setSearch(query, prompt: searchPrompt, usesStackedPlacement: searchUsesStackedPlacement, alwaysVisible: searchAlwaysVisible)
    }
    public func setSearch(_ binding: Binding<String>?, prompt: String, usesStackedPlacement: Bool = false, alwaysVisible: Bool = false) {
        setSearch(binding, prompt: prompt, usesStackedPlacement: usesStackedPlacement, alwaysVisible: alwaysVisible, owner: nil)
    }
    func claimSearchOwner(_ owner: UUID) {
        searchOwner = owner
    }
    func releaseSearch(owner: UUID) {
        guard searchOwner == owner else { return }
        searchOwner = nil
        setSearch(nil, prompt: "", owner: nil)
    }
    func setSearch(_ binding: Binding<String>?, prompt: String, usesStackedPlacement: Bool = false, alwaysVisible: Bool = false, owner: UUID?) {
        if let owner {
            if let currentOwner = searchOwner, currentOwner != owner {
                return
            }
            searchOwner = owner
        }
        query = binding
        searchPrompt = prompt
        searchUsesStackedPlacement = usesStackedPlacement
        searchAlwaysVisible = alwaysVisible
        guard let controller else { return }
        guard let binding else {
            if let search, search.isActive {
                search.isActive = false
            }
            if controller.navigationItem.searchController != nil {
                controller.navigationItem.searchController = nil
            }
            return
        }
        if search == nil {
            let search = UISearchController(searchResultsController: nil)
            search.searchResultsUpdater = self
            search.obscuresBackgroundDuringPresentation = false
            self.search = search
        }
        if controller.navigationItem.searchController !== search {
            controller.navigationItem.searchController = search
            controller.definesPresentationContext = true
        }
        let hidesWhenScrolling = !alwaysVisible
        if controller.navigationItem.hidesSearchBarWhenScrolling != hidesWhenScrolling {
            controller.navigationItem.hidesSearchBarWhenScrolling = hidesWhenScrolling
        }
        let placement: UINavigationItem.SearchBarPlacement = usesStackedPlacement ? .stacked : .automatic
        if controller.navigationItem.preferredSearchBarPlacement != placement {
            controller.navigationItem.preferredSearchBarPlacement = placement
        }
        if search?.searchBar.placeholder != prompt {
            search?.searchBar.placeholder = prompt
        }
        if let bar = search?.searchBar, bar.searchTextField.markedTextRange == nil,
           bar.text != binding.wrappedValue { bar.text = binding.wrappedValue }
    }
    public func updateSearchResults(for searchController: UISearchController) {
        guard searchController === search,
              controller?.navigationItem.searchController === searchController else { return }
        guard searchController.searchBar.searchTextField.markedTextRange == nil else { return }
        let text = searchController.searchBar.text ?? ""
        if let searchPage {
            guard searchPage.isSearching() else { return }
            if searchPage.query.wrappedValue != text { searchPage.query.wrappedValue = text }
            return
        }
        if let query, query.wrappedValue != text { query.wrappedValue = text }
    }

    public func setSearchPage(_ presentation: FrontAMSearchPresentation) {
        let changedScroll = searchResultsScrollIdentifier != presentation.resultsScrollIdentifier
        searchPage = presentation
        setSearch(presentation.query, prompt: presentation.prompt)
        guard let search else { return }
        search.delegate = self
        search.searchBar.delegate = self
        if controller?.navigationItem.preferredSearchBarPlacement != .stacked {
            controller?.navigationItem.preferredSearchBarPlacement = .stacked
        }
        if controller?.navigationItem.hidesSearchBarWhenScrolling != false {
            controller?.navigationItem.hidesSearchBarWhenScrolling = false
        }
        if changedScroll { controller?.viewIfLoaded?.setNeedsLayout() }
        activateSearchPageIfNeeded()
    }
    func registerSearchResultsScrollView(_ scrollView: UIScrollView, identifier: String) {
        guard searchResultsScrollViews[identifier]?.view !== scrollView else { return }
        searchResultsScrollViews[identifier] = ScrollViewReference(scrollView)
        if searchResultsScrollIdentifier == identifier { controller?.viewIfLoaded?.setNeedsLayout() }
    }
    public func focusSearch() {
        pendingSearchFocus = true
        performPendingSearchFocusIfPossible()
    }
    private func performPendingSearchFocusIfPossible() {
        guard pendingSearchFocus, hasAppeared, isActive, let search,
              controller?.navigationItem.searchController === search else { return }
        pendingSearchFocus = false
        if !search.isActive {
            search.isActive = true
        }
        DispatchQueue.main.async { [weak search] in
            search?.searchBar.becomeFirstResponder()
        }
    }
    public func activateSearchPageIfNeeded() {
        performPendingSearchFocusIfPossible()
        guard hasAppeared, searchPage?.isSearching() == true, let search,
              controller?.navigationItem.searchController === search else { return }
        if !search.isActive {
            search.isActive = true
            if searchPage?.isSubmitted() == false {
                DispatchQueue.main.async { [weak search] in
                    search?.searchBar.becomeFirstResponder()
                }
            }
        }
    }
    public func willPresentSearchController(_ searchController: UISearchController) {
        guard searchController === search else { return }
        searchPage?.onPresent()
    }
    public func didPresentSearchController(_ searchController: UISearchController) {
        guard searchController === search, searchPage?.isSearching() == true, searchPage?.isSubmitted() == false else { return }
        searchController.searchBar.becomeFirstResponder()
    }
    public func willDismissSearchController(_ searchController: UISearchController) {
        guard searchController === search else { return }
        searchPage?.onDismiss()
    }
    public func completeSearchSubmission() {
        guard let searchPage, searchPage.isSubmitted(), let search else { return }
        if !search.isActive, hasAppeared, isActive {
            search.searchBar.text = searchPage.query.wrappedValue
            search.isActive = true
        }
        if search.searchBar.searchTextField.isFirstResponder {
            search.searchBar.resignFirstResponder()
        }
    }
    public func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchPage?.onSubmit()
        completeSearchSubmission()
    }
    public func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        guard searchPage?.isSearching() == true else { return }
        searchPage?.onResumeEditing()
    }
}

extension EnvironmentValues {
    @Entry public var libraryNavigationChrome: FrontAMNavigationChrome?
}

public extension View {
    func libraryNavigationTitle(_ title: String) -> some View { modifier(LibraryTitle(title: title)) }
    func libraryTitleDisplayMode(_ mode: NavigationBarItem.TitleDisplayMode) -> some View { modifier(LibraryTitleMode(mode: mode)) }
    func libraryRootLargeTitle() -> some View { modifier(LibraryRootLargeTitle()) }
    func libraryHomeNavigation(title: String) -> some View { modifier(LibraryHomeChrome(title: title)) }
    func librarySearchable(text: Binding<String>, prompt: String, enabled: Bool = true, usesStackedPlacement: Bool = false, alwaysVisible: Bool = false) -> some View {
        modifier(LibrarySearch(query: text, prompt: prompt, enabled: enabled, usesStackedPlacement: usesStackedPlacement, alwaysVisible: alwaysVisible))
    }
    func frontAMSearchPage(_ presentation: FrontAMSearchPresentation, submitted: Bool) -> some View {
        modifier(FrontAMSearchPage(presentation: presentation, submitted: submitted))
    }
}

private struct FrontAMSearchPage: ViewModifier {
    let presentation: FrontAMSearchPresentation
    let submitted: Bool
    @Environment(\.libraryNavigationChrome) private var chrome
    func body(content: Content) -> some View {
        content.background {
            LibraryChromeUpdate { chrome?.setSearchPage(presentation) }.frame(width: 0, height: 0)
        }
        .onChange(of: submitted) { _, submitted in
            if submitted { chrome?.completeSearchSubmission() }
        }
    }
}

package struct FrontAMSearchResultsScrollMarker: UIViewRepresentable {
    let identifier: String
    @Environment(\.libraryNavigationChrome) private var chrome

    package init(identifier: String) { self.identifier = identifier }

    package func makeUIView(context: Context) -> Attachment {
        let view = Attachment()
        view.isUserInteractionEnabled = false
        return view
    }

    package func updateUIView(_ view: Attachment, context: Context) {
        view.identifier = identifier
        view.chrome = chrome
        view.reportScrollView()
    }

    package final class Attachment: UIView {
        var identifier = ""
        weak var chrome: FrontAMNavigationChrome?

        override public func didMoveToWindow() {
            super.didMoveToWindow()
            reportScrollView()
        }

        func reportScrollView() {
            guard window != nil, let chrome else { return }
            var ancestor = superview
            while let view = ancestor {
                if let scrollView = view as? UIScrollView {
                    chrome.registerSearchResultsScrollView(scrollView, identifier: identifier)
                    return
                }
                ancestor = view.superview
            }
        }
    }
}

private struct LibraryChromeUpdate: UIViewRepresentable {
    let update: () -> Void
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; return view }
    func updateUIView(_ view: UIView, context: Context) { update() }
}
private struct LibraryTitle: ViewModifier {
    let title: String
    @Environment(\.libraryNavigationChrome) private var chrome
    @ViewBuilder func body(content: Content) -> some View {
        if let chrome { content.background { LibraryChromeUpdate { chrome.title = title; chrome.apply() }.frame(width: 0, height: 0) } }
        else { content.navigationTitle(title) }
    }
}
private struct LibraryTitleMode: ViewModifier {
    let mode: NavigationBarItem.TitleDisplayMode
    @Environment(\.libraryNavigationChrome) private var chrome
    @ViewBuilder func body(content: Content) -> some View {
        if let chrome {
            content.background { LibraryChromeUpdate {
                chrome.mode = mode == .large ? .always : .never
                chrome.apply()
            }.frame(width: 0, height: 0) }
        } else { content.navigationBarTitleDisplayMode(mode) }
    }
}
private struct LibraryRootLargeTitle: ViewModifier {
    @Environment(\.libraryNavigationChrome) private var chrome
    @ViewBuilder func body(content: Content) -> some View {
        if let chrome {
            content.background { LibraryChromeUpdate {
                guard chrome.isRoot else { return }
                if !chrome.locksLargeTitleOnRoot {
                    chrome.locksLargeTitleOnRoot = true
                }
                chrome.apply()
            }.frame(width: 0, height: 0) }
        } else { content.navigationBarTitleDisplayMode(.large) }
    }
}
private struct LibraryHomeChrome: ViewModifier {
    let title: String
    @Environment(\.libraryNavigationChrome) private var chrome
    private var minimizesOnScroll: Bool { UIDevice.current.userInterfaceIdiom != .pad }
    @ViewBuilder func body(content: Content) -> some View {
        let base = content
        if chrome != nil {
            applyMinimization(to: base)
        } else {
            applyMinimization(to: base.navigationTitle(title).toolbarTitleDisplayMode(.inlineLarge))
        }
    }

    @ViewBuilder private func applyMinimization(to content: some View) -> some View {
        if #available(iOS 27.0, *) {
            content
                .toolbarMinimizationBehavior(minimizesOnScroll ? .onScrollDown : .never, for: .navigationBar)
                .toolbarMinimizationRestoration(minimizesOnScroll ? .atScrollEdge : .automatic, for: .navigationBar)
                .toolbarMinimizationSafeAreaAdjustment(minimizesOnScroll ? .disabled : .automatic, for: .navigationBar)
        } else {
            content
        }
    }
}
private struct LibrarySearchChromeUpdate: UIViewRepresentable {
    let chrome: FrontAMNavigationChrome
    let query: Binding<String>?
    let prompt: String
    let usesStackedPlacement: Bool
    let alwaysVisible: Bool

    final class Coordinator {
        let owner = UUID()
        weak var chrome: FrontAMNavigationChrome?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        context.coordinator.chrome = chrome
        chrome.claimSearchOwner(context.coordinator.owner)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.chrome !== chrome {
            coordinator.chrome?.releaseSearch(owner: coordinator.owner)
            coordinator.chrome = chrome
            chrome.claimSearchOwner(coordinator.owner)
        }
        chrome.setSearch(query, prompt: prompt, usesStackedPlacement: usesStackedPlacement, alwaysVisible: alwaysVisible, owner: coordinator.owner)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.chrome?.releaseSearch(owner: coordinator.owner)
        coordinator.chrome = nil
    }
}

private struct LibrarySearch: ViewModifier {
    @Binding var query: String
    let prompt: String
    let enabled: Bool
    let usesStackedPlacement: Bool
    let alwaysVisible: Bool
    @Environment(\.libraryNavigationChrome) private var chrome
    @ViewBuilder func body(content: Content) -> some View {
        if let chrome {
            content.background {
                LibrarySearchChromeUpdate(
                    chrome: chrome,
                    query: enabled ? $query : nil,
                    prompt: prompt,
                    usesStackedPlacement: usesStackedPlacement,
                    alwaysVisible: alwaysVisible
                )
                .frame(width: 0, height: 0)
            }
        } else if enabled { content.searchable(text: $query, placement: .navigationBarDrawer(displayMode: alwaysVisible ? .always : .automatic), prompt: Text(prompt)) }
        else { content }
    }
}
