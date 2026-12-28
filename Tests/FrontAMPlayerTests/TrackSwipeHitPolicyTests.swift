import SwiftUI
import UIKit
import Testing
@testable import FrontAMPlayer

@Suite("Now Playing root track swipe hit policy")
@MainActor
struct TrackSwipeHitPolicyTests {
    private let headerFrame = CGRect(x: 116, y: 31, width: 161.75, height: 48)

    private var portraitModeWithHeader: NowPlayingTrackSwipeHitPolicy.Mode {
        .portrait(
            contentMinX: 32,
            contentMaxX: 370,
            progressTopY: 476,
            compactHeaderFrame: headerFrame
        )
    }

    @Test("Artwork page allows everything above progress bar plus side margins below it")
    func artworkPageRegions() {
        let policy = NowPlayingTrackSwipeHitPolicy(
            page: .artwork,
            mode: .portrait(contentMinX: 32, contentMaxX: 370, progressTopY: 476, compactHeaderFrame: nil)
        )

        #expect(policy.allowsTouch(at: CGPoint(x: 201, y: 200)))
        #expect(policy.allowsTouch(at: CGPoint(x: 160, y: 440)))
        #expect(policy.allowsTouch(at: CGPoint(x: 12, y: 200)))
        #expect(policy.allowsTouch(at: CGPoint(x: 390, y: 200)))

        #expect(!policy.allowsTouch(at: CGPoint(x: 201, y: 476)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 201, y: 580)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 201, y: 700)))

        #expect(policy.allowsTouch(at: CGPoint(x: 16, y: 580)))
        #expect(policy.allowsTouch(at: CGPoint(x: 386, y: 680)))
    }

    @Test("Lyrics page allows compact header title area and left/right side margins")
    func lyricsPageRegions() {
        let policy = NowPlayingTrackSwipeHitPolicy(page: .lyrics, mode: portraitModeWithHeader)

        // Compact header title/artist area is swipeable; mini cover stays dedicated to tap-to-return
        #expect(policy.allowsCompactHeaderTouch(at: CGPoint(x: 180, y: 55)))
        #expect(policy.allowsTouch(at: CGPoint(x: 180, y: 55)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 60, y: 55)))

        // Middle lyrics body and bottom controls are blocked
        #expect(!policy.allowsTouch(at: CGPoint(x: 201, y: 260)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 201, y: 600)))

        // Side margins along full height trigger track swipe
        #expect(policy.allowsTouch(at: CGPoint(x: 16, y: 40)))
        #expect(policy.allowsTouch(at: CGPoint(x: 16, y: 260)))
        #expect(policy.allowsTouch(at: CGPoint(x: 386, y: 260)))
        #expect(policy.allowsTouch(at: CGPoint(x: 386, y: 640)))
    }

    @Test("Queue page allows compact header title area and side margins below progress bar")
    func queuePageRegions() {
        let policy = NowPlayingTrackSwipeHitPolicy(page: .queue, mode: portraitModeWithHeader)

        // Compact header title/artist area is swipeable when visible
        #expect(policy.allowsCompactHeaderTouch(at: CGPoint(x: 180, y: 55)))
        #expect(policy.allowsTouch(at: CGPoint(x: 180, y: 55)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 60, y: 55)))

        // Queue list body and upper side margins are blocked
        #expect(!policy.allowsTouch(at: CGPoint(x: 201, y: 200)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 16, y: 200)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 386, y: 400)))

        // Middle controls below progress bar are blocked
        #expect(!policy.allowsTouch(at: CGPoint(x: 201, y: 520)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 201, y: 680)))

        // Left & right side margins below progress bar trigger track swipe
        #expect(policy.allowsTouch(at: CGPoint(x: 16, y: 520)))
        #expect(policy.allowsTouch(at: CGPoint(x: 386, y: 680)))
    }

    @Test("iPad split layout blocks side panel and left controls while allowing left artwork and outer margins")
    func padSplitRegions() {
        let policy = NowPlayingTrackSwipeHitPolicy(
            page: .lyrics,
            mode: .padSplit(controlsMinX: 60, controlsMaxX: 500, progressTopY: 560, sidePanelMinX: 560)
        )

        #expect(policy.allowsTouch(at: CGPoint(x: 280, y: 300)))
        #expect(policy.allowsTouch(at: CGPoint(x: 20, y: 640)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 280, y: 640)))
        #expect(!policy.allowsTouch(at: CGPoint(x: 700, y: 300)))
    }

