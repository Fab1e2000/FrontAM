import FrontAMCore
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
        self.headerAccessory = headerAccessory
    }
}

extension EnvironmentValues {
    @Entry public var isHotChartDetail = false

    /// Personalized signature shared by the featured playlist pages.
    @Entry public var dailyRecommendationByline: String? = nil

    /// Matched fluid-mesh color palette for the daily recommendation detail page.
    @Entry public var dailyRecommendationPalette: HomeRibbonPalette? = nil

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
    var palette: HomeRibbonPalette? = nil
    let backdrop: AlbumArtworkBackdrop
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.playlistScrollDistance) private var scroll
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LibraryArtworkSurface(content: FeaturedRibbonLayer(action: action, palette: palette, backdrop: backdrop, scroll: scroll, active: scenePhase != .background,
                                                       reduceMotion: reduceMotion),
                              cornerRadius: 0, isZoomAlignmentTarget: true,
                              hostedBackgroundColor: backdrop.uiColor)
            .accessibilityHidden(true)
    }
}

private struct FeaturedRibbonLayer: View {
    let action: HomeQuickAction
    let palette: HomeRibbonPalette?
    let backdrop: AlbumArtworkBackdrop
    let scroll: PlaylistScrollDistance?
    let active: Bool
    let reduceMotion: Bool

    var body: some View {
        let metrics = ImmersiveHeaderScrollMetrics(scrollDistance: scroll?.distance ?? 0, reduceMotion: reduceMotion)
        HomeRibbonBackdrop(action: action, palette: palette, isActive: active && metrics.opacity > 0)
            .offset(y: metrics.parallaxOffset)
            .blur(radius: metrics.blurRadius)
            .opacity(metrics.opacity)
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.47),
                                       .init(color: backdrop.color.opacity(0.35), location: 0.72),
                                       .init(color: backdrop.color, location: 1)],
                               startPoint: .top, endPoint: .bottom)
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showsAll = false

    private var horizontalMargin: CGFloat { sizeClass == .regular ? 28 : 20 }

    private var chevronColor: Color {
        CollectionPagePalette(background: UIColor(sectionBackground), isDark: colorScheme == .dark).iconColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { showsAll = true } label: {
                HStack {
                    Text(pageText("精选艺人")).font(.headline)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(chevronColor)
                }
            }.padding(.horizontal, horizontalMargin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(artists, id: \.id) { artist in
                        Button { open(.artist(artist.id)) } label: {
                            VStack(spacing: 6) {
                                avatar(artist).frame(width: 104, height: 104)
                                Text(artist.name).font(.subheadline).lineLimit(2)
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
        .sheet(isPresented: $showsAll) {
            NavigationStack {
                List(artists, id: \.id) { artist in
                    Button {
                        showsAll = false
                        open(.artist(artist.id))
                    } label: {
                        HStack {
                            avatar(artist).frame(width: 44, height: 44)
                            Text(artist.name)
                        }
                    }
                }.navigationTitle(pageText("精选艺人"))
            }
        }
    }

    private func avatar(_ artist: LibraryArtistReference) -> some View {
        ArtistAvatar(source: artist.artwork.map(ArtistAvatarArtwork.portrait) ?? .missing,
                     identity: .catalog(id: artist.id, ownerID: owner))
    }
}
