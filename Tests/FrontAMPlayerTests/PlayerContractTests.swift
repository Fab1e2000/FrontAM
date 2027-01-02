import XCTest
import SwiftUI
import Observation
@testable import FrontAMPlayer

@MainActor final class PlayerContractTests: XCTestCase {
    func testPlaybackReadsStayLiveWithoutPublishingAnotherQueue() {
        let owner = TestPlaybackSource()
        let player = PlayerState(source: owner)
        var titleChanges = 0
        withObservationTracking { _ = player.currentTrack?.title } onChange: {
            MainActor.assumeIsolated { titleChanges += 1 }
        }
        owner.progress = 15
        XCTAssertEqual(player.progress, 15)
        XCTAssertEqual(titleChanges, 0)
        owner.currentTrack = PlayerTrack(id: "other", title: "Other", artists: "Artist", albumTitle: "Album", coverURL: nil, duration: 120)
        XCTAssertEqual(player.currentTrack?.id, "other")
        XCTAssertEqual(titleChanges, 1)
        XCTAssertTrue(player.upcomingQueueEntries.isEmpty)
    }

    func testCommandsReachTheSameOwnerAndSeparatePlayersStayIndependent() {
        let first = TestPlaybackSource(), second = TestPlaybackSource()
        let player = PlayerState(source: first), other = PlayerState(source: second)
        player.togglePlayback()
        player.seek(to: 42)
        player.next()
        player.next()
        player.moveUpcomingQueueItems(fromOffsets: [0], toOffset: 2)
        player.removeFromQueue(at: 3)
        XCTAssertTrue(first.isPlaying)
        XCTAssertEqual(first.progress, 42)
        XCTAssertEqual(first.commands, ["next", "next", "move:0:2", "remove:3"])
        XCTAssertFalse(other.isPlaying)
        XCTAssertEqual(other.progress, 0)
        XCTAssertTrue(second.commands.isEmpty)
    }

    func testPublicRootAcceptsHostServicesAndAnOptionalContainerModifier() {
        let owner = TestPlaybackSource()
        let player = PlayerState(source: owner)
        let services = makeServices()
        let root = FullScreenPlayerView(player: player, services: services)
        let decorated = FullScreenPlayerView(player: player, services: services, initialPage: .queue,
                                             artworkTransition: TestTransition())
        _ = root.body
        _ = decorated.body
    }

    func testArtworkProviderPreservesRequestDimensionsAndForwardsPreparation() async throws {
        var prepared: [String] = [], requests: [PlayerArtworkRequest] = []
        let image = UIImage()
        let provider = PlayerArtworkProvider(cached: { _ in image }, load: { request in
            requests.append(request); return image
        }, prefetch: { requests.append(contentsOf: $0) }, prepare: { prepared.append($0) })
        let request = PlayerArtworkRequest(url: URL(fileURLWithPath: "/cover"), pixelWidth: 320, pixelHeight: 240, fits: true)
        provider.prepare("opaque-resource")
        provider.prepare(nil)
        XCTAssertTrue(provider.cached(request) === image)
        let loaded = try await provider.load(request)
        XCTAssertTrue(loaded === image)
        await provider.prefetch([request])
        XCTAssertEqual(requests, [request, request])
        XCTAssertEqual(prepared, ["opaque-resource"])
    }

    func testLyricsServiceUsesOpaqueIdentityAndHostRevision() async throws {
        let revision = Revision()
        let provider = PlayerLyricsSource(revision: { revision.value }, load: { id in
            PlayerLyrics(lines: [.init(id: 9, time: 3, text: id)])
        })
        let document = try await provider.load(trackID: "arbitrary/identity")
        XCTAssertEqual(document.lines.first?.text, "arbitrary/identity")
        XCTAssertEqual(document.activeLine(at: 3), 9)
        revision.value = 2
        XCTAssertEqual(provider.contentRevision, 2)
    }

    func testRowMenuPlaysTheSelectedOccurrenceEvenWhenSongIsCurrent() throws {
        let owner = TestPlaybackSource()
        owner.isPlaying = true
        let track = try XCTUnwrap(owner.currentTrack)
        let player = PlayerState(source: owner)
        var plays = 0
        var configuration: SongMenuConfiguration?
        let menu = SongMenuHost(track: track, play: { plays += 1 }) { value in
            configuration = value
            return Color.clear
        }
        let renderer = ImageRenderer(content: menu.environment(player).environment(makeServices().actions).frame(width: 4, height: 4))
        XCTAssertNotNil(renderer.uiImage)
        let command = try XCTUnwrap(configuration?.primary.first(where: { $0.id == "play" }))
        XCTAssertEqual(command.systemImage, "play.fill")
        command.perform()
        XCTAssertEqual(plays, 1)
        XCTAssertTrue(owner.isPlaying)
    }