    private func entry(_ index: Int, artist: String = "Artist") -> PlayerAdjacentTrack {
        PlayerAdjacentTrack(index: index, track: PlayerTrack(
            id: "\(index)", title: "Song \(index)", artists: artist, albumTitle: "", coverURL: nil, duration: 180
        ))
    }

    private func controller(_ mode: TrackSwipeThresholds = .fullScreen) -> TrackSwipeController {
        let controller = TrackSwipeController(thresholds: mode)
        controller.prepareFeedbackHandler = {}
        controller.feedbackHandler = {}
        controller.nowProvider = { Date(timeIntervalSinceReferenceDate: 100) }
        return controller
    }

    private func begin(_ controller: TrackSwipeController, _ x: CGFloat, width: CGFloat = 402, slot: CGFloat = 185) {
        controller.panBegan(translation: x, distance: slot,
                            triggerDistance: TrackSwipeThresholds.fullScreenTriggerDistance(viewportWidth: width),
                            previous: entry(0), next: entry(2))
    }

    @discardableResult
    private func end(_ controller: TrackSwipeController, _ x: CGFloat, velocity: CGFloat = 0) -> Int? {
        var selected: Int?
        controller.panEnded(translation: x, velocity: velocity, song: entry(1).track,
                            previous: entry(0), next: entry(2), reduceMotion: false) { selected = $0 }
        return selected
    }

    @Test("Residual spring travel cannot commit or vibrate on a short second drag", arguments: [-1.0, 1.0])
    func interruptedFlick(direction: Double) {
        let controller = controller()
        var time = Date(timeIntervalSinceReferenceDate: 100)
        controller.nowProvider = { time }
        var haptics = 0
        controller.feedbackHandler = { haptics += 1 }
        let sign = CGFloat(direction)
        begin(controller, sign * 90)
        #expect(end(controller, sign * 90, velocity: sign * 1600) == (sign < 0 ? 2 : 0))
        #expect(controller.isSettling)
        #expect(controller.pinnedArtistDuringTransition == "Artist")
        time.addTimeInterval(0.008)
        controller.stepSpringFrame(at: time)
        let live = controller.motion.value
        #expect(live * sign < -185 * 0.58)
        begin(controller, 0)
        #expect(controller.motion.value == live)
        controller.panChanged(translation: sign * 20, previous: entry(0), next: entry(2))
        #expect(end(controller, sign * 20) == nil)
        #expect(haptics == 1)
        #expect(controller.currentStep == (sign < 0 ? 1 : -1))
    }

    @Test("Repeated flicks commit once each in finger direction, even before rebasing settles")
    func rapidFlicks() {
        let controller = controller()
        var time = Date(timeIntervalSinceReferenceDate: 100)
        controller.nowProvider = { time }
        var haptics = 0
        controller.feedbackHandler = { haptics += 1 }
        var index = 30
        controller.syncTrack(song: entry(index).track, queueIndex: index)
        for step in 0..<40 {
            let delta = step < 20 ? 1 : -1
            let travel = CGFloat(-delta) * 92
            let previous = entry(index - 1)
            let next = entry(index + 1)
            controller.panBegan(translation: 0, distance: 185, triggerDistance: 289.44, previous: previous, next: next)
            controller.panChanged(translation: travel, previous: previous, next: next)
            let expected = index + delta
            controller.panEnded(translation: travel, velocity: travel * 20, song: entry(index).track,
                                previous: previous, next: next, reduceMotion: false) { index = $0 }
            #expect(index == expected)
            #expect(haptics == step + 1)
            #expect(abs(controller.motion.value) <= 185)
            controller.syncTrack(song: entry(index).track, queueIndex: index)
            #expect(controller.isSettling)
            time.addTimeInterval(0.01)
            controller.stepSpringFrame(at: time)
        }
        #expect(index == 30)
    }

