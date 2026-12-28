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
}
