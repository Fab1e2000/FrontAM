// Source: NeoDizzy Features/Player/PlayerPopup.swift; see THIRD_PARTY_NOTICES.md.
import FrontAMCore
import FrontAMPlayer
import LNPopupUI
import MelismaControls
import SwiftUI
import UIKit

public struct FrontAMPlayerPopup<MissingArtwork: View, ExpandedContent: View>: ViewModifier {
    @Binding private var isPresented: Bool
    private let isSuppressed: Bool
    private let artworkProvider: PlayerArtworkProvider
    private let barColorScheme: ColorScheme?
    private let onClose: () -> Void
    private let onContentActivityChange: ((Bool, PlayerTrack) -> Void)?
    private let missingArtwork: () -> MissingArtwork
    private let expandedContent: (Bool, @escaping () -> Void) -> ExpandedContent

    public init(
        isPresented: Binding<Bool>,
        isSuppressed: Bool = false,
        artwork: PlayerArtworkProvider,
        barColorScheme: ColorScheme? = nil,
        onClose: @escaping () -> Void = {},
        onContentActivityChange: ((Bool, PlayerTrack) -> Void)? = nil,
        @ViewBuilder missingArtwork: @escaping () -> MissingArtwork,
        @ViewBuilder expandedContent: @escaping (_ isActive: Bool, _ onDismiss: @escaping () -> Void) -> ExpandedContent
    ) {
        _isPresented = isPresented
        self.isSuppressed = isSuppressed
        artworkProvider = artwork
        self.barColorScheme = barColorScheme
        self.onClose = onClose
        self.onContentActivityChange = onContentActivityChange
        self.missingArtwork = missingArtwork
        self.expandedContent = expandedContent
    }

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.immersiveCollectionDetailEnabled) private var immersiveCollectionDetailEnabled
    @Environment(\.lyricsControlsAutoHidePolicy) private var lyricsControlsAutoHidePolicy
    @Environment(PlayerState.self) private var player
    @Environment(PlayerActions.self) private var actions: PlayerActions?
    @State private var artwork: UIImage?
    @State private var artworkTrackID: String?
    @State private var artworkLoadFailed = false
    @State private var artworkRetryToken = 0
    @State private var interactionDelegate = PlayerPopupInteractionDelegate()
    @State private var barTouchDelegate = MiniPlayerBarTouchDelegate()

    private struct ArtworkLoadKey: Equatable {
        let track: PlayerTrack?
        let retryToken: Int
    }
    @State private var barMetrics = PopupBarLayoutMetrics()
    @State private var volumeHUDRefreshID = 0
    @State private var pageRequest: NowPlayingPageRequest?
    @State private var nextPageRequestID = 0

    private var displayedTrack: PlayerTrack? { isSuppressed ? nil : player.presentedTrack }
    private var isBarActive: Bool { displayedTrack != nil && !isPresented && scenePhase == .active }
    private var layoutMode: MiniPlayerLayoutMode {
        MiniPlayerLayoutMode.resolve(
            horizontalSizeClass: horizontalSizeClass,
            idiom: UIDevice.current.userInterfaceIdiom,
            isInline: barMetrics.isInline,
            effectiveContentWidth: barMetrics.effectiveContentWidth(for: horizontalSizeClass),
            fallbackBarWidth: barMetrics.barWidth
        )
    }

    private func openNowPlaying(page: NowPlayingPage) {
        guard displayedTrack != nil else { return }
        nextPageRequestID &+= 1
        pageRequest = NowPlayingPageRequest(id: nextPageRequestID, page: page)
        isPresented = true
    }

    public func body(content: Content) -> some View {
        content
            .background {
                if displayedTrack != nil {
                    PlayerPopupArtworkPrefetcher(
                        isPresented: isPresented,
                        scenePhase: scenePhase,
                        artwork: artworkProvider
                    )
                }
            }
            .transaction { transaction in
                if reducesMotion { transaction.disablesAnimations = true }
            } body: { content in
                content.popup(isBarPresented: .constant(true), isPopupOpen: displayedTrack == nil ? .constant(false) : $isPresented, onOpen: {
                    volumeHUDRefreshID &+= 1
                }, onClose: onClose) {
                    PlayerPopupContent(track: displayedTrack, barImage: barImage,
                                       barColorScheme: barColorScheme ?? colorScheme,
                                       layoutMode: layoutMode,
                                       isActive: isPresented,
                                       isBarActive: isBarActive,
                                       interactionDelegate: interactionDelegate,
                                       onContentActivityChange: onContentActivityChange,
                                       openPage: openNowPlaying(page:)) {
                        expandedContent(isPresented) { isPresented = false }
                    }
                        .environment(actions)
                        .environment(\.playerVolumeHUDRefreshID, volumeHUDRefreshID)
                        .environment(\.immersiveCollectionDetailEnabled, immersiveCollectionDetailEnabled)
                        .environment(\.lyricsControlsAutoHidePolicy, lyricsControlsAutoHidePolicy)
                        .environment(\.nowPlayingPageRequest, pageRequest)
                }
            }
            .popupBarStyle(layoutMode.isPadBar ? .floating : .floatingCompact)
            .onPopupBarGeometryChange(for: CGFloat.self, of: { $0.effectiveBarContentSize.width }) { width in
                barMetrics.updateEffectiveContentWidth(width)
            }
            .popupContentViewCustomizer { view in
                view.overrideUserInterfaceStyle = .dark
                view.isTranslucent = false
                view.popupInteractionGestureRecognizer.delegate = interactionDelegate
                interactionDelegate.popupContentView = view
            }
            .popupInteractionStyle(displayedTrack == nil ? .none : .automatic)
            .popupBarCustomizer { bar in
                interactionDelegate.popupBar = bar
                barMetrics.attach(to: bar)
                let empty = displayedTrack == nil
                bar.popupOpenGestureRecognizer.delegate = barTouchDelegate
                bar.barHighlightGestureRecognizer.delegate = barTouchDelegate
                bar.popupOpenGestureRecognizer.isEnabled = !empty
                bar.barHighlightGestureRecognizer.isEnabled = !empty
                bar.isAccessibilityElement = empty
                bar.accessibilityElements = empty ? [] : nil
                bar.accessibilityIdentifier = empty ? "mini.empty" : nil
                bar.accessibilityLabel = empty ? popupText("未在播放，迷你播放器") : nil
                bar.accessibilityTraits = empty ? [.staticText, .notEnabled] : []
            }
            .popupCloseButtonStyle(.none)
            .popupBarMarqueeScrollEnabled(isBarActive)
            .onChange(of: displayedTrack == nil, initial: true) { _, empty in
                if empty { isPresented = false }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, artworkLoadFailed, displayedTrack?.coverURL != nil {
                    artworkRetryToken &+= 1
                }
            }
            .onChange(of: isSuppressed) { _, suppressed in
                if !suppressed, artworkLoadFailed, displayedTrack?.coverURL != nil {
                    artworkRetryToken &+= 1
                }
            }
            .task(id: ArtworkLoadKey(track: displayedTrack, retryToken: artworkRetryToken)) {
                artworkLoadFailed = false
                let track = displayedTrack
                if artworkTrackID != track?.id {
                    artwork = track?.coverURL.flatMap { PlayerPopupArtwork.cached(for: $0, using: artworkProvider) }
                    artworkTrackID = track?.id
                }
                guard let url = track?.coverURL else {
                    if track?.artworkLoadID == nil { artwork = nil }
                    return
                }
                let request = PlayerPopupArtwork.request(for: url)
                if let cached = artworkProvider.cached(request) {
                    artwork = cached
                    return
                }
                for attempt in 0..<2 {
                    do {
                        let image = try await artworkProvider.load(request)
                        try Task.checkCancellation()
                        artwork = image
                        return
                    } catch is CancellationError {
                        return
                    } catch {
                        guard !Task.isCancelled else { return }
                        if attempt == 0 {
                            do {
                                try await Task.sleep(for: .milliseconds(350))
                            } catch {
                                return
                            }
                            if let cached = artworkProvider.cached(request) {
                                artwork = cached
                                return
                            }
                            continue
                        }
                        artworkLoadFailed = true
                    }
                }
            }
    }

    private var barImage: PopupItemViewImage {
        let scheme = barColorScheme ?? colorScheme
        return PopupItemViewImage {
            if let artwork = displayedArtwork {
                NowPlayingBackdropImage(image: artwork, animated: !reducesMotion)
            } else {
                missingArtwork()
                    .environment(\.colorScheme, scheme)
            }
        }
    }

    private var displayedArtwork: UIImage? {
        guard let track = displayedTrack,
              track.coverURL != nil || track.artworkLoadID != nil else { return nil }
        if let url = track.coverURL, let cached = PlayerPopupArtwork.cached(for: url, using: artworkProvider) {
            return cached
        }
        return artworkTrackID == track.id ? artwork : nil
    }

}

