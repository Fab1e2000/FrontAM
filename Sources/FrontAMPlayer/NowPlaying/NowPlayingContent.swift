// Direct source port from MeloX (GPL-3.0), b8bc60f.
import FrontAMCore
import SwiftUI
import UniformTypeIdentifiers

enum PhoneSingAlongPlacement {
    case overlay, stacked

    init(wide: Bool, accessibilitySize: Bool) {
        self = !wide && accessibilitySize ? .stacked : .overlay
    }
}

struct NowPlayingContent<ArtworkTransition: ViewModifier>: View {
    let artworkTransition: ArtworkTransition
    @Environment(PlayerServices.self) private var services: PlayerServices?
    @Environment(PlayerActions.self) private var playerActions: PlayerActions?
    private var portraitHorizontalPadding: CGFloat { ReferenceNowPlayingLayout.horizontalInset }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var accessibilityVoiceOverEnabled
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(PlayerState.self) private var player
    @Environment(PlayerLyricsSource.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.immersiveCollectionDetailEnabled) private var immersiveEnabled
    @Environment(\.lyricsControlsAutoHidePolicy) private var lyricsControlsAutoHidePolicy
    @Environment(\.nowPlayingPageRequest) private var pageRequest
    @Environment(\.playerTrackSwipeGestureRole) private var trackSwipeGestureRole
    @State private var page: NowPlayingPage
    @State private var pageChange: NowPlayingPageChange?
    @State private var showsLyricsControls = true
    @AppStorage("frontam.lyrics.showsPronunciation") private var showsPronunciation = false
    @AppStorage(LyricsTranslationPreference.storageKey) private var showsLyricsTranslation = true
    @State private var isLyricsOptionsMenuPresented = false
    @State private var appleMusicControlsActivityGeneration = 0
    @State private var lyricsControlTouchCount = 0
    @State private var touchesControls = false
    @State private var isPressingSingAlong = false
    @State private var queueHeaderOffset = QueueHeaderOffset()
    @State private var geometryState: NowPlayingGeometry
    @State private var artworkPageFrame = CGRect.zero
    @State private var lyricsModel = NowPlayingLyricsModel()
    @State private var progressInteraction = NowPlayingProgressInteraction()
    @State private var controlsHeight = NowPlayingBottomControls.overlayHeight
    @State private var pagePerformanceInterval: (() -> Void)?
    @Namespace private var pageArtworkNamespace
    @State private var padArtworkBounceScale: CGFloat = 1
    @State private var padBounceGeneration = 0
    @State private var padHandledBounceGeneration = 0
    @State private var lastActivePadViewport: NowPlayingViewport?
    @State private var isPadSplitStage = false
    @State private var padPortraitControlsHeight: CGFloat = 290
    @State private var hasSettledOpen = false
    @State private var pendingLyricsRequestTrackID: String?
    @State private var showsPadAudioOutputName = false
    @State private var trackSwipeController = TrackSwipeController(thresholds: .fullScreen)
    @State private var rotationCoordinator = NowPlayingRotationCoordinator()
    private let onDismiss: (() -> Void)?
    private let onPresentationColorSchemeChange: ((ColorScheme) -> Void)?
    private let isActive: Bool
    private var visualsActive: Bool { isActive && scenePhase == .active }
    private var foregroundVisualsActive: Bool { isActive && scenePhase != .background }
    private var lyricsActive: Bool { foregroundVisualsActive && page == .lyrics }
    private var animatesPageChanges: Bool { visualsActive && !accessibilityReduceMotion }
    private var compactHeaderOffset: CGFloat {
        page == .queue ? queueHeaderOffset.rawPoints : 0
    }
    // Direct lyrics/queue changes keep one header resident instead of swapping its text and actions.
    private var showsSharedSongHeader: Bool {
        page != .artwork && (page != .queue || !queueHeaderOffset.isArtworkOffscreen)
    }
    private var sharedSongHeaderOpacityAnimation: Animation? {
        guard animatesPageChanges else { return nil }
        if pageChange?.stationaryArtworkPage != nil { return NowPlayingPageChange.stationaryFade }
        if let pageChange, NowPlayingPageTransition.isDirectLyricsQueueTransition(
            from: pageChange.source, to: pageChange.destination
        ) { return nil }
        if page == .queue, pageChange == nil { return nil }
        return showsSharedSongHeader
            ? .easeInOut(duration: 0.125).delay(0.234)
            : .easeInOut(duration: 0.12)
    }
    init(artworkTransition: ArtworkTransition, initialPage: NowPlayingPage = .artwork, onDismiss: (() -> Void)? = nil,
         geometry: NowPlayingGeometry = NowPlayingGeometry(), isActive: Bool = true,
         onPresentationColorSchemeChange: ((ColorScheme) -> Void)? = nil) {
        self.artworkTransition = artworkTransition
        self.onDismiss = onDismiss
        self.onPresentationColorSchemeChange = onPresentationColorSchemeChange
        self.isActive = isActive
        _page = State(initialValue: initialPage)
        _geometryState = State(initialValue: geometry)
    }
    private struct ArtworkPreparationKey: Equatable {
        let isActive: Bool
        let isSceneActive: Bool
        let servicesID: ObjectIdentifier?
        let ids: [String]
    }

    private var artworkPreparationIDs: [String] {
        guard visualsActive else { return [] }
        return [player.currentTrack?.artworkLoadID, player.previousInOrder?.track.artworkLoadID,
                player.nextInOrder?.track.artworkLoadID].compactMap { $0 }
    }

    private var artworkPreparationKey: ArtworkPreparationKey {
        ArtworkPreparationKey(
            isActive: isActive,
            isSceneActive: scenePhase == .active,
            servicesID: services.map(ObjectIdentifier.init),
            ids: artworkPreparationIDs
        )
    }

    private var lyricsLoadKey: NowPlayingLyricsModel.LoadKey? {
        guard isActive,
              scenePhase != .background || (page == .lyrics && player.isPlaying),
              let trackID = player.presentedTrack?.id else { return nil }
        return .init(trackID: trackID, library: ObjectIdentifier(library), libraryRevision: library.contentRevision,
                     refreshRevision: lyricsModel.revision)
    }

    var body: some View {
        let lyricsLoadKey = lyricsLoadKey
        GeometryReader { geometry in
            let current = NowPlayingViewport(size: geometry.size, safeAreaInsets: geometry.safeAreaInsets)
            let viewport = current.resolved(phase: scenePhase, lastActive: lastActivePadViewport)
            stageContent(geometry: viewport)
                .frame(width: viewport.size.width, height: viewport.size.height)
                .onChange(of: scenePhase == .active ? current : nil, initial: true) { _, value in
                    guard UIDevice.current.userInterfaceIdiom == .pad, let value,
                          value.size.width > 0, value.size.height > 0 else { return }
                    lastActivePadViewport = value
                }
        }
        .coordinateSpace(.named(NowPlayingContentCoordinateSpace.name))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .environment(\.playerVisualsActive, foregroundVisualsActive)
        .environment(\.nowPlayingTrackSwipeController, trackSwipeController)
        .environment(\.lyricOptions, LyricOptions(
            language: lyricsContent.lyrics?.pronunciationLanguage,
            showsPronunciation: showsPronunciation,
            hasTranslation: lyricsContent.lyrics?.hasTranslation == true,
            toggle: {
                showsPronunciation.toggle()
                registerAppleMusicControlsActivity()
            }
        ))
        .environment(geometryState)
        .environment(progressInteraction)
        .task(id: artworkPreparationKey) {
            guard visualsActive, !artworkPreparationIDs.isEmpty else { return }
            for identity in Set(artworkPreparationIDs) { services?.artwork.prepare(identity) }
        }
        .task(id: lyricsLoadKey) {
            guard let lyricsLoadKey else { return }
            await lyricsModel.load(key: lyricsLoadKey, library: library)
        }
        .transaction {
            if !animatesPageChanges { $0.animation = nil; $0.disablesAnimations = true }
        }
        .onChange(of: accessibilityReduceMotion) { _, reduced in
            if reduced { finishPageChange() }
        }
        .onChange(of: geometryState.presentationColorScheme, initial: true) { _, scheme in
            onPresentationColorSchemeChange?(scheme)
        }
        .onChange(of: visualsActive) { _, active in
            if !active { finishPageChange() }
        }
        .onChange(of: page) { _, _ in
            showsLyricsControls = true
            isLyricsOptionsMenuPresented = false
            lyricsControlTouchCount = 0
            isPressingSingAlong = false
            trackSwipeController.cancelMotion()
        }
        .onChange(of: pageRequest) { _, request in
            guard let request else { return }
            pendingLyricsRequestTrackID = nil
            if request.page == .lyrics {
                switch lyricsAvailability {
                case .available, .failed:
                    if isActive {
                        selectPage(.lyrics)
                    } else {
                        page = .lyrics
                        showsLyricsControls = true
                    }
                case .empty:
                    if page == .lyrics {
                        if isActive {
                            selectPage(.artwork)
                        } else {
                            page = .artwork
                            showsLyricsControls = true
                        }
                    } else if !isActive {
                        page = .artwork
                        showsLyricsControls = true
                    }
                case .loading:
                    if page != .artwork {
                        if isActive {
                            selectPage(.artwork)
                        } else {
                            page = .artwork
                            showsLyricsControls = true
                        }
                    }
                    pendingLyricsRequestTrackID = player.presentedTrack?.id
                }
            } else if isActive {
                selectPage(request.page)
            } else {
                page = request.page
                showsLyricsControls = true
            }
        }
        .onChange(of: isActive) { _, active in
            if !active {
                hasSettledOpen = false
                pendingLyricsRequestTrackID = nil
                trackSwipeController.cancelMotion()
            } else if page == .lyrics, lyricsAvailability == .empty {
                page = .artwork
                showsLyricsControls = true
            }
        }
        .task(id: isActive) {
            guard isActive else {
                hasSettledOpen = false
                return
            }
            if accessibilityReduceMotion {
                hasSettledOpen = true
                return
            }
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled, isActive else { return }
            hasSettledOpen = true
        }
        .onChange(of: "\(player.presentedQueueIndex):\(player.presentedTrack?.id ?? "")", initial: true) { _, _ in
            guard let song = player.presentedTrack else {
                trackSwipeController.cancelMotion()
                return
            }
            trackSwipeController.syncTrack(song: song, queueIndex: player.presentedQueueIndex)
        }
        .onChange(of: player.presentedTrack?.id) { _, _ in
            lyricsControlTouchCount = 0
            isLyricsOptionsMenuPresented = false
            pendingLyricsRequestTrackID = nil
        }
        .onChange(of: player.presentedProgressTrackToken) { previous, current in
            if previous.shouldResetInteraction(transitioningTo: current) {
                progressInteraction.resetForTrackChange()
            }
        }
        .onChange(of: lyricsAvailability, initial: true) { _, availability in
            if availability != .loading,
               let pendingTrackID = pendingLyricsRequestTrackID,
               pendingTrackID == player.presentedTrack?.id {
                pendingLyricsRequestTrackID = nil
                if availability.canOpenPage {
                    if isActive {
                        selectPage(.lyrics)
                    } else {
                        page = .lyrics
                        showsLyricsControls = true
                    }
                }
            }
            guard page == .lyrics else { return }
            if availability == .empty {
                if isActive {
                    selectPage(.artwork)
                } else {
                    page = .artwork
                    showsLyricsControls = true
                }
            } else if availability == .failed {
                showsLyricsControls = true
            }
        }
        .onChange(of: accessibilityVoiceOverEnabled) { _, enabled in
            if enabled, page == .lyrics { showsLyricsControls = true }
        }
        .onChange(of: lyricsControlsAutoHidePolicy.isEnabled) { _, enabled in
            if !enabled, page == .lyrics { showsLyricsControls = true }
        }
        .onChange(of: player.currentTrack == nil) { _, empty in if empty { closePlayer() } }
        .onDisappear {
            finishPageChange()
            trackSwipeController.cancelMotion()
        }
    }

    private func closePlayer() {
        if let onDismiss { onDismiss() } else { dismiss() }
    }