    func testHostCanSuppressUnresolvableArtistDestinations() throws {
        let track = try XCTUnwrap(TestPlaybackSource().currentTrack)
        let actions = PlayerActions(isFavorite: { _ in false }, toggleFavorite: { _ in },
            addToPlaylist: { _ in }, openAlbum: { _ in }, openArtist: { _ in }, artistNames: { _ in [] })
        XCTAssertTrue(actions.artistNames(for: track).isEmpty)
        XCTAssertEqual(makeServices().actions.artistNames(for: track), [track.artists])
    }

    func testAdjustableProgressReadsTheLiveValueBeforeEachAdjustment() {
        let slider = NowPlayingScrubbingSlider()
        slider.maximumValue = 120
        slider.value = 6
        var presentedProgress: TimeInterval = 31
        slider.currentAccessibilityProgress = { presentedProgress }

        XCTAssertEqual(slider.accessibilityValue, "0:31，共 2:00")
        slider.accessibilityIncrement()
        XCTAssertEqual(slider.value, 37)

        presentedProgress = 54
        XCTAssertEqual(slider.accessibilityValue, "0:54，共 2:00")
        slider.accessibilityDecrement()
        XCTAssertEqual(slider.value, 48)
    }

    func testHistoricalQueueMenuNotifiesOnlyAfterOwnerAcceptsEvent() throws {
        let owner = TestPlaybackSource()
        let player = PlayerState(source: owner)
        let track = try XCTUnwrap(owner.currentTrack)
        let id = UUID()
        var notices: [PlayerNotice] = []
        let actions = PlayerActions(isFavorite: { _ in false }, toggleFavorite: { _ in },
                                   addToPlaylist: { _ in }, openAlbum: { _ in }, openArtist: { _ in },
                                   notify: { notices.append($0) })
        var configuration: SongMenuConfiguration?
        let menu = SongMenuHost(track: track, play: {}) { value in
            configuration = value
            return Color.clear
        }
        let renderer = ImageRenderer(content: menu.environment(player).environment(actions)
            .environment(\.playerHistoryMenuEvent, id).frame(width: 4, height: 4))
        XCTAssertNotNil(renderer.uiImage)
        let next = try XCTUnwrap(configuration?.secondary.first(where: { $0.id == "playNext" }))
        let last = try XCTUnwrap(configuration?.secondary.first(where: { $0.id == "playLast" }))
        next.perform()
        XCTAssertTrue(notices.isEmpty)
        owner.acceptedHistoryEvent = id
        next.perform()
        last.perform()
        XCTAssertEqual(notices.count, 2)
        XCTAssertEqual(owner.historyEnqueueDirections, [true, false])
    }

    func testHistoryRowEqualityLeavesLiveArtworkInTheRow() throws {
        let track = try XCTUnwrap(TestPlaybackSource().currentTrack)
        var reads = 0
        let identity = NSObject()
        let entries = (0..<100).map { _ in
            PlayerHistoryEntry(id: UUID(), artworkIdentity: ObjectIdentifier(identity)) {
                reads += 1
                return track
            }
        }
        let rows = entries.map { $0 }
        XCTAssertEqual(rows, entries)
        XCTAssertEqual(reads, 0)
        XCTAssertEqual(rows[5].song, track)
        XCTAssertEqual(reads, 1)
    }

    func testTimedLyricLookupMatchesLastSourceLineAndBoundsComparisons() {
        func line(_ index: Int, _ time: TimeInterval) -> PlayerLyricLine {
            .init(id: index, time: time, text: "line")
        }
        var lyrics = PlayerLyrics(lines: (0..<8192).map { line($0, Double($0)) })
        for time in [-1, 0, 1, 4152, 8191, 8192] {
            var comparisons = 0
            let id = lyrics.activeLine(at: Double(time)) { first, second in
                comparisons += 1
                return first <= second
            }
            XCTAssertEqual(id, lyrics.lines.last(where: { $0.time <= Double(time) })?.id)
            XCTAssertLessThanOrEqual(comparisons, 14)
        }
        lyrics.lines = [line(1, 8), line(2, 2), line(3, 4), line(4, 2), line(5, .nan), line(6, 7)]
        for time in [-Double.infinity, -1, 2, 4, 7, 8, .infinity, .nan] {
            XCTAssertEqual(lyrics.activeLine(at: time), lyrics.lines.last(where: { $0.time <= time })?.id)
        }
        lyrics.lines.append(line(7, 1))
        XCTAssertEqual(lyrics.activeLine(at: 8), 7)
    }