@MainActor enum PlayerPopupArtwork {
    static func request(for url: URL) -> PlayerArtworkRequest {
        PlayerArtworkRequest(url: url, pixelWidth: 160, pixelHeight: 160)
    }

    static func cached(for url: URL, using artwork: PlayerArtworkProvider) -> UIImage? {
        let request = request(for: url)
        return artwork.cached(request) ?? artwork.displayFallback(request)
    }
}

enum MiniPlayerLayoutMode: Equatable {
    case phoneCompact
    case padNarrow
    case padWide

    static let padWideMinContentWidth: CGFloat = 560
    static let padNarrowMinContentWidth: CGFloat = 460
    static let phoneWideFallbackBarWidth: CGFloat = 700

    var isPadBar: Bool { self != .phoneCompact }

    static func resolve(
        horizontalSizeClass: UserInterfaceSizeClass?,
        idiom: UIUserInterfaceIdiom,
        isInline: Bool,
        effectiveContentWidth: CGFloat,
        fallbackBarWidth: CGFloat
    ) -> Self {
        let effectiveInline = isInline && idiom != .pad
        guard horizontalSizeClass == .regular, !effectiveInline else {
            return .phoneCompact
        }
        if effectiveContentWidth > 0 {
            if effectiveContentWidth >= padWideMinContentWidth {
                return .padWide
            }
            if effectiveContentWidth >= padNarrowMinContentWidth {
                return .padNarrow
            }
            return .phoneCompact
        }
        if idiom == .pad {
            return fallbackBarWidth > 0 && fallbackBarWidth < padWideMinContentWidth ? .padNarrow : .padWide
        }
        return fallbackBarWidth >= phoneWideFallbackBarWidth ? .padWide : .phoneCompact
    }
}

