import XCTest
@testable import FrontAMPages

final class PlaylistSubmissionTests: XCTestCase {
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