    func testSleepTimerMenuFormatsCountdownAndExcludesQueueRowMenus() throws {
        let owner = TestPlaybackSource()
        let player = PlayerState(source: owner)
        let track = try XCTUnwrap(owner.currentTrack)
        let actions = PlayerActions(
            isFavorite: { _ in false },
            toggleFavorite: { _ in },
            addToPlaylist: { _ in },
            openAlbum: { _ in },
            openArtist: { _ in }
        )
        var selectedPresets: [PlayerSleepTimerPreset?] = []
        actions.sleepTimer.onSelect = { selectedPresets.append($0) }

        var queueRowConfig: SongMenuConfiguration?
        let queueMenu = SongMenuHost(track: track, play: {}) { value in
            queueRowConfig = value
            return Color.clear
        }
        XCTAssertNotNil(ImageRenderer(content: queueMenu.environment(player).environment(actions).frame(width: 4, height: 4)).uiImage)
        XCTAssertNil(queueRowConfig?.sleepTimer)

        var nowPlayingConfig: SongMenuConfiguration?
        let playerMenu = SongMenuHost(track: track, includesSleepTimer: true) { value in
            nowPlayingConfig = value
            return Color.clear
        }
        XCTAssertNotNil(ImageRenderer(content: playerMenu.environment(player).environment(actions).frame(width: 4, height: 4)).uiImage)
        let timer = try XCTUnwrap(nowPlayingConfig?.sleepTimer)
        XCTAssertNil(timer.statusSubtitle())

        let base = Date(timeIntervalSince1970: 1_000_000)
        timer.syncMode(.countdown(preset: .minutes30, endsAt: base.addingTimeInterval(18 * 60 + 5)))
        XCTAssertEqual(timer.statusSubtitle(at: base), "剩余 18:05")
        XCTAssertEqual(PlayerSleepTimer.formatCountdown(3661), "1:01:01")

        timer.select(.endOfTrack)
        timer.select(nil)
        XCTAssertEqual(selectedPresets, [.endOfTrack, nil])
    }

    private func makeServices() -> PlayerServices {
        PlayerServices(actions: PlayerActions(isFavorite: { _ in false }, toggleFavorite: { _ in },
            addToPlaylist: { _ in }, openAlbum: { _ in }, openArtist: { _ in }),
            lyrics: PlayerLyricsSource(load: { _ in PlayerLyrics() }),
            artwork: PlayerArtworkProvider(cached: { _ in nil }, load: { _ in throw URLError(.fileDoesNotExist) }))
    }
}

private struct TestTransition: ViewModifier {
    func body(content: Content) -> some View { content.accessibilityIdentifier("external-transition") }
}

@MainActor @Observable final class TestPlaybackSource: PlayerPlaybackSource {
    var currentTrack: PlayerTrack? = PlayerTrack(id: "one", title: "One", artists: "Artist", albumTitle: "Album", coverURL: nil, duration: 120)
    var tracks: [PlayerTrack] { currentTrack.map { [$0] } ?? [] }
    var currentQueueIndex = 0
    var isPlaying = false
    var isLoading = false
    var issue: String?
    var duration = 120.0
    var progress = 0.0
    @ObservationIgnored var timelineReads = 0
    var timelineAnchor: PlayerTimelineAnchor {
        timelineReads += 1
        return PlayerTimelineAnchor(baseElapsed: progress, rate: isPlaying ? 1 : 0, duration: duration)
    }
    var isCrossfadeEnabled = false
    var crossfadeAccessibilityLabel = "AutoMix 智能衔接"
    var isShuffled = false
    var repeatMode = PlayerRepeatMode.off
    var canPlayNext = true
    var canPlayPrevious = true
    var canAutomaticallyContinue = false
    var isAutomaticContinuationEnabled = false
    var automaticContinuationDescription = "Queue"
    var automaticContinuationStartID: UUID?
    var autoplaySubtitle = "将继续播放类似音乐"
    var previousInOrder: PlayerAdjacentTrack?
    var nextInOrder: PlayerAdjacentTrack?
    var upcoming: [PlayerAdjacentTrack] = []
    var upcomingQueueVersion = PlayerQueueVersion(revision: 0, index: 0, repeatMode: .off)
    var upcomingQueueEntries: [PlayerQueueEntry] = []
    var commands: [String] = []
    var acceptedHistoryEvent: UUID?
    var historyEnqueueDirections: [Bool] = []
    func enqueueHistoryEvent(_ eventID: UUID, next: Bool) -> Bool {
        guard acceptedHistoryEvent == eventID else { return false }
        historyEnqueueDirections.append(next)
        return true
    }
    func togglePlayback() { isPlaying.toggle() }
    func seek(to value: Double) { progress = value }
    func next() { commands.append("next") }
    func previous() { commands.append("previous") }
    func skip(toQueueIndex index: Int) { currentQueueIndex = index }
    func playFromQueue(at index: Int) { currentQueueIndex = index; isPlaying = true }
    func enqueue(_ track: PlayerTrack, next: Bool) { commands.append("enqueue:\(track.id):\(next)") }
    func toggleShuffle() { isShuffled.toggle() }
    func cycleRepeatMode() { repeatMode = repeatMode == .off ? .all : .off }
    func toggleCrossfade() { isCrossfadeEnabled.toggle() }
    func toggleAutomaticContinuation() { isAutomaticContinuationEnabled.toggle() }
    func moveUpcomingQueueItems(fromOffsets source: IndexSet, toOffset destination: Int) {
        commands.append("move:\(source.first ?? -1):\(destination)")
    }
    func removeFromQueue(at index: Int) { commands.append("remove:\(index)") }
}

@MainActor @Observable private final class Revision { var value = 1 }