@MainActor @Observable final class PopupBarLayoutMetrics {
    var effectiveContentWidth: CGFloat = 0
    var effectiveContentWidthSizeClass: UIUserInterfaceSizeClass = .unspecified
    var barWidth: CGFloat = 0
    var isInline = false
    @ObservationIgnored private weak var observedBar: LNPopupBar?
    @ObservationIgnored private var boundsObservation: NSKeyValueObservation?
    @ObservationIgnored private var environmentRegistration: (any UITraitChangeRegistration)?
    @ObservationIgnored private var pendingEffectiveContentWidth: CGFloat?
    @ObservationIgnored private var pendingEffectiveContentWidthSizeClass: UIUserInterfaceSizeClass?
    @ObservationIgnored private var pendingBarWidth: CGFloat?
    @ObservationIgnored private var pendingIsInline: Bool?
    @ObservationIgnored private var updateScheduled = false

    func effectiveContentWidth(for horizontalSizeClass: UserInterfaceSizeClass?) -> CGFloat {
        guard effectiveContentWidth > 0 else { return 0 }
        guard let horizontalSizeClass else { return effectiveContentWidth }
        let expected: UIUserInterfaceSizeClass = horizontalSizeClass == .regular ? .regular : .compact
        if effectiveContentWidthSizeClass != .unspecified && effectiveContentWidthSizeClass != expected {
            return 0
        }
        return effectiveContentWidth
    }