    @ViewBuilder
    private func stageContent(geometry: NowPlayingViewport) -> some View {
        let padStage = NowPlayingPadStage(size: geometry.size)
        let columns = NowPlayingColumns(size: geometry.size)
        let portraitSize = geometry.size.width > 520
            ? CGSize(width: min(geometry.size.width, 480), height: geometry.size.height)
            : geometry.size
        let layout = padStage.map { ReferenceNowPlayingLayout(columnWidth: $0.playerColumnWidth(isSplit: $0.allowsSplit && page != .artwork), height: geometry.size.height) }
            ?? columns.map { ReferenceNowPlayingLayout(columnWidth: $0.contentWidth, height: geometry.size.height) }
            ?? ReferenceNowPlayingLayout(contentSize: portraitSize)
        let viewport = geometry.size
        let safe = geometry.safeAreaInsets
        let defaultSlotDistance = max(layout.width(278), 240)
        let triggerDistance = TrackSwipeThresholds.fullScreenTriggerDistance(viewportWidth: geometry.size.width)
        let overflow: CGFloat = textSize.isAccessibilitySize && !layout.hasSeparateControls
            ? max(0, controlsHeight - NowPlayingBottomControls.overlayHeight) : 0
        ZStack {
            PlaybackLinkedBackdrop(
                showsLyrics: page == .lyrics,
                pausesAmbientMotion: !hasSettledOpen || pageChange != nil,
                onFrameChange: { geometryState.backdropFrame = $0 }
            )
            if let song = player.currentTrack {
                playerContent(for: song, layout: layout, padStage: padStage, columns: columns,
                              lyricsBottomExtension: geometry.safeAreaInsets.bottom + ReferenceNowPlayingLayout.bottomInset,
                              screenTop: -geometry.safeAreaInsets.top - NowPlayingDismissalHandleLayout.height,
                              leadingSafeArea: geometry.safeAreaInsets.leading,
                              topSafeArea: geometry.safeAreaInsets.top,
                              bottomSafeArea: geometry.safeAreaInsets.bottom)
            } else {
                ContentUnavailableView("当前没有播放歌曲", systemImage: "music.note").foregroundStyle(.white)
            }
        }
        .contentShape(.rect)
        .background {
            rootTrackSwipeInstaller(
                safeInsets: UIEdgeInsets(top: safe.top, left: safe.leading, bottom: safe.bottom, right: safe.trailing),
                hitPolicy: {
                    var policy = resolveTrackSwipeHitPolicy(
                        viewportSize: viewport, layout: layout, padStage: padStage, columns: columns
                    )
                    policy.dismissalFrame = trackSwipeController.dismissalFrame
                    return policy
                },
                defaultSlotDistance: defaultSlotDistance,
                triggerDistance: triggerDistance
            )
        }
        .background {
            NowPlayingRotationObserver(coordinator: rotationCoordinator)
        }
        .background {
            LyricsControlsAutoHideObserver(
                onLyricsPage: padStage?.allowsSplit != true && page == .lyrics && lyricsAvailability == .available && lyricsContent.lyrics?.isTimed == true,
                controlsVisible: showsLyricsControls,
                active: visualsActive,
                voiceOver: accessibilityVoiceOverEnabled,
                touching: lyricsControlTouchCount > 0 || touchesControls || isPressingSingAlong || isLyricsOptionsMenuPresented,
                transitioning: pageChange != nil,
                generation: appleMusicControlsActivityGeneration,
                policy: lyricsControlsAutoHidePolicy,
                onAutoHide: { setAppleMusicLyricsControlsVisible(false) }
            )
        }
        .onChange(of: viewport) { old, new in
            trackSwipeController.viewportChanged(from: old, to: new)
        }
        .onChange(of: padStage?.allowsSplit == true, initial: true) { _, isSplit in
            isPadSplitStage = isSplit
            if isSplit { showsLyricsControls = true }
        }
        .environment(\.nowPlayingLayout, layout)
        .environment(\.immersiveCollectionDetailEnabled, immersiveEnabled)
        .environment(\.nowPlayingControlsOverflow, overflow)
    }

    private func resolveTrackSwipeHitPolicy(
        viewportSize: CGSize,
        layout: ReferenceNowPlayingLayout,
        padStage: NowPlayingPadStage?,
        columns: NowPlayingColumns?
    ) -> NowPlayingTrackSwipeHitPolicy {
        let titleSize = trackSwipeController.titleSize
        let measuredTop = trackSwipeController.progressTopY
        if let padStage {
            let isSplit = padStage.allowsSplit && page != .artwork
            let columnWidth = padStage.playerColumnWidth(isSplit: isSplit)
            let progressTop = measuredTop ?? (viewportSize.height * 0.68)
            if isSplit {
                let contentStart = padStage.playerColumnMinX(isSplit: true)
                let controlsMaxX = contentStart + columnWidth
                return NowPlayingTrackSwipeHitPolicy(
                    page: page,
                    mode: .padSplit(
                        controlsMinX: contentStart,
                        controlsMaxX: controlsMaxX,
                        progressTopY: progressTop,
                        sidePanelMinX: padStage.splitSidePanelMinX
                    )
                )
            }
            let minX = padStage.playerColumnMinX(isSplit: false)
            let thumbSide = padStage.portraitCompactThumbnailSide
            let thumbCenterY = 24 + thumbSide / 2
            let padHeaderFrame: CGRect? = page != .artwork
                ? CGRect(x: minX + thumbSide + 14, y: thumbCenterY - titleSize.height / 2, width: titleSize.width, height: titleSize.height)
                : nil
            return NowPlayingTrackSwipeHitPolicy(
                page: page,
                mode: .portrait(
                    contentMinX: minX,
                    contentMaxX: minX + columnWidth,
                    progressTopY: progressTop,
                    compactHeaderFrame: padHeaderFrame
                )
            )
        }
        if let columns {
            let artworkMaxX = columns.artworkMaxX
            let controlsMinX = columns.controlsMinX
            let height = trackSwipeController.landscapeHeight ?? viewportSize.height
            let header = LandscapeSongHeaderLayout(page: page, height: height, rawPoints: queueHeaderOffset.rawPoints)
            return NowPlayingTrackSwipeHitPolicy(
                page: page,
                mode: .landscapeColumns(
                    artworkMaxX: artworkMaxX,
                    controlsMinX: controlsMinX,
                    progressTopY: measuredTop ?? (LandscapePlayerRows(height: height).progressY - 21.5),
                    compactHeaderFrame: header.visibleFrame(minX: controlsMinX, size: titleSize)
                )
            )
        }
        let columnWidth = max(0, layout.contentSize.width - portraitHorizontalPadding * 2)
        let contentMinX = (viewportSize.width - columnWidth) / 2
        let contentMaxX = contentMinX + columnWidth
        let progressTop = measuredTop ?? (textSize.isAccessibilitySize
            ? (viewportSize.height - 3 - controlsHeight)
            : layout.contentY(538))
        let compactHeaderFrame = NowPlayingTrackSwipeHitPolicy.portraitHeader(
            page: page, contentMinX: contentMinX, size: titleSize,
            queue: queueHeaderOffset, layout: layout, progressTop: progressTop
        )
        return NowPlayingTrackSwipeHitPolicy(
            page: page,
            mode: .portrait(
                contentMinX: contentMinX,
                contentMaxX: contentMaxX,
                progressTopY: progressTop,
                compactHeaderFrame: compactHeaderFrame
            )
        )
    }

    private func rootTrackSwipeInstaller(
        safeInsets: UIEdgeInsets,
        hitPolicy: @escaping @MainActor () -> NowPlayingTrackSwipeHitPolicy,
        defaultSlotDistance: CGFloat,
        triggerDistance: CGFloat
    ) -> NowPlayingRootTrackSwipeInstaller {
        let controller = trackSwipeController
        return NowPlayingRootTrackSwipeInstaller(
            controller: controller,
            safeInsets: safeInsets,
            gestureRole: trackSwipeGestureRole,
            shouldReceiveTouch: { point, view in
                guard isActive, player.presentedTrack != nil else { return nil }
                return hitPolicy().target(at: point, view: view)
            },
            onStart: { translation, target in
                controller.panBegan(
                    translation: translation,
                    distance: defaultSlotDistance,
                    triggerDistance: target == .header ? nil : triggerDistance,
                    previous: player.presentedPreviousInOrder,
                    next: player.presentedNextInOrder
                )
            },
            onChange: { translation in
                guard isActive, let song = player.presentedTrack else {
                    controller.cancelMotion()
                    return
                }
                controller.syncTrack(song: song, queueIndex: player.presentedQueueIndex)
                controller.panChanged(
                    translation: translation, previous: player.presentedPreviousInOrder, next: player.presentedNextInOrder
                )
            },
            onEnd: { translation, velocity in
                guard isActive, let song = player.presentedTrack else {
                    controller.cancelMotion()
                    return
                }
                controller.syncTrack(song: song, queueIndex: player.presentedQueueIndex)
                controller.panEnded(
                    translation: translation, velocity: velocity, song: song,
                    previous: player.presentedPreviousInOrder, next: player.presentedNextInOrder,
                    reduceMotion: accessibilityReduceMotion, select: player.skip(toQueueIndex:)
                )
            },
            onCancel: {
                controller.panCancelled(reduceMotion: accessibilityReduceMotion)
            }
        )
    }

