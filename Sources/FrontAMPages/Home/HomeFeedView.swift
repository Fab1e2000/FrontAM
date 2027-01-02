import FrontAMCore
import FrontAMNavigation
import SwiftUI
import UIKit

public enum HomeMetrics {
    public static let hotChartBackdrop = AlbumArtworkBackdrop(red: 124 / 255, green: 84 / 255, blue: 235 / 255)
    public static let styleDailyBackdrop = AlbumArtworkBackdrop(red: 124 / 255, green: 84 / 255, blue: 235 / 255)
    public static let dailyDetailBackdrop = AlbumArtworkBackdrop(red: 223 / 255, green: 79 / 255, blue: 130 / 255)
    public static let margin: CGFloat = DesignTokens.Spacing.pageMargin
    public static let cardSpacing: CGFloat = 12
    public static let sectionSpacing: CGFloat = 32
    public static let headingHeight: CGFloat = 24
    public static let headingSpacing: CGFloat = 14
    public static let artworkSize: CGFloat = 161
    public static let heroWidth: CGFloat = 248
    public static let heroHeight: CGFloat = 330

    public static func margin(isRegular: Bool) -> CGFloat { isRegular ? 28 : margin }
    public static func cardSpacing(isRegular: Bool) -> CGFloat { isRegular ? 16 : cardSpacing }
    public static func sectionSpacing(isRegular: Bool) -> CGFloat { isRegular ? 36 : sectionSpacing }
    public static func artworkSize(isRegular: Bool) -> CGFloat { isRegular ? 196 : artworkSize }
    public static func heroWidth(isRegular: Bool) -> CGFloat { isRegular ? 272 : heroWidth }
    public static func heroHeight(isRegular: Bool) -> CGFloat { isRegular ? 364 : heroHeight }
    public static func songColumnSpacing(isRegular: Bool) -> CGFloat { isRegular ? 24 : cardSpacing }
    public static func songColumnWidth(containerWidth: CGFloat, isRegular: Bool) -> CGFloat {
        guard isRegular else { return max(240, containerWidth - 16) }
        return containerWidth >= 700 ? 336 : max(260, containerWidth - 48)
    }
}

public struct HomeFeedView: View {
    public let model: HomeContentModel
    @Environment(\.openLibraryRoute) private var openRoute
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var quickActionScrollID: HomeQuickAction?
    @State private var quickActionSource: (() -> UIView?)?
    @State private var artworkSources = LibraryArtworkSources()

    public var body: some View {
        let isRegular = sizeClass == .regular
        let margin = HomeMetrics.margin(isRegular: isRegular)
        let cardSpacing = HomeMetrics.cardSpacing(isRegular: isRegular)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: HomeMetrics.sectionSpacing(isRegular: isRegular)) {
                if model.isGuest {
                    HStack(spacing: 16) {
                        Text(pageText("登录，发现为你推荐的音乐")).font(.subheadline).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Button(pageText("登录"), action: model.login).font(.subheadline.weight(.semibold))
                    }.padding(.horizontal, margin)
                }
                if !model.quickActions.isEmpty {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: cardSpacing) {
                            ForEach(model.quickActions) { item in
                                HomeQuickActionCard(item: item, state: model.quickActionStates[item.action] ?? .idle,
                                                    cardStyles: model.cardStyles,
                                                    sources: artworkSources, sourceID: "\(model.navigationOwnerID ?? "public"):quick:\(item.id)",
                                                    allowsImmediateFeedback: false,
                                                    captureSource: { quickActionSource = $0 }) {
                                    model.performQuickAction(item.action)
                                }
                            }
                        }.scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, margin, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned)
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                    .scrollPosition(id: $quickActionScrollID, anchor: .leading)
                    .accessibilityIdentifier("home.quick-actions")
                }
                ForEach(model.feedIssues.filter { $0.sectionID == nil }) { issue in
                    HomeFeedIssueRow(issue: issue) { await model.retryIssue(issue.id) }
                        .padding(.horizontal, margin)
                }
                ForEach(model.sections) { section in
                    let issue = model.feedIssues.first { $0.sectionID == section.id }
                    HomeContentShelf(section: section, issue: issue, ownerID: model.navigationOwnerID, sources: artworkSources,
                                     prepareNavigation: model.prepareNavigation,
                                     retry: { if let issue { await model.retryIssue(issue.id) } }) { item in
                        model.play(section.id, item.id)
                    }
                }
                if model.isLoading && model.sections.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding()
                }
            }
            .padding(.top, 15)
            .padding(.bottom, isRegular ? 88 : 24)
        }
        .refreshable { await model.refresh() }
        .onChange(of: model.quickActionRoute, initial: true) { _, route in
            guard let route else { return }
            let sourceProvider = quickActionSource
            let preview = model.quickActionPreview
            model.quickActionRoute = nil
            model.quickActionPreview = nil
            quickActionSource = nil
            if let preview { openRoute(route, preview: preview, sourceProvider: sourceProvider ?? { nil }) }
            else if let sourceProvider { openRoute(route, sourceProvider: sourceProvider) }
            else { openRoute(route) }
        }
        .accessibilityIdentifier("home.feed")
        .background(Color(.systemBackground))
        .libraryNavigationTitle(pageText("主页"))
        .libraryHomeNavigation(title: pageText("主页"))
        .toolbar { FrontAMPageToolbar() }
    }

    public init(model: HomeContentModel) {
        self.model = model
    }

}