    func attach(to bar: LNPopupBar) {
        let isNewBar = observedBar !== bar
        if isNewBar {
            boundsObservation?.invalidate()
            if let observedBar, let environmentRegistration {
                observedBar.unregisterForTraitChanges(environmentRegistration)
            }
            observedBar = bar
            boundsObservation = bar.observe(\.bounds, options: [.initial, .new]) { [weak self] bar, _ in
                let width = bar.bounds.width
                MainActor.assumeIsolated {
                    self?.scheduleUpdate(barWidth: width)
                }
            }
            environmentRegistration = bar.registerForTraitChanges(
                [LNPopupBar.EnvironmentTrait.self, UITraitHorizontalSizeClass.self]
            ) { [weak self] (bar: LNPopupBar, previous: UITraitCollection) in
                let inline = bar.traitCollection.popupBarEnvironment == .inline
                let sizeClass = bar.traitCollection.horizontalSizeClass
                let sizeClassChanged = previous.horizontalSizeClass != sizeClass
                let barWidth = bar.bounds.width
                MainActor.assumeIsolated {
                    if sizeClassChanged {
                        self?.scheduleUpdate(
                            effectiveContentWidth: 0,
                            effectiveContentWidthSizeClass: sizeClass,
                            barWidth: barWidth,
                            isInline: inline
                        )
                    } else {
                        self?.scheduleUpdate(isInline: inline)
                    }
                }
            }
            scheduleUpdate(
                effectiveContentWidth: bar.effectiveContentSize.width,
                effectiveContentWidthSizeClass: bar.traitCollection.horizontalSizeClass,
                barWidth: bar.bounds.width,
                isInline: bar.traitCollection.popupBarEnvironment == .inline
            )
        } else {
            scheduleUpdate(
                barWidth: bar.bounds.width,
                isInline: bar.traitCollection.popupBarEnvironment == .inline
            )
        }
    }

    func updateEffectiveContentWidth(_ width: CGFloat) {
        let inline = observedBar?.traitCollection.popupBarEnvironment == .inline
        let sizeClass = observedBar?.traitCollection.horizontalSizeClass ?? .unspecified
        scheduleUpdate(
            effectiveContentWidth: width,
            effectiveContentWidthSizeClass: sizeClass,
            isInline: inline
        )
    }

    private func scheduleUpdate(
        effectiveContentWidth: CGFloat? = nil,
        effectiveContentWidthSizeClass: UIUserInterfaceSizeClass? = nil,
        barWidth: CGFloat? = nil,
        isInline: Bool? = nil
    ) {
        var changed = false
        if let effectiveContentWidth,
           abs((pendingEffectiveContentWidth ?? self.effectiveContentWidth) - effectiveContentWidth) > 0.5 {
            pendingEffectiveContentWidth = effectiveContentWidth
            changed = true
        }
        if let effectiveContentWidthSizeClass,
           (pendingEffectiveContentWidthSizeClass ?? self.effectiveContentWidthSizeClass) != effectiveContentWidthSizeClass {
            pendingEffectiveContentWidthSizeClass = effectiveContentWidthSizeClass
            changed = true
        }
        if let barWidth,
           abs((pendingBarWidth ?? self.barWidth) - barWidth) > 0.5 {
            pendingBarWidth = barWidth
            changed = true
        }
        if let isInline,
           (pendingIsInline ?? self.isInline) != isInline {
            pendingIsInline = isInline
            changed = true
        }
        guard changed, !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updateScheduled = false
            if let width = self.pendingEffectiveContentWidth {
                self.pendingEffectiveContentWidth = nil
                if abs(self.effectiveContentWidth - width) > 0.5 {
                    self.effectiveContentWidth = width
                }
            }
            if let sizeClass = self.pendingEffectiveContentWidthSizeClass {
                self.pendingEffectiveContentWidthSizeClass = nil
                if self.effectiveContentWidthSizeClass != sizeClass {
                    self.effectiveContentWidthSizeClass = sizeClass
                }
            }
            if let width = self.pendingBarWidth {
                self.pendingBarWidth = nil
                if abs(self.barWidth - width) > 0.5 {
                    self.barWidth = width
                }
            }
            if let inline = self.pendingIsInline {
                self.pendingIsInline = nil
                if self.isInline != inline {
                    self.isInline = inline
                }
            }
        }
    }

    deinit {
        boundsObservation?.invalidate()
    }
}