    @Test("The last translation can cancel or commit without duplicate haptics")
    func releaseTranslation() {
        let controller = controller()
        var haptics = 0
        controller.feedbackHandler = { haptics += 1 }
        begin(controller, -150)
        #expect(abs(controller.motion.value + 150 * 185 * 0.58 / 200) < 0.001)
        #expect(haptics == 0)
        controller.panChanged(translation: -205, previous: entry(0), next: entry(2))
        #expect(haptics == 1)
        #expect(end(controller, -190, velocity: 2000) == nil)
        #expect(haptics == 1)
        begin(controller, -150)
        #expect(end(controller, -205) == 2)
        #expect(haptics == 2)
        begin(controller, 205)
        #expect(end(controller, 215) == 0)
        #expect(haptics == 3)
        #expect(end(controller, 215) == nil)
        begin(controller, 87)
        #expect(end(controller, 87, velocity: 2500) == nil)
        begin(controller, -100)
        #expect(end(controller, -100, velocity: 1800) == nil)
        #expect(haptics == 3)
    }

    @Test("Wide screens retain the 200 pt trigger and never overshoot a slot", arguments: [834, 1194, 1366])
    func longSwipe(width: Int) {
        let trigger = TrackSwipeThresholds.fullScreenTriggerDistance(viewportWidth: CGFloat(width))
        #expect(abs(trigger - 200) < 0.001)
        for sign: CGFloat in [-1, 1] {
            let controller = controller()
            var haptics = 0
            controller.feedbackHandler = { haptics += 1 }
            begin(controller, sign * (trigger - 1), width: CGFloat(width), slot: 320)
            #expect(haptics == 0)
            controller.panChanged(translation: sign * trigger, previous: entry(0), next: entry(2))
            #expect(abs(controller.motion.value - sign * 320 * 0.58) < 0.001)
            #expect(haptics == 1)
            var last = abs(controller.motion.value)
            for travel in [trigger + 1, 500, CGFloat(width), 1_000_000] {
                controller.panChanged(translation: sign * travel, previous: entry(0), next: entry(2))
                #expect(abs(controller.motion.value) > last)
                #expect(abs(controller.motion.value) <= 320)
                last = abs(controller.motion.value)
            }
            #expect(last >= 320 * 0.92)
            #expect(end(controller, sign * CGFloat(width)) == (sign < 0 ? 2 : 0))
            #expect(haptics == 1)
        }
    }

    @Test("Mini player uses the original 30% threshold, 50% interruption guard and velocity rules")
    func miniPlayer() {
        let controller = controller(.compact)
        begin(controller, -59, slot: 200)
        #expect(controller.motion.value == -59)
        #expect(end(controller, -59) == nil)
        controller.cancelMotion()
        begin(controller, 60, slot: 200)
        #expect(end(controller, 60) == 0)
        for sign: CGFloat in [-1, 1] {
            func resolve(_ raw: CGFloat, base: CGFloat, velocity: CGFloat = 0) -> Int? {
                TrackSwipeController.resolveCommit(
                    rawDragOffset: raw * sign, dragBaseOffset: base * sign, translation: (raw - base) * sign,
                    velocity: velocity * sign, distance: 200, previous: entry(0), next: entry(2)
                )?.entry.index
            }
            #expect(resolve(70, base: 84) == nil)
            #expect(resolve(100, base: 110) == nil)
            #expect(resolve(101, base: 110) == (sign < 0 ? 2 : 0))
            #expect(resolve(5, base: 10, velocity: 600) == nil)
            #expect(resolve(5, base: 10, velocity: 601) == (sign < 0 ? 2 : 0))
        }
    }

    @Test("Mini player spring takeover keeps the original 50% protection in both directions")
    func miniPlayerSpring() {
        for sign: CGFloat in [-1, 1] {
            let controller = controller(.compact)
            var haptics = 0
            controller.feedbackHandler = { haptics += 1 }
            var time = Date(timeIntervalSinceReferenceDate: 100)
            controller.nowProvider = { time }
            begin(controller, sign * 116, slot: 200)
            #expect(end(controller, sign * 116) == (sign < 0 ? 2 : 0))
            time.addTimeInterval(0.004)
            controller.stepSpringFrame(at: time)
            let residual = controller.motion.value
            #expect(residual * sign < -74)
            begin(controller, sign * 14, slot: 200)
            #expect(controller.motion.value == residual + sign * 14)
            #expect(end(controller, sign * 14) == nil)
            #expect(haptics == 1)
        }
    }

