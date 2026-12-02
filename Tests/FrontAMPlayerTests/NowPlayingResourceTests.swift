import UIKit
import XCTest
import AVFoundation
@testable import FrontAMPlayer

@MainActor final class NowPlayingResourceTests: XCTestCase {
    func testBluetoothIdentificationRequiresOneBluetoothOutput() {
        for port: AVAudioSession.Port in [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE] {
            XCTAssertTrue(ReferenceAudioOutput(outputs: [(port, "Headphones")]).isSingleBluetoothOutput)
            XCTAssertFalse(ReferenceAudioOutput(outputs: [(port, "Headphones"), (.airPlay, "AirPlay")]).isSingleBluetoothOutput)
        }
        XCTAssertFalse(ReferenceAudioOutput(outputs: [(.builtInSpeaker, "Speaker")]).isSingleBluetoothOutput)
        XCTAssertFalse(ReferenceAudioOutput(outputs: []).isSingleBluetoothOutput)
    }

    func testReopeningPreservesLoadedLyricsUntilTheirRevisionChanges() async {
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

    func testBackdropSharesInFlightSourceAndSurvivesCancellationOfOneWaiter() async {
        let cache = NowPlayingBackdropCache()
        let url = URL(fileURLWithPath: "/test-cover")
        let size = CGSize(width: 16, height: 16)
        let image = UIGraphicsImageRenderer(size: size).image { renderer in
            UIColor.systemOrange.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
        }
        var receiveImage: CheckedContinuation<UIImage, Never>?
        let first = Task {
            await cache.prepare(for: url) {
                await withCheckedContinuation { receiveImage = $0 }
            }
        }
        while receiveImage == nil { await Task.yield() }

        var secondStarted = false
        let second = Task {
            secondStarted = true
            return await cache.prepare(for: url) {
                XCTFail("Both requests must reuse the already running load")
                return nil
            }
        }
        while !secondStarted { await Task.yield() }
        first.cancel()
        receiveImage?.resume(returning: image)

        let firstPalette = await first.value
        let secondPalette = await second.value
        XCTAssertNil(firstPalette)
        XCTAssertNotNil(secondPalette)
        XCTAssertEqual(cache.cached(for: url), secondPalette)
    }
}