private struct PlayerPopupContent<ExpandedContent: View>: View {
    let track: PlayerTrack?
    let barImage: PopupItemViewImage
    let barColorScheme: ColorScheme
    let layoutMode: MiniPlayerLayoutMode
    let isActive: Bool
    let isBarActive: Bool
    let interactionDelegate: PlayerPopupInteractionDelegate
    let onContentActivityChange: ((Bool, PlayerTrack) -> Void)?
    let openPage: (NowPlayingPage) -> Void
    @ViewBuilder let expandedContent: () -> ExpandedContent
    @Environment(PlayerState.self) private var player
    @Environment(PlayerActions.self) private var actions: PlayerActions?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let base = Group {
            if let track {
                expandedContent()
                    .onChange(of: isActive, initial: true) { _, active in
                        onContentActivityChange?(active, track)
                    }
            } else {
                Color.clear
            }
        }
        .popupStatusBarStyle(.lightContent)
        .environment(\.playerTrackSwipeGestureRole, interactionDelegate.trackSwipeRole(for:))

        base.popupItem {
            PopupItem(id: track?.id, image: barImage,
                      accessibilityLabel: accessibilityLabel,
                      accessibilityHint: accessibilityHint, title: {
                titleContent
            }, leadingButtons: {
                if layoutMode.isPadBar {
                    ToolbarItem(placement: .popupBar) {
                        PadMiniPlayerLeadingControls(hasTrack: track != nil, showsModeToggles: layoutMode == .padWide)
                            .environment(player)
                            .environment(\.colorScheme, barColorScheme)
                    }
                }
            }, trailingButtons: {
                ToolbarItem(placement: .popupBar) {
                    if layoutMode.isPadBar {
                        PadMiniPlayerTrailingControls(track: track, showsPageShortcuts: layoutMode == .padWide, openPage: openPage)
                            .environment(player)
                            .environment(actions)
                            .environment(\.colorScheme, barColorScheme)
                    } else if track != nil || !textSize.isAccessibilitySize {
                        MiniPlayerControlsObserver(hasTrack: track != nil)
                            .environment(player)
                            .environment(\.colorScheme, barColorScheme)
                    }
                }
            })
        }
    }

    private var accessibilityLabel: String {
        [track?.title ?? popupText("未在播放"), track?.artists ?? "", popupText("迷你播放器")]
            .filter { !$0.isEmpty }.joined(separator: "，")
    }

    private var accessibilityHint: String {
        track == nil ? "" : popupText("打开正在播放")
    }

    private var titleContent: some View {
        Group {
            if let track {
                MiniPlayerTitle(fallbackTrack: track, isActive: isBarActive, isPadBar: layoutMode.isPadBar)
                    .environment(player)
                    .environment(\.playerTrackSwipeGestureRole, interactionDelegate.trackSwipeRole(for:))
            } else {
                Text(popupText("未在播放"))
                    .font(.footnote.weight(.medium))
                    .lineLimit(textSize.isAccessibilitySize ? 2 : nil)
                    .minimumScaleFactor(textSize.isAccessibilitySize ? 0.75 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, layoutMode.isPadBar ? 0 : 8)
            }
        }
        .environment(\.colorScheme, barColorScheme)
        .accessibilityIdentifier("mini.trackTitle")
    }
}

