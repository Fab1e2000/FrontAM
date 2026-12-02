import UIKit
import XCTest
import AVFoundation
@testable import FrontAMPlayer

final class NowPlayingResourceTests: XCTestCase {
    @MainActor func testBluetoothIdentificationRequiresOneBluetoothOutput() {
        for port: AVAudioSession.Port in [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE] {
            XCTAssertTrue(ReferenceAudioOutput(outputs: [(port, "Headphones")]).isSingleBluetoothOutput)
            XCTAssertFalse(ReferenceAudioOutput(outputs: [(port, "Headphones"), (.airPlay, "AirPlay")]).isSingleBluetoothOutput)
        }
        XCTAssertFalse(ReferenceAudioOutput(outputs: [(.builtInSpeaker, "Speaker")]).isSingleBluetoothOutput)
        XCTAssertFalse(ReferenceAudioOutput(outputs: []).isSingleBluetoothOutput)
    }

    @MainActor func testReopeningPreservesLoadedLyricsUntilTheirRevisionChanges() async {
        let model = NowPlayingLyricsModel()
        var loads = 0
        let library = PlayerLyricsSource(load: { trackID in
            loads += 1
            return PlayerLyrics(plainText: "\(trackID) lyrics \(loads)")
        })
        let libraryID = ObjectIdentifier(library)
        let initial = NowPlayingLyricsModel.LoadKey(trackID: "track", library: libraryID,
                                                     libraryRevision: 0, refreshRevision: 0)
        await model.load(key: initial, library: library)
        await model.load(key: initial, library: library)
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(model.lyrics?.plainText, "track lyrics 1")

        let updated = NowPlayingLyricsModel.LoadKey(trackID: "track", library: libraryID,
                                                     libraryRevision: 1, refreshRevision: 0)
        await model.load(key: updated, library: library)
        XCTAssertEqual(loads, 2)
        XCTAssertEqual(model.lyrics?.plainText, "track lyrics 2")
    }

    @MainActor func testBackdropSharesInFlightSourceAndSurvivesCancellationOfOneWaiter() async {
        let cache = NowPlayingBackdropCache()
        let url = URL(fileURLWithPath: "/test-cover")
        let started = expectation(description: "Shared artwork request started")
        let joined = expectation(description: "Second waiter joined the request")
        let cancelled = expectation(description: "First waiter returned while the artwork request was suspended")
        var receiveImage: CheckedContinuation<UIImage, Never>?
        let first = Task {
            let result = await cache.prepare(for: url) {
                await withCheckedContinuation {
                    receiveImage = $0
                    started.fulfill()
                }
            }
            cancelled.fulfill()
            return result
        }
        await fulfillment(of: [started], timeout: 3)

        let second = Task {
            joined.fulfill()
            return await cache.prepare(for: url) {
                XCTFail("Both requests must reuse the already running load")
                return nil
            }
        }
        await fulfillment(of: [joined], timeout: 3)
        first.cancel()
        await fulfillment(of: [cancelled], timeout: 3)
        receiveImage?.resume(returning: cover(.systemOrange))

        let firstPalette = await first.value
        let secondPalette = await second.value
        XCTAssertNil(firstPalette)
        XCTAssertNotNil(secondPalette)
        XCTAssertEqual(cache.cached(for: url), secondPalette)
    }

    @MainActor func testBackdropInvalidationReleasesWaiterAndDiscardsLateArtwork() async {
        let cache = NowPlayingBackdropCache()
        let url = URL(fileURLWithPath: "/test-cover")
        let started = expectation(description: "Old artwork request started")
        let invalidated = expectation(description: "Old waiter returned while its artwork provider was suspended")
        let returned = expectation(description: "Old artwork provider returned")
        var receiveImage: CheckedContinuation<UIImage, Never>?
        let first = Task {
            let result = await cache.prepare(for: url) {
                let image = await withCheckedContinuation {
                    receiveImage = $0
                    started.fulfill()
                }
                returned.fulfill()
                return image
            }
            invalidated.fulfill()
            return result
        }
        await fulfillment(of: [started], timeout: 3)
        cache.removeCached(for: url)
        await fulfillment(of: [invalidated], timeout: 3)

        let replacement = await cache.prepare(cover(.systemBlue), for: url)
        receiveImage?.resume(returning: cover(.systemOrange))
        await fulfillment(of: [returned], timeout: 3)
        let stale = await first.value
        XCTAssertNil(stale)
        XCTAssertNotNil(replacement)
        XCTAssertEqual(cache.cached(for: url), replacement)
    }

    @MainActor private func cover(_ color: UIColor) -> UIImage {
        let size = CGSize(width: 16, height: 16)
        return UIGraphicsImageRenderer(size: size).image { renderer in
            color.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
        }
    }
}