    @Test("Commit and cancel springs glide smoothly across mid-flight frames in mini and full-screen modes")
    func smoothReleaseSpringProgression() {
        for (mode, slot, dragX, expectedRebased) in [
            (TrackSwipeThresholds.compact, CGFloat(200), CGFloat(-70), CGFloat(130)),
            (TrackSwipeThresholds.fullScreen, CGFloat(340), CGFloat(-200), CGFloat(340 * (1 - 0.58))),
        ] {
            let controller = controller(mode)
            let time = Date(timeIntervalSinceReferenceDate: 100)
            controller.nowProvider = { time }
            controller.panBegan(
                translation: 0,
                distance: slot,
                triggerDistance: mode == .fullScreen ? 200 : nil,
                previous: entry(0),
                next: entry(2)
            )
            controller.panChanged(translation: dragX, previous: entry(0), next: entry(2))
            var selected: Int?
            controller.panEnded(
                translation: dragX,
                velocity: -1600,
                song: entry(1).track,
                previous: entry(0),
                next: entry(2),
                reduceMotion: false
            ) { selected = $0 }

            #expect(selected == 2)
            #expect(controller.isSettling)
            #expect(abs(controller.motion.value - expectedRebased) < 0.01)

            var samples: [CGFloat] = []
            for ms in [40.0, 80.0, 120.0, 160.0] {
                controller.stepSpringFrame(at: time.addingTimeInterval(ms / 1000.0))
                samples.append(controller.motion.value)
            }
            #expect(samples[0] > samples[1] && samples[1] > samples[2] && samples[2] > samples[3])
            #expect(samples[1] > expectedRebased * 0.35)
            #expect(samples[2] > expectedRebased * 0.15)
            #expect(controller.isSettling)

            controller.stepSpringFrame(at: time.addingTimeInterval(0.9))
            #expect(!controller.isSettling)
            #expect(controller.motion.value == 0)
            #expect(controller.exitingSlot == nil)
        }

        // Cancel-bounce should also glide smoothly back to rest.
        let cancelController = controller(.compact)
        let cancelTime = Date(timeIntervalSinceReferenceDate: 200)
        cancelController.nowProvider = { cancelTime }
        cancelController.panBegan(translation: 0, distance: 200, previous: entry(0), next: entry(2))
        cancelController.panChanged(translation: -45, previous: entry(0), next: entry(2))
        var cancelledSelection: Int?
        cancelController.panEnded(
            translation: -45,
            velocity: 0,
            song: entry(1).track,
            previous: entry(0),
            next: entry(2),
            reduceMotion: false
        ) { cancelledSelection = $0 }
        #expect(cancelledSelection == nil)
        #expect(cancelController.isSettling)
        cancelController.stepSpringFrame(at: cancelTime.addingTimeInterval(0.080))
        #expect(cancelController.motion.value < -20)
        cancelController.stepSpringFrame(at: cancelTime.addingTimeInterval(0.120))
        #expect(cancelController.motion.value < -10)
        cancelController.stepSpringFrame(at: cancelTime.addingTimeInterval(0.9))
        #expect(!cancelController.isSettling)
        #expect(cancelController.motion.value == 0)
    }

    @Test("Track selection runs before starting the spring clock and preserves motion across synchronous syncTrack")
    func selectPrecedesSpringStartClock() {
        let controller = controller(.compact)
        var time = Date(timeIntervalSinceReferenceDate: 500)
        controller.nowProvider = { time }
        controller.syncTrack(song: entry(1).track, queueIndex: 1)

        controller.panBegan(translation: 0, distance: 200, previous: entry(0), next: entry(2))
        controller.panChanged(translation: -70, previous: entry(0), next: entry(2))
        controller.panEnded(
            translation: -70,
            velocity: -500,
            song: entry(1).track,
            previous: entry(0),
            next: entry(2),
            reduceMotion: false
        ) { selectedIndex in
            #expect(selectedIndex == 2)
            // Simulate synchronous playback-switch work and immediate track sync before release spring starts.
            time.addTimeInterval(0.060)
            controller.syncTrack(song: entry(2).track, queueIndex: 2)
        }

        #expect(controller.isSettling)
        #expect(abs(controller.motion.value - 130) < 0.01)

        // Sampling 80ms after select returns must reflect dt = 0.080s, not 0.140s.
        let expectedAt80ms: CGFloat = 130 + TrackSwipeController.spring.value(
            target: CGFloat(-130),
            initialVelocity: CGFloat(-500),
            time: 0.080
        )
        controller.stepSpringFrame(at: time.addingTimeInterval(0.080))
        #expect(abs(controller.motion.value - expectedAt80ms) < 0.01)
    }