private struct PlayerPopupArtworkPrefetcher: View {
    let isPresented: Bool
    let scenePhase: ScenePhase
    let artwork: PlayerArtworkProvider
    @Environment(PlayerState.self) private var player
    @State private var foregroundRetryToken = 0

    private struct ArtworkPreparationKey: Equatable {
        let ids: [String]
        let retryToken: Int
    }

    private var prefetchURLs: [URL] {
        scenePhase == .active && (isPresented || player.isPlaying) ? player.adjacentArtworkURLs : []
    }

    private var artworkLoadIDs: [String] {
        let current = [player.presentedTrack?.artworkLoadID, player.currentTrack?.artworkLoadID].compactMap { $0 }
        guard scenePhase == .active, isPresented || player.isPlaying else { return current }
        return current + [player.previousInOrder?.track.artworkLoadID, player.nextInOrder?.track.artworkLoadID].compactMap { $0 }
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active,
                      let track = player.currentTrack,
                      track.coverURL == nil,
                      track.artworkLoadID != nil else { return }
                foregroundRetryToken &+= 1
            }
            .task(id: ArtworkPreparationKey(ids: artworkLoadIDs, retryToken: foregroundRetryToken)) {
                for id in Set(artworkLoadIDs) { artwork.prepare(id) }
            }
            .task(id: prefetchURLs) {
                let requests = prefetchURLs.flatMap { url in
                    [160, 240].map { PlayerArtworkRequest(url: url, pixelWidth: $0, pixelHeight: $0) }
                }
                await artwork.prefetch(requests)
            }
    }
}

private struct MiniPlayerControlsObserver: View {
    let hasTrack: Bool
    @Environment(PlayerState.self) private var player

    var body: some View {
        MiniPlayerControls(
            hasTrack: hasTrack,
            isPlaying: hasTrack && player.isPlaying,
            canPlayNext: hasTrack && player.canPlayNext,
            togglePlayback: player.togglePlayback,
            next: player.next
        )
        .disabled(!hasTrack)
        .opacity(hasTrack ? 1 : 0.3)
        .accessibilityHidden(!hasTrack)
    }
}

private struct MiniPlayerTitle: View {
    let fallbackTrack: PlayerTrack
    let isActive: Bool
    var isPadBar = false
    @Environment(PlayerState.self) private var player
    @Environment(\.popupBarPlacement) private var placement
    @ScaledMetric(relativeTo: .footnote) private var titleSize = 13.0
    @ScaledMetric(relativeTo: .caption) private var artistSize = 12.0
    @ScaledMetric(relativeTo: .subheadline) private var padTitleSize = 15.0
    @ScaledMetric(relativeTo: .footnote) private var padArtistSize = 14.0
    @ScaledMetric(relativeTo: .footnote) private var compactHeight = 18.0
    @ScaledMetric(relativeTo: .footnote) private var regularHeight = 36.0
    @ScaledMetric(relativeTo: .subheadline) private var padHeight = 40.0

    var body: some View {
        let compact = !isPadBar && placement == .inline
        let activeTrack = player.presentedTrack ?? fallbackTrack
        let height = compact ? compactHeight : (isPadBar ? padHeight : regularHeight)
        ReferenceMiniPlayerTitlePager(height: height, song: activeTrack) { song, marqueeActive in
            NowPlayingMarqueeText(text: song.title, isActive: isActive && marqueeActive && !compact)
                .font(.system(size: isPadBar ? padTitleSize : titleSize, weight: isPadBar ? .semibold : .medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } artist: { song, _ in
            Text(song.artists)
                .font(.system(size: isPadBar ? padArtistSize : artistSize))
                .foregroundStyle(isPadBar ? AnyShapeStyle(.primary.opacity(0.76)) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: compact ? 0 : nil)
                .opacity(compact ? 0 : 1)
                .accessibilityHidden(compact)
        }
        .padding(.leading, isPadBar ? 2 : 8)
        .frame(height: height)
    }
}

private func miniPlayerControlTint(for colorScheme: ColorScheme) -> ControlColor {
    let style: UIUserInterfaceStyle = colorScheme == .dark ? .dark : .light
    return ControlColor(UIColor.label.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)))
}

