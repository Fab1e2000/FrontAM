import Foundation
import XCTest
@testable import FrontAMPlayer

final class HandoffTimingTests: XCTestCase {
    func testVisualWindowSpansOneSecondAfterGainCrossover() {
        let handoff = makeHandoff(outgoingFraction: 0.83)
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        let frames = handoff.frameDates(now: start, uptime: 100)
        XCTAssertEqual(frames.first, start)
        XCTAssertEqual(frames.count, 61)
        XCTAssertEqual(frames.last, start.addingTimeInterval(1))
        XCTAssertEqual(handoff.weight(at: 99.9), 0)
        XCTAssertEqual(handoff.weight(at: 100.5), 0.5, accuracy: 0.0001)
        XCTAssertEqual(handoff.weight(at: 101), 1)
        XCTAssertEqual(handoff.weight(at: 101.1), 1)
    }

    func testProgressMovesFromOutgoingPositionToAdvancingIncomingPosition() {
        let handoff = makeHandoff(outgoingFraction: 0.83)
        let incoming = PlayerTimelineAnchor(baseElapsed: 16, hostTimestamp: 100, rate: 1, duration: 80)

        func visibleFraction(at timestamp: TimeInterval) -> Double {
            handoff.progressFraction(toward: incoming.elapsed(at: timestamp) / incoming.duration, at: timestamp)
        }

        XCTAssertEqual(visibleFraction(at: 100), 0.83, accuracy: 0.0001)
        XCTAssertEqual(visibleFraction(at: 100.5), (0.83 + 16.5 / 80) / 2, accuracy: 0.0001)
        XCTAssertEqual(visibleFraction(at: 101), 17 / 80, accuracy: 0.0001)
        XCTAssertEqual(visibleFraction(at: 101.05), 17.05 / 80, accuracy: 0.0001)
    }

    @MainActor func testPresentedTrackAndNeighborsAdvanceWithAutoMixDestination() {
        let source = AutoMixGenerationPlaybackSource()
        source.tracks.append(.init(id: "track-c", title: "C", artists: "Artist", albumTitle: "Album", coverURL: nil, duration: 200))
        let state = PlayerState(source: source)
        XCTAssertEqual(state.presentedTrack?.id, "track-a")
        XCTAssertEqual(state.presentedQueueIndex, 0)

        source.visualHandoff = PlayerVisualHandoff(
            outgoingTrack: source.tracks[0],
            startedAt: 100,
            outgoingFraction: 0.9,
            destination: .init(
                track: source.tracks[1],
                queueIndex: 1,
                playbackGeneration: 2,
                timeline: .init(baseElapsed: 4, hostTimestamp: 100, rate: 1, duration: 180)
            )
        )
        XCTAssertEqual(state.presentedTrack?.id, "track-b")
        XCTAssertEqual(state.presentedQueueIndex, 1)
        XCTAssertEqual(state.presentedPreviousInOrder?.index, 0)
        XCTAssertEqual(state.presentedPreviousInOrder?.track.id, "track-a")
        XCTAssertEqual(state.presentedNextInOrder?.index, 2)
        XCTAssertEqual(state.presentedNextInOrder?.track.id, "track-c")
    }

    @MainActor func testOptimisticAutoMixGenerationPreservesLyricsScrubbingForMatchingTrack() {
        let source = AutoMixGenerationPlaybackSource()
        let state = PlayerState(source: source)
        XCTAssertTrue(state.presentedProgressMatchesCurrentTrack)

        // During AutoMix handoff reconciliation where destination carries optimistic generation (G + 1)
        // for the same track & queue slot, lyrics scrubbing must remain connected.
        let incomingTrack = source.tracks[1]
        source.currentQueueIndex = 1
        source.playbackGeneration = 5
        source.visualHandoff = PlayerVisualHandoff(
            outgoingTrack: source.tracks[0],
            startedAt: 100,
            outgoingFraction: 0.9,
            destination: .init(
                track: incomingTrack,
                queueIndex: 1,
                playbackGeneration: 6,
                timeline: .init(baseElapsed: 4, hostTimestamp: 100, rate: 1, duration: 180)
            )
        )
        XCTAssertNotEqual(state.currentTrackTransitionKey, state.presentedProgressTrackKey)
        XCTAssertTrue(state.presentedProgressMatchesCurrentTrack)

        let optimisticToken = state.presentedProgressTrackToken
        source.visualHandoff = nil
        source.playbackGeneration = 7 // e.g. user committed seek during AutoMix crossfade
        let committedToken = state.presentedProgressTrackToken
        XCTAssertFalse(optimisticToken.shouldResetInteraction(transitioningTo: committedToken))

        // Genuine non-AutoMix repeat-one restart on the same slot still resets interaction.
        source.playbackGeneration = 8
        let repeatOneToken = state.presentedProgressTrackToken
        XCTAssertTrue(committedToken.shouldResetInteraction(transitioningTo: repeatOneToken))

        // Switching to a different track always resets interaction.
        source.currentQueueIndex = 0
        let differentTrackToken = state.presentedProgressTrackToken
        XCTAssertTrue(repeatOneToken.shouldResetInteraction(transitioningTo: differentTrackToken))
    }