    private func padPlayerContent(
        for song: PlayerTrack,
        stage: NowPlayingPadStage,
        layout: ReferenceNowPlayingLayout,
        topSafeArea: CGFloat,
        leadingSafeArea: CGFloat,
        bottomSafeArea: CGFloat
    ) -> some View {
        let isSplit = stage.allowsSplit && page != .artwork
        let isPortraitSubpage = !stage.allowsSplit && page != .artwork
        let usesImmersiveArtwork = immersiveEnabled
        let scale = stage.controlsScale
        let columnWidth = stage.playerColumnWidth(isSplit: isSplit)
        let artworkSide = stage.artworkSide(isSplit: isSplit)
        let sideWidth = stage.sidePanelWidth()
        let columnLayout = ReferenceNowPlayingLayout(columnWidth: columnWidth, height: stage.size.height)
        let splitAnimation: Animation? = animatesPageChanges
            ? (isSplit
                ? NowPlayingPageTransition.motion.artworkCollapse.animation
                : NowPlayingPageTransition.animation)
            : nil
        let externalOutputExtraPadding: CGFloat = stage.allowsSplit && showsPadAudioOutputName
            ? (ReferenceAirPlayButton.outputLabelHeight * scale).rounded()
            : 0
        let bottomBarPadding: CGFloat = stage.allowsSplit
            ? max(bottomSafeArea + 12, (24 * scale).rounded()) + externalOutputExtraPadding
            : max(bottomSafeArea + 28, min(52, (stage.size.height * 0.036).rounded()))
        let landscapeBottomBarFootprint = (48 * scale).rounded() + bottomBarPadding
        let landscapeAvailableColumnHeight = stage.size.height - landscapeBottomBarFootprint
        let landscapeArtworkSide = min(artworkSide, max(120, landscapeAvailableColumnHeight - (220 * scale).rounded()))
        let portraitGaps = stage.portraitControlGaps
        let landscapeGaps = stage.landscapeControlGaps
        let compactThumbSide = stage.portraitCompactThumbnailSide
        let compactThumbTop: CGFloat = 24
        let compactThumbCenterY = compactThumbTop + compactThumbSide / 2
        let displayedSong = player.presentedTrack ?? song
        let showsLandscapeSingAlong = isSplit && showsSingAlongButton(for: displayedSong) && playerActions?.singAlong != nil
        let showsLandscapeLyricsOptions = isSplit && showsLyricsOptionsButton
        let hasLandscapeTopRightLyricsAccessory = showsLandscapeSingAlong || showsLandscapeLyricsOptions

        return ZStack(alignment: .bottom) {
            if !stage.allowsSplit {
                let hidesPortraitControls = hidesLyricsControls || (page == .queue && queueHeaderOffset.isReordering)
                let lyricsBottomExtension = padPortraitControlsHeight + 10
                VStack(spacing: 0) {
                    GeometryReader { proxy in
                        let minimumTop: CGFloat = 28
                        let reservedBottom: CGFloat = 86
                        let fittedCoverSide = min(artworkSide, max(0, proxy.size.height - minimumTop - reservedBottom))
                        let remainingVerticalSpace = max(0, proxy.size.height - reservedBottom - fittedCoverSide)
                        let largeTop = min(max(minimumTop, remainingVerticalSpace * 0.62), remainingVerticalSpace)
                        let targetSide: CGFloat = isPortraitSubpage ? compactThumbSide : fittedCoverSide
                        let targetCenterX: CGFloat = isPortraitSubpage ? compactThumbSide / 2 : proxy.size.width / 2
                        let targetCenterY: CGFloat = isPortraitSubpage ? compactThumbCenterY : largeTop + fittedCoverSide / 2
                        let targetCornerRadius: CGFloat = isPortraitSubpage ? 10 : 14
                        let artworkMotion: Animation? = animatesPageChanges
                            ? (isPortraitSubpage
                                ? .interpolatingSpring(mass: 1, stiffness: 484, damping: 44)
                                : .interpolatingSpring(mass: 1, stiffness: 324, damping: 36))
                            : nil
                        let playbackScale: CGFloat = isPortraitSubpage
                            ? 1
                            : (player.isPlaying ? 1 : NowPlayingPadStage.pausedArtworkScale) * padArtworkBounceScale
                        let playbackSpring: Animation? = animatesPageChanges
                            ? .interpolatingSpring(
                                mass: 1,
                                stiffness: player.isPlaying ? 180 : 153,
                                damping: player.isPlaying ? 16.4 : 22.8
                            )
                            : nil
                        let compactHeaderSlide: Animation? = animatesPageChanges
                            ? (isPortraitSubpage ? NowPlayingPageTransition.motion.titleCollapse.animation : NowPlayingPageTransition.animation)
                            : nil
                        let compactHeaderFade: Animation? = animatesPageChanges
                            ? (isPortraitSubpage ? .easeInOut(duration: 0.16).delay(0.14) : .easeInOut(duration: 0.10))
                            : nil
                        let largeInfoFade: Animation? = animatesPageChanges
                            ? (isPortraitSubpage ? .easeInOut(duration: 0.12) : .easeInOut(duration: 0.16).delay(0.14))
                            : nil

                        ZStack(alignment: .topLeading) {
                            // 1. Resident Lyrics & Queue (always mounted below compact header slot).
                            // Each resident page handles its own clipping so lyrics preserve horizontalBleed.
                            ZStack {
                                residentQueuePage(for: song, wide: true, collapseDistance: 0,
                                                  usesCompactPadHeader: true, usesVerticalSlide: false)
                                residentAppleMusicLyricsPage(for: song, wide: true,
                                                             bottomExtension: lyricsBottomExtension,
                                                             usesVerticalSlide: false,
                                                             lyricsFontScale: stage.lyricsFontScale,
                                                             allowsAutoHidingControls: true)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.top, compactThumbTop + compactThumbSide + 14)
                            .padding(.bottom, 10)
                            .overlay(alignment: .bottomLeading) {
                                if showsLyricsOptionsButton {
                                    padPortraitControlLayer(.progress, isHidden: hidesPortraitControls) {
                                        lyricsOptionsButton
                                    }
                                    .gesture(LyricsControlsTouchObserver { touchesControls = $0 })
                                    .allowsHitTesting(!hidesPortraitControls)
                                    .accessibilityHidden(hidesPortraitControls)
                                    .padding(.bottom, 14)
                                    .transition(.opacity)
                                }
                            }
                            .overlay(alignment: .bottomTrailing) {
                                if showsSingAlongButton(for: displayedSong), let singAlong = playerActions?.singAlong {
                                    padPortraitControlLayer(.progress, isHidden: hidesPortraitControls) {
                                        singAlongButton(for: displayedSong, model: singAlong)
                                    }
                                    .gesture(LyricsControlsTouchObserver { touchesControls = $0 })
                                    .allowsHitTesting(!hidesPortraitControls)
                                    .accessibilityHidden(hidesPortraitControls)
                                    .padding(.bottom, 14)
                                    .transition(.opacity)
                                }
                            }
                            .allowsHitTesting(isPortraitSubpage)
                            .accessibilityHidden(!isPortraitSubpage)

                            // 2. Compact top song-info header (slides & fades beside proportional thumbnail).
                            HStack(spacing: 12) {
                                NowPlayingTrackSwipe(song: song) { track, active in
                                    NowPlayingMarqueeText(text: track.title, isActive: active)
                                        .font(.headline.weight(.bold))
                                } artist: { track, interactive in
                                    NowPlayingArtistButton(track: track, interactive: interactive, lineHeight: 22, fontSize: 16)
                                }

                                NowPlayingSongActions(track: displayedSong)
                                    .fixedSize()
                                    .padding(.trailing, -13)
                            }
                            .frame(height: compactThumbSide)
                            .padding(.leading, compactThumbSide + 14)
                            .padding(.top, compactThumbTop)
                            .offset(y: isPortraitSubpage || accessibilityReduceMotion ? 0 : 28)
                            .animation(compactHeaderSlide, value: isPortraitSubpage)
                            .opacity(isPortraitSubpage ? 1 : 0)
                            .animation(compactHeaderFade, value: isPortraitSubpage)
                            .allowsHitTesting(isPortraitSubpage)
                            .accessibilityHidden(!isPortraitSubpage)
                            .environment(\.playerVisualsActive, foregroundVisualsActive && isPortraitSubpage)

                            // 3. Large cover song-info row (anchored cleanly above persistent controls).
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                HStack(spacing: 12) {
                                    NowPlayingTrackSwipe(song: song) { track, active in
                                        NowPlayingMarqueeText(text: track.title, isActive: active)
                                            .font(.title3.weight(.bold))
                                    } artist: { track, interactive in
                                        NowPlayingArtistButton(track: track, interactive: interactive, lineHeight: 22, fontSize: 17)
                                    }
                                    NowPlayingSongActions(track: displayedSong)
                                        .fixedSize()
                                        .padding(.trailing, -13)
                                }
                                .padding(.bottom, 18)
                            }
                            .offset(y: isPortraitSubpage && !accessibilityReduceMotion ? -36 : 0)
                            .animation(compactHeaderSlide, value: isPortraitSubpage)
                            .opacity(isPortraitSubpage ? 0 : 1)
                            .animation(largeInfoFade, value: isPortraitSubpage)
                            .allowsHitTesting(!isPortraitSubpage)
                            .accessibilityHidden(isPortraitSubpage)
                            .environment(\.playerVisualsActive, foregroundVisualsActive && !isPortraitSubpage)

                            // 4. Artwork layer.
                            if usesImmersiveArtwork {
                                Button {
                                    selectPage(.artwork)
                                } label: {
                                    NowPlayingPortraitArtwork(
                                        song: song,
                                        isArtworkPage: false,
                                        decodeSize: CGSize(width: compactThumbSide, height: compactThumbSide),
                                        cornerRadius: 10,
                                        fillsFrame: false,
                                        showsShadow: false
                                    )
                                    .frame(width: compactThumbSide, height: compactThumbSide)
                                    .modifier(artworkTransition)
                                    .environment(\.playerArtworkTransitionTargetVisible, isPortraitSubpage && pageChange == nil)
                                }
                                .buttonStyle(PadThumbnailButtonStyle(reducesMotion: accessibilityReduceMotion))
                                .accessibilityLabel(playerText("返回封面"))
                                .position(x: compactThumbSide / 2, y: compactThumbCenterY)
                                .offset(y: isPortraitSubpage || accessibilityReduceMotion ? 0 : 48)
                                .animation(compactHeaderSlide, value: isPortraitSubpage)
                                .opacity(isPortraitSubpage ? 1 : 0)
                                .animation(compactHeaderFade, value: isPortraitSubpage)
                                .allowsHitTesting(isPortraitSubpage)
                                .accessibilityHidden(!isPortraitSubpage)
                            } else {
                                NowPlayingPortraitArtwork(
                                    song: song,
                                    isArtworkPage: !isPortraitSubpage,
                                    decodeSize: CGSize(width: max(fittedCoverSide, 1), height: max(fittedCoverSide, 1)),
                                    cornerRadius: targetCornerRadius,
                                    fillsFrame: false,
                                    showsShadow: !isPortraitSubpage
                                )
                                .frame(width: targetSide, height: targetSide)
                                .scaleEffect(playbackScale)
                                .animation(playbackSpring, value: player.isPlaying)
                                .modifier(artworkTransition)
                                .environment(\.playerArtworkTransitionTargetVisible, pageChange == nil)
                                .position(x: targetCenterX, y: targetCenterY)
                                .animation(artworkMotion, value: isPortraitSubpage)
                                .allowsHitTesting(false)

                                if isPortraitSubpage {
                                    Button {
                                        selectPage(.artwork)
                                    } label: {
                                        Color.clear.frame(width: compactThumbSide, height: compactThumbSide)
                                            .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(playerText("返回封面"))
                                    .position(x: compactThumbSide / 2, y: compactThumbCenterY)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(width: columnWidth)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.nowPlayingLayout, columnLayout)

                    // Bottom controls — transport strictly centered between progress and volume,
                    // auto-hiding on timed lyrics and queue reorder just like iPhone portrait.
                    VStack(spacing: 0) {
                        VStack(spacing: 0) {
                            padPortraitControlLayer(.progress, isHidden: hidesPortraitControls) {
                                NowPlayingProgressControl(song: displayedSong)
                            }
                            .padding(.bottom, portraitGaps.afterProgress)

                            padPortraitControlLayer(.transport, isHidden: hidesPortraitControls) {
                                NowPlayingPadTransportControls()
                            }
                            .padding(.bottom, portraitGaps.afterTransport)

                            padPortraitControlLayer(.volume, isHidden: hidesPortraitControls) {
                                NowPlayingVolumeControl(isInterfaceHidden: hidesPortraitControls)
                                    .frame(height: 40)
                            }
                            .padding(.bottom, portraitGaps.afterVolume)
                        }
                        .frame(width: columnWidth)
                        .environment(\.nowPlayingLayout, columnLayout)

                        padPortraitControlLayer(.pageSelector, isHidden: hidesPortraitControls) {
                            NowPlayingPadBottomBar(
                                page: page,
                                usesCornerLayout: false,
                                columnWidth: columnWidth,
                                splitTotalWidth: stage.splitTotalWidth,
                                onPageTap: { selectPage(page == $0 ? .artwork : $0) },
                                hasLyrics: lyricsAvailability.canOpenPage,
                                onOutputNameVisibilityChange: { showsPadAudioOutputName = $0 }
                            )
                            .padding(.bottom, bottomBarPadding)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if height > 0, abs(padPortraitControlsHeight - height) > 0.5 {
                            padPortraitControlsHeight = height
                        }
                    }
                    .modifier(LyricsControlSurfaceHitShield(isActive: (page == .lyrics || page == .queue) && !hidesPortraitControls))
                    .gesture(LyricsControlsTouchObserver { touchesControls = $0 })
                    .allowsHitTesting(!hidesPortraitControls)
                    .accessibilityHidden(hidesPortraitControls)
                    .zIndex(1)
                }
            } else {
                let sidePanelLayout = ReferenceNowPlayingLayout(columnWidth: sideWidth, height: stage.size.height)
                // Always reserve constant trailing gutter on landscape split lyrics so page switches
                // and async sing-along availability probes never resize the table or trigger reloadData().
                let lyricsTrailingClearance: CGFloat = (52 * scale).rounded()
                ZStack(alignment: .leading) {
                    // Right split panel extends full height to screen bottom; content fades naturally near bottom-right controls.
                    ZStack {
                        residentQueuePage(for: song, wide: true, collapseDistance: 0,
                                          usesCompactPadHeader: true, usesVerticalSlide: false,
                                          extraBottomInset: landscapeBottomBarFootprint)
                            .padding(.top, usesImmersiveArtwork ? 28 : 34)
                        residentAppleMusicLyricsPage(for: song, wide: true,
                                                     bottomExtension: landscapeBottomBarFootprint,
                                                     usesVerticalSlide: false,
                                                     lyricsFontScale: stage.lyricsFontScale,
                                                     allowsAutoHidingControls: false)
                            .padding(.top, usesImmersiveArtwork ? 28 : 34)
                            .padding(.trailing, lyricsTrailingClearance)
                    }
                    .frame(width: sideWidth)
                    .frame(maxHeight: .infinity)
                    .offset(x: stage.splitSidePanelMinX)
                    .allowsHitTesting(isSplit)
                    .accessibilityHidden(!isSplit)
                    .environment(\.nowPlayingLayout, sidePanelLayout)

                    // Left/center player column glides horizontally without resizing controls or artwork.
                    VStack(spacing: 0) {
                        if usesImmersiveArtwork {
                            Spacer(minLength: 0)
                        } else {
                            Spacer(minLength: (20 * scale).rounded())
                            NowPlayingPortraitArtwork(
                                song: song,
                                isArtworkPage: true,
                                decodeSize: CGSize(width: max(landscapeArtworkSide, 1), height: max(landscapeArtworkSide, 1)),
                                cornerRadius: (14 * scale).rounded(),
                                fillsFrame: false,
                                showsShadow: true
                            )
                            .frame(width: landscapeArtworkSide, height: landscapeArtworkSide)
                            .scaleEffect((player.isPlaying ? 1 : NowPlayingPadStage.pausedArtworkScale) * padArtworkBounceScale)
                            .animation(animatesPageChanges ? .smooth(duration: 0.48) : nil, value: player.isPlaying)
                            .modifier(artworkTransition)
                            .environment(\.playerArtworkTransitionTargetVisible, true)
                            .padding(.bottom, (14 * scale).rounded())
                        }

                        HStack(spacing: (12 * scale).rounded()) {
                            NowPlayingTrackSwipe(song: song) { track, active in
                                NowPlayingMarqueeText(text: track.title, isActive: active)
                                    .font(.system(size: (20 * scale).rounded(), weight: .bold))
                            } artist: { track, interactive in
                                NowPlayingArtistButton(track: track, interactive: interactive,
                                                       lineHeight: (22 * scale).rounded(),
                                                       fontSize: (17 * scale).rounded(),
                                                       fontSizeIsScaled: scale > 1.01)
                            }
                            NowPlayingSongActions(track: displayedSong)
                                .fixedSize()
                                .padding(.trailing, -13 * scale)
                        }
                        .padding(.bottom, (10 * scale).rounded())

                        NowPlayingProgressControl(song: displayedSong)
                            .padding(.bottom, landscapeGaps.afterProgress)

                        NowPlayingPadTransportControls()
                            .padding(.bottom, landscapeGaps.afterTransport)

                        NowPlayingVolumeControl(isInterfaceHidden: false)
                            .frame(height: (40 * scale).rounded())
                    }
                    .padding(.bottom, landscapeBottomBarFootprint + (4 * scale).rounded())
                    .frame(width: columnWidth)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .environment(\.nowPlayingLayout, columnLayout)
                    .offset(x: stage.playerColumnMinX(isSplit: isSplit))
                    .animation(splitAnimation, value: isSplit)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .overlay(alignment: .topTrailing) {
                    if hasLandscapeTopRightLyricsAccessory {
                        Group {
                            if showsLandscapeSingAlong, let singAlong = playerActions?.singAlong {
                                NowPlayingSingAlongButton(
                                    model: singAlong,
                                    track: displayedSong,
                                    expansionAlignment: .topTrailing,
                                    belowSpacing: (12 * scale).rounded(),
                                    onPressingChange: { isPressingSingAlong = $0 },
                                    onInteraction: { registerAppleMusicControlsActivity() }
                                ) {
                                    if showsLandscapeLyricsOptions {
                                        lyricsOptionsButton
                                    }
                                }
                            } else if showsLandscapeLyricsOptions {
                                lyricsOptionsButton
                            }
                        }
                        .padding(.top, max(topSafeArea + 18, (stage.size.height * 0.085).rounded()))
                        .padding(.trailing, stage.splitTrailingMargin)
                        .transition(.opacity)
                    }
                }

                // Floating corner bottom bar aligns flush with split left/right outer edges.
                NowPlayingPadBottomBar(
                    page: page,
                    usesCornerLayout: true,
                    columnWidth: columnWidth,
                    splitTotalWidth: stage.splitTotalWidth,
                    onPageTap: { selectPage(page == $0 ? .artwork : $0) },
                    hasLyrics: lyricsAvailability.canOpenPage,
                    onOutputNameVisibilityChange: { showsPadAudioOutputName = $0 }
                )
                .padding(.bottom, bottomBarPadding)
                .frame(maxWidth: .infinity)
                .modifier(LyricsControlSurfaceHitShield(isActive: isSplit))
            }
        }
        .environment(\.nowPlayingControlScale, scale)
        .background {
            if usesImmersiveArtwork {
                padImmersiveArtworkBackdrop(
                    for: song,
                    stage: stage,
                    isSplit: isSplit,
                    isPortraitSubpage: isPortraitSubpage,
                    topSafeArea: topSafeArea,
                    leadingSafeArea: leadingSafeArea,
                    bottomSafeArea: bottomSafeArea
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            padDismissalHandle
        }
        .onChange(of: player.isPlaying) { _, playing in
            if playing && foregroundVisualsActive && !accessibilityReduceMotion {
                padBounceGeneration += 1
            }
        }
        .task(id: ArtworkBounceRequest(generation: padBounceGeneration,
                                       isActive: foregroundVisualsActive && player.isPlaying && !accessibilityReduceMotion)) {
            guard padBounceGeneration > padHandledBounceGeneration else { padArtworkBounceScale = 1; return }
            padHandledBounceGeneration = padBounceGeneration
            await animatePadArtworkBounce()
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func animatePadArtworkBounce() async {
        padArtworkBounceScale = 1
        guard foregroundVisualsActive && player.isPlaying && !accessibilityReduceMotion else { return }

        await Task.yield()
        guard !Task.isCancelled else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            withAnimation(.easeOut(duration: 0.17), completionCriteria: .removed) {
                padArtworkBounceScale = 1.045
            } completion: {
                continuation.resume()
            }
        }
        guard !Task.isCancelled else { return }
        withAnimation(.spring(duration: 0.42, bounce: 0.24)) {
            padArtworkBounceScale = 1
        }
    }

    private func padImmersiveArtworkBackdrop(
        for song: PlayerTrack,
        stage: NowPlayingPadStage,
        isSplit: Bool,
        isPortraitSubpage: Bool,
        topSafeArea: CGFloat,
        leadingSafeArea: CGFloat,
        bottomSafeArea: CGFloat
    ) -> some View {
        let safeTop = max(0, topSafeArea)
        let safeLeading = max(0, leadingSafeArea)
        let safeBottom = max(0, bottomSafeArea)
        let fullDecodeSide = max(stage.size.width + safeLeading * 2, stage.size.height + safeTop + safeBottom)
        let bleedWidth = stage.immersiveLeftBleedWidth(leadingSafeArea: safeLeading)

        let width: CGFloat = (stage.allowsSplit && isSplit)
            ? bleedWidth
            : (stage.allowsSplit ? stage.size.width + safeLeading * 2 : stage.size.width)
        let height: CGFloat = (stage.allowsSplit && isSplit)
            ? (stage.size.height + safeTop + safeBottom)
            : (stage.size.height + safeTop) * (stage.allowsSplit ? 0.78 : 0.72)
        let offsetX: CGFloat = stage.allowsSplit ? -safeLeading : 0
        let offsetY: CGFloat = -safeTop
        let trailingFade: Double = (stage.allowsSplit && isSplit) ? 0.30 : 0
        let backdropOpacity: Double = isPortraitSubpage ? 0 : 1
        let splitMorphAnimation: Animation? = animatesPageChanges
            ? (isSplit
                ? NowPlayingPageTransition.motion.artworkCollapse.animation
                : NowPlayingPageTransition.animation)
            : nil
        let portraitSpatialAnimation: Animation? = animatesPageChanges
            ? (isPortraitSubpage ? NowPlayingPageTransition.motion.artworkCollapse.animation : NowPlayingPageTransition.animation)
            : nil
        let portraitOpacityAnimation: Animation? = animatesPageChanges
            ? (isPortraitSubpage ? .easeOut(duration: 0.22) : .easeInOut(duration: 0.28).delay(0.05))
            : nil

        return ZStack(alignment: .topLeading) {
            Color.clear
            NowPlayingPortraitArtwork(
                song: song,
                isArtworkPage: true,
                decodeSize: CGSize(width: fullDecodeSide, height: fullDecodeSide),
                cornerRadius: 0,
                fillsFrame: true,
                showsShadow: false,
                bottomFadeStrength: 1,
                appliesBottomFadeMask: true,
                horizontalFade: .init(leadingFraction: 0, trailingFraction: trailingFade)
            )
            .frame(width: width, height: height)
            .scaleEffect(isPortraitSubpage && !accessibilityReduceMotion ? 1.035 : 1, anchor: .top)
            .animation(portraitSpatialAnimation, value: isPortraitSubpage)
            .opacity(backdropOpacity)
            .animation(portraitOpacityAnimation, value: isPortraitSubpage)
            .offset(x: offsetX, y: offsetY)
            .animation(splitMorphAnimation, value: isSplit)
            .modifier(artworkTransition)
            .environment(\.playerArtworkTransitionTargetVisible, false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func playerContent(for song: PlayerTrack, layout: ReferenceNowPlayingLayout, padStage: NowPlayingPadStage?, columns: NowPlayingColumns?,
                               lyricsBottomExtension: CGFloat, screenTop: CGFloat,
                               leadingSafeArea: CGFloat, topSafeArea: CGFloat, bottomSafeArea: CGFloat) -> some View {
        let controlsLayout = columns.map { ReferenceNowPlayingLayout(columnWidth: $0.controlsWidth, height: layout.contentSize.height) }
            ?? layout
        if let padStage {
            padPlayerContent(for: song, stage: padStage, layout: layout,
                             topSafeArea: topSafeArea, leadingSafeArea: leadingSafeArea, bottomSafeArea: bottomSafeArea)
        } else {
            // Keep the page views mounted while the system animates the new size proposal.
            GeometryReader { proxy in
                let wide = columns != nil
                let rows = LandscapePlayerRows(height: proxy.size.height)
                let stageLayout = PhonePlayerStageLayout(
                    viewportSize: proxy.size,
                    layout: layout,
                    columns: columns
                )
                let rotationAnimation = rotationCoordinator.geometryAnimation(reducesMotion: !animatesPageChanges)
                let landscapeArtwork = columns.map {
                    NowPlayingLandscapeArtworkLayout.resolve(
                        immersiveEnabled: immersiveEnabled, isPlaying: player.isPlaying,
                        columns: $0, viewportHeight: rows.height,
                        leadingSafeArea: leadingSafeArea, topSafeArea: topSafeArea
                    )
                }
                rotatingPlayer(for: song, layout: controlsLayout, stageLayout: stageLayout,
                               columns: columns, rows: rows,
                               landscapeArtwork: landscapeArtwork, lyricsBottomExtension: lyricsBottomExtension,
                               screenTop: screenTop, rotationAnimation: rotationAnimation)
                    .overlay(alignment: .top) {
                        dismissalHandle(layout: layout)
                            .padding(.top, stageLayout.dismissalTop)
                            .animation(rotationAnimation, value: wide)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .environment(\.nowPlayingRotationAnimation, rotationAnimation)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        if wide { trackSwipeController.landscapeHeight = $0 }
                    }
            }
            .ignoresSafeArea(.container, edges: columns == nil ? [] : .bottom)
        }
    }

    private func playerControls(for song: PlayerTrack, rows: LandscapePlayerRows?) -> some View {
        let wide = rows != nil
        let displayedSong = player.presentedTrack ?? song
        let hidesControls = hidesLyricsControls || (!wide && page == .queue && queueHeaderOffset.isReordering)
        return NowPlayingBottomControls(
            song: song, page: page, onPageTap: { selectPage(page == $0 ? .artwork : $0) },
            hasLyrics: lyricsAvailability.canOpenPage,
            showsLyricsOptions: !wide && textSize.isAccessibilitySize && showsLyricsOptionsButton,
            singAlong: PhoneSingAlongPlacement(wide: wide, accessibilitySize: textSize.isAccessibilitySize) == .stacked
                && showsSingAlongButton(for: displayedSong)
                ? playerActions?.singAlong : nil,
            onSingAlongPressingChange: { isPressingSingAlong = $0 },
            onSingAlongInteraction: { registerAppleMusicControlsActivity() },
            showsTranslation: showsLyricsTranslation,
            onToggleTranslation: toggleLyricsTranslation,
            onLyricsOptionsMenuVisibilityChange: { isLyricsOptionsMenuPresented = $0 },
            isInterfaceHidden: hidesControls, landscapeRows: rows, isPageChange: pageChange != nil
        )
        .modifier(LyricsControlSurfaceHitShield(isActive: !wide && (page == .lyrics || page == .queue)))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !wide { controlsHeight = $0 } }
        .gesture(LyricsControlsTouchObserver { touchesControls = $0 })
        .allowsHitTesting(!hidesControls)
        .accessibilityHidden(hidesControls)
    }

    private var lyricsOptionsButton: some View {
        NowPlayingLyricsOptionsButton(
            showsTranslation: showsLyricsTranslation,
            onToggleTranslation: toggleLyricsTranslation,
            onMenuVisibilityChange: { isLyricsOptionsMenuPresented = $0 }
        )
    }

    private func lyricsOptionsOverlay(layout: ReferenceNowPlayingLayout, rows: LandscapePlayerRows?) -> some View {
        let inset = rows == nil ? portraitHorizontalPadding : 0
        let hidesControls = hidesLyricsControls || (page == .queue && queueHeaderOffset.isReordering)
        return GeometryReader { _ in
            lyricsOptionsButton
                .transformEnvironment(\.playerVisualsActive) {
                    if hidesControls { $0 = false }
                }
            .offset(
                y: hidesControls
                    ? NowPlayingInterfaceTransition.hiddenOffset(for: .progress) * layout.verticalScale
                    : 0
            )
            .animation(
                NowPlayingInterfaceTransition.controlAnimation(
                    for: .progress,
                    isVisible: !hidesControls,
                    reducesMotion: accessibilityReduceMotion
                ),
                value: hidesControls
            )
            .animation(
                NowPlayingInterfaceTransition.controlOpacityAnimation(
                    isVisible: !hidesControls,
                    reducesMotion: accessibilityReduceMotion
                )
            ) {
                $0.opacity(hidesControls ? 0 : 1)
            }
            .padding(3)
            .gesture(LyricsControlsTouchObserver { touchesControls = $0 })
            .position(x: rows == nil ? 19 : ReferenceNowPlayingLayout.selectorEdgeCenter, y: rows?.volumeY ?? layout.pageY(506))
            .animation(
                rotationCoordinator.geometryAnimation(reducesMotion: !animatesPageChanges),
                value: rows != nil
            )
        }
        .padding(.horizontal, inset)
        .modifier(NowPlayingPagePresentation(
            isVisible: page == .lyrics, page: .lyrics, selectedPage: page, change: pageChange,
            animates: animatesPageChanges, isLyricsAccessory: true, phoneLandscape: rows != nil
        ))
        .padding(.horizontal, -inset)
        .frame(height: rows?.contentBottom)
        .geometryGroup()
        .allowsHitTesting(showsLyricsOptionsButton && !hidesControls)
        .accessibilityHidden(!showsLyricsOptionsButton || hidesControls)
    }

    private func singAlongOverlay(for song: PlayerTrack, model: PlayerSingAlong, layout: ReferenceNowPlayingLayout,
                                  rows: LandscapePlayerRows?) -> some View {
        let inset = rows == nil ? portraitHorizontalPadding : 0
        let hidesControls = hidesLyricsControls || (page == .queue && queueHeaderOffset.isReordering)
        let isShown = page == .lyrics && !hidesControls
        return GeometryReader { proxy in
            NowPlayingSingAlongButton(model: model, track: song, onPressingChange: { isPressingSingAlong = $0 }) {
                registerAppleMusicControlsActivity()
            }
            .transformEnvironment(\.playerVisualsActive) {
                if hidesControls { $0 = false }
            }
            .offset(
                y: hidesControls
                    ? NowPlayingInterfaceTransition.hiddenOffset(for: .progress) * layout.verticalScale
                    : 0
            )
            .animation(
                NowPlayingInterfaceTransition.controlAnimation(
                    for: .progress,
                    isVisible: !hidesControls,
                    reducesMotion: accessibilityReduceMotion
                ),
                value: hidesControls
            )
            .animation(
                NowPlayingInterfaceTransition.controlOpacityAnimation(
                    isVisible: !hidesControls,
                    reducesMotion: accessibilityReduceMotion
                )
            ) {
                $0.opacity(hidesControls ? 0 : 1)
            }
            .padding(3)
            .position(x: proxy.size.width - (rows == nil ? 19 : ReferenceNowPlayingLayout.selectorEdgeCenter),
                      y: rows?.volumeY ?? layout.pageY(506))
            .animation(rotationCoordinator.geometryAnimation(reducesMotion: !animatesPageChanges), value: rows != nil)
        }
        .padding(.horizontal, inset)
        .modifier(NowPlayingPagePresentation(
            isVisible: page == .lyrics, page: .lyrics, selectedPage: page, change: pageChange,
            animates: animatesPageChanges, isLyricsAccessory: true, phoneLandscape: rows != nil
        ))
        .padding(.horizontal, -inset)
        .frame(height: rows?.contentBottom)
        .geometryGroup()
        .allowsHitTesting(isShown)
        .accessibilityHidden(!isShown)
    }

    private var hasLyricsOptions: Bool {
        lyricsContent.lyrics?.hasTranslation == true || lyricsContent.lyrics?.pronunciationLanguage != nil
    }

    private var showsLyricsOptionsButton: Bool {
        page == .lyrics && hasLyricsOptions
    }

    private func showsSingAlongButton(for song: PlayerTrack) -> Bool {
        guard page == .lyrics,
              let singAlong = playerActions?.singAlong else { return false }
        return singAlong.canPresent(for: song)
    }

    private func singAlongButton(
        for song: PlayerTrack,
        model: PlayerSingAlong,
        expansionAlignment: Alignment = .bottomTrailing
    ) -> some View {
        NowPlayingSingAlongButton(
            model: model,
            track: song,
            expansionAlignment: expansionAlignment,
            onPressingChange: { isPressingSingAlong = $0 }
        ) {
            registerAppleMusicControlsActivity()
        }
    }

    private func toggleLyricsTranslation() {
        showsLyricsTranslation.toggle()
        registerAppleMusicControlsActivity()
    }

    private var lyricsAvailability: NowPlayingLyricsModel.Availability {
        lyricsModel.availability(for: player.presentedTrack?.id)
    }

    private var lyricsContent: NowPlayingLyricsContent {
        NowPlayingLyricsContent(availability: lyricsAvailability,
                                lyrics: lyricsModel.lyrics, error: lyricsModel.error)
    }

    private func selectPage(_ destination: NowPlayingPage) {
        pendingLyricsRequestTrackID = nil
        guard destination != page,
              destination != .lyrics || lyricsAvailability.canOpenPage else { return }
        finishPageMeasurement()
        pagePerformanceInterval = services?.diagnostics?.begin("PlayerPageSwitch", animation: true)
        let request = NowPlayingPageChange(
            source: page, destination: destination,
            stationaryArtworkPage: NowPlayingPageChange.resolveStationaryArtworkPage(
                from: page, to: destination,
                queueArtworkOffscreen: queueHeaderOffset.isArtworkOffscreen
            )
        )
        let animation = animatesPageChanges
            ? NowPlayingPageTransition.selectionAnimation(from: page, to: destination) : nil
        if page == .lyrics && destination == .queue {
            queueHeaderOffset.queue?.preparePageTransition(returningToQueue: true)
        }
        withAnimation(animation, completionCriteria: .removed) {
            if request.matchesQueueAndArtwork {
                queueHeaderOffset.queue?.preparePageTransition(returningToQueue: destination == .queue)
            }
            pageChange = request
            page = destination
            showsLyricsControls = true
        } completion: {
            guard pageChange?.id == request.id else { return }
            finishPageChange()
        }
    }

    private func finishPageChange() {
        if pageChange != nil {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { pageChange = nil }
        }
        finishPageMeasurement()
    }

    private var titleSpatialAnimation: Animation? {
        guard animatesPageChanges else { return nil }
        return pageChange?.source == .artwork
            ? NowPlayingPageTransition.motion.titleCollapse.animation
            : NowPlayingPageTransition.animation
    }

    private func padPortraitControlLayer<Content: View>(
        _ layer: NowPlayingInterfaceTransition.ControlLayer,
        isHidden: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .transformEnvironment(\.playerVisualsActive) {
                if layer == .progress && isHidden { $0 = false }
            }
            .offset(y: isHidden ? NowPlayingInterfaceTransition.hiddenOffset(for: layer) : 0)
            .animation(
                NowPlayingInterfaceTransition.controlAnimation(
                    for: layer,
                    isVisible: !isHidden,
                    reducesMotion: accessibilityReduceMotion
                ),
                value: isHidden
            )
            .animation(
                NowPlayingInterfaceTransition.controlOpacityAnimation(
                    isVisible: !isHidden,
                    reducesMotion: accessibilityReduceMotion
                )
            ) {
                $0.opacity(layer == .volume || !isHidden ? 1 : 0)
            }
    }

    private var hidesLyricsControls: Bool {
        !isPadSplitStage && page == .lyrics && lyricsContent.lyrics?.isTimed != false && !showsLyricsControls
    }

    private var usesAutoHidingAppleMusicInterface: Bool {
        !isPadSplitStage && page == .lyrics && lyricsContent.lyrics?.isTimed == true
    }

    private var padDismissalHandle: some View {
        Button(action: closePlayer) {
            Capsule()
                .fill(.white.opacity(NowPlayingVisualHierarchy.grabberOpacity))
                .blendMode(.plusLighter)
                .frame(width: NowPlayingPadStage.dismissalHandleWidth, height: 4)
                .padding(.top, 12)
                .frame(width: 84, height: 28, alignment: .top)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("收起播放器")
        .accessibilityHint("返回上一页")
        .accessibilityIdentifier("player.dismiss")
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(NowPlayingContentCoordinateSpace.name))
        } action: { trackSwipeController.dismissalFrame = $0 }
    }

    private func dismissalHandle(layout: ReferenceNowPlayingLayout) -> some View {
        Button(action: closePlayer) {
            Capsule()
                .fill(.white.opacity(NowPlayingVisualHierarchy.grabberOpacity))
                .blendMode(.plusLighter)
                .frame(width: layout.width(60), height: NowPlayingDismissalHandleLayout.capsuleHeight)
                .padding(.top, NowPlayingDismissalHandleLayout.capsuleTop(in: layout))
                .frame(width: 76, height: NowPlayingDismissalHandleLayout.touchHeight, alignment: .top)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("收起播放器")
        .accessibilityHint("返回上一页")
        .accessibilityIdentifier("player.dismiss")
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(NowPlayingContentCoordinateSpace.name))
        } action: { trackSwipeController.dismissalFrame = $0 }
    }

    private func rotatingPlayer(
        for song: PlayerTrack, layout: ReferenceNowPlayingLayout, stageLayout: PhonePlayerStageLayout,
        columns: NowPlayingColumns?, rows: LandscapePlayerRows,
        landscapeArtwork: NowPlayingLandscapeArtworkLayout?,
        lyricsBottomExtension: CGFloat, screenTop: CGFloat,
        rotationAnimation: Animation?
    ) -> some View {
        let wide = stageLayout.isLandscape
        let phoneLandscape = wide && UIDevice.current.userInterfaceIdiom == .phone
        let artworkDetailsFade = NowPlayingRotationTransition.artworkHeaderOpacityAnimation(
            isShowing: !wide,
            reducesMotion: !animatesPageChanges
        )
        let header = columns.map { _ in
            LandscapeSongHeaderLayout(page: page, height: rows.height, rawPoints: queueHeaderOffset.rawPoints)
        }
        return ZStack(alignment: .topLeading) {
            residentQueuePage(for: song, wide: wide, collapseDistance: header?.collapseDistance ?? 0,
                              phoneLandscape: phoneLandscape)
                .geometryGroup()
                .frame(width: stageLayout.queueFrame.width, height: stageLayout.queueFrame.height, alignment: .top)
                .offset(x: stageLayout.queueFrame.minX, y: stageLayout.queueFrame.minY)
                .animation(rotationAnimation, value: wide)
                .zIndex(page == .queue && queueHeaderOffset.hasLiftedRow ? 1 : 0)

            residentAppleMusicLyricsPage(for: song, wide: wide,
                                         bottomExtension: wide ? rows.bottomInset : lyricsBottomExtension,
                                         phoneLandscape: phoneLandscape)
                .geometryGroup()
                .frame(width: stageLayout.lyricsFrame.width, height: stageLayout.lyricsFrame.height, alignment: .top)
                .offset(x: stageLayout.lyricsFrame.minX, y: stageLayout.lyricsFrame.minY)
                .animation(rotationAnimation, value: wide)

            QueueLinkedArtwork(
                song: song, page: page, pageChange: pageChange, offset: queueHeaderOffset,
                artworkPageFrame: artworkPageFrame, screenTop: screenTop,
                portraitOrigin: stageLayout.portraitOrigin,
                portraitBottomInset: stageLayout.portraitBottomInset,
                reducesMotion: accessibilityReduceMotion, animatesPageChanges: animatesPageChanges,
                artworkTransition: artworkTransition, landscape: landscapeArtwork,
                returnToArtwork: { selectPage(.artwork) }
            )

            transientArtworkPageContent(for: song, isHiddenByLandscape: wide)
                .frame(width: stageLayout.artworkDetailsFrame.width, height: stageLayout.artworkDetailsFrame.height)
                .padding(.horizontal, portraitHorizontalPadding)
                .clipped()
                .padding(.horizontal, -portraitHorizontalPadding)
                .offset(x: stageLayout.artworkDetailsFrame.minX, y: stageLayout.artworkDetailsFrame.minY)
                .opacity(wide ? 0 : 1)
                .animation(artworkDetailsFade, value: wide)
                .allowsHitTesting(!wide && page == .artwork)
                .accessibilityHidden(wide || page != .artwork)

            sharedSongHeader(for: song, landscape: header, stageLayout: stageLayout,
                             rotationAnimation: rotationAnimation)
                .frame(width: stageLayout.columnWidth)
                .offset(x: stageLayout.columnMinX)
                .animation(rotationAnimation, value: wide)
        }
        .frame(width: stageLayout.viewportSize.width, height: stageLayout.viewportSize.height, alignment: .topLeading)
        .background(alignment: .topLeading) {
            if !wide {
                NowPlayingArtworkFrameMeasurement(screenTop: screenTop, onFrameChange: recordArtworkPageFrame)
                    .frame(width: stageLayout.artworkDetailsFrame.width, height: stageLayout.artworkDetailsFrame.height)
                    .coordinateSpace(name: NowPlayingPortraitCoordinateSpace.name)
                    .offset(x: stageLayout.artworkDetailsFrame.minX, y: stageLayout.artworkDetailsFrame.minY)
                    .environment(\.playerVisualsActive, foregroundVisualsActive && page == .artwork)
            }
        }
        .overlay(alignment: .bottomLeading) {
            playerControls(for: song, rows: wide ? rows : nil)
                .geometryGroup()
                .frame(width: stageLayout.columnWidth)
                .offset(x: stageLayout.columnMinX, y: -stageLayout.controlsBottomOffset)
                .animation(rotationAnimation, value: wide)
        }
        .overlay(alignment: .topLeading) {
            if phoneLandscape || !wide {
                if (wide || !textSize.isAccessibilitySize) && hasLyricsOptions {
                    lyricsOptionsOverlay(layout: layout, rows: wide ? rows : nil)
                        .frame(width: stageLayout.lyricsOptionsFrame.width, height: stageLayout.lyricsOptionsFrame.height, alignment: .top)
                        .offset(x: stageLayout.lyricsOptionsFrame.minX, y: stageLayout.lyricsOptionsFrame.minY)
                        .animation(rotationAnimation, value: wide)
                }
                let displayedSong = player.presentedTrack ?? song
                if PhoneSingAlongPlacement(wide: wide, accessibilitySize: textSize.isAccessibilitySize) == .overlay,
                   let singAlong = playerActions?.singAlong,
                   singAlong.canPresent(for: displayedSong) {
                    singAlongOverlay(for: displayedSong, model: singAlong, layout: layout, rows: wide ? rows : nil)
                        .frame(width: stageLayout.lyricsOptionsFrame.width, height: stageLayout.lyricsOptionsFrame.height, alignment: .top)
                        .offset(x: stageLayout.lyricsOptionsFrame.minX, y: stageLayout.lyricsOptionsFrame.minY)
                        .animation(rotationAnimation, value: wide)
                        .transition(.opacity)
                }
            } else if !hidesLyricsControls {
                let displayedSong = player.presentedTrack ?? song
                if showsLyricsOptionsButton {
                    lyricsOptionsButton
                        .position(x: 22, y: rows.contentBottom - 22)
                        .offset(x: stageLayout.columnMinX)
                        .transition(.opacity)
                }
                if showsSingAlongButton(for: displayedSong), let singAlong = playerActions?.singAlong {
                    singAlongButton(for: displayedSong, model: singAlong)
                        .position(x: stageLayout.columnWidth - 22, y: rows.contentBottom - 22)
                        .offset(x: stageLayout.columnMinX)
                        .transition(.opacity)
                }
            }
        }
        .environment(\.nowPlayingLayout, layout)
    }

    private func sharedSongHeader(
        for song: PlayerTrack,
        landscape: LandscapeSongHeaderLayout?,
        stageLayout: PhonePlayerStageLayout,
        rotationAnimation: Animation?
    ) -> some View {
        let wide = landscape != nil
        let rotationOpacityAnimation = NowPlayingRotationTransition.artworkHeaderOpacityAnimation(
            isShowing: wide,
            reducesMotion: !animatesPageChanges
        )
        let opacity = landscape?.opacity ?? (showsSharedSongHeader ? 1 : 0)
        let fadingOut = pageChange?.destination == .artwork
            && (pageChange?.source == .lyrics
                || (pageChange?.source == .queue && !queueHeaderOffset.isArtworkOffscreen))
        let artworkTapAction: (() -> Void)? = { selectPage(.artwork) }
        return NowPlayingSongHeader(
            song: song, artworkNamespace: pageArtworkNamespace, usesReferenceLayout: !wide,
            usesArtworkTransition: false, showsArtwork: false, onArtworkTap: artworkTapAction,
            landscapeColumn: wide
        )
        .frame(height: NowPlayingSongHeader.referenceHeight)
        .offset(y: landscape.map { $0.titleY - NowPlayingSongHeader.referenceHeight / 2 }
            ?? (stageLayout.portraitOrigin.y + NowPlayingSongHeader.sharedTopInset + compactHeaderOffset))
        .offset(y: !wide && page == .artwork && !accessibilityReduceMotion ? NowPlayingPageTransition.motion.songHeaderTravel : 0)
        .animation(titleSpatialAnimation, value: page == .artwork)
        .animation(rotationAnimation, value: wide)
        .opacity(opacity)
        .animation(wide ? nil : sharedSongHeaderOpacityAnimation, value: showsSharedSongHeader)
        .animation(rotationOpacityAnimation, value: wide)
        .allowsHitTesting(opacity > 0)
        .accessibilityHidden(opacity == 0)
        .environment(\.playerVisualsActive, foregroundVisualsActive && (opacity > 0 || fadingOut))
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(QueueArtworkScrollMask(
            page: page, pageChange: pageChange, offset: queueHeaderOffset,
            portraitTopOffset: stageLayout.portraitOrigin.y,
            portraitBottomInset: stageLayout.portraitBottomInset
        ))
    }

    @ViewBuilder
    private func transientArtworkPageContent(for song: PlayerTrack, isHiddenByLandscape: Bool = false) -> some View {
        let isVisible = page == .artwork
        let yOffset = isVisible || accessibilityReduceMotion ? 0 : NowPlayingPageTransition.motion.artworkDetailsTravel
        NowPlayingArtworkPage(
            song: song,
            artworkNamespace: pageArtworkNamespace,
            usesArtworkTransition: false,
            showsArtwork: false
        )
        .geometryGroup()
        .offset(y: yOffset)
        .animation(titleSpatialAnimation, value: isVisible)
        .opacity(isVisible ? 1 : 0)
        .animation(animatesPageChanges
                   ? (isVisible ? .easeInOut(duration: 0.125).delay(0.15)
                                : .easeInOut(duration: pageChange?.destination == .lyrics ? 0.15 : 0.12).delay(0.04)) : nil,
                   value: isVisible)
        .allowsHitTesting(isVisible && !isHiddenByLandscape)
        .accessibilityHidden(!isVisible || isHiddenByLandscape)
        .environment(\.playerVisualsActive, foregroundVisualsActive && isVisible && !isHiddenByLandscape)
    }

    private func recordArtworkPageFrame(_ frame: CGRect) {
        guard frame.width.isFinite,
              frame.height.isFinite,
              frame.minX.isFinite,
              frame.minY.isFinite,
              frame.width > 0,
              frame.height > 0 else {
            return
        }
        let tolerance: CGFloat = 0.5
        guard abs(artworkPageFrame.minX - frame.minX) > tolerance
                || abs(artworkPageFrame.minY - frame.minY) > tolerance
                || abs(artworkPageFrame.width - frame.width) > tolerance
                || abs(artworkPageFrame.height - frame.height) > tolerance else {
            return
        }
        artworkPageFrame = frame
    }

    private func residentQueuePage(for song: PlayerTrack, wide: Bool, collapseDistance: CGFloat = 0, usesCompactPadHeader: Bool = false, usesVerticalSlide: Bool = true, phoneLandscape: Bool = false, extraBottomInset: CGFloat = 0) -> some View {
        let isVisible = page == .queue
        let clipPadding: CGFloat = usesCompactPadHeader
            ? NowPlayingQueuePage.padHorizontalInset
            : (wide ? 0 : portraitHorizontalPadding)

        return NowPlayingQueuePage(
            header: NowPlayingQueueSongHeader(
                song: song,
                artworkNamespace: pageArtworkNamespace,
                artworkDecodeSize: artworkPageFrame.width > 0 ? artworkPageFrame.size : nil
            ),
            showsSongHeader: false,
            landscapeHeaderHeight: collapseDistance,
            usesCompactPadHeader: usesCompactPadHeader,
            extraBottomInset: extraBottomInset,
            onScroll: { _ in },
            headerOffset: queueHeaderOffset,
            onViewportHeightChange: { queueHeaderOffset.viewportHeight = $0 }
        )
        .padding(.horizontal, clipPadding)
        .clipped()
        .modifier(NowPlayingPagePresentation(
            isVisible: isVisible, page: .queue, selectedPage: page, change: pageChange,
            animates: animatesPageChanges, clipsAboveControls: !isVisible || pageChange != nil,
            usesVerticalSlide: usesVerticalSlide, phoneLandscape: phoneLandscape
        ))
        .padding(.top, wide ? 0 : -NowPlayingSongHeader.lift)
        .padding(.horizontal, -clipPadding)
        .allowsHitTesting(isVisible)
        .accessibilityHidden(!isVisible)
        .environment(\.playerVisualsActive, foregroundVisualsActive && (isVisible || pageChange?.source == .queue || hasSettledOpen))
    }

    private func lyricsPage(for song: PlayerTrack, wide: Bool, bottomExtension: CGFloat, lyricsFontScale: CGFloat = 1,
                            allowsAutoHidingControls: Bool = true) -> some View {
        let displayedSong = player.presentedTrack ?? song
        let interfaceHidden = allowsAutoHidingControls && hidesLyricsControls
        return NowPlayingLyricsPage(
            song: displayedSong, lyrics: lyricsContent.lyrics, errorMessage: lyricsContent.error,
            isActive: lyricsActive,
            isPageVisible: isActive && page == .lyrics,
            prewarmsLayout: foregroundVisualsActive && hasSettledOpen && !lyricsActive,
            presentation: wide ? .landscape : .portrait,
            isInterfaceHidden: interfaceHidden,
            artworkNamespace: pageArtworkNamespace, showsSongHeader: false,
            showsTranslation: showsLyricsTranslation,
            bottomOverlayExtension: bottomExtension,
            fontScale: lyricsFontScale,
            onRetry: { lyricsModel.retry(trackID: displayedSong.id) },
            onInterfaceInteraction: handleLyricsInterfaceInteraction,
            onInterfaceVisibilityChange: { visible in
                setAppleMusicLyricsControlsVisible(visible, allowsAutoHide: allowsAutoHidingControls)
            },
            onUserInteractionChange: { active in
                if active { lyricsControlTouchBegan() } else { lyricsControlTouchEnded() }
            }
        )
        .accessibilityAction(named: lyricsInterfaceAccessibilityActionName) {
            handleLyricsInterfaceInteraction()
        }
    }

    private func residentAppleMusicLyricsPage(for song: PlayerTrack, wide: Bool, bottomExtension: CGFloat, usesVerticalSlide: Bool = true, lyricsFontScale: CGFloat = 1,
                                              allowsAutoHidingControls: Bool = true, phoneLandscape: Bool = false) -> some View {
        let displayedSong = player.presentedTrack ?? song
        let isVisible = page == .lyrics
        let interfaceHidden = allowsAutoHidingControls && hidesLyricsControls
        // Include the lyric rows' horizontal drawing area inside the page transition's clip.
        let clipPadding = wide ? NativeLyricsScrollView.horizontalBleed : portraitHorizontalPadding
        return lyricsPage(for: displayedSong, wide: wide, bottomExtension: bottomExtension, lyricsFontScale: lyricsFontScale,
                          allowsAutoHidingControls: allowsAutoHidingControls)
            .id(displayedSong.id)
            .padding(.horizontal, clipPadding)
            .modifier(NowPlayingPagePresentation(
                isVisible: isVisible, page: .lyrics, selectedPage: page, change: pageChange,
                animates: animatesPageChanges,
                clipsAboveControls: !isVisible || (!interfaceHidden && pageChange != nil),
                usesVerticalSlide: usesVerticalSlide, phoneLandscape: phoneLandscape
            ))
            .padding(.horizontal, -clipPadding)
            .padding(.bottom, (!wide || allowsAutoHidingControls) ? -bottomExtension : 0)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
    }

    private func finishPageMeasurement() {
        guard let interval = pagePerformanceInterval else { return }
        interval()
        pagePerformanceInterval = nil
    }

    private var lyricsInterfaceAccessibilityActionName: String { "显示播放控件" }

    private func handleLyricsInterfaceInteraction() {
        registerAppleMusicControlsActivity()
    }

    private func lyricsControlTouchBegan() {
        guard page == .lyrics else { return }
        lyricsControlTouchCount += 1
        appleMusicControlsActivityGeneration &+= 1
    }

    private func lyricsControlTouchEnded() {
        lyricsControlTouchCount = max(0, lyricsControlTouchCount - 1)
        if page == .lyrics {
            appleMusicControlsActivityGeneration &+= 1
        }
    }

    private func registerAppleMusicControlsActivity() {
        guard usesAutoHidingAppleMusicInterface else { return }

        appleMusicControlsActivityGeneration &+= 1
        guard !showsLyricsControls else { return }

        // Each control layer and the lyrics fade already animate their own reveal.
        showsLyricsControls = true
    }

    private func setAppleMusicLyricsControlsVisible(_ isVisible: Bool, allowsAutoHide: Bool = true) {
        guard allowsAutoHide, usesAutoHidingAppleMusicInterface else { return }
        if isVisible {
            registerAppleMusicControlsActivity()
            return
        }

        guard showsLyricsControls,
              !accessibilityVoiceOverEnabled else {
            return
        }
        cancelAppleMusicControlsAutoHide()
        withAnimation(
            NowPlayingInterfaceTransition.interfaceAnimation(
                isVisible: false,
                reducesMotion: accessibilityReduceMotion
            )
        ) {
            showsLyricsControls = false
        }
    }

    private func cancelAppleMusicControlsAutoHide() {
        appleMusicControlsActivityGeneration &+= 1
    }

}

enum LyricsControlsIdle {
    static let duration: Duration = .seconds(LyricsControlsAutoHidePolicy.defaultDuration)

    static func duration(for policy: LyricsControlsAutoHidePolicy) -> Duration {
        .seconds(policy.duration)
    }

    static func isTouchActive(
        touchCount: Int = 0,
        touchesControls: Bool = false,
        pressingSingAlong: Bool = false,
        menuPresented: Bool = false,
        scrubbing: Bool = false,
        adjustingSingAlong: Bool = false
    ) -> Bool {
        touchCount > 0 || touchesControls || pressingSingAlong || menuPresented || scrubbing || adjustingSingAlong
    }

    static func shouldScheduleHide(onLyricsPage: Bool, controlsVisible: Bool, voiceOver: Bool,
                                    playerActive: Bool, touching: Bool, transitioning: Bool,
                                    isPlaying: Bool = true, autoHideEnabled: Bool = true) -> Bool {
        autoHideEnabled && onLyricsPage && controlsVisible && playerActive && isPlaying && !voiceOver && !touching && !transitioning
    }
}

private struct LyricsControlsIdleKey: Equatable {
    let onLyricsPage: Bool
    let controlsVisible: Bool
    let active: Bool
    let isPlaying: Bool
    let voiceOver: Bool
    let touching: Bool
    let transitioning: Bool
    let generation: Int
    let autoHideEnabled: Bool
    let autoHideDuration: TimeInterval
}

private struct LyricsControlsAutoHideObserver: View {
    @Environment(PlayerState.self) private var player
    @Environment(PlayerActions.self) private var actions: PlayerActions?
    @Environment(NowPlayingProgressInteraction.self) private var progressInteraction: NowPlayingProgressInteraction?
    let onLyricsPage: Bool
    let controlsVisible: Bool
    let active: Bool
    let voiceOver: Bool
    let touching: Bool
    let transitioning: Bool
    let generation: Int
    let policy: LyricsControlsAutoHidePolicy
    let onAutoHide: () -> Void

    private var effectiveTouching: Bool {
        LyricsControlsIdle.isTouchActive(
            touchesControls: touching,
            scrubbing: progressInteraction?.isPressed == true || progressInteraction?.scrubbingProgress != nil,
            adjustingSingAlong: actions?.singAlong.isAdjusting == true
        )
    }

    private var idleKey: LyricsControlsIdleKey {
        LyricsControlsIdleKey(
            onLyricsPage: onLyricsPage,
            controlsVisible: controlsVisible,
            active: active,
            isPlaying: player.isPlaying,
            voiceOver: voiceOver,
            touching: effectiveTouching,
            transitioning: transitioning,
            generation: generation,
            autoHideEnabled: policy.isEnabled,
            autoHideDuration: policy.duration
        )
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .task(id: idleKey) {
                guard LyricsControlsIdle.shouldScheduleHide(
                    onLyricsPage: onLyricsPage,
                    controlsVisible: controlsVisible,
                    voiceOver: voiceOver,
                    playerActive: active,
                    touching: effectiveTouching,
                    transitioning: transitioning,
                    isPlaying: player.isPlaying,
                    autoHideEnabled: policy.isEnabled
                ) else { return }
                do { try await Task.sleep(for: LyricsControlsIdle.duration(for: policy)) } catch { return }
                guard !Task.isCancelled else { return }
                onAutoHide()
            }
    }
}

// Observes touches on the controls without ever recognizing, so sliders and buttons keep them.
private struct LyricsControlsTouchObserver: UIGestureRecognizerRepresentable {
    let onChange: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> Recognizer {
        let recognizer = Recognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.onChange = onChange
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) {
        recognizer.onChange = onChange
    }

    final class Recognizer: UIGestureRecognizer {
        var onChange: ((Bool) -> Void)?
        private var activeTouches: Set<UITouch> = []

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if activeTouches.isEmpty { onChange?(true) }
            activeTouches.formUnion(touches)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches) }

        private func finish(_ touches: Set<UITouch>) {
            activeTouches.subtract(touches)
            if activeTouches.isEmpty { state = .failed }
        }

        // UIKit resets the recognizer after every touch sequence, including interrupted ones.
        override func reset() {
            super.reset()
            activeTouches.removeAll()
            onChange?(false)
        }
    }
}

struct LyricsControlSurfaceHitShield: ViewModifier {
    var isActive: Bool

    func body(content: Content) -> some View {
        content.background {
            if isActive {
                Color.black.opacity(0.001)
                    .contentShape(.rect)
                    .onTapGesture {}
                    .accessibilityHidden(true)
            }
        }
    }
}

@MainActor @Observable
final class QueueHeaderOffset {
    @ObservationIgnored weak var queue: NowPlayingQueueList.Coordinator?
    var isReordering = false
    var hasLiftedRow = false
    var rawPoints: CGFloat = 0
    var viewportHeight: CGFloat = 0
    var points: CGFloat { max(-NowPlayingQueuePage.songHeaderHeight, rawPoints) }

    var isArtworkAboveViewport: Bool {
        NowPlayingSongHeader.topInset + rawPoints + NowPlayingSongHeader.referenceHeight <= 0
    }

    var isArtworkOffscreen: Bool {
        let top = NowPlayingSongHeader.topInset + rawPoints
        return isArtworkAboveViewport || (viewportHeight > 0 && top >= viewportHeight)
    }

    var hasVisibleArtwork: Bool { viewportHeight > 0 && !isArtworkOffscreen }

    func artworkFrame(screenTop: CGFloat) -> CGRect {
        let side = NowPlayingSongHeader.referenceHeight
        let top = NowPlayingSongHeader.sharedTopInset + rawPoints
        let y = if isArtworkAboveViewport {
            min(screenTop, -NowPlayingSongHeader.lift) - side
        } else if viewportHeight > 0 {
            min(top, viewportHeight - NowPlayingSongHeader.lift)
        } else {
            top
        }
        return CGRect(x: 0, y: y, width: side, height: side)
    }
}

private struct PlaybackLinkedBackdrop: View {
    @Environment(NowPlayingGeometry.self) private var geometry
    @Environment(PlayerState.self) private var player
    let showsLyrics: Bool
    var pausesAmbientMotion: Bool = false
    let onFrameChange: (CGRect) -> Void

    var body: some View {
        let artwork = player.presentedArtworkTrack
        NowPlayingArtworkBackdrop(
            artworkURL: artwork?.coverURL,
            trackID: artwork?.id,
            nextArtworkURL: player.nextInOrder?.track.coverURL,
            showsLyrics: showsLyrics,
            pausesAmbientMotion: pausesAmbientMotion,
            onFrameChange: onFrameChange,
            onPaletteChange: { geometry.palette = $0 }
        )
    }
}

struct QueueLinkedArtwork<ArtworkTransition: ViewModifier>: View {
    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.nowPlayingRotationAnimation) private var rotationAnimation
    @Environment(\.nowPlayingControlsOverflow) private var controlsOverflow
    @Environment(\.immersiveCollectionDetailEnabled) private var immersiveEnabled
    @Environment(PlayerState.self) private var player
    let song: PlayerTrack
    let page: NowPlayingPage
    let pageChange: NowPlayingPageChange?
    let offset: QueueHeaderOffset
    let artworkPageFrame: CGRect
    let screenTop: CGFloat
    var portraitOrigin: CGPoint = .zero
    var portraitBottomInset: CGFloat = 0
    let reducesMotion: Bool
    let animatesPageChanges: Bool

    let artworkTransition: ArtworkTransition
    let landscape: NowPlayingLandscapeArtworkLayout?
    let returnToArtwork: () -> Void
    private var geometryPage: NowPlayingPage {
        pageChange?.stationaryArtworkPage ?? page
    }
    private var expanded: Bool { player.isPlaying }
    private var usesImmersiveLayout: Bool { immersiveEnabled && !layout.hasSeparateControls }
    private var standardFrame: CGRect {
        if let landscape { return landscape.frame }
        if geometryPage == .artwork {
            return artworkPageFrame.width > 0
                ? artworkPageFrame
                : NowPlayingRotationTransition.fallbackPortraitArtworkFrame(
                    layout: layout,
                    controlsOverflow: controlsOverflow
                )
        }
        if geometryPage == .queue { return offset.artworkFrame(screenTop: screenTop) }
        return CGRect(
            x: 0,
            y: NowPlayingSongHeader.sharedTopInset,
            width: NowPlayingSongHeader.referenceHeight,
            height: NowPlayingSongHeader.referenceHeight
        )
    }
    private var resolvedLayout: NowPlayingImmersiveArtworkLayout {
        NowPlayingImmersiveArtworkLayout.resolve(
            immersiveEnabled: immersiveEnabled,
            hasSeparateControls: layout.hasSeparateControls,
            page: geometryPage,
            isPlaying: expanded,
            layout: layout,
            screenTop: screenTop,
            horizontalPadding: 32,
            controlsOverflow: controlsOverflow,
            standardFrame: standardFrame
        )
    }
    private var frame: CGRect { resolvedLayout.frame }
    private var artworkDecodeSize: CGSize? {
        artworkPageFrame.width > 0 ? artworkPageFrame.size : nil
    }
    private var showsCompactHeader: Bool {
        page != .artwork && (page != .queue || !offset.isArtworkOffscreen)
    }
    private var compactHeaderOffset: CGFloat {
        page == .queue ? offset.rawPoints : 0
    }
    private var compactSpatialAnimation: Animation? {
        guard animatesPageChanges else { return nil }
        return pageChange?.source == .artwork
            ? NowPlayingPageTransition.motion.titleCollapse.animation
            : NowPlayingPageTransition.animation
    }
    private var compactOpacityAnimation: Animation? {
        guard animatesPageChanges else { return nil }
        if pageChange?.stationaryArtworkPage != nil { return NowPlayingPageChange.stationaryFade }
        if let pageChange, NowPlayingPageTransition.isDirectLyricsQueueTransition(
            from: pageChange.source, to: pageChange.destination
        ) { return nil }
        if page == .queue, pageChange == nil { return nil }
        return showsCompactHeader
            ? .easeInOut(duration: 0.125).delay(0.234)
            : .easeInOut(duration: 0.12)
    }

    var body: some View {
        if usesImmersiveLayout {
            immersivePortraitBody
        } else {
            standardBody
        }
    }

    private var immersivePortraitBody: some View {
        let fullBleed = NowPlayingImmersiveArtworkLayout.fullBleedFrame(
            layout: layout,
            screenTop: screenTop,
            horizontalPadding: 32,
            controlsOverflow: controlsOverflow
        )
        let fullBleedDecodeSize = NowPlayingImmersiveArtworkLayout.fullBleedDecodeSize(
            layout: layout,
            screenTop: screenTop,
            horizontalPadding: 32,
            controlsOverflow: controlsOverflow,
            fallbackSide: artworkPageFrame.width
        )
        let isArtworkVisible = page == .artwork
        let fullBleedSpatialAnimation: Animation? = animatesPageChanges
            ? (isArtworkVisible ? NowPlayingPageTransition.animation : NowPlayingPageTransition.motion.artworkCollapse.animation)
            : nil
        let fullBleedOpacityAnimation: Animation? = animatesPageChanges
            ? (isArtworkVisible ? .easeInOut(duration: 0.28).delay(0.05) : .easeOut(duration: 0.22))
            : nil

        return ZStack(alignment: .topLeading) {
            GeometryReader { _ in
                if fullBleed.width > 0, fullBleed.height > 0 {
                    NowPlayingPortraitArtwork(
                        song: song,
                        isArtworkPage: true,
                        decodeSize: fullBleedDecodeSize,
                        cornerRadius: 0,
                        fillsFrame: true,
                        showsShadow: false,
                        bottomFadeStrength: 1,
                        appliesBottomFadeMask: true
                    )
                    .frame(width: fullBleed.width, height: fullBleed.height)
                    .scaleEffect(isArtworkVisible || reducesMotion ? 1 : 1.035, anchor: .top)
                    .animation(fullBleedSpatialAnimation, value: isArtworkVisible)
                    .opacity(isArtworkVisible ? 1 : 0)
                    .animation(fullBleedOpacityAnimation, value: isArtworkVisible)
                    .position(x: fullBleed.midX + CGFloat(32), y: fullBleed.midY)
                    .accessibilityHidden(!isArtworkVisible)
                }
            }
            .padding(.horizontal, -CGFloat(32))

            NowPlayingPortraitArtwork(
                song: song,
                isArtworkPage: false,
                decodeSize: CGSize(
                    width: NowPlayingSongHeader.referenceHeight,
                    height: NowPlayingSongHeader.referenceHeight
                ),
                cornerRadius: 12,
                fillsFrame: false,
                showsShadow: false
            )
            .frame(width: NowPlayingSongHeader.referenceHeight, height: NowPlayingSongHeader.referenceHeight)
            .modifier(artworkTransition)
            .environment(\.playerArtworkTransitionTargetVisible, showsCompactHeader && pageChange == nil)
            .offset(y: NowPlayingSongHeader.sharedTopInset)
            .offset(y: compactHeaderOffset)
            .offset(y: page == .artwork && !reducesMotion ? NowPlayingPageTransition.motion.songHeaderTravel : 0)
            .animation(compactSpatialAnimation, value: page == .artwork)
            .opacity(showsCompactHeader ? 1 : 0)
            .animation(compactOpacityAnimation, value: showsCompactHeader)
            .accessibilityHidden(!showsCompactHeader)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(QueueArtworkScrollMask(page: page, pageChange: pageChange, offset: offset))
        }
        .padding(.top, portraitOrigin.y)
        .padding(.horizontal, portraitOrigin.x)
        .padding(.bottom, portraitBottomInset)
        .allowsHitTesting(false)
    }

    private var standardBody: some View {
        let resolved = resolvedLayout
        let isLandscape = landscape != nil
        let stageFrame = isLandscape
            ? resolved.frame
            : resolved.frame.offsetBy(dx: portraitOrigin.x, dy: portraitOrigin.y)
        let canReturn = isLandscape && page != .artwork
        return GeometryReader { geometry in
            if stageFrame.width > 0 {
                NowPlayingPortraitArtwork(
                    song: song,
                    isArtworkPage: isLandscape || geometryPage == .artwork,
                    decodeSize: landscape?.frame.size ?? artworkDecodeSize ?? stageFrame.size,
                    cornerRadius: landscape?.cornerRadius ?? resolved.cornerRadius,
                    fillsFrame: landscape?.fillsFrame ?? false,
                    showsShadow: landscape?.showsShadow ?? resolved.showsShadow,
                    horizontalFade: landscape?.horizontalFade ?? .none
                )
                    .transaction(disableStationaryGeometryAnimation) {
                        $0.frame(width: stageFrame.width, height: stageFrame.height)
                    }
                    .scaleEffect(landscape?.playbackScale ?? resolved.playbackScale)
                    .animation(reducesMotion ? nil : .interpolatingSpring(
                        mass: 1, stiffness: expanded ? 180 : 153, damping: expanded ? 16.4 : 22.8
                    ), value: expanded)
                    .modifier(artworkTransition)
                    .environment(\.playerArtworkTransitionTargetVisible, landscape?.usesPopupTransitionTarget ?? hasPopupArtworkTarget(in: geometry.size))
                    .contentShape(.rect)
                    .onTapGesture { if canReturn { returnToArtwork() } }
                    .accessibilityLabel(playerText("返回封面"), isEnabled: canReturn)
                    .accessibilityAddTraits(canReturn ? .isButton : [])
                    .transaction(disableStationaryGeometryAnimation) {
                        $0.position(x: stageFrame.midX, y: stageFrame.midY)
                    }
                    .animation(
                        rotationAnimation ?? NowPlayingRotationTransition.geometryAnimation(reducesMotion: !animatesPageChanges),
                        value: isLandscape
                    )
                    .accessibilityHidden(!isLandscape && geometryPage == .queue && offset.isArtworkOffscreen)
            }
        }
        .transaction { transaction in
            guard !reducesMotion, !transaction.disablesAnimations, transaction.animation != nil,
                  let change = pageChange else { return }
            if change.source == .lyrics && change.destination == .artwork {
                transaction.animation = .interpolatingSpring(mass: 1, stiffness: 324, damping: 36)
            } else if change.source == .artwork && change.destination == .lyrics {
                transaction.animation = .interpolatingSpring(mass: 1, stiffness: 484, damping: 44)
            }
        }
        .geometryGroup()
        .modifier(QueueArtworkScrollMask(
            page: page, pageChange: pageChange, offset: offset,
            artworkTransitionScreenTop: screenTop,
            portraitTopOffset: portraitOrigin.y,
            portraitBottomInset: portraitBottomInset
        ))
        .allowsHitTesting(canReturn)
    }

    private func disableStationaryGeometryAnimation(_ transaction: inout Transaction) {
        guard pageChange?.stationaryArtworkPage != nil else { return }
        transaction.animation = nil
        transaction.disablesAnimations = true
    }

    private func hasPopupArtworkTarget(in viewport: CGSize) -> Bool {
        guard pageChange == nil, viewport.width > 0, viewport.height > 0,
              resolvedLayout.usesPopupTransitionTarget else { return false }
        if layout.hasSeparateControls { return page == .artwork }
        if page == .queue {
            return offset.hasVisibleArtwork
        }
        return frame.intersects(CGRect(origin: .zero, size: viewport))
    }
}

private struct QueueArtworkScrollMask: ViewModifier {
    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.nowPlayingControlsOverflow) private var controlsOverflow
    let page: NowPlayingPage
    let pageChange: NowPlayingPageChange?
    let offset: QueueHeaderOffset
    var artworkTransitionScreenTop: CGFloat?
    var portraitTopOffset: CGFloat = 0
    var portraitBottomInset: CGFloat = 0

    private var matchesQueueArtwork: Bool {
        !layout.hasSeparateControls && artworkTransitionScreenTop != nil && pageChange?.matchesQueueAndArtwork == true
    }

    func body(content: Content) -> some View {
        // Keep the mask attached across page changes so SwiftUI animates a single artwork view.
        content.mask(alignment: .top) {
            GeometryReader { geometry in
                let isQueue = page == .queue && !layout.hasSeparateControls
                let clipsQueue = !layout.hasSeparateControls
                    && pageChange?.stationaryArtworkPage == nil
                    && (isQueue || (!matchesQueueArtwork && pageChange?.source == .queue && offset.points != 0))
                let overflow = max(geometry.size.width, geometry.size.height)
                let topOffset = layout.hasSeparateControls ? 0 : portraitTopOffset
                let localHeight = max(0, geometry.size.height - topOffset - (layout.hasSeparateControls ? 0 : portraitBottomInset))
                let startsAboveScreen = isQueue && artworkTransitionScreenTop != nil && offset.isArtworkAboveViewport
                let localTop = startsAboveScreen ? artworkTransitionScreenTop ?? 0
                    : clipsQueue ? -NowPlayingSongHeader.lift
                    : (matchesQueueArtwork ? artworkTransitionScreenTop ?? 0 : -overflow)
                let bottomInset = NowPlayingQueuePage.bottomContentInset(layout: layout, controlsOverflow: controlsOverflow)
                let localBottom: CGFloat = if isQueue && offset.isReordering {
                    localHeight
                } else if clipsQueue || matchesQueueArtwork {
                    layout.visiblePageHeight(max(0, localHeight - bottomInset))
                } else {
                    localHeight + overflow
                }
                let top = localTop == -overflow ? -overflow : topOffset + localTop
                let bottom = topOffset + localBottom
                let topFade = isQueue && clipsQueue && !startsAboveScreen
                    ? min(24, max(0, -offset.points), localBottom) : 0
                // A distant gradient isolates the header's plusLighter text from the backdrop.
                // Only the cover/header near the lower edge needs this fade.
                let compactBottom = NowPlayingSongHeader.sharedTopInset + offset.rawPoints
                    + NowPlayingSongHeader.referenceHeight
                let needsBottomFade = artworkTransitionScreenTop != nil
                    || compactBottom > localBottom - NowPlayingQueueList.bottomFadeHeight
                let bottomFade = isQueue && needsBottomFade
                    ? min(NowPlayingQueueList.bottomFadeHeight, max(0, localBottom - topFade)) : 0
                VStack(spacing: 0) {
                    NowPlayingQueueTopFade(height: topFade)
                    Rectangle()
                    NowPlayingQueueTopFade(height: bottomFade)
                        .rotationEffect(.degrees(180))
                }
                .padding(.horizontal, -overflow)
                .frame(height: max(0, bottom - top), alignment: .top)
                .offset(y: top)
                .transaction { if !matchesQueueArtwork { $0.animation = nil } }
            }
        }
        .transaction { transaction in
            // Cancel inherited motion outside geometryGroup for both the cover and the title.
            guard !layout.hasSeparateControls, pageChange?.source == .queue,
                  pageChange?.stationaryArtworkPage == .lyrics else { return }
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }
}

private struct PadThumbnailButtonStyle: ButtonStyle {
    let reducesMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? (reducesMotion ? 1 : 0.92) : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reducesMotion ? nil : .spring(duration: 0.28, bounce: 0.25), value: configuration.isPressed)
    }
}
