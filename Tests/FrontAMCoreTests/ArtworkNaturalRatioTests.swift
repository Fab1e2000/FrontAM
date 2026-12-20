import SwiftUI
import XCTest
@testable import FrontAMCore

@MainActor final class ArtworkNaturalRatioTests: XCTestCase {
    // Pixel assertions require the decoded image to stay resident during the
    // synchronous render, even if NSCache is purged under simulator pressure.
    private final class FixtureProvider: FrontAMArtworkProvider {
        let url: URL
        let image: UIImage
        init(url: URL, image: UIImage) { self.url = url; self.image = image }
        func cached(_ url: URL, pixels: Int) -> UIImage? { url == self.url ? image : nil }
        func load(_ url: URL, pixels: Int) async -> UIImage? { cached(url, pixels: pixels) }
        func resolvedURL(for id: String) -> URL? { nil }
        func registerResolvedArtwork(_ id: String, url: URL) {}
        func cachedBackdrop(for artwork: Artwork) -> AlbumArtworkBackdrop? { nil }
        func loadBackdrop(for url: URL) async -> AlbumArtworkBackdrop? { nil }
    }

    /// Green ends and a red middle on the long axis: seeing both ends proves nothing was cropped.
    private func cover(width: Int, height: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let wide = width >= height
        return UIGraphicsImageRenderer(size: .init(width: width, height: height), format: format).image { context in
            UIColor.green.setFill()
            context.fill(.init(x: 0, y: 0, width: width, height: height))
            UIColor.red.setFill()
            context.fill(wide ? CGRect(x: width / 10, y: 0, width: width * 8 / 10, height: height)
                              : CGRect(x: 0, y: height / 10, width: width, height: height * 8 / 10))
        }
    }

    private func render(width: Int, height: Int, fillsSlot: Bool) async throws -> [UInt8] {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try XCTUnwrap(cover(width: width, height: height).pngData()).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let loaded = await FrontAMLocalArtworkProvider.shared.load(url, pixels: 512)
        let provider = FixtureProvider(url: url, image: try XCTUnwrap(loaded))
        let renderer = ImageRenderer(content: ArtworkView(artwork: .file(url), cornerRadius: 0, showsBorder: false, fillsSlot: fillsSlot)
            .environment(\.artworkLoadAction, ArtworkLoadAction(artworkProvider: provider))
            .frame(width: 100, height: 100))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: 100 * 100 * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: 100, height: 100, bitsPerComponent: 8,
            bytesPerRow: 400, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: .init(x: 0, y: 0, width: 100, height: 100))
        return pixels
    }

    private func rgba(_ pixels: [UInt8], _ x: Int, _ y: Int) -> [Int] {
        (0..<4).map { Int(pixels[y * 400 + x * 4 + $0]) }
    }

    func testNonSquareCoversKeepTheirRatioCenteredInTheSquareSlot() async throws {
        for (width, height) in [(320, 160), (160, 320)] {
            let pixels = try await render(width: width, height: height, fillsSlot: false)
            func at(_ long: Int, _ short: Int) -> [Int] { width > height ? rgba(pixels, long, short) : rgba(pixels, short, long) }
            for end in [at(4, 50), at(95, 50)] { XCTAssertGreaterThan(end[1], 200); XCTAssertLessThan(end[0], 60) }
            for inside in [at(50, 28), at(50, 71)] { XCTAssertGreaterThan(inside[0], 200); XCTAssertEqual(inside[3], 255) }
            // Nothing is painted beside the short side.
            for outside in [at(50, 20), at(50, 79)] { XCTAssertEqual(outside[3], 0) }
        }
    }

    func testPhotosThatFillTheSlotStillCropAroundTheirCenter() async throws {
        let pixels = try await render(width: 320, height: 160, fillsSlot: true)
        for (x, y) in [(4, 50), (95, 50), (50, 4), (50, 95)] {
            XCTAssertGreaterThan(rgba(pixels, x, y)[0], 200, "(\(x), \(y))")
            XCTAssertLessThan(rgba(pixels, x, y)[1], 60, "(\(x), \(y))")
        }
    }
}
