import SwiftUI
import XCTest
@testable import FrontAMPlayer

@MainActor final class MenuAppearanceTests: XCTestCase {
    func testMenuUsesItsCurrentPositionInThePlayerBackdrop() {
        let geometry = NowPlayingGeometry()
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 400, height: 800)) as! UIWindow
        let surface = UIView(frame: window.bounds)
        let control = UIView(frame: CGRect(x: 330, y: 0, width: 44, height: 44))
        window.addSubview(surface)
        window.addSubview(control)
        geometry.backdropAnchor.view = surface
        XCTAssertEqual(geometry.menuScheme(at: control), .dark)

        let dark = NowPlayingBackdropPalette.Swatch(red: 0.1, green: 0.1, blue: 0.1)
        let light = NowPlayingBackdropPalette.Swatch(red: 0.9, green: 0.9, blue: 0.9)
        geometry.palette = NowPlayingBackdropPalette(
            swatches: [dark, dark, light, dark, dark, light, dark, dark, dark], seed: 0)
        XCTAssertEqual(geometry.menuScheme(at: control), .light)
        control.frame.origin.y = 728
        XCTAssertEqual(geometry.menuScheme(at: control), .dark)

        surface.frame.size = CGSize(width: 800, height: 400)
        control.frame.origin = CGPoint(x: 330, y: 0)
        XCTAssertEqual(geometry.menuScheme(at: control), .dark)
        control.frame.origin.x = 744
        XCTAssertEqual(geometry.menuScheme(at: control), .light)
        control.removeFromSuperview()
        XCTAssertEqual(geometry.menuScheme(at: control), .dark)
    }

    func testCenteredAlertAndRouteControlReadDifferentBackdropPositions() {
        let geometry = NowPlayingGeometry()
        geometry.backdropFrame = CGRect(x: -10, y: -40, width: 400, height: 800)
        XCTAssertEqual(geometry.presentationColorScheme, .dark)
        XCTAssertEqual(geometry.scheme(at: CGPoint(x: 190, y: 720)), .dark)

        let dark = NowPlayingBackdropPalette.Swatch(red: 0.1, green: 0.1, blue: 0.1)
        let light = NowPlayingBackdropPalette.Swatch(red: 0.9, green: 0.9, blue: 0.9)
        geometry.palette = NowPlayingBackdropPalette(
            swatches: [dark, dark, dark, dark, light, dark, dark, dark, dark], seed: 0)

        XCTAssertEqual(geometry.presentationColorScheme, .light)
        XCTAssertEqual(geometry.scheme(at: CGPoint(x: 190, y: 360)), .light)
        XCTAssertEqual(geometry.scheme(at: CGPoint(x: 190, y: 720)), .dark)
    }

    func testArtistMenuButtonStaysOutsidePlusLighterAndMaskedTrackSwipeLayers() throws {
        final class StubSource: PlayerPlaybackSource {
            let track = PlayerTrack(
                id: "1",
                title: "詩",
                artists: "心华 / doriko / 茶米 DEVI",
                albumTitle: "心華",
                coverURL: nil,
                duration: 246
            )
            var tracks: [PlayerTrack] { [track] }
            var currentTrack: PlayerTrack? { track }
            var currentQueueIndex: Int { 0 }
            var isPlaying = true
            var isLoading: Bool { false }
            var issue: String? { nil }
            var duration: Double { 246 }
            var progress: Double { 60 }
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
            var autoplaySubtitle: String { "将继续播放类似音乐" }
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

        let state = PlayerState(source: StubSource())
        let actions = PlayerActions(
            isFavorite: { _ in false },
            toggleFavorite: { _ in },
            addToPlaylist: { _ in },
            openAlbum: { _ in },
            openArtist: { _ in },
            artistNames: { _ in ["心华", "doriko", "茶米 DEVI"] }
        )
        let services = PlayerServices(
            actions: actions,
            lyrics: PlayerLyricsSource(load: { _ in
                PlayerLyrics(lines: [PlayerLyricLine(id: 0, time: 0, text: "歌词")])
            }),
            artwork: PlayerArtworkProvider(cached: { _ in nil }, load: { _ in UIImage() })
        )

        func findArtistButtons(in view: UIView) -> [UIButton] {
            var found: [UIButton] = []
            if let button = view as? UIButton, button.accessibilityHint == "打开歌曲位置菜单" {
                found.append(button)
            }
            for subview in view.subviews {
                found.append(contentsOf: findArtistButtons(in: subview))
            }
            return found
        }

        for page in [NowPlayingPage.artwork, .lyrics] {
            let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 874)) as! UIWindow
            let host = UIHostingController(
                rootView: FullScreenPlayerView(player: state, services: services, initialPage: page)
            )
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            host.view.layoutIfNeeded()

            let buttons = findArtistButtons(in: host.view)
            XCTAssertFalse(buttons.isEmpty, "Expected artist menu button on \(page)")

            for button in buttons {
                XCTAssertNotNil(button.menu)
                var cursor: UIView? = button
                while let view = cursor, view !== host.view {
                    XCTAssertNil(
                        view.layer.compositingFilter,
                        "Artist menu button must not inherit a compositingFilter (e.g. plusLighter) on \(page)"
                    )
                    if let mask = view.layer.mask {
                        XCTAssertGreaterThan(
                            mask.bounds.height, 200,
                            "Artist menu button must not be clipped by a row-level edge-fade mask on \(page)"
                        )
                    }
                    cursor = view.superview
                }
            }
            window.isHidden = true
        }
    }
}