private var miniPlayerControlMotion: ControlMotionConfiguration {
    var motion = ControlMotionConfiguration.standard
    motion.actionCommitDelay = 0
    return motion
}

private var miniPlayerAccessibilityLabels: ControlAccessibilityLabels {
    ControlAccessibilityLabels(
        play: popupText("播放"),
        pause: popupText("暂停"),
        previous: popupText("上一首"),
        next: popupText("下一首")
    )
}

private struct PadMiniPlayerLeadingControls: View {
    let hasTrack: Bool
    let showsModeToggles: Bool
    @Environment(PlayerState.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    private var controlConfiguration: ControlConfiguration {
        ControlConfiguration(
            metrics: ControlMetrics(
                hitSize: 42,
                playSymbolSize: 31,
                skipSymbolSize: 49,
                hitSlop: 8
            ),
            style: ControlStyle(
                tintColor: miniPlayerControlTint(for: colorScheme),
                disabledOpacity: hasTrack ? 0.35 : 1.0,
                hapticFeedback: .none,
                showsPressHighlight: false
            ),
            motion: miniPlayerControlMotion,
            accessibilityLabels: miniPlayerAccessibilityLabels
        )
    }

    var body: some View {
        let configuration = controlConfiguration
        HStack(spacing: 3) {
            if showsModeToggles {
                Button(action: player.toggleShuffle) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(player.isShuffled ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                        .frame(width: 36, height: 42)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!hasTrack)
                .accessibilityLabel(popupText("随机播放"))
                .accessibilityAddTraits(player.isShuffled ? .isSelected : [])
                .accessibilityIdentifier("mini.shuffle")
            }

            SkipButton(
                direction: .previous,
                isEnabled: hasTrack && player.canPlayPrevious,
                configuration: configuration
            ) {
                player.previous()
            }
            .accessibilityIdentifier("mini.previous")

            PlayPauseButton(
                isPlaying: hasTrack && player.isPlaying,
                isEnabled: hasTrack,
                configuration: configuration
            ) {
                player.togglePlayback()
            }
            .accessibilityIdentifier("mini.playPause")

            SkipButton(
                direction: .next,
                isEnabled: hasTrack && player.canPlayNext,
                configuration: configuration
            ) {
                player.next()
            }
            .accessibilityIdentifier("mini.next")

            if showsModeToggles {
                Button(action: player.cycleRepeatMode) {
                    Image(systemName: player.repeatMode.systemImage)
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(player.repeatMode != .off ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                        .frame(width: 36, height: 42)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!hasTrack)
                .accessibilityLabel(player.repeatMode.accessibilityTitle)
                .accessibilityAddTraits(player.repeatMode != .off ? .isSelected : [])
                .accessibilityIdentifier("mini.repeat")
            }
        }
        .padding(.leading, showsModeToggles ? 2 : 0)
        .tint(.primary)
        .foregroundStyle(.primary)
        .opacity(hasTrack ? 1 : 0.3)
        .accessibilityHidden(!hasTrack)
        .fixedSize()
    }
}

private struct PadMiniPlayerTrailingControls: View {
    let track: PlayerTrack?
    let showsPageShortcuts: Bool
    let openPage: (NowPlayingPage) -> Void
    private var hasTrack: Bool { track != nil }

    var body: some View {
        HStack(spacing: 6) {
            MiniPlayerTrackMenuButton(
                track: track,
                iconSize: 19,
                iconWeight: .bold,
                buttonWidth: 42,
                buttonHeight: 42
            )

            if showsPageShortcuts {
                Button {
                    openPage(.lyrics)
                } label: {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 42, height: 42)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!hasTrack)
                .accessibilityLabel(popupText("歌词"))
                .accessibilityIdentifier("mini.lyrics")

                Button {
                    openPage(.queue)
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 42, height: 42)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!hasTrack)
                .accessibilityLabel(popupText("继续播放"))
                .accessibilityIdentifier("mini.queue")
            }
        }
        .padding(.trailing, showsPageShortcuts ? 8 : 2)
        .tint(.primary)
        .foregroundStyle(.primary)
        .disabled(!hasTrack)
        .opacity(hasTrack ? 1 : 0.3)
        .accessibilityHidden(!hasTrack)
        .fixedSize()
    }
}