    @Test("Rearming requires a real pullback, and reduced motion settles immediately")
    func feedbackRearm() {
        let controller = controller()
        var haptics = 0
        controller.feedbackHandler = { haptics += 1 }
        begin(controller, -220)
        for x: CGFloat in [-190, -225, -180, -210] {
            controller.panChanged(translation: x, previous: entry(0), next: entry(2))
        }
        #expect(haptics == 1)
        controller.panChanged(translation: -160, previous: entry(0), next: entry(2))
        var selected: Int?
        controller.panEnded(translation: -220, velocity: 0, song: entry(1).track,
                            previous: entry(0), next: entry(2, artist: "Another"), reduceMotion: true) { selected = $0 }
        #expect(selected == 2)
        #expect(haptics == 2)
        #expect(!controller.isActive)
        #expect(controller.motion.value == 0)
        #expect(controller.pinnedArtistDuringTransition == nil)
    }

    @Test("Compact header swipe keeps 1:1 title travel and commits at slot threshold")
    func compactHeaderDirectTravel() {
        let controller = controller()
        var haptics = 0
        controller.feedbackHandler = { haptics += 1 }
        controller.panBegan(translation: -50, distance: 185, triggerDistance: nil,
                            previous: entry(0), next: entry(2))
        #expect(abs(controller.motion.value + 50) < 0.001)
        #expect(haptics == 0)
        controller.panChanged(translation: -108, previous: entry(0), next: entry(2))
        #expect(haptics == 1)
        #expect(end(controller, -108) == 2)
        #expect(haptics == 1)
    }

    @Test("First and last track rubber bands are continuous at every sampled takeover")
    func rubberBandTakeover() {
        for sign: CGFloat in [-1, 1] {
            for delay in [0.0, 0.008, 0.032, 0.06, 0.1] {
                let controller = controller()
                let previous = sign > 0 ? nil : entry(0)
                let next = sign < 0 ? nil : entry(2)
                var time = Date(timeIntervalSinceReferenceDate: 100)
                controller.nowProvider = { time }
                controller.feedbackHandler = { Issue.record("Haptic at unavailable edge") }
                controller.panBegan(translation: sign * 390, distance: 185, triggerDistance: 289.44,
                                    previous: previous, next: next)
                #expect(abs(controller.motion.value) < 185 * 0.45)
                controller.panEnded(translation: sign * 390, velocity: 0, song: entry(1).track,
                                    previous: previous, next: next, reduceMotion: false) { _ in Issue.record("Edge commit") }
                time.addTimeInterval(delay)
                controller.stepSpringFrame(at: time)
                let before = controller.motion.value
                controller.panBegan(translation: 0, distance: 185, triggerDistance: 289.44, previous: previous, next: next)
                #expect(controller.motion.value == before)
                controller.panChanged(translation: sign * 0.001, previous: previous, next: next)
                #expect(abs(controller.motion.value - before) < 0.002)
            }
        }
    }

    @Test("Only valid title widths are published and each drag freezes its latest measurement")
    func distanceSession() {
        let controller = controller()
        controller.recordTitle(size: .zero, pageDistance: nil)
        #expect(controller.activeDistance == nil)
        controller.recordTitle(size: .zero, pageDistance: 278)
        controller.recordTitle(size: CGSize(width: 1, height: 48), pageDistance: nil)
        #expect(controller.activeDistance == 278)
        controller.recordTitle(size: CGSize(width: 161, height: 48), pageDistance: nil)
        let trigger = TrackSwipeThresholds.fullScreenTriggerDistance(viewportWidth: 402)
        begin(controller, 10, slot: 278)
        controller.recordTitle(size: CGSize(width: 270, height: 48), pageDistance: nil)
        controller.panChanged(translation: trigger, previous: entry(0), next: entry(2))
        #expect(abs(controller.motion.value - 185 * 0.58) < 0.001)
        #expect(end(controller, trigger) == 0)
        #expect(abs(controller.motion.value + 185 * 0.42) < 0.001)
        controller.finishSettling()
        begin(controller, trigger)
        #expect(abs(controller.motion.value - 294 * 0.58) < 0.001)
    }