public struct HomeQuickActionCard: View {
    public let item: HomeQuickActionItem
    public let state: HomeQuickActionState
    public let cardStyles: HomeCardStylePreferences
    public var sources: LibraryArtworkSources? = nil
    public var sourceID: String? = nil
    public var allowsImmediateFeedback = true
    public var captureSource: (@escaping () -> UIView?) -> Void = { _ in }
    public let action: () -> Void
    @State private var localSources = LibraryArtworkSources()
    private var artworkSources: LibraryArtworkSources { sources ?? localSources }
    private var sourceIdentity: String { sourceID ?? "quick:\(item.id)" }

    private var isLoading: Bool { state == .loading }
    private var accessibilityStatus: String {
        switch state {
        case .idle: item.subtitle
        case .loading: item.action.loadingMessage
        case .failed(let error): pageText("\(error)，轻点重试")
        }
    }
    private var accessibilityHint: String {
        if case .failed = state { return pageText("重新尝试\(item.action.title)") }
        return item.action.accessibilityHint
    }

    public var body: some View {
        cardButton
        .disabled(isLoading)
        .accessibilityLabel(item.action.title)
        .accessibilityValue(accessibilityStatus)
        .accessibilityHint(accessibilityHint)
        .accessibilityIdentifier("home.quick-action.\(item.action.rawValue)")
    }

    @ViewBuilder private var cardButton: some View {
        let button = Button(action: activate) {
            HomeQuickActionCardLabel(item: item, state: state, cardStyles: cardStyles,
                                     sources: artworkSources, sourceID: sourceIdentity)
        }
        if item.action.isPlaybackCard {
            button.buttonStyle(PlaybackCardButtonStyle())
        } else {
            button.buttonStyle(.plain)
        }
    }

    private func activate() {
        if allowsImmediateFeedback, !item.action.opensDetail { LibraryHaptics.impact() }
        captureSource { [sources = artworkSources, id = sourceIdentity] in sources.view(for: id) }
        action()
    }

    public init(item: HomeQuickActionItem,
                state: HomeQuickActionState,
                cardStyles: HomeCardStylePreferences,
                sources: LibraryArtworkSources? = nil,
                sourceID: String? = nil,
                allowsImmediateFeedback: Bool = true,
                captureSource: @escaping (@escaping () -> UIView?) -> Void = { _ in },
                action: @escaping () -> Void) {
        self.item = item
        self.state = state
        self.cardStyles = cardStyles
        self.sources = sources
        self.sourceID = sourceID
        self.allowsImmediateFeedback = allowsImmediateFeedback
        self.captureSource = captureSource
        self.action = action
    }

}

private struct PlaybackCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect(cornerRadius: DesignTokens.Radius.heroCard))
    }
}

private extension HomeQuickAction {
    var isPlaybackCard: Bool { self == .heartMode || self == .privateRoaming }

    var usesWholeCardZoom: Bool { self == .dailySongs || self == .styleDailySongs }

