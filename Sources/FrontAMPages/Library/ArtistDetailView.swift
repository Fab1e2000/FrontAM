import FrontAMCore
import FrontAMNavigation
import SwiftUI
import UIKit

@MainActor public func artistPreview(_ artist: LibraryArtistItem) -> LibraryNavigationPreview {
    .init(route: .artist(artist.id), ownerID: nil, title: artist.name, artwork: artist.artwork ?? .missing)
}

public enum ArtistSection: String, Hashable, Sendable { case songs, albums, singles, similar
    public var title: String { switch self { case .songs: pageText("歌曲排行"); case .albums: pageText("专辑"); case .singles: pageText("单曲与 EP"); case .similar: pageText("类似艺人") } }
}
public struct ArtistDetail {
    public let name: String
    @ArtworkResource public var artwork: Artwork?
    public var isFavorite = false
    public let albums: [LibraryShelfItem]
    public var id = ""
    public var biography = ""
    public var songs: [LibrarySongItem] = []
    public var singles: [LibraryShelfItem] = []
    public var similar: [LibraryArtistItem] = []
    public var latest: LibraryShelfItem?
    public var latestCaption: String?
    public var shareURL: URL?
    public var errors: [String: String] = [:]

    public init(name: String,
                artwork: Artwork? = nil,
                isFavorite: Bool = false,
                albums: [LibraryShelfItem],
                id: String = "",
                biography: String = "",
                songs: [LibrarySongItem] = [],
                singles: [LibraryShelfItem] = [],
                similar: [LibraryArtistItem] = [],
                latest: LibraryShelfItem? = nil,
                latestCaption: String? = nil,
                shareURL: URL? = nil,
                errors: [String: String] = [:]) {
        self.name = name
        self.artwork = artwork
        self.isFavorite = isFavorite
        self.albums = albums
        self.id = id
        self.biography = biography
        self.songs = songs
        self.singles = singles
        self.similar = similar
        self.latest = latest
        self.latestCaption = latestCaption
        self.shareURL = shareURL
        self.errors = errors
    }
}