private struct MiniPlayerControls: View {
    let hasTrack: Bool
    let isPlaying: Bool
    let canPlayNext: Bool
    let togglePlayback: () -> Void
    let next: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.popupBarPlacement) private var placement

    private var controlConfiguration: ControlConfiguration {
        ControlConfiguration(
            metrics: ControlMetrics(
                hitSize: 44,
                playSymbolSize: 18,
                skipSymbolSize: 40,
                hitSlop: 8
            ),
            style: ControlStyle(
                tintColor: miniPlayerControlTint(for: colorScheme),
                disabledOpacity: hasTrack ? 0.35 : 1.0,
                hapticFeedback: .none,
                showsPressHighlight: false
            ),
            motion: miniPlayerControlMotion,
            accessibilityLabels: miniPlayerAccessibilityLabels
        )
    }

    var body: some View {
        let compact = placement == .inline
        let configuration = controlConfiguration
        HStack(spacing: 0) {
            PlayPauseButton(
                isPlaying: isPlaying,
                isEnabled: hasTrack,
                configuration: configuration,
                action: togglePlayback
            )
            .offset(x: 8)
            .accessibilityIdentifier("mini.playPause")

            SkipButton(
                direction: .next,
                isEnabled: canPlayNext,
                configuration: configuration,
                action: next
            )
            .offset(x: 8)
            .accessibilityIdentifier("mini.next")
            .frame(width: compact ? 0 : 44)
            .opacity(compact ? 0 : 1)
            .clipped()
            .allowsHitTesting(!compact)
            .accessibilityHidden(compact)
        }
        .tint(.primary)
        .foregroundStyle(.primary)
        .fixedSize()
    }
}

@MainActor private final class MiniPlayerBarTouchDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let candidate = view {
            if candidate is PlayPauseButtonView || candidate is SkipButtonView {
                return false
            }
            view = candidate.superview
        }
        return true
    }
}

@MainActor final class PlayerPopupInteractionDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var popupBar: LNPopupBar?
    weak var popupContentView: LNPopupContentView?
    private weak var queuePanAllowedToDismiss: UIPanGestureRecognizer?

    func trackSwipeRole(for gesture: UIGestureRecognizer) -> PlayerTrackSwipeGestureRole? {
        if gesture === popupBar?.barHighlightGestureRecognizer { return .highlight }
        if gesture === popupBar?.popupOpenGestureRecognizer ||
            gesture === popupContentView?.popupInteractionGestureRecognizer {
            return .yieldsToTrackSwipe
        }
        return nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        shouldReceiveTouch(in: touch.view)
    }

    func shouldReceiveTouch(in hitView: UIView?) -> Bool {
        queuePanAllowedToDismiss = nil
        var view = hitView
        while let candidate = view {
            if let scrollView = candidate as? UIScrollView,
               scrollView.panGestureRecognizer.name == PlayerInteraction.queueScrollGestureName {
                // LN can drive dismissal from this scroll pan. Sample the top before the list moves
                // so a drag that only reaches the top cannot also dismiss the player.
                if scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top {
                    queuePanAllowedToDismiss = scrollView.panGestureRecognizer
                }
                return false
            }
            view = candidate.superview
        }
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let travel = pan.translation(in: pan.view)
        return abs(travel.y) >= abs(travel.x)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if otherGestureRecognizer.name == PlayerInteraction.queueScrollGestureName {
            return otherGestureRecognizer === queuePanAllowedToDismiss
        }
        return otherGestureRecognizer.name != PlayerInteraction.trackSwipeGestureName
    }
}