    var usesFeaturedTitleLayout: Bool { self == .dailySongs || self == .styleDailySongs }

    var usesRadarBackdrop: Bool { self == .heartMode || self == .privateRadar }

    var hasAnimatedCover: Bool {
        usesWholeCardZoom || usesRadarBackdrop || self == .privateRoaming
    }
}

public struct HomeQuickActionCardLabel: View {
    public let item: HomeQuickActionItem
    public let state: HomeQuickActionState
    public let cardStyles: HomeCardStylePreferences
    public let sources: LibraryArtworkSources
    public let sourceID: String
    @Environment(\.musicAppName) private var musicAppName
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var coverVisible = false
    @State private var hasVisibleArtwork = false

    private var usesFirstSongCover: Bool {
        item.action.usesFeaturedTitleLayout && cardStyles.featuredBackdropStyle == .firstSongCover
    }

    private var usesWholeCardZoom: Bool {
        item.action.usesWholeCardZoom && !usesFirstSongCover
    }

    @ViewBuilder
    public var body: some View {
        let isRegular = sizeClass == .regular
        let heroWidth = HomeMetrics.heroWidth(isRegular: isRegular)
        let heroHeight = HomeMetrics.heroHeight(isRegular: isRegular)
        if usesWholeCardZoom {
            // SwiftUI owns the button hit region; UIKit owns only the zoom source.
            Color.clear
                .frame(width: heroWidth, height: heroHeight)
                .overlay {
                    LibraryCardArtwork(content: AnyView(label(showsArtwork: true)), sources: sources,
                                       sourceID: sourceID, cornerRadius: DesignTokens.Radius.heroCard)
                        .allowsHitTesting(false)
                }
                .contentShape(.rect(cornerRadius: DesignTokens.Radius.heroCard))
                .shadow(color: .black.opacity(0.18), radius: 16, x: 0, y: 12)
                .onScrollVisibilityChange(threshold: 0.01) { coverVisible = $0 }
        } else if item.action.hasAnimatedCover && !usesFirstSongCover {
            label(showsArtwork: true)
                .onScrollVisibilityChange(threshold: 0.01) { coverVisible = $0 }
        } else if let expiration = item.artworkExpiresAt {
            TimelineView(.explicit([.distantPast, expiration])) { context in
                label(showsArtwork: context.date < expiration && Date.now < expiration)
            }
        } else {
            label(showsArtwork: true)
        }
    }