public struct ArtistDetailView: View {
    public let detail: ArtistDetail
    public var playSong: ((LibrarySongItem) -> Void)?
    private let playSongRow: ((LibrarySongItem) -> Void)?
    public var toggleFavorite: (() -> Void)?
    public var collectRelease: ((LibraryShelfItem) -> Void)?
    public var retry: ((String) -> Void)?
    @Environment(\.collectionMenuActions) private var actions
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .largeTitle) private var nameSize = 34.0
    @ScaledMetric(relativeTo: .subheadline) private var captionSize = 14.0
    @ScaledMetric(relativeTo: .callout) private var releaseTitleSize = 16.0
    @ScaledMetric(relativeTo: .title3) private var headingSize = 20.0
    @Environment(\.libraryNavigationChrome) private var chrome
    @State private var biography = false
    @State private var shareSource = ArtistShareSource()
    /// Scroll-driven dimming lives in an observable box so only the page fill and backdrop
    /// re-render while scrolling; the rest of the page body stays untouched.
    @State private var shade = ArtistScrollShade()
    @State private var scrollOffset = ArtistScrollOffset()
    @State private var menuCenter: CGPoint?
    @State private var headerMenuScheme: ColorScheme?
    @State private var artworkBackground: (artwork: Artwork?, color: ArtistBackdropColor?)?
    private var identity: String { detail.id.isEmpty ? detail.name : detail.id }
    public var body: some View {
        let background = pageBackground
        let shade = shade
        // Dimming only darkens an already dark page, so the color scheme and text palette are
        // derived from the undimmed fill and stay stable for the whole scroll.
        let color = background.fill(shade: ArtistScrollShade.top).resolve(in: EnvironmentValues())
        let scheme = AlbumArtworkBackdrop.colorScheme(linearRed: Double(color.linearRed),
                                                      green: Double(color.linearGreen), blue: Double(color.linearBlue))
        let fillUIColor = UIColor(
            red: CGFloat(ArtworkColorSpace.linearToSRGB(color.linearRed)),
            green: CGFloat(ArtworkColorSpace.linearToSRGB(color.linearGreen)),
            blue: CGFloat(ArtworkColorSpace.linearToSRGB(color.linearBlue)),
            alpha: 1
        )
        let palette = CollectionPagePalette(background: fillUIColor, isDark: scheme == .dark)
        let barScheme = headerMenuScheme ?? scheme
        let barInk: Color = barScheme == .dark ? .white : .black
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: ArtistDetailBackdrop.coverHeight(isRegular: sizeClass == .regular) - 2)
                    Text(detail.name).font(.system(size: nameSize, weight: .bold))
                        .multilineTextAlignment(.center).padding(.horizontal, 20).padding(.top, -43)
                    HStack(spacing: 24) {
                        Button { biography = true } label: { Image(systemName: "info").font(.system(size: 22, weight: .semibold)).frame(width: 48, height: 48).background(.white.opacity(0.1), in: Circle()) }.disabled(detail.biography.isEmpty).accessibilityLabel(pageText("艺人简介"))
                        Button { if let first = detail.songs.first, let playSong { playSong(first) } else { actions.play(.artist(identity), false) } } label: {
                            Circle()
                                .fill(.white)
                                .overlay {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 36))
                                        .blendMode(.destinationOut)
                                }
                                .compositingGroup()
                                .frame(width: 72, height: 72)
                                .contentShape(Circle())
                        }.accessibilityLabel(pageText("播放"))
                        Button(action: favorite) { Image(systemName: detail.isFavorite ? "star.fill" : "star").font(.system(size: 20)).frame(width: 48, height: 48).background(.white.opacity(0.1), in: Circle()) }.accessibilityLabel(detail.isFavorite ? pageText("取消喜爱") : pageText("喜爱"))
                    }.buttonStyle(.plain).padding(.top, 34.0 / 3)
                }
                if let latest = detail.latest {
                    let layout = textSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        CollectionCardLink(item: latest) { ArtworkView(artwork: latest.artwork, hidesLoadingPlaceholder: true).frame(width: 96, height: 96) }
                        CollectionCardLink(item: latest) {
                            VStack(alignment: .leading, spacing: 2) {
                                if let caption = detail.latestCaption {
                                    Text(caption).font(.system(size: captionSize))
                                        .foregroundStyle(palette.secondaryColor)
                                }
                                Text(latest.title).font(.system(size: releaseTitleSize, weight: .semibold))
                                    .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                                if let subtitle = latest.subtitle {
                                    Text(subtitle).font(.system(size: captionSize))
                                        .foregroundStyle(palette.secondaryColor)
                                        .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if latest.isInLibrary, let route = latest.route {
                            CollectionDownloadButton(route: route, songs: [], compact: true)
                        } else if let collectRelease {
                            Button {
                                collectRelease(latest)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .semibold))
                                    .frame(width: 32, height: 32)
                                    .background(.white.opacity(0.2), in: Circle())
                                    .frame(width: 44, height: 44)
                                    .contentShape(.rect)
                            }
                            .accessibilityLabel(pageText("将\(latest.title)加入资料库"))
                        }
                    }.padding(12).padding(.trailing, 8).background(.white.opacity(0.13), in: .rect(cornerRadius: 26)).overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.17), lineWidth: 0.7)).padding(.horizontal, 20).padding(.top, 24)
                }
                if !detail.songs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        heading(.songs, iconColor: palette.iconColor)
                        VStack(spacing: 0) {
                            ForEach(detail.songs.prefix(5)) { song in
                                ArtistSongRow(song: song, songs: detail.songs, source: detail.name, dark: true, playSong: playSongRow ?? playSong)
                            }
                        }
                    }.padding(.horizontal, 20).padding(.top, 24)
                }
                ForEach(detail.errors.keys.sorted(), id: \.self) { key in
                    VStack(spacing: 8) {
                        Text(detail.errors[key] ?? "").font(.footnote).foregroundStyle(palette.secondaryColor)
                        if let retry { Button(pageText("重试")) { retry(key) } }
                    }.padding(.horizontal, 20).padding(.top, 16)
                }
                shelf(.albums, items: detail.albums, iconColor: palette.iconColor)
                shelf(.singles, items: detail.singles, iconColor: palette.iconColor)
                if !detail.similar.isEmpty {
                    let similarAvatarSize: CGFloat = sizeClass == .regular ? 120 : 104
                    VStack(alignment: .leading, spacing: 12) {
                        heading(.similar, iconColor: palette.iconColor).padding(.horizontal, 20)
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(detail.similar) { artist in
                                    LibraryRouteLink(value: .artist(artist.id), preview: artistPreview(artist), showsDisclosureIndicator: false) {
                                        VStack(spacing: 8) {
                                            ArtistAvatar(artwork: artist.artwork).frame(width: similarAvatarSize, height: similarAvatarSize)
                                            Text(artist.name)
                                                .font(.system(size: captionSize))
                                                .multilineTextAlignment(.center)
                                                .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                                        }.frame(width: similarAvatarSize)
                                    }
                                }
                            }.scrollTargetLayout()
                        }.fixedSize(horizontal: false, vertical: true)
                            .contentMargins(.horizontal, 20).scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
                    }.padding(.top, 24)
                }
            }.padding(.bottom, sizeClass == .regular ? 96 : 24)
        }
        .ignoresSafeArea(edges: .top).scrollEdgeEffectHidden(true, for: .top)
        .background(alignment: .top) {
            let artwork = detail.artwork
            // Keep the backdrop outside the ScrollView so its top edge can never detach on fast pull-down.
            ArtistDetailBackdrop(artwork: artwork, theme: background.color) { color in
                guard detail.artwork == artwork else { return }
                artworkBackground = (artwork, color)
            }
            .menuBackground(at: menuCenter) { background.fill(shade: shade.value) }
            .pinnedToScrollTop { scrollOffset.y }
            .ignoresSafeArea(edges: .top)
        }
        .foregroundStyle(.white)
        .environment(\.collectionPagePalette, palette)
        .libraryTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let url = detail.shareURL {
                    Button { shareSource.share(url, colorScheme: barScheme) } label: {
                        Image(systemName: "square.and.arrow.up").foregroundStyle(barInk)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                                shareSource.buttonFrame = $0
                            }
                    }
                    .accessibilityLabel(pageText("共享"))
                }
                Menu {
                    Button(detail.isFavorite ? pageText("取消喜爱") : pageText("喜爱"),
                           systemImage: detail.isFavorite ? "star.fill" : "star", action: favorite)
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(barInk)
                        .onGeometryChange(for: CGPoint.self) {
                            let frame = $0.frame(in: .global)
                            return CGPoint(x: frame.midX, y: frame.midY)
                        } action: { menuCenter = $0 }
                }
                .accessibilityLabel(pageText("更多"))
            }
        }
        .onPreferenceChange(ArtistToolbarScheme.self) { headerMenuScheme = $0 }
        .environment(\.colorScheme, scheme)
        .toolbarColorScheme(barScheme, for: .navigationBar)
        .toolbarColorScheme(scheme, for: .tabBar)
        .onChange(of: [scheme, barScheme], initial: true) { _, _ in
            chrome?.setColorScheme(scheme, navigationBar: barScheme)
        }
        .onScrollGeometryChange(for: Int.self) {
            let raw = max(44, 96 - max(0, $0.contentOffset.y + $0.contentInsets.top - 192) * 0.047)
            return Int((raw * 2).rounded())
        } action: { _, quantized in shade.value = CGFloat(quantized) / 2 }
        .onScrollGeometryChange(for: CGFloat.self) {
            -($0.contentOffset.y + $0.contentInsets.top)
        } action: { _, y in scrollOffset.y = y }
        .background { ArtistPageFill(background: background, shade: shade).ignoresSafeArea() }
        .background { if detail.shareURL != nil { ArtistShareAnchor(source: shareSource) } }
        .sheet(isPresented: $biography) {
            // Continue the artist page's undimmed theme color so the biography reads as part of the page.
            let sheetFill = background.fill(shade: ArtistScrollShade.top)
            NavigationStack {
                ScrollView {
                    Text(detail.biography).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                }
                .background { sheetFill.ignoresSafeArea() }
                .navigationTitle(detail.name)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(pageText("完成")) { biography = false } } }
            }
            .presentationDetents([.large])
            .presentationBackground(sheetFill)
            .preferredColorScheme(.dark)
            .environment(\.colorScheme, .dark)
        }
    }
    private var pageBackground: ArtistPageBackground {
        if artworkBackground?.artwork != detail.artwork,
           let cached = ArtistDetailBackdrop.cachedTheme(for: detail.artwork) { return .ready(cached) }
        return ArtistPageBackground(artwork: detail.artwork, result: artworkBackground)
    }

    private func favorite() {
        if let toggleFavorite {
            toggleFavorite()
        } else {
            LibraryHaptics.success()
            actions.toggleFavorite(.artist(identity))
            actions.notify(detail.isFavorite ? .unfavorited : .favorited)
        }
    }
    private func heading(_ section: ArtistSection, iconColor: Color) -> some View {
        LibraryRouteLink(value: .artistSection(identity, section), showsDisclosureIndicator: false) {
            HStack(spacing: 6) {
                Text(section.title).font(.system(size: headingSize, weight: .bold))
                Image(systemName: "chevron.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(iconColor)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .padding(.vertical, -8)
        .buttonStyle(.plain)
    }
    @ViewBuilder private func shelf(_ section: ArtistSection, items: [LibraryShelfItem], iconColor: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                heading(section, iconColor: iconColor).padding(.horizontal, 20)
                ScrollView(.horizontal) { LazyHStack(alignment: .top, spacing: 12) { ForEach(items) { item in CollectionCardLink(item: item) { AlbumCard(item: item) }.frame(width: 160) } }.scrollTargetLayout() }
                    .fixedSize(horizontal: false, vertical: true)
                    .contentMargins(.horizontal, 20).scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
            }.padding(.top, 24)
        }
    }

    public init(detail: ArtistDetail,
                playSong: ((LibrarySongItem) -> Void)? = nil,
                playSongRow: ((LibrarySongItem) -> Void)? = nil,
                toggleFavorite: (() -> Void)? = nil,
                collectRelease: ((LibraryShelfItem) -> Void)? = nil,
                retry: ((String) -> Void)? = nil) {
        self.detail = detail
        self.playSong = playSong
        self.playSongRow = playSongRow
        self.toggleFavorite = toggleFavorite
        self.collectRelease = collectRelease
        self.retry = retry
    }
}

