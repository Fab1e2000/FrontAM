import SwiftUI
import UIKit
import XCTest
@testable import FrontAMPages

final class PlaylistSubmissionTests: XCTestCase {
    @MainActor func testCoverJPEGUsesBackgroundEncoderPreservesImageAndChecksCancellation() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 12)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 14, height: 12))
        }
        let image = UIImage(cgImage: try XCTUnwrap(source.cgImage), scale: 2, orientation: .rightMirrored)
        let expected = try XCTUnwrap(image.jpegData(compressionQuality: 0.85))
        let actual = try await PlaylistCoverSelection.encodeJPEG(image)
        XCTAssertEqual(actual, expected)
        let cancelled = Task {
            try await PlaylistCoverSelection.encodeJPEG(image) { value in
                XCTAssertFalse(Thread.isMainThread)
                withUnsafeCurrentTask { $0?.cancel() }
                return value.jpegData(compressionQuality: 0.85)
            }
        }
        do {
            _ = try await cancelled.value
            XCTFail("Cancelled cover data must not reach the writer")
        } catch is CancellationError {}
    }

    @MainActor func testUnconfirmedCreatePreventsAnotherWriteFromSameDraft() async throws {
        var unconfirmed = false, writes = 0
        let state = Binding(get: { unconfirmed }, set: { unconfirmed = $0 })
        for _ in 0..<2 {
            do {
                _ = try await NewPlaylistView.create(unconfirmed: state) {
                    writes += 1
                    throw UnconfirmedPlaylistCreation()
                }
                XCTFail("The draft must wait for the user to verify creation")
            } catch is UnconfirmedPlaylistCreation {}
        }
        XCTAssertTrue(unconfirmed)
        XCTAssertEqual(writes, 1)
    }

    @MainActor func testDoubleTapSubmitsOnceAndFailedDraftCanRetry() async {
        let submission = PlaylistSubmission()
        let first = expectation(description: "First submission")
        let retry = expectation(description: "Retry")
        var calls = 0
        submission.perform {
            calls += 1
            first.fulfill()
            throw CocoaError(.fileWriteUnknown)
        }
        submission.perform { XCTFail("Duplicate tap reached the writer") }
        XCTAssertTrue(submission.busy)
        await fulfillment(of: [first], timeout: 2)
        XCTAssertFalse(submission.busy)
        XCTAssertNotNil(submission.message)
        submission.message = nil
        submission.perform {
            calls += 1
            retry.fulfill()
        }
        await fulfillment(of: [retry], timeout: 2)
        XCTAssertEqual(calls, 2)
        XCTAssertFalse(submission.busy)
    }
}