    private func label(showsArtwork: Bool) -> some View {
        let animated = item.action.hasAnimatedCover && !usesFirstSongCover
        let artworkIsVisible = animated || showsArtwork && item.artwork != nil && hasVisibleArtwork
        let effectiveTitleStyle: HomeFeaturedTitleStyle = usesFirstSongCover ? .bottomLeading : cardStyles.featuredTitleStyle
        return HomeQuickActionCardContent(item: item, state: state,
                                   featuredTitleStyle: effectiveTitleStyle,
                                   usesArtworkInkCaption: artworkIsVisible,
                                   textColor: artworkIsVisible ? .white : .primary,
                                   eyebrowColor: artworkIsVisible ? .white.opacity(0.75) : .secondary,
                                   secondaryColor: artworkIsVisible ? .white.opacity(0.85) : .secondary)
            .background {
                let artwork = AnyView(
                    Group {
                        if item.action == .heartMode {
                            PrivateRadarBackdrop(
                                style: cardStyles.heartBackdropStyle,
                                isActive: coverVisible && scenePhase != .background
                            )
                        } else if item.action.usesRadarBackdrop {
                            PrivateRadarBackdrop(
                                style: .cornerWave,
                                isActive: coverVisible && scenePhase != .background
                            )
                        } else if item.action == .privateRoaming {
                            RoamingFanBackdrop(
                                style: cardStyles.roamingBackdropStyle,
                                isActive: coverVisible && scenePhase != .background
                            )
                        } else if animated {
                            HomeRibbonBackdrop(
                                action: item.action,
                                style: item.action.usesFeaturedTitleLayout ? cardStyles.featuredBackdropStyle : .meshGradient,
                                palette: item.ribbonPalette,
                                isActive: coverVisible && scenePhase != .background
                            )
                        } else if showsArtwork {
                            HomeQuickActionArtwork(item: item, onVisibleArtworkChange: { hasVisibleArtwork = $0 })
                        } else {
                            Color(.secondarySystemFill).onAppear { hasVisibleArtwork = false }
                        }
                    }.id(sourceID)
                )
                if usesWholeCardZoom {
                    artwork
                } else {
                    LibraryCardArtwork(content: artwork, sources: sources, sourceID: sourceID,
                                       cornerRadius: DesignTokens.Radius.heroCard)
                        .overlay { if !artworkIsVisible { Color(.secondarySystemBackground) } }
                }
            }
            .overlay(alignment: .topTrailing) {
                if animated || (usesFirstSongCover && artworkIsVisible) {
                    Text(verbatim: musicAppName)
                        .font(.system(size: 15, weight: .heavy)).tracking(-0.5)
                        .scaleEffect(x: 1.2, y: 1, anchor: .trailing)
                        .foregroundStyle(.white)
                        .shadow(color: usesFirstSongCover ? .black.opacity(0.24) : .clear, radius: 4, x: 0, y: 1)
                        .padding(.top, 8).padding(.trailing, 11)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(.rect(cornerRadius: DesignTokens.Radius.heroCard))
            .background {
                if !usesWholeCardZoom {
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.heroCard)
                        .fill(Color(.systemBackground))
                        .shadow(color: .black.opacity(0.18), radius: 16, x: 0, y: 12)
                }
            }
            .contentShape(.rect(cornerRadius: DesignTokens.Radius.heroCard))
    }

    public init(item: HomeQuickActionItem,
                state: HomeQuickActionState,
                cardStyles: HomeCardStylePreferences,
                sources: LibraryArtworkSources,
                sourceID: String) {
        self.item = item
        self.state = state
        self.cardStyles = cardStyles
        self.sources = sources
        self.sourceID = sourceID
    }
}

public struct HomeQuickActionCardContent: View {
    public let item: HomeQuickActionItem
    public let state: HomeQuickActionState
    public var featuredTitleStyle: HomeFeaturedTitleStyle = .centered
    public var usesArtworkInkCaption: Bool = true
    public let textColor: Color
    public let eyebrowColor: Color
    public let secondaryColor: Color
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    @ScaledMetric(relativeTo: .largeTitle) private var featuredTitleSize: CGFloat = 40

    @ScaledMetric(relativeTo: .footnote) private var featuredCreditLineSpacing: CGFloat = 4

    private var heroWidth: CGFloat { HomeMetrics.heroWidth(isRegular: sizeClass == .regular) }
    private var heroHeight: CGFloat { HomeMetrics.heroHeight(isRegular: sizeClass == .regular) }

    private var featuredEyebrow: String {
        switch state {
        case .idle: item.action.eyebrow
        case .loading: item.action.isPlaybackCard ? item.action.eyebrow : item.action.loadingMessage
        case .failed: pageText("轻点重试")
        }
    }

