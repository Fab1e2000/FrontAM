import FrontAMCore
@testable import FrontAMPages
import UIKit
import XCTest

final class PadLayoutParityTests: XCTestCase {
    func testHomeHeroMetricsPreserveCompactAndEnlargeRegular() {
        XCTAssertEqual(HomeMetrics.heroWidth(isRegular: false), 248)
        XCTAssertEqual(HomeMetrics.heroHeight(isRegular: false), 330)
        XCTAssertEqual(HomeMetrics.heroWidth(isRegular: true), 272)
        XCTAssertEqual(HomeMetrics.heroHeight(isRegular: true), 364)
        XCTAssertGreaterThan(HomeMetrics.heroWidth(isRegular: true), HomeMetrics.artworkSize(isRegular: true))
    }

    @MainActor func testPlaylistTrackCellSwitchesBetweenCompactWideStackedAndWideTable() {
        let song = LibrarySongItem(
            id: "song-1",
            title: "Stargazing Youth (feat. Hatsune Miku)",
            artist: "nerdneko",
            album: "Stargazing Youth",
            albumArtist: "nerdneko",
            trackNumber: 1,
            artwork: .missing,
            duration: 205,
            displaySource: .init()
        )

        let regularWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 900, height: 600))
        regularWindow.traitOverrides.horizontalSizeClass = .regular
        let regularCell = PlaylistTrackCell(frame: CGRect(x: 0, y: 0, width: 820, height: 60))
        regularWindow.addSubview(regularCell)
        regularCell.traitOverrides.horizontalSizeClass = .regular
        regularWindow.updateTraitsIfNeeded()
        regularCell.updateTraitsIfNeeded()

        // Playlist detail mode on iPad: 2-line stacked title/artist + duration, no wide columns.
        regularCell.configure(
            song: song,
            cornerRadius: 6,
            subtitleColor: .secondaryLabel,
            favoriteColor: .systemYellow,
            downloadColor: .secondaryLabel,
            moreColor: .label,
            isCurrent: false,
            isPlayingActive: false,
            samples: { [] },
            downloads: nil,
            accessibilityLayout: false,
            showsWideColumns: false,
            play: { true },
            loadAction: ArtworkLoadAction(),
            menuProvider: { UIMenu(children: []) }
        )
        regularCell.layoutIfNeeded()

        let stackedLabels = labels(in: regularCell.contentView)
        let stackedDuration = stackedLabels.first { $0.text == "3:25" }
        let stackedAlbum = stackedLabels.first { $0.text == "Stargazing Youth" }
        let stackedArtistLabels = stackedLabels.filter { $0.text == "nerdneko" }
        XCTAssertEqual(stackedDuration?.isHidden, false)
        XCTAssertEqual(stackedAlbum?.isHidden, true)
        XCTAssertEqual(stackedArtistLabels.filter { !$0.isHidden }.count, 1)
        if let title = stackedLabels.first(where: { $0.text == song.title }),
           let visibleArtist = stackedArtistLabels.first(where: { !$0.isHidden }) {
            XCTAssertGreaterThan(visibleArtist.frame.minY, title.frame.minY,
                                 "Playlist detail rows on iPad should stack artist below title")
        } else {
            XCTFail("Expected visible title and stacked artist labels")
        }

        // Songs list mode on iPad: 3-column wide table (Title | Artist | Album | Duration).
        regularCell.configure(
            song: song,
            cornerRadius: 6,
            subtitleColor: .secondaryLabel,
            favoriteColor: .systemYellow,
            downloadColor: .secondaryLabel,
            moreColor: .label,
            isCurrent: false,
            isPlayingActive: false,
            samples: { [] },
            downloads: nil,
            accessibilityLayout: false,
            showsWideColumns: true,
            play: { true },
            loadAction: ArtworkLoadAction(),
            menuProvider: { UIMenu(children: []) }
        )
        regularCell.layoutIfNeeded()

        let tableLabels = labels(in: regularCell.contentView)
        let tableTitle = tableLabels.first { $0.text == song.title && !$0.isHidden }
        let tableArtist = tableLabels.first { $0.text == "nerdneko" && !$0.isHidden }
        let tableAlbum = tableLabels.first { $0.text == "Stargazing Youth" && !$0.isHidden }
        let tableDuration = tableLabels.first { $0.text == "3:25" && !$0.isHidden }
        XCTAssertNotNil(tableTitle)
        XCTAssertNotNil(tableArtist)
        XCTAssertNotNil(tableAlbum)
        XCTAssertNotNil(tableDuration)
        if let tableTitle, let tableArtist, let tableAlbum, let tableDuration {
            let titleFrame = tableTitle.convert(tableTitle.bounds, to: regularCell.contentView)
            let artistFrame = tableArtist.convert(tableArtist.bounds, to: regularCell.contentView)
            let albumFrame = tableAlbum.convert(tableAlbum.bounds, to: regularCell.contentView)
            let durationFrame = tableDuration.convert(tableDuration.bounds, to: regularCell.contentView)
            XCTAssertLessThan(titleFrame.maxX, artistFrame.minX)
            XCTAssertLessThan(artistFrame.maxX, albumFrame.minX)
            XCTAssertLessThan(albumFrame.maxX, durationFrame.minX)
        }

        // Compact iPhone mode: hides duration and wide columns even when showsWideColumns is true.
        let compactWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        compactWindow.traitOverrides.horizontalSizeClass = .compact
        let compactCell = PlaylistTrackCell(frame: CGRect(x: 0, y: 0, width: 390, height: 60))
        compactWindow.addSubview(compactCell)
        compactCell.traitOverrides.horizontalSizeClass = .compact
        compactWindow.updateTraitsIfNeeded()
        compactCell.updateTraitsIfNeeded()
        compactCell.configure(
            song: song,
            cornerRadius: 6,
            subtitleColor: .secondaryLabel,
            favoriteColor: .systemYellow,
            downloadColor: .secondaryLabel,
            moreColor: .label,
            isCurrent: false,
            isPlayingActive: false,
            samples: { [] },
            downloads: nil,
            accessibilityLayout: false,
            showsWideColumns: true,
            play: { true },
            loadAction: ArtworkLoadAction(),
            menuProvider: { UIMenu(children: []) }
        )
        compactCell.layoutIfNeeded()
        let compactLabels = labels(in: compactCell.contentView)
        XCTAssertNil(compactLabels.first { $0.text == "3:25" })
        XCTAssertEqual(compactLabels.first { $0.text == "Stargazing Youth" }?.isHidden, true)
    }

    func testArtistsSplitSelectionPreservesValidSelectionAndFallsBack() {
        let a = LibraryArtistEntry(id: .local(UUID()), name: "nerdneko")
        let b = LibraryArtistEntry(id: .local(UUID()), name: "Yorushika")
        let c = LibraryArtistEntry(id: .local(UUID()), name: "周杰伦", isFavorite: true)

        XCTAssertEqual(ArtistsSplitSelection.resolve(selectedID: nil, results: [a, b, c])?.id, a.id)
        XCTAssertEqual(ArtistsSplitSelection.resolve(selectedID: c.id, results: [a, b, c])?.id, c.id)
        XCTAssertEqual(ArtistsSplitSelection.resolve(selectedID: c.id, results: [a, b])?.id, a.id)
        XCTAssertNil(ArtistsSplitSelection.resolve(selectedID: a.id, results: []))
    }

    @MainActor private func labels(in view: UIView) -> [UILabel] {
        var result: [UILabel] = []
        if let label = view as? UILabel { result.append(label) }
        for subview in view.subviews { result.append(contentsOf: labels(in: subview)) }
        return result
    }
}
