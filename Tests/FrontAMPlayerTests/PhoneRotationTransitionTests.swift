import SwiftUI
import XCTest
@testable import FrontAMPlayer

@MainActor final class PhoneRotationTransitionTests: XCTestCase {
    func testRotationAnimationsRespectReduceMotion() {
        XCTAssertNotNil(NowPlayingRotationTransition.geometryAnimation(reducesMotion: false))
        XCTAssertNil(NowPlayingRotationTransition.geometryAnimation(reducesMotion: true))

        XCTAssertNotNil(NowPlayingRotationTransition.controlsOpacityAnimation(isPageChange: false, isShowing: false, reducesMotion: false))
        XCTAssertNotNil(NowPlayingRotationTransition.controlsOpacityAnimation(isPageChange: false, isShowing: true, reducesMotion: false))
        XCTAssertNotNil(NowPlayingRotationTransition.controlsOpacityAnimation(isPageChange: true, isShowing: false, reducesMotion: false))
        XCTAssertNil(NowPlayingRotationTransition.controlsOpacityAnimation(isPageChange: false, isShowing: true, reducesMotion: true))
        XCTAssertNil(NowPlayingRotationTransition.controlsOpacityAnimation(isPageChange: true, isShowing: false, reducesMotion: true))

        XCTAssertNotNil(NowPlayingRotationTransition.artworkHeaderOpacityAnimation(isShowing: false, reducesMotion: false))
        XCTAssertNotNil(NowPlayingRotationTransition.artworkHeaderOpacityAnimation(isShowing: true, reducesMotion: false))
        XCTAssertNil(NowPlayingRotationTransition.artworkHeaderOpacityAnimation(isShowing: true, reducesMotion: true))
    }

    func testRotationTimingFitsSystemRotationWindow() {
        XCTAssertEqual(NowPlayingRotationTransition.duration, 0.35, accuracy: 0.001)
        XCTAssertLessThan(NowPlayingRotationTransition.controlsHideDuration, NowPlayingRotationTransition.duration)
        XCTAssertLessThanOrEqual(
            NowPlayingRotationTransition.controlsShowDelay + NowPlayingRotationTransition.controlsShowDuration,
            NowPlayingRotationTransition.duration
        )
        XCTAssertLessThanOrEqual(
            NowPlayingRotationTransition.artworkHeaderShowDelay + NowPlayingRotationTransition.artworkHeaderShowDuration,
            NowPlayingRotationTransition.duration
        )
        XCTAssertGreaterThanOrEqual(
            NowPlayingRotationTransition.artworkHeaderShowDelay,
            NowPlayingRotationTransition.artworkHeaderHideDuration
        )
    }

    func testFallbackPortraitArtworkFrameMatchesMeasuredLayout() {
        for size in [CGSize(width: 375, height: 667), CGSize(width: 390, height: 844),
                     CGSize(width: 402, height: 778), CGSize(width: 430, height: 932)] {
            let layout = ReferenceNowPlayingLayout(contentSize: size)
            let frame = NowPlayingRotationTransition.fallbackPortraitArtworkFrame(layout: layout)
            let expectedSide = NowPlayingArtworkPage.artworkSide(layout: layout, textScale: 1, controlsOverflow: 0)
            let containerWidth = size.width - 2 * ReferenceNowPlayingLayout.horizontalInset
            XCTAssertEqual(frame.width, expectedSide, accuracy: 0.001)
            XCTAssertEqual(frame.height, expectedSide, accuracy: 0.001)
            XCTAssertEqual(frame.minY, layout.artworkTop, accuracy: 0.001)
            XCTAssertEqual(frame.midX, containerWidth / 2, accuracy: 0.001)
        }
    }

    func testQueueOffsetPreservesBrowsingPositionAndReversibilityAcrossRotation() {
        let portraitHeader = NowPlayingQueuePage.songHeaderHeight
        let landscapeHeader = LandscapeSongHeaderLayout(page: .queue, height: 402, rawPoints: 0).collapseDistance
        let tolerance: CGFloat = 1

        // Rest at top stays at top in both directions.
        XCTAssertEqual(
            NowPlayingRotationTransition.preservedQueueOffset(
                previousOffset: 0, previousHeaderHeight: portraitHeader,
                newHeaderHeight: landscapeHeader, restTolerance: tolerance
            ),
            0, accuracy: 0.001
        )

        // Collapsed header remains collapsed when rotating portrait <-> landscape.
        let collapsedLandscape = NowPlayingRotationTransition.preservedQueueOffset(
            previousOffset: portraitHeader, previousHeaderHeight: portraitHeader,
            newHeaderHeight: landscapeHeader, restTolerance: tolerance
        )
        XCTAssertEqual(collapsedLandscape, landscapeHeader, accuracy: 0.001)
        let collapsedPortrait = NowPlayingRotationTransition.preservedQueueOffset(
            previousOffset: collapsedLandscape, previousHeaderHeight: landscapeHeader,
            newHeaderHeight: portraitHeader, restTolerance: tolerance
        )
        XCTAssertEqual(collapsedPortrait, portraitHeader, accuracy: 0.001)

        // Deep queue browsing keeps the exact track offset past the header and is reversible.
        let deepPortrait = portraitHeader + 240
        let deepLandscape = NowPlayingRotationTransition.preservedQueueOffset(
            previousOffset: deepPortrait, previousHeaderHeight: portraitHeader,
            newHeaderHeight: landscapeHeader, restTolerance: tolerance
        )
        XCTAssertEqual(deepLandscape - landscapeHeader, 240, accuracy: 0.001)
        let returnedPortrait = NowPlayingRotationTransition.preservedQueueOffset(
            previousOffset: deepLandscape, previousHeaderHeight: landscapeHeader,
            newHeaderHeight: portraitHeader, restTolerance: tolerance
        )
        XCTAssertEqual(returnedPortrait, deepPortrait, accuracy: 0.001)
    }

