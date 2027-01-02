import SwiftUI
import UIKit
import XCTest
@testable import FrontAMPlayer

@MainActor
final class PlayerSingAlongTests: XCTestCase {
    private let track = PlayerTrack(
        id: "netease:1:100",
        title: "Test",
        artists: "Artist",
        albumTitle: "Album",
        coverURL: nil,
        duration: 180
    )

    func testPhoneLyricsKeepsSingAlongAccessibleAcrossRotationAndTypeChanges() {
        let model = PlayerSingAlong()
        model.isAvailable = { _ in true }
        model.syncState(isEnabled: true, vocalLevel: 0.25)
        for accessibility in [false, true] {
            XCTAssertEqual(PhoneSingAlongPlacement(wide: true, accessibilitySize: accessibility), .overlay)
            XCTAssertEqual(PhoneSingAlongPlacement(wide: false, accessibilitySize: accessibility),
                           accessibility ? .stacked : .overlay)
        }
        model.setVocalLevel(0.6, for: track)
        model.setEnabled(false, for: track)
        XCTAssertEqual(model.state, .init(isEnabled: false, vocalLevel: 0.6))
    }

    func testSetVocalLevelEmitsOnChangeDuringAdjustmentAndHonorsBoundaries() {
        let model = PlayerSingAlong()
        var events: [PlayerSingAlong.State] = []
        model.onChange = { _, state in events.append(state) }

        model.setEnabled(true, for: track)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.last, .init(isEnabled: true, vocalLevel: PlayerSingAlong.defaultVocalLevel))

        // Delta smaller than 0.005 is ignored away from boundaries.
        model.setVocalLevel(PlayerSingAlong.defaultVocalLevel + 0.002, for: track)
        XCTAssertEqual(events.count, 1)

