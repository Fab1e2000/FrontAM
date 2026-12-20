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
    var isShuffled = false
    var repeatMode: PlayerRepeatMode = .off
    var canPlayNext = true
    var canPlayPrevious = false
    var canAutomaticallyContinue = false
    var isAutomaticContinuationEnabled = false
    var automaticContinuationDescription = ""
    var previousInOrder: PlayerAdjacentTrack? { nil }
    var nextInOrder: PlayerAdjacentTrack? { nil }
    var upcoming: [PlayerAdjacentTrack] { [] }
    var upcomingQueueVersion: PlayerQueueVersion { .init(revision: 0, index: currentQueueIndex, repeatMode: repeatMode) }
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