    public var body: some View {
        if item.action.usesFeaturedTitleLayout {
            switch featuredTitleStyle {
            case .centered:
                Text(item.action.title)
                    .font(.system(size: featuredTitleSize, weight: .semibold))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 16)
                    .padding(.bottom, heroHeight * 0.03)
                    .frame(width: heroWidth, height: heroHeight)
                    .overlay(alignment: .bottomLeading) {
                        let caption = state == .idle ? item.subtitle : featuredEyebrow
                        if !caption.isEmpty {
                            featuredCaption(caption)
                                .lineSpacing(featuredCreditLineSpacing)
                                .lineLimit(textSize.isAccessibilitySize ? 2 : 3)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding([.leading, .bottom], DesignTokens.Spacing.heroCardInset)
                                .padding(.trailing, 14)
                        }
                    }
            case .bottomLeading:
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.action.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(textColor)
                        .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                    let caption = state == .idle ? item.subtitle : featuredEyebrow
                    if !caption.isEmpty {
                        featuredCaption(caption)
                            .lineSpacing(featuredCreditLineSpacing)
                            .lineLimit(textSize.isAccessibilitySize ? 2 : 3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding([.leading, .bottom], DesignTokens.Spacing.heroCardInset)
                .padding(.trailing, 14)
                .frame(width: heroWidth, height: heroHeight, alignment: .bottomLeading)
            }
        } else {
            standardContent
        }
    }

    @ViewBuilder
    private func featuredCaption(_ text: String) -> some View {
        if usesArtworkInkCaption {
            Text(text)
                .font(.footnote)
                .featuredArtworkInk()
        } else {
            Text(text)
                .font(.footnote)
                .foregroundStyle(secondaryColor)
        }
    }

    private var standardContent: some View {
        VStack(alignment: .leading, spacing: item.action.hasAnimatedCover ? 2 : 4) {
            Spacer(minLength: textSize.isAccessibilitySize ? heroHeight - DesignTokens.Spacing.heroCardInset : 0)
            if item.action.hasAnimatedCover {
                featuredCaption(featuredEyebrow)
                Text(item.action.title)
                    .font(.subheadline.weight(.semibold))
            } else {
                Text(item.action.eyebrow)
                    .font(.footnote)
                    .foregroundStyle(eyebrowColor)
                    .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                Text(item.action.title).font(.title2.bold()).lineLimit(textSize.isAccessibilitySize ? nil : 2)
                switch state {
                case .idle:
                    if !item.subtitle.isEmpty {
                        Text(item.subtitle)
                            .font(.footnote)
                            .foregroundStyle(secondaryColor)
                            .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                    }
                case .loading:
                    Text(item.action.loadingMessage)
                        .font(.footnote)
                        .foregroundStyle(secondaryColor)
                        .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                case .failed(let error):
                    Text(error).font(.footnote).lineLimit(textSize.isAccessibilitySize ? nil : 3)
                    Text(pageText("轻点重试")).font(.footnote.weight(.semibold))
                }
            }
        }
        .foregroundStyle(textColor)
        .multilineTextAlignment(.leading)
        .padding(DesignTokens.Spacing.heroCardInset)
        .frame(width: heroWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: textSize.isAccessibilitySize)
        .frame(minHeight: heroHeight, alignment: .bottomLeading)
    }
}

public struct HomeFeedIssueRow: View {
    public let issue: HomeFeedIssue
    public let retry: () async -> Void

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(issue.isRetrying ? pageText("正在重新载入\(issue.title)") : issue.message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(issue.isRetrying ? pageText("正在重试") : pageText("重试")) { Task { await retry() } }
                .font(.subheadline.weight(.semibold))
                .disabled(issue.isRetrying)
                .accessibilityLabel(pageText("重试\(issue.title)"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.issue.\(issue.id)")
    }

    public init(issue: HomeFeedIssue,
                retry: @escaping () async -> Void) {
        self.issue = issue
        self.retry = retry
    }
}

public struct HomeQuickActionArtwork: View {
    public let item: HomeQuickActionItem
    public var onVisibleArtworkChange: (Bool) -> Void = { _ in }

    public var body: some View {
        Group {
            if let artwork = item.artwork {
                HomePlaylistArtwork(artwork: artwork, usesGradientBlur: true, onVisibleArtworkChange: onVisibleArtworkChange)
            } else {
                Color(.secondarySystemFill)
                    .onAppear { onVisibleArtworkChange(false) }
            }
        }.accessibilityHidden(true)
    }

    public init(item: HomeQuickActionItem,
                onVisibleArtworkChange: @escaping (Bool) -> Void = { _ in }) {
        self.item = item
        self.onVisibleArtworkChange = onVisibleArtworkChange
    }
}

private struct HomeContentShelf: View {
    let section: HomeContentSection
    let issue: HomeFeedIssue?
    let ownerID: String?
    let sources: LibraryArtworkSources
    let prepareNavigation: (LibraryNavigationPreview) -> Void
    let retry: () async -> Void
    let play: (HomeContentItem) -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .title3) private var headingSize: CGFloat = 19
    private var isRegular: Bool { sizeClass == .regular }
    private var songGroups: [[HomeContentItem]] {
        var groups: [[HomeContentItem]] = []
        for item in section.items {
            if let last = groups.last, last.count < 3, last.first?.groupID == item.groupID {
                groups[groups.count - 1].append(item)
            } else { groups.append([item]) }
        }
        return groups
    }
    var body: some View {
        let margin = HomeMetrics.margin(isRegular: isRegular)
        VStack(alignment: .leading, spacing: HomeMetrics.headingSpacing) {
            if !section.title.isEmpty {
                Text(section.title).font(.system(size: isRegular ? headingSize + 2 : headingSize, weight: .semibold))
                    .padding(.horizontal, margin)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home.heading.\(section.id)")
            }
            if !section.items.isEmpty {
                if section.kind == .songs || section.kind == .hero {
                    scrollContent.scrollTargetBehavior(.viewAligned)
                } else {
                    scrollContent
                }
            }
            if let issue {
                HomeFeedIssueRow(issue: issue, retry: retry)
                    .padding(.horizontal, margin)
            }
        }
    }
    private var scrollContent: some View {
        let margin = HomeMetrics.margin(isRegular: isRegular)
        let spacing = section.kind == .songs
            ? HomeMetrics.songColumnSpacing(isRegular: isRegular)
            : HomeMetrics.cardSpacing(isRegular: isRegular)
        return ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: spacing) {
                if section.kind == .songs {
                    ForEach(songGroups, id: \.first!.id) { group in
                        VStack(spacing: 0) {
                            ForEach(group) { item in
                                HomeSongRecommendationRow(item: item, ownerID: ownerID, prepareNavigation: prepareNavigation) { play(item) }
                                if item.id != group.last?.id { Divider().padding(.leading, DesignTokens.Spacing.rowDividerInset) }
                            }
                        }
                        .containerRelativeFrame(.horizontal) { width, _ in
                            HomeMetrics.songColumnWidth(containerWidth: width, isRegular: isRegular)
                        }
                    }
                } else {
                    ForEach(section.items) { item in
                        HomeContentCard(item: item, large: section.kind == .hero, ownerID: ownerID,
                                        sources: sources, sourceID: "\(ownerID ?? "public"):\(section.id):\(item.id)",
                                        prepareNavigation: prepareNavigation) { play(item) }
                    }
                }
            }.scrollTargetLayout()
        }
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .accessibilityIdentifier("home.shelf.\(section.id)")
    }

}

private struct HomeSongRecommendationRow: View {
    let item: HomeContentItem
    let ownerID: String?
    let prepareNavigation: (LibraryNavigationPreview) -> Void
    let play: () -> Void
    @Environment(\.openLibraryRoute) private var openRoute
    @Environment(\.artworkLoadAction) private var loadArtwork
    @State private var coverSize: CGSize?
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        Button {
            switch item.action {
            case .navigate(let route):
                let preview = LibraryNavigationPreview(route: route, ownerID: ownerID, title: item.title, subtitle: item.subtitle, artwork: item.artwork, artworkProvider: loadArtwork.provider)
                prepareNavigation(preview)
                openRoute(route, preview: preview, sourceProvider: { nil })
            case .playSong: play()
            }
        } label: {
            HStack(spacing: 12) {
                ArtworkView(artwork: item.artwork, contentID: "\(ownerID ?? "public"):\(item.id)", cornerRadius: DesignTokens.Radius.songRowCover,
                            onCoverSize: { coverSize = $0 })
                    .environment(\.nativeArtworkSurfaceEnabled, false)
                    .songPlaybackOverlay(songID: item.playbackSongID ?? item.id, cornerRadius: DesignTokens.Radius.songRowCover,
                                         coverSize: coverSize)
                    .frame(width: DesignTokens.Artwork.rowCoverSize, height: DesignTokens.Artwork.rowCoverSize)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.footnote.weight(.medium)).foregroundStyle(.primary).lineLimit(textSize.isAccessibilitySize ? nil : 1)
                    Text(item.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(textSize.isAccessibilitySize ? nil : 1)
                }
                Spacer(minLength: 0)
            }.frame(minHeight: 64).fixedSize(horizontal: false, vertical: true).contentShape(.rect)
        }.buttonStyle(.plain)
            .accessibilityIdentifier("home.item.\(item.id)")
    }
}