    @Test("Cancellation, external changes and rotation cannot restart via stale changed events")
    func cancelledSequence() {
        let controller = controller()
        controller.syncTrack(song: entry(1).track, queueIndex: 1)
        controller.feedbackHandler = { Issue.record("Stale haptic") }
        for reason in 0..<4 {
            begin(controller, 80)
            switch reason {
            case 0: controller.cancelMotion()
            case 1: controller.syncTrack(song: entry(2).track, queueIndex: 2)
            case 2: controller.viewportChanged(from: CGSize(width: 402, height: 778), to: CGSize(width: 778, height: 402))
            default: controller.panCancelled(reduceMotion: true)
            }
            controller.panChanged(translation: 350, previous: entry(0), next: entry(2))
            #expect(!controller.isActive)
            #expect(controller.motion.value == 0)
            #expect(end(controller, 350) == nil)
        }
    }

    @Test("Landscape hit area follows the rendered title, including both ends of its fade")
    func landscapeHeader() {
        func policy(_ page: NowPlayingPage, _ raw: CGFloat) -> NowPlayingTrackSwipeHitPolicy {
            let layout = LandscapeSongHeaderLayout(page: page, height: 400, rawPoints: raw)
            let frame = layout.visibleFrame(minX: 388, size: CGSize(width: 290, height: 50))
            return NowPlayingTrackSwipeHitPolicy(
                page: page, mode: .landscapeColumns(artworkMaxX: 348, controlsMinX: 388,
                                                     progressTopY: 130.5, compactHeaderFrame: frame)
            )
        }
        for page in [NowPlayingPage.lyrics, .queue] {
            let visible = policy(page, 0)
            #expect(visible.allowsCompactHeaderTouch(at: CGPoint(x: 450, y: 60)))
            #expect(visible.allowsTouch(at: CGPoint(x: 450, y: 94)))
            #expect(!visible.allowsTouch(at: CGPoint(x: 700, y: 74)))
            #expect(!visible.allowsTouch(at: CGPoint(x: 450, y: 150)))
            #expect(visible.allowsTouch(at: CGPoint(x: 100, y: 200)))
        }
        let point = CGPoint(x: 470, y: 32)
        #expect(policy(.queue, -43).allowsTouch(at: point))
        #expect(!policy(.queue, -44).allowsTouch(at: point))
        #expect(!policy(.queue, 220).allowsTouch(at: CGPoint(x: 470, y: 290)))
        #expect(policy(.lyrics, -100).allowsTouch(at: CGPoint(x: 470, y: 74)))
        #expect(policy(.artwork, 0).allowsTouch(at: CGPoint(x: 450, y: 130)))
        #expect(!policy(.artwork, 0).allowsTouch(at: CGPoint(x: 450, y: 130.5)))
    }

    @Test("Portrait title excludes artwork, actions, grabber and clipped queue content at touch time")
    func livePortraitHeader() {
        let queue = QueueHeaderOffset()
        queue.viewportHeight = 400
        func policy(_ page: NowPlayingPage = .queue) -> NowPlayingTrackSwipeHitPolicy {
            let title = NowPlayingTrackSwipeHitPolicy.portraitHeader(
                page: page, contentMinX: 32, size: headerFrame.size, queue: queue,
                layout: ReferenceNowPlayingLayout(), progressTop: 477
            )
            return NowPlayingTrackSwipeHitPolicy(
                page: page,
                mode: .portrait(contentMinX: 32, contentMaxX: 370, progressTopY: 477, compactHeaderFrame: title),
                dismissalFrame: CGRect(x: 163, y: 0, width: 76, height: 44)
            )
        }
        for page in [NowPlayingPage.lyrics, .queue] {
            let header = policy(page)
            for x in [60, 110, 300, 350] {
                #expect(!header.allowsTouch(at: CGPoint(x: x, y: 55)))
            }
            #expect(!header.allowsTouch(at: CGPoint(x: 201, y: 38)))
            #expect(header.allowsTouch(at: CGPoint(x: 125, y: 38)))
            #expect(header.allowsTouch(at: CGPoint(x: 201, y: 66)))
        }
        let probe = { @MainActor in policy().allowsTouch(at: CGPoint(x: 125, y: 24)) }
        #expect(!probe())
        queue.rawPoints = -40
        #expect(probe())
        #expect(!policy().allowsTouch(at: CGPoint(x: 125, y: 17)))
        queue.rawPoints = -74
        #expect(!probe())
        queue.rawPoints = 365
        #expect(policy().allowsTouch(at: CGPoint(x: 125, y: 405)))
        #expect(!policy().allowsTouch(at: CGPoint(x: 125, y: 420)))
        queue.rawPoints = 400
        #expect(!policy().allowsTouch(at: CGPoint(x: 125, y: 440)))
        #expect(policy(.lyrics).allowsTouch(at: CGPoint(x: 125, y: 55)))
    }

