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

    private func makeHandoff(outgoingFraction: Double) -> PlayerVisualHandoff {
        PlayerVisualHandoff(outgoingTrack: .init(id: "outgoing", title: "Outgoing", artists: "",
                                                albumTitle: "", coverURL: nil, duration: 120),
                            startedAt: 100, outgoingFraction: outgoingFraction)
    }
}