private struct HomeContentCard: View {
    let item: HomeContentItem
    let large: Bool
    let ownerID: String?
    let sources: LibraryArtworkSources
    let sourceID: String
    let prepareNavigation: (LibraryNavigationPreview) -> Void
    let play: () -> Void
    @Environment(\.openLibraryRoute) private var openRoute
    @Environment(\.artworkLoadAction) private var loadArtwork
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let isRegular = sizeClass == .regular
        let coverSize = HomeMetrics.artworkSize(isRegular: isRegular)
        let heroWidth = HomeMetrics.heroWidth(isRegular: isRegular)
        Button {
            switch item.action {
            case .navigate(let route):
                let preview = LibraryNavigationPreview(route: route, ownerID: ownerID, title: item.title, subtitle: item.subtitle, artwork: item.artwork, artworkProvider: loadArtwork.provider)
                prepareNavigation(preview)
                openRoute(route, preview: preview, sourceProvider: { [sources, sourceID] in sources.view(for: sourceID) })
            case .playSong: play()
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                cover
                    .frame(width: large ? heroWidth : coverSize,
                           height: large ? nil : coverSize)
                    .clipShape(.rect(cornerRadius: large ? DesignTokens.Radius.heroCard : DesignTokens.Radius.card))
                    .overlay { if !large && item.style == .favorites { RoundedRectangle(cornerRadius: DesignTokens.Radius.card).strokeBorder(.black.opacity(0.10), lineWidth: 1 / displayScale) } }
                    .background {
                        if large {
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.heroCard)
                                .fill(Color(.systemBackground))
                                .shadow(color: .black.opacity(0.18), radius: 16, x: 0, y: 12)
                        }
                    }
                if !large {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.title).font(.footnote.weight(.medium)).foregroundStyle(.primary).lineLimit(textSize.isAccessibilitySize ? nil : 1)
                        if !item.subtitle.isEmpty {
                            Text(item.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(textSize.isAccessibilitySize ? nil : 1)
                        }
                    }
                }
            }.frame(width: large ? heroWidth : coverSize, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.title)，\(item.subtitle)")
        .accessibilityIdentifier("home.item.\(item.id)")
    }

    @ViewBuilder private var cover: some View {
        let isRegular = sizeClass == .regular
        let heroWidth = HomeMetrics.heroWidth(isRegular: isRegular)
        let heroHeight = HomeMetrics.heroHeight(isRegular: isRegular)
        if large {
            VStack(spacing: 0) {
                Spacer(minLength: textSize.isAccessibilitySize ? 90 : 0)
                caption
            }
            .frame(width: heroWidth)
            .frame(minHeight: heroHeight, alignment: .bottomLeading)
            .background {
                LibraryCardArtwork(content: AnyView(artwork), sources: sources, sourceID: sourceID, cornerRadius: DesignTokens.Radius.heroCard)
            }
        } else {
            LibraryCardArtwork(content: AnyView(artwork), sources: sources, sourceID: sourceID, cornerRadius: large ? DesignTokens.Radius.heroCard : DesignTokens.Radius.card)
        }
    }

    private var artwork: some View {
        Group {
            switch item.style {
            case .favorites: HomeArtwork(artwork: .favorites)
            case .daily, .artwork:
                if large {
                    HomePlaylistArtwork(artwork: item.artwork).id(sourceID)
                } else {
                    ArtworkView(artwork: item.artwork, contentID: sourceID, cornerRadius: DesignTokens.Radius.card)
                        .environment(\.nativeArtworkSurfaceEnabled, false)
                }
            }
        }
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let eyebrow = item.eyebrow, !eyebrow.isEmpty {
                Text(eyebrow).font(.footnote).foregroundStyle(.white.opacity(0.75)).lineLimit(textSize.isAccessibilitySize ? nil : 1)
            }
            if item.style != .daily { Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(textSize.isAccessibilitySize ? nil : 2) }
            if !item.subtitle.isEmpty {
                Text(item.subtitle).font(.footnote).foregroundStyle(.white.opacity(0.8)).lineLimit(textSize.isAccessibilitySize ? nil : 1)
            }
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.white)
        .frame(width: HomeMetrics.heroWidth(isRegular: sizeClass == .regular) - 32, alignment: .leading)
        .padding(DesignTokens.Spacing.heroCardInset)
    }
}