@MainActor @Observable
private final class ArtistScrollShade {
    static let top: CGFloat = 96
    var value: CGFloat = top
}

@MainActor @Observable
private final class ArtistScrollOffset {
    var y: CGFloat = 0
}

private struct ArtistPageFill: View {
    let background: ArtistPageBackground
    let shade: ArtistScrollShade

    var body: some View { background.fill(shade: shade.value) }
}

public enum ArtistPageBackground {
    case loading, unavailable, ready(ArtistBackdropColor)

    public init(artwork: Artwork?, result: (artwork: Artwork?, color: ArtistBackdropColor?)?) {
        switch artwork {
        case .file, .image, .deferred:
            guard let result, result.artwork == artwork else { self = .loading; return }
            self = result.color.map(Self.ready) ?? .unavailable
        default:
            self = .unavailable
        }
    }

    public var color: ArtistBackdropColor? {
        if case .ready(let color) = self { color } else { nil }
    }

    public func fill(shade: CGFloat) -> Color {
        switch self {
        case .loading: .black
        case .unavailable: Color(red: shade / 255, green: (shade - 1) / 255, blue: (shade - 2) / 255)
        case .ready(let color): color.dimmed(by: shade / 96)
        }
    }
}

public struct ArtistSectionView: View {
    public let detail: ArtistDetail
    public let section: ArtistSection
    public var playSong: ((LibrarySongItem) -> Void)?
    @Environment(\.libraryNavigationChrome) private var chrome
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var columns: [GridItem] {
        if textSize.isAccessibilitySize {
            return [GridItem(.flexible(), spacing: 12)]
        }
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 168, maximum: 220), spacing: 16)]
        }
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
    }
    public var body: some View {
        Group {
            switch section {
            case .songs:
                List {
                    ForEach(detail.songs) { song in
                        ArtistSongRow(song: song, songs: detail.songs, source: detail.name, dark: false, showsSeparator: false, playSong: playSong)
                            .songListRow(song, mode: .standard(), swipeBackground: Color(.systemBackground))
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                            .listRowSeparator(.visible, edges: .bottom)
                            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 60 }
                            .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
                    }
                    .listSectionSeparator(.hidden, edges: .top)
                }.listStyle(.plain)
                    .contentMargins(.bottom, sizeClass == .regular ? 96 : 0, for: .scrollContent)
            case .similar:
                List {
                    ForEach(detail.similar) { artist in
                        LibraryRouteLink(value: .artist(artist.id), preview: artistPreview(artist)) {
                            HStack(spacing: 12) {
                                ArtistAvatar(artwork: artist.artwork).frame(width: 64, height: 64)
                                Text(artist.name)
                                    .font(.body)
                                    .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }.padding(.vertical, 8)
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                        .listRowSeparator(artist.id == detail.similar.first?.id ? .hidden : .automatic, edges: .top)
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 76 }
                        .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
                    }
                    .listSectionSeparator(.hidden, edges: .top)
                }.listStyle(.plain)
                    .contentMargins(.bottom, sizeClass == .regular ? 96 : 0, for: .scrollContent)
            case .albums, .singles:
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                        ForEach(section == .albums ? detail.albums : detail.singles) { item in
                            CollectionCardLink(item: item) { AlbumCard(item: item) }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .contentMargins(.bottom, sizeClass == .regular ? 96 : 0, for: .scrollContent)
            }
        }.libraryNavigationTitle(section.title).libraryTitleDisplayMode(.inline).onAppear { chrome?.setColorScheme(nil) }
    }

    public init(detail: ArtistDetail,
                section: ArtistSection,
                playSong: ((LibrarySongItem) -> Void)? = nil) {
        self.detail = detail
        self.section = section
        self.playSong = playSong
    }
}