        // Meaningful drag emits immediately.
        model.setVocalLevel(0.25, for: track)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events.last?.vocalLevel ?? -1, 0.25, accuracy: 0.0001)

        // Tiny step reaching exact 0 boundary still emits.
        model.setVocalLevel(0.002, for: track)
        let afterNearZero = events.count
        model.setVocalLevel(-0.5, for: track)
        XCTAssertEqual(events.count, afterNearZero + 1)
        XCTAssertEqual(events.last?.vocalLevel, 0)

        // Tiny step reaching exact 1 boundary still emits.
        model.setVocalLevel(0.998, for: track)
        let afterNearOne = events.count
        model.setVocalLevel(1.5, for: track)
        XCTAssertEqual(events.count, afterNearOne + 1)
        XCTAssertEqual(events.last?.vocalLevel, 1)
    }

    func testSyncStateUpdatesWithoutTriggeringOnChange() {
        let model = PlayerSingAlong()
        var callCount = 0
        model.onChange = { _, _ in callCount += 1 }
        model.isAdjusting = true

        model.syncState(isEnabled: true, vocalLevel: 0.3)
        XCTAssertTrue(model.isEnabled)
        XCTAssertEqual(model.vocalLevel, 0.3, accuracy: 0.0001)
        XCTAssertEqual(callCount, 0)

        // Turning off via syncState clears isAdjusting and preserves vocalLevel when nil.
        model.syncState(isEnabled: false)
        XCTAssertFalse(model.isEnabled)
        XCTAssertFalse(model.isAdjusting)
        XCTAssertEqual(model.vocalLevel, 0.3, accuracy: 0.0001)
        XCTAssertEqual(callCount, 0)
    }

    func testNotifyAvailabilityChangedBumpsRevisionAndDrivesCanPresent() {
        let model = PlayerSingAlong()
        var available = false
        model.isAvailable = { _ in available }

        let before = model.availabilityRevision
        XCTAssertFalse(model.canPresent(for: track))

        available = true
        model.notifyAvailabilityChanged()
        XCTAssertGreaterThan(model.availabilityRevision, before)
        XCTAssertTrue(model.canPresent(for: track))

        model.syncState(isEnabled: true)
        XCTAssertTrue(model.isActive(for: track))

        available = false
        model.notifyAvailabilityChanged()
        XCTAssertFalse(model.canPresent(for: track))
        XCTAssertFalse(model.isActive(for: track))
    }

    func testSingAlongBadgeIlluminatesSynchronouslyOnFirstFrameAndRespectsReduceMotion() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)

        // Frame 0 (now == start) must illuminate immediately without waiting for an async .task hop.
        XCTAssertTrue(
            NowPlayingSingAlongBadge.shouldIlluminate(
                activationDate: start,
                reducesMotion: false,
                finishedActivationDate: nil,
                now: start
            )
        )
        XCTAssertEqual(
            NowPlayingSingAlongBadge.remainingIlluminationDuration(
                from: start,
                reducesMotion: false,
                now: start
            ) ?? -1,
            NowPlayingSingAlongBadge.illuminationDuration,
            accuracy: 0.001
        )

        // Mid-window continues illuminating with remaining duration.
        let mid = start.addingTimeInterval(2.25)
        XCTAssertTrue(
            NowPlayingSingAlongBadge.shouldIlluminate(
                activationDate: start,
                reducesMotion: false,
                finishedActivationDate: nil,
                now: mid
            )
        )
        XCTAssertEqual(
            NowPlayingSingAlongBadge.remainingIlluminationDuration(
                from: start,
                reducesMotion: false,
                now: mid
            ) ?? -1,
            2.75,
            accuracy: 0.001
        )

        // Marking this activation finished stops illumination, while a newer activation starts immediately.
        XCTAssertFalse(
            NowPlayingSingAlongBadge.shouldIlluminate(
                activationDate: start,
                reducesMotion: false,
                finishedActivationDate: start,
                now: mid
            )
        )
        let restarted = start.addingTimeInterval(3.0)
        XCTAssertTrue(
            NowPlayingSingAlongBadge.shouldIlluminate(
                activationDate: restarted,
                reducesMotion: false,
                finishedActivationDate: start,
                now: restarted
            )
        )

        // Past the 5s window, Reduce Motion, or nil activationDate all suppress illumination.
        let expired = start.addingTimeInterval(NowPlayingSingAlongBadge.illuminationDuration)
        XCTAssertFalse(
            NowPlayingSingAlongBadge.shouldIlluminate(
                activationDate: start,
                reducesMotion: false,
                finishedActivationDate: nil,
                now: expired
            )
        )
        XCTAssertNil(
            NowPlayingSingAlongBadge.remainingIlluminationDuration(
                from: start,
                reducesMotion: false,
                now: expired
            )
        )
        XCTAssertFalse(
            NowPlayingSingAlongBadge.shouldIlluminate(
                activationDate: start,
                reducesMotion: true,
                finishedActivationDate: nil,
                now: start
            )
        )
        XCTAssertNil(
            NowPlayingSingAlongBadge.remainingIlluminationDuration(
                from: start,
                reducesMotion: true,
                now: start
            )
        )
        XCTAssertFalse(
            NowPlayingSingAlongBadge.shouldIlluminate(
                activationDate: nil,
                reducesMotion: false,
                finishedActivationDate: nil,
                now: start
            )
        )
    }

    func testStackedAccessibilitySingAlongPreventsAutoHideDuringPressAndAdjustment() throws {
        // Even if LyricsControlsTouchObserver resets touchesControls to false when TouchView begins,
        // pressingSingAlong or adjustingSingAlong must keep auto-hide suppressed.
        let pressingTouches = LyricsControlsIdle.isTouchActive(
            touchesControls: false,
            pressingSingAlong: true,
            adjustingSingAlong: false
        )
        XCTAssertTrue(pressingTouches)
        XCTAssertFalse(
            LyricsControlsIdle.shouldScheduleHide(
                onLyricsPage: true,
                controlsVisible: true,
                voiceOver: false,
                playerActive: true,
                touching: pressingTouches,
                transitioning: false,
                isPlaying: true
            )
        )

        let adjustingTouches = LyricsControlsIdle.isTouchActive(
            touchesControls: false,
            pressingSingAlong: false,
            adjustingSingAlong: true
        )
        XCTAssertTrue(adjustingTouches)
        XCTAssertFalse(
            LyricsControlsIdle.shouldScheduleHide(
                onLyricsPage: true,
                controlsVisible: true,
                voiceOver: false,
                playerActive: true,
                touching: adjustingTouches,
                transitioning: false,
                isPlaying: true
            )
        )

        let idleTouches = LyricsControlsIdle.isTouchActive(
            touchesControls: false,
            pressingSingAlong: false,
            adjustingSingAlong: false
        )
        XCTAssertFalse(idleTouches)
        XCTAssertTrue(
            LyricsControlsIdle.shouldScheduleHide(
                onLyricsPage: true,
                controlsVisible: true,
                voiceOver: false,
                playerActive: true,
                touching: idleTouches,
                transitioning: false,
                isPlaying: true
            )
        )

        // Mount NowPlayingBottomControls in stacked accessibility mode and verify the sing-along
        // touch surface and pressing callback are wired cleanly.
        final class StubSource: PlayerPlaybackSource {
            let track: PlayerTrack
            init(track: PlayerTrack) { self.track = track }
            var tracks: [PlayerTrack] { [track] }
            var currentTrack: PlayerTrack? { track }
            var currentQueueIndex: Int { 0 }
            var isPlaying = true
            var isLoading: Bool { false }
            var issue: String? { nil }
            var duration: Double { 180 }
            var progress: Double { 30 }
            var isCrossfadeEnabled: Bool { false }
            var crossfadeAccessibilityLabel: String { "AutoMix 智能衔接" }
            var isShuffled: Bool { false }
            var repeatMode: PlayerRepeatMode { .off }
            var canPlayNext: Bool { false }
            var canPlayPrevious: Bool { false }
            var canAutomaticallyContinue: Bool { false }
            var isAutomaticContinuationEnabled: Bool { false }
            var automaticContinuationDescription: String { "" }
            var automaticContinuationStartID: UUID? { nil }
            var autoplaySubtitle: String { "" }
            var previousInOrder: PlayerAdjacentTrack? { nil }
            var nextInOrder: PlayerAdjacentTrack? { nil }
            var upcoming: [PlayerAdjacentTrack] { [] }
            var upcomingQueueVersion: PlayerQueueVersion { PlayerQueueVersion(revision: 1, index: 0, repeatMode: .off) }
            var upcomingQueueEntries: [PlayerQueueEntry] { [] }
            func togglePlayback() {}
            func seek(to value: Double) {}
            func next() {}
            func previous() {}
            func skip(toQueueIndex index: Int) {}
            func playFromQueue(at index: Int) {}
            func enqueue(_ track: PlayerTrack, next: Bool) {}
            func toggleShuffle() {}
            func cycleRepeatMode() {}
            func toggleCrossfade() {}
            func toggleAutomaticContinuation() {}
            func moveUpcomingQueueItems(fromOffsets source: IndexSet, toOffset destination: Int) {}
            func removeFromQueue(at index: Int) {}
        }

        let state = PlayerState(source: StubSource(track: track))
        let actions = PlayerActions(
            isFavorite: { _ in false },
            toggleFavorite: { _ in },
            addToPlaylist: { _ in },
            openAlbum: { _ in },
            openArtist: { _ in }
        )
        actions.singAlong.isAvailable = { _ in true }
        actions.singAlong.syncState(isEnabled: true, vocalLevel: 0.4)

        var pressingEvents: [Bool] = []
        let controls = NowPlayingBottomControls(
            song: track,
            page: .lyrics,
            onPageTap: { _ in },
            hasLyrics: true,
            showsLyricsOptions: false,
            singAlong: actions.singAlong,
            onSingAlongPressingChange: { pressingEvents.append($0) },
            onSingAlongInteraction: {},
            isInterfaceHidden: false
        )
        .environment(state)
        .environment(actions)
        .environment(\.dynamicTypeSize, .accessibility3)

        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
        let host = UIHostingController(rootView: controls)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.view.layoutIfNeeded()

        func findView(id: String, in root: UIView) -> UIView? {
            if root.accessibilityIdentifier == id { return root }
            for sub in root.subviews {
                if let found = findView(id: id, in: sub) { return found }
            }
            return nil
        }

        let touchView = try XCTUnwrap(findView(id: "player.lyrics.singAlong", in: host.view))
        XCTAssertTrue(touchView.gestureRecognizers?.contains(where: { $0 is UILongPressGestureRecognizer }) == true)
        XCTAssertTrue(pressingEvents.isEmpty)
    }

    func testLandscapeBelowAccessoryYieldsSpaceWhenSingAlongExpands() {
        let model = PlayerSingAlong()
        model.isAvailable = { _ in true }
        var belowFrames: [CGRect] = []
        let spacing: CGFloat = 12
        let diameter = NowPlayingSingAlongButton<EmptyView>.visualDiameter

        struct AccessoryProbe: View {
            let model: PlayerSingAlong
            let track: PlayerTrack
            let spacing: CGFloat
            let onFrame: (CGRect) -> Void

            var body: some View {
                ZStack(alignment: .topTrailing) {
                    Color.clear
                    NowPlayingSingAlongButton(
                        model: model,
                        track: track,
                        expansionAlignment: .topTrailing,
                        belowSpacing: spacing
                    ) {
                        Color.clear
                            .frame(width: 38, height: 38)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("probe")) } action: {
                                onFrame($0)
                            }
                    }
                }
                .frame(width: 240, height: 320)
                .coordinateSpace(name: "probe")
            }
        }

        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 240, height: 320)) as! UIWindow
        let host = UIHostingController(rootView: AccessoryProbe(
            model: model,
            track: track,
            spacing: spacing,
            onFrame: { belowFrames.append($0) }
        ))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func pump(_ duration: TimeInterval) {
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(duration))
            host.view.layoutIfNeeded()
        }

        pump(0.08)
        let offY = belowFrames.last?.minY ?? -1
        XCTAssertEqual(offY, diameter + spacing, accuracy: 1.0)

        // Enabling sing-along stretches capsule to 2x height, pushing below accessory down by +diameter.
        model.syncState(isEnabled: true, vocalLevel: 0.4)
        pump(0.95)
        let onY = belowFrames.last?.minY ?? -1
        XCTAssertEqual(onY, diameter * 2 + spacing, accuracy: 1.0)

        // Adjusting vocal level expands capsule to 4x height, pushing below accessory down to 4*diameter + spacing.
        model.isAdjusting = true
        pump(0.35)
        let adjustingY = belowFrames.last?.minY ?? -1
        XCTAssertEqual(adjustingY, diameter * 4 + spacing, accuracy: 1.0)
    }
}