    func testBackdropFrameCoversBothOrientationsInvariantly() {
        for (shortSide, longSide) in [(CGFloat(375), CGFloat(667)), (CGFloat(390), CGFloat(844)),
                                      (CGFloat(402), CGFloat(874)), (CGFloat(430), CGFloat(932))] {
            let portrait = CGSize(width: shortSide, height: longSide)
            let landscape = CGSize(width: longSide, height: shortSide)
            let portraitBackdrop = NowPlayingRotationTransition.backdropFrame(for: portrait)
            let landscapeBackdrop = NowPlayingRotationTransition.backdropFrame(for: landscape)
            XCTAssertEqual(portraitBackdrop, landscapeBackdrop)
            XCTAssertTrue(portraitBackdrop.contains(CGRect(origin: .zero, size: portrait)))
            XCTAssertTrue(portraitBackdrop.contains(CGRect(origin: .zero, size: landscape)))
            XCTAssertLessThanOrEqual(portraitBackdrop.minX, -NowPlayingRotationTransition.backdropRotationBleed)
            XCTAssertLessThanOrEqual(portraitBackdrop.minY, -NowPlayingRotationTransition.backdropRotationBleed)
            XCTAssertGreaterThanOrEqual(portraitBackdrop.maxX, longSide + NowPlayingRotationTransition.backdropRotationBleed)
            XCTAssertGreaterThanOrEqual(portraitBackdrop.maxY, longSide + NowPlayingRotationTransition.backdropRotationBleed)
        }
    }

    func testPhoneStageLayoutAvoidsPaddingCollapseAndMatchesPortraitAndLandscapeAnchors() throws {
        let portraitViewport = CGSize(width: 402, height: 778)
        let portraitLayout = ReferenceNowPlayingLayout(contentSize: portraitViewport)
        let portraitStage = PhonePlayerStageLayout(viewportSize: portraitViewport, layout: portraitLayout, columns: nil)
        XCTAssertFalse(portraitStage.isLandscape)
        XCTAssertEqual(portraitStage.columnMinX, ReferenceNowPlayingLayout.horizontalInset, accuracy: 0.001)
        XCTAssertEqual(portraitStage.columnWidth, 338, accuracy: 0.001)
        XCTAssertEqual(portraitStage.portraitOrigin, CGPoint(x: 32, y: NowPlayingDismissalHandleLayout.height))
        XCTAssertEqual(portraitStage.lyricsFrame.minY, NowPlayingDismissalHandleLayout.height, accuracy: 0.001)
        XCTAssertEqual(portraitStage.lyricsFrame.width, 338, accuracy: 0.001)
        XCTAssertEqual(portraitStage.queueFrame, portraitStage.lyricsFrame)
        XCTAssertEqual(portraitStage.controlsBottomOffset, ReferenceNowPlayingLayout.bottomInset, accuracy: 0.001)

        let landscapeViewport = CGSize(width: 750, height: 402)
        let columns = try XCTUnwrap(NowPlayingColumns(size: landscapeViewport))
        let landscapeLayout = ReferenceNowPlayingLayout(columnWidth: columns.contentWidth, height: landscapeViewport.height)
        let landscapeStage = PhonePlayerStageLayout(viewportSize: landscapeViewport, layout: landscapeLayout, columns: columns)
        let rows = LandscapePlayerRows(height: landscapeViewport.height)
        XCTAssertTrue(landscapeStage.isLandscape)
        XCTAssertEqual(landscapeStage.columnMinX, columns.controlsMinX, accuracy: 0.001)
        XCTAssertEqual(landscapeStage.columnWidth, columns.controlsWidth, accuracy: 0.001)
        XCTAssertEqual(landscapeStage.lyricsFrame.minX, columns.controlsMinX, accuracy: 0.001)
        XCTAssertEqual(landscapeStage.lyricsFrame.minY, rows.lyricsTop, accuracy: 0.001)
        XCTAssertEqual(landscapeStage.queueFrame.minY, LandscapeSongHeaderLayout.queueTop, accuracy: 0.001)
        XCTAssertEqual(landscapeStage.queueFrame.maxY, rows.contentBottom, accuracy: 0.001)
        XCTAssertEqual(landscapeStage.controlsBottomOffset, 0, accuracy: 0.001)
        // Column width stays close between orientations so content is never squeezed mid-rotation.
        XCTAssertGreaterThan(min(portraitStage.columnWidth, landscapeStage.columnWidth), 300)
    }
}