private struct ArtistSongRow: View {
    let song: LibrarySongItem
    let songs: [LibrarySongItem]
    let source: String
    let dark: Bool
    var showsSeparator = true
    var playSong: ((LibrarySongItem) -> Void)?
    @Environment(\.songMenuActions) private var actions
    @Environment(\.collectionPagePalette) private var palette
    @ScaledMetric(relativeTo: .body) private var titleSize = 17.0
    @ScaledMetric(relativeTo: .footnote) private var albumSize = 13.0
    var body: some View {
        let subtitleColor = dark ? (palette?.secondaryColor ?? Color.white.opacity(0.72)) : Color.secondary
        let iconColor = dark ? (palette?.iconColor ?? Color.white.opacity(0.8)) : Color.secondary
        let separatorColor = dark ? (palette.map { Color(uiColor: $0.separator) } ?? Color.white.opacity(0.2)) : Color.black.opacity(0.18)
        SharedSongRow(
            song: song,
            subtitle: song.album,
            appearance: SongRowAppearance(
                titleFont: .system(size: titleSize),
                subtitleFont: .system(size: albumSize),
                subtitleColor: subtitleColor,
                titleSubtitleSpacing: 1,
                moreColor: iconColor,
                favoriteMarkColor: iconColor,
                downloadStatusStyle: AnyShapeStyle(iconColor),
                minHeight: 0
            )
        ) {
            if let playSong { playSong(song) }
            else if let index = songs.firstIndex(where: { $0.id == song.id }) { actions.play(songs, index, source) }
        } leading: {
            PlaylistSongArtwork(song: song).frame(width: 48, height: 48)
        }
        .environment(\.detailDownloadInk, dark ? iconColor : nil)
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle().fill(separatorColor)
                    .frame(height: 0.33).padding(.leading, 60)
            }
        }
        .songContextMenu(song)
    }
}

@MainActor
private final class ArtistShareSource {
    weak var view: UIView?
    var buttonFrame: CGRect = .zero

    func share(_ url: URL, colorScheme: ColorScheme) {
        guard let view, let (owner, presenter) = NativePresentation.presenters(for: view),
              owner === presenter else { return }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        activity.overrideUserInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = view
            if !buttonFrame.isEmpty, let window = view.window {
                popover.sourceRect = view.convert(buttonFrame, from: window).insetBy(dx: -6, dy: -6)
            } else {
                popover.sourceRect = CGRect(x: max(0, view.bounds.maxX - 88), y: view.safeAreaInsets.top,
                                            width: 44, height: 44)
            }
        }
        presenter.present(activity, animated: true)
    }
}

private struct ArtistShareAnchor: UIViewRepresentable {
    let source: ArtistShareSource

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { source.view = view }
}