    private func coordinator(_ controller: TrackSwipeController) -> NowPlayingRootTrackSwipeInstaller.Coordinator {
        let policy = NowPlayingTrackSwipeHitPolicy(page: .lyrics, mode: portraitModeWithHeader)
        return NowPlayingRootTrackSwipeInstaller(
            controller: controller, safeInsets: UIEdgeInsets(top: 20, left: 0, bottom: 12, right: 0),
            gestureRole: { _ in nil }, shouldReceiveTouch: { policy.target(at: $0, view: $1) },
            onStart: { _, _ in }, onChange: { _ in }, onEnd: { _, _ in }, onCancel: {}
        ).makeCoordinator()
    }

    @Test("Only a header touch gives the root pan priority over the touched scroll pan")
    func scrollPriority() throws {
        let controller = controller()
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 778))
        let coordinator = coordinator(controller)
        coordinator.attach(to: host, referenceView: host)
        let pan = try #require(controller.rootPan)
        #expect(pan.maximumNumberOfTouches == 1)
        let queue = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
        queue.panGestureRecognizer.name = PlayerInteraction.queueScrollGestureName
        let plain = UIScrollView()
        let native = NativeLyricsScrollView(frame: .zero, style: .plain)
        let unrelated = UIScrollView()
        for scroll in [queue, plain, native] as [UIScrollView] {
            host.addSubview(scroll)
            let child = UIView()
            scroll.addSubview(child)
            #expect(coordinator.receive(at: CGPoint(x: 130, y: 55), in: host.bounds, view: child))
            #expect(coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: scroll.panGestureRecognizer))
            #expect(!coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: unrelated.panGestureRecognizer))
            #expect(!coordinator.gestureRecognizer(pan, shouldRecognizeSimultaneouslyWith: scroll.panGestureRecognizer))
            #expect(!coordinator.receive(at: CGPoint(x: 130, y: 260), in: host.bounds, view: child))
            #expect(!coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: scroll.panGestureRecognizer))
        }
        final class StubPanGestureRecognizer: UIPanGestureRecognizer {
            var stubTranslation: CGPoint = .zero
            override func translation(in view: UIView?) -> CGPoint { stubTranslation }
        }
        let stubPan = StubPanGestureRecognizer()
        host.addGestureRecognizer(stubPan)
        stubPan.stubTranslation = CGPoint(x: 24, y: 15)
        #expect(coordinator.gestureRecognizerShouldBegin(stubPan))
        stubPan.stubTranslation = CGPoint(x: 15, y: 24)
        #expect(!coordinator.gestureRecognizerShouldBegin(stubPan))
        let slider = UISlider()
        let thumb = UIView()
        slider.addSubview(thumb)
        #expect(!coordinator.receive(at: CGPoint(x: 130, y: 55), in: host.bounds, view: thumb))
        #expect(coordinator.receive(at: CGPoint(x: 130, y: 55), in: host.bounds, view: UIButton()))
        #expect(!coordinator.receive(at: CGPoint(x: -1, y: 12), in: host.bounds, view: host))
        #expect(!coordinator.receive(at: CGPoint(x: 403, y: 12), in: host.bounds, view: host))
        #expect(coordinator.receive(at: CGPoint(x: 10, y: -19), in: host.bounds, view: host))
        #expect(!coordinator.receive(at: CGPoint(x: 10, y: -21), in: host.bounds, view: host))
    }

    @Test("Changing host or detaching cancels the session and removes the root recognizer")
    func hostLifecycle() throws {
        let controller = controller()
        let coordinator = coordinator(controller)
        let first = UIView()
        let second = UIView()
        coordinator.attach(to: first, referenceView: first)
        let pan = try #require(controller.rootPan)
        begin(controller, -100)
        coordinator.attach(to: first, referenceView: first)
        #expect(controller.isDragging)
        coordinator.attach(to: second, referenceView: second)
        #expect(!controller.isActive)
        #expect(pan.view === second)
        #expect(first.gestureRecognizers?.contains(pan) != true)
        begin(controller, -100)
        coordinator.detach()
        controller.panChanged(translation: -350, previous: entry(0), next: entry(2))
        #expect(end(controller, -350) == nil)
        #expect(controller.rootPan == nil)
        #expect(pan.view == nil)
    }
}
