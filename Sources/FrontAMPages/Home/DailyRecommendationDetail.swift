import FrontAMCore
import FrontAMNavigation
import SwiftUI

public struct FeaturedPlaylistDetailStyle {
    public let byline: String
    public let updateCaption: String?
    public let backdrop: AlbumArtworkBackdrop
    public let artistsBackground: Color
    public let headerArtwork: AnyView
    public let heroSquareSize: CGFloat?
    public let usesRelativeUpdateDate: Bool
    public let allowsCollectAndDownload: Bool
    public let featuredRibbonAction: HomeQuickAction?
    public let featuredRibbonPalette: HomeRibbonPalette?
    public let featuredRibbonBackdropStyle: HomeFeaturedBackdropStyle
    public let headerAccessory: AnyView?

    public init(
        byline: String,
        updateCaption: String? = nil,
        backdrop: AlbumArtworkBackdrop,
        artistsBackground: Color,
        headerArtwork: AnyView,
        heroSquareSize: CGFloat? = nil,
        usesRelativeUpdateDate: Bool = true,
        allowsCollectAndDownload: Bool = true,
        featuredRibbonAction: HomeQuickAction? = nil,
        featuredRibbonPalette: HomeRibbonPalette? = nil,
        featuredRibbonBackdropStyle: HomeFeaturedBackdropStyle = .meshGradient,
        headerAccessory: AnyView? = nil
    ) {
        self.byline = byline
        self.updateCaption = updateCaption
        self.backdrop = backdrop
        self.artistsBackground = artistsBackground
        self.headerArtwork = headerArtwork
        self.heroSquareSize = heroSquareSize
        self.usesRelativeUpdateDate = usesRelativeUpdateDate
        self.allowsCollectAndDownload = allowsCollectAndDownload
        self.featuredRibbonAction = featuredRibbonAction
        self.featuredRibbonPalette = featuredRibbonPalette
        self.featuredRibbonBackdropStyle = featuredRibbonBackdropStyle
        self.headerAccessory = headerAccessory
    }
}

extension EnvironmentValues {
    @Entry public var isHotChartDetail = false

    /// Personalized signature shared by the featured playlist pages.
    @Entry public var dailyRecommendationByline: String? = nil

    /// Matched fluid-mesh color palette for the daily recommendation detail page.
    @Entry public var dailyRecommendationPalette: HomeRibbonPalette? = nil

    /// Selected flowing backdrop shader style for the daily recommendation detail page.
    @Entry public var dailyRecommendationBackdropStyle: HomeFeaturedBackdropStyle = .meshGradient

    /// Custom full-bleed editorial style for specialized playlists such as radar mixes.
    @Entry public var featuredPlaylistDetailStyle: FeaturedPlaylistDetailStyle? = nil
}

enum FeaturedArtworkInk {
    static let white: CGFloat = 0.55
    static let color = Color(.sRGB, white: Double(white), opacity: 1)
}

extension View {
    func featuredArtworkInk(_ color: Color = FeaturedArtworkInk.color) -> some View {
        foregroundStyle(color).blendMode(.plusLighter)
    }
}

enum DailyRecommendationDate {
    // The recommendation service identifies each edition by its Shanghai calendar day.
    private static let parser: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func caption(_ value: String, now: Date = .now) -> String {
        guard let date = parser.date(from: value) else { return pageText("\(value) 更新") }
        return caption(date, now: now)
    }

    static func caption(_ date: Date, now: Date = .now) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = parser.timeZone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days == 0 { return pageText("今天更新") }
        if days == 1 { return pageText("昨天更新") }
        if days > 1 { return pageText("\(days) 天前更新") }
        return pageText("\(parser.string(from: date)) 更新")
    }
}

struct FeaturedSquareHeroArtwork: View {
    let side: CGFloat
    let pageBackground: Color
    let content: AnyView
    @Environment(\.playlistScrollDistance) private var scroll
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let metrics = ImmersiveHeaderScrollMetrics(
            scrollDistance: scroll?.distance ?? 0,
            reduceMotion: reduceMotion
        )
        LibraryArtworkSurface(
            content: content.environment(\.nativeArtworkSurfaceEnabled, false),
            cornerRadius: 0,
            isZoomAlignmentTarget: true,
            alignsZoomToFilledSquare: false,
            hostedBackgroundColor: UIColor(pageBackground)
        )
        .frame(width: side, height: side)
        .offset(y: metrics.parallaxOffset)
        .blur(radius: metrics.blurRadius)
        .opacity(metrics.opacity)
        .accessibilityHidden(true)
    }
}