    @MainActor func testLyricsTimelineFollowsPresentedAutoMixDestinationAndSeeksPresentedTrack() {
        let source = AutoMixGenerationPlaybackSource()
        source.progress = 115
        let state = PlayerState(source: source)
        let incomingTime = 14.0
        source.visualHandoff = PlayerVisualHandoff(
            outgoingTrack: source.tracks[0],
            startedAt: 100,
            outgoingFraction: 0.95,
            destination: .init(
                track: source.tracks[1],
                queueIndex: 1,
                playbackGeneration: 2,
                timeline: .init(baseElapsed: incomingTime, hostTimestamp: 100, rate: 0, duration: 180)
            )
        )

        let lyrics = PlayerLyrics(lines: [
            .init(id: 1, time: 0, text: "Intro"),
            .init(id: 2, time: 12, text: "Verse"),
            .init(id: 3, time: 100, text: "Outro"),
        ])
        XCTAssertEqual(
            LyricLineObserver.resolveLine(lyrics: lyrics, anchor: state.presentedProgressTimeline, progressInteraction: nil),
            2
        )

        state.seekPresentedProgress(to: 25)
        XCTAssertEqual(source.lastPresentedSeek, 25)
        XCTAssertNil(source.lastSeek)
    }

    private func makeHandoff(outgoingFraction: Double) -> PlayerVisualHandoff {
        PlayerVisualHandoff(outgoingTrack: .init(id: "outgoing", title: "Outgoing", artists: "",
                                                albumTitle: "", coverURL: nil, duration: 120),
                            startedAt: 100, outgoingFraction: outgoingFraction)
    }
}

@MainActor @Observable private final class AutoMixGenerationPlaybackSource: PlayerPlaybackSource {
    var tracks: [PlayerTrack] = [
        .init(id: "track-a", title: "A", artists: "Artist", albumTitle: "Album", coverURL: nil, duration: 120),
        .init(id: "track-b", title: "B", artists: "Artist", albumTitle: "Album", coverURL: nil, duration: 180),
    ]
    var currentQueueIndex = 0
    var currentTrack: PlayerTrack? { tracks.indices.contains(currentQueueIndex) ? tracks[currentQueueIndex] : nil }
    var playbackGeneration: UInt64 = 1
    var visualHandoff: PlayerVisualHandoff?
    var isPlaying = true
    var isLoading = false
    var issue: String?
    var duration: Double { currentTrack?.duration ?? 0 }
    var progress: Double = 0
    var isCrossfadeEnabled = true
    var crossfadeAccessibilityLabel: String { "AutoMix 智能衔接" }
    var isShuffled = false
    var repeatMode: PlayerRepeatMode = .off
    var canPlayNext = true
    var canPlayPrevious = false
    var canAutomaticallyContinue = false
    var isAutomaticContinuationEnabled = false
    var automaticContinuationDescription = ""
    var automaticContinuationStartID: UUID? { nil }
    var autoplaySubtitle = "将继续播放类似音乐"
    var previousInOrder: PlayerAdjacentTrack? { nil }
    var nextInOrder: PlayerAdjacentTrack? { nil }
    var upcoming: [PlayerAdjacentTrack] { [] }
    var upcomingQueueVersion: PlayerQueueVersion { .init(revision: 0, index: currentQueueIndex, repeatMode: repeatMode) }
    var upcomingQueueEntries: [PlayerQueueEntry] { [] }

    var lastSeek: Double?
    var lastPresentedSeek: Double?

    func togglePlayback() {}
    func seek(to value: Double) { lastSeek = value }
    func seekPresentedProgress(to value: Double) { lastPresentedSeek = value }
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