struct FeaturedPlaylistArtwork: View {
    let action: HomeQuickAction
    var style: HomeFeaturedBackdropStyle = .meshGradient
    var palette: HomeRibbonPalette? = nil
    let backdrop: AlbumArtworkBackdrop
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.playlistScrollDistance) private var scroll
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LibraryArtworkSurface(content: FeaturedRibbonLayer(action: action, style: style, palette: palette, backdrop: backdrop, scroll: scroll, active: scenePhase != .background,
                                                       reduceMotion: reduceMotion),
                              cornerRadius: 0, isZoomAlignmentTarget: true,
                              hostedBackgroundColor: backdrop.uiColor)
            .accessibilityHidden(true)
    }
}

private struct FeaturedRibbonLayer: View {
    let action: HomeQuickAction
    let style: HomeFeaturedBackdropStyle
    let palette: HomeRibbonPalette?
    let backdrop: AlbumArtworkBackdrop
    let scroll: PlaylistScrollDistance?
    let active: Bool
    let reduceMotion: Bool

    var body: some View {
        let metrics = ImmersiveHeaderScrollMetrics(scrollDistance: scroll?.distance ?? 0, reduceMotion: reduceMotion)
        HomeRibbonBackdrop(action: action, style: style, palette: palette, isActive: active && metrics.opacity > 0)
            .offset(y: metrics.parallaxOffset)
            .blur(radius: metrics.blurRadius)
            .opacity(metrics.opacity)
            .padding(.bottom, 2) // Keep animated Metal edge safely inside the bottom fade during zoom and fractional heights.
            .overlay {
                CollectionHeaderGradient(color: backdrop.color)
                    .padding(.bottom, -2)
            }
            .background(backdrop.color)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: backdrop)
    }
}

struct DailyFeaturedArtists: View {
    static let backgroundColor = Color(.sRGB, red: 204 / 255, green: 61 / 255, blue: 114 / 255)

    var sectionBackground = Self.backgroundColor
    let artists: [LibraryArtistReference]
    let owner: String?
    let open: OpenLibraryRouteAction
    var chrome: FrontAMNavigationChrome? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .title3) private var headingSize = 20.0

    private var horizontalMargin: CGFloat { sizeClass == .regular ? 28 : 20 }

    private var chevronColor: Color {
        CollectionPagePalette(background: UIColor(sectionBackground), isDark: colorScheme == .dark).iconColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                chrome?.push(
                    FeaturedArtistsListView(artists: artists, owner: owner),
                    title: pageText("精选艺人"),
                    largeTitleDisplayMode: .never
                )
            } label: {
                HStack(spacing: 6) {
                    Text(pageText("精选艺人"))
                        .font(.system(size: headingSize, weight: .bold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(chevronColor)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .padding(.vertical, -8)
            .padding(.horizontal, horizontalMargin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(artists, id: \.id) { artist in
                        Button { open(.artist(artist.id)) } label: {
                            VStack(spacing: 8) {
                                avatar(artist).frame(width: 104, height: 104)
                                Text(artist.name)
                                    .font(.subheadline)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                            }.frame(width: 104)
                        }
                    }
                }
            }.contentMargins(.horizontal, horizontalMargin).scrollIndicators(.hidden)
        }
        .padding(.top, 24)
        .padding(.bottom, sizeClass == .regular ? 96 : 24)
        .background(sectionBackground)
        .buttonStyle(.plain)
    }

    private func avatar(_ artist: LibraryArtistReference) -> some View {
        ArtistAvatar(source: artist.artwork.map(ArtistAvatarArtwork.portrait) ?? .missing,
                     identity: .catalog(id: artist.id, ownerID: owner))
    }
}

private struct FeaturedArtistsListView: View {
    let artists: [LibraryArtistReference]
    let owner: String?
    @Environment(\.libraryNavigationChrome) private var chrome
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        List {
            ForEach(artists, id: \.id) { artist in
                LibraryRouteLink(
                    value: .artist(artist.id),
                    preview: .init(route: .artist(artist.id), ownerID: owner, title: artist.name, artwork: artist.artwork ?? .missing)
                ) {
                    HStack(spacing: 12) {
                        ArtistAvatar(source: artist.artwork.map(ArtistAvatarArtwork.portrait) ?? .missing,
                                     identity: .catalog(id: artist.id, ownerID: owner))
                            .frame(width: 64, height: 64)
                        Text(artist.name)
                            .font(.body)
                            .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 8)
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                .listRowSeparator(artist.id == artists.first?.id ? .hidden : .automatic, edges: .top)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 76 }
                .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
            }
            .listSectionSeparator(.hidden, edges: .top)
        }
        .listStyle(.plain)
        .contentMargins(.bottom, sizeClass == .regular ? 96 : 0, for: .scrollContent)
        .libraryNavigationTitle(pageText("精选艺人"))
        .libraryTitleDisplayMode(.inline)
        .onAppear { chrome?.setColorScheme(nil) }
    }
}
