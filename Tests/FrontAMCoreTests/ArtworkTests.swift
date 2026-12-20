import CoreImage
import UIKit
import XCTest
@testable import FrontAMCore

final class ArtworkTests: XCTestCase {
    @MainActor func testDeferredURLIndexIsBoundedAndRecentLookupSurvivesRotation() async {
        let provider = FrontAMLocalArtworkProvider(resolvedGenerationSize: 2)
        let url = URL(fileURLWithPath: "/visible")
        provider.registerResolvedArtwork("visible", url: url)
        for id in ["old", "next", "another"] {
            provider.registerResolvedArtwork(id, url: URL(fileURLWithPath: "/" + id))
        }
        XCTAssertEqual(provider.resolvedURL(for: "visible"), url)
        XCTAssertNil(provider.resolvedURL(for: "old"))
        var visibleFile: URL?
        let action = ArtworkLoadAction(resolve: { _ in XCTFail("A registered URL is available"); return nil },
                                       artworkProvider: provider)
        await action.resolveDeferred("visible") { visibleFile = $0 }
        for index in 0..<1000 { provider.registerResolvedArtwork(String(index), url: url) }
        XCTAssertNil(provider.resolvedURL(for: "visible"))
        XCTAssertEqual(visibleFile, url)
        XCTAssertEqual((0..<1000).reversed().filter { provider.resolvedURL(for: String($0)) != nil }.count, 3)
        provider.removeResolvedArtwork { _ in true }
        XCTAssertNil(provider.resolvedURL(for: "999"))
    }

    func testToastResourcesKeepChineseAndFormatEnglishCounts() throws {
        let chinese = try XCTUnwrap(Bundle.module.url(forResource: "zh-Hans", withExtension: "lproj").flatMap(Bundle.init(url:)))
        let english = try XCTUnwrap(Bundle.module.url(forResource: "en", withExtension: "lproj").flatMap(Bundle.init(url:)))
        XCTAssertEqual(String(localized: "已喜爱", bundle: chinese), "已喜爱")
        XCTAssertEqual(String(localized: "已喜爱", bundle: english), "Favorited")
        let count = 2
        XCTAssertEqual(String(localized: "已添加\(count)首歌曲", bundle: chinese), "已添加2首歌曲")
        XCTAssertEqual(String(localized: "已添加\(count)首歌曲", bundle: english), "Songs added: 2")
    }

    func testGradientBlurKeepsCoverDetailAndSoftensTheCaptionArea() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let coverSize = CGSize(width: 248, height: 248)
        let stripes = UIGraphicsImageRenderer(size: coverSize, format: format).image { renderer in
            UIColor.black.setFill()
            renderer.fill(CGRect(origin: .zero, size: coverSize))
            UIColor.white.setFill()
            for x in stride(from: 0, to: 248, by: 8) {
                renderer.fill(CGRect(x: x, y: 0, width: 4, height: 248))
            }
        }
        let context = CIContext()
        let rendered = try XCTUnwrap(ArtworkGradientBlur.render(stripes, width: 248, coverHeight: 248,
                                                                height: 330, scale: 1, context: context)?.cgImage)
        let image = CIImage(cgImage: rendered)
        func stripeContrast(atDepth depth: Int) -> Int {
            var row = [UInt8](repeating: 0, count: 8 * 4)
            let bounds = CGRect(x: 120, y: rendered.height - 1 - depth, width: 8, height: 1)
            context.render(image, toBitmap: &row, rowBytes: row.count, bounds: bounds,
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            return abs(Int(row[2 * 4]) - Int(row[6 * 4]))
        }
        let top = stripeContrast(atDepth: 100)
        let transition = stripeContrast(atDepth: 204)
        let caption = stripeContrast(atDepth: 285)
        XCTAssertGreaterThan(top, 245)
        XCTAssertGreaterThan(top, transition)
        XCTAssertGreaterThan(transition, caption)
        XCTAssertLessThan(caption, 10)
    }

    func testSRGBAndOKLabReferencePoints() {
        XCTAssertEqual(ArtworkColorSpace.sRGBToLinear(0.5, power: pow), 0.21404114, accuracy: 0.000001)

        let white = ArtworkColorSpace.linearToOKLab(r: 1.0, g: 1.0, b: 1.0, cubeRoot: cbrt)
        XCTAssertEqual(white.l, 1, accuracy: 0.000001)
        XCTAssertEqual(white.a, 0, accuracy: 0.000001)
        XCTAssertEqual(white.b, 0, accuracy: 0.000001)

        let red = ArtworkColorSpace.linearToOKLab(r: 1.0, g: 0.0, b: 0.0, cubeRoot: cbrt)
        let linear = ArtworkColorSpace.oklabToLinearSRGB(l: Float(red.l), a: Float(red.a), b: Float(red.b))
        XCTAssertEqual(linear.x, 1, accuracy: 0.00001)
        XCTAssertEqual(linear.y, 0, accuracy: 0.00001)
        XCTAssertEqual(linear.z, 0, accuracy: 0.00001)
    }

    @MainActor func testFileProviderDecodesAndReusesImageIOThumbnail() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".image")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 120), format: format).pngData { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 120))
        }
        try png.write(to: url)
        let provider = FrontAMLocalArtworkProvider()
        XCTAssertNil(provider.cached(url, pixels: 80))
        let first = await provider.load(url, pixels: 80)
        let image = try XCTUnwrap(first)
        XCTAssertEqual(image.cgImage?.width, 80)
        XCTAssertEqual(image.cgImage?.height, 40)

        provider.registerResolvedArtwork("opaque-cover", url: url)
        XCTAssertTrue(provider.cachedResolved("opaque-cover", pixels: 80) === image)
        let second = await provider.load(url, pixels: 80)
        XCTAssertTrue(second === image)

        let other = FrontAMLocalArtworkProvider()
        XCTAssertNil(other.resolvedURL(for: "opaque-cover"))
        XCTAssertNil(other.cached(url, pixels: 80))
    }

    @MainActor func testCancelledArtworkConsumerReturnsWhileSharedDecodeContinues() async throws {
        let url = URL(fileURLWithPath: "/shared.image")
        let decodeStarted = expectation(description: "Shared decode started")
        let secondStarted = expectation(description: "Second request entered the provider")
        let firstFinished = expectation(description: "Cancelled request returned before decode finished")
        let gate = ThumbnailDecodeGate(started: decodeStarted)
        let provider = FrontAMLocalArtworkProvider(decode: { _, _ in await gate.decode() })
        let first = Task {
            let result = await provider.load(url, pixels: 80)
            firstFinished.fulfill()
            return result
        }
        await fulfillment(of: [decodeStarted], timeout: 3)
        let second = Task {
            secondStarted.fulfill()
            return await provider.load(url, pixels: 80)
        }
        await fulfillment(of: [secondStarted], timeout: 3)
        first.cancel()
        await fulfillment(of: [firstFinished], timeout: 3)
        gate.finish()

        let cancelledImage = await first.value
        let visibleImage = await second.value
        XCTAssertNil(cancelledImage)
        XCTAssertNotNil(visibleImage)
        XCTAssertTrue(provider.cached(url, pixels: 80) === visibleImage)
        XCTAssertEqual(gate.runs, 1)
    }

    @MainActor func testLastArtworkConsumerCancelsDecodeAndItsResultIsDiscarded() async throws {
        let url = URL(fileURLWithPath: "/cancelled.image")
        let decodeStarted = expectation(description: "Image decode started")
        let decodeCancelled = expectation(description: "Provider cancelled work with no callers")
        let decodeFinished = expectation(description: "Image decoder returned its stale result")
        let gate = ThumbnailDecodeGate(started: decodeStarted, cancelled: decodeCancelled, finished: decodeFinished)
        let provider = FrontAMLocalArtworkProvider(decode: { _, _ in await gate.decode() })
        let request = Task { await provider.load(url, pixels: 80) }
        await fulfillment(of: [decodeStarted], timeout: 3)
        request.cancel()
        await fulfillment(of: [decodeCancelled], timeout: 3)
        gate.finish()
        await fulfillment(of: [decodeFinished], timeout: 3)

        let cancelledImage = await request.value
        XCTAssertNil(cancelledImage)
        XCTAssertNil(provider.cached(url, pixels: 80))
    }

    @MainActor func testBackdropPaletteCacheSurvivesDecodedImageEvictionAndBoundsGenerations() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        func writeImage(_ color: UIColor) throws -> URL {
            let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".image")
            let data = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).pngData { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            }
            try data.write(to: url)
            return url
        }

        let firstURL = try writeImage(.systemRed)
        let secondURL = try writeImage(.systemGreen)
        let thirdURL = try writeImage(.systemBlue)
        let fourthURL = try writeImage(.systemPurple)
        defer {
            for url in [firstURL, secondURL, thirdURL, fourthURL] {
                try? FileManager.default.removeItem(at: url)
            }
        }

        // Limit decoded UIImage cache to less than two 80x80 RGBA bitmaps (25,600 bytes each).
        let provider = FrontAMLocalArtworkProvider(
            resolvedGenerationSize: 4,
            backdropGenerationSize: 2,
            imageCacheCostLimit: 30_000
        )

        let loadedBackdrop = await provider.loadBackdrop(for: firstURL)
        let firstBackdrop = try XCTUnwrap(loadedBackdrop)
        let firstImage = await provider.load(firstURL, pixels: 80)
        XCTAssertNotNil(firstImage)
        XCTAssertEqual(provider.cachedBackdrop(for: .file(firstURL)), firstBackdrop)

        // Loading additional decoded bitmaps + explicit image cache eviction wipes UIImage entries
        // while keeping the lightweight computed AlbumArtworkBackdrop intact.
        _ = await provider.load(secondURL, pixels: 80)
        _ = await provider.load(thirdURL, pixels: 80)
        provider.evictCachedImages()
        XCTAssertNil(provider.cached(firstURL, pixels: 80))
        XCTAssertEqual(provider.cachedBackdrop(for: .file(firstURL)), firstBackdrop)

        let reused = await provider.loadBackdrop(for: firstURL) { _ in
            XCTFail("Evicting decoded UIImage bitmaps must not force backdrop palette recomputation")
            return nil
        }
        XCTAssertEqual(reused, firstBackdrop)

        // Verify two-generation rotation on the decoupled backdrop table remains bounded.
        _ = await provider.loadBackdrop(for: secondURL)
        _ = await provider.loadBackdrop(for: thirdURL)
        // Promote firstURL from olderBackdrops back into recentBackdrops before fourthURL rotates generations.
        XCTAssertEqual(provider.cachedBackdrop(for: .file(firstURL)), firstBackdrop)
        _ = await provider.loadBackdrop(for: fourthURL)
        XCTAssertEqual(provider.cachedBackdrop(for: .file(firstURL)), firstBackdrop)
        XCTAssertNil(provider.cachedBackdrop(for: .file(secondURL)))
    }

    func testArtistBackdropBlurCrossfadeOpacityReplacesDynamicBlurSmoothly() {
        let rest = ImmersiveHeaderScrollMetrics(scrollDistance: 0, reduceMotion: false)
        let mid = ImmersiveHeaderScrollMetrics(scrollDistance: 315, reduceMotion: false)
        let full = ImmersiveHeaderScrollMetrics(scrollDistance: 480, reduceMotion: false)
        XCTAssertEqual(ArtistDetailBackdrop.blurCrossfadeOpacity(for: rest, reduceMotion: false), 0, accuracy: 0.0001)
        XCTAssertEqual(ArtistDetailBackdrop.blurCrossfadeOpacity(for: mid, reduceMotion: false), 0.75, accuracy: 0.0001)
        XCTAssertEqual(ArtistDetailBackdrop.blurCrossfadeOpacity(for: full, reduceMotion: false), 1, accuracy: 0.0001)
        XCTAssertEqual(ArtistDetailBackdrop.blurCrossfadeOpacity(for: mid, reduceMotion: true), 0, accuracy: 0.0001)
    }
}

@MainActor private final class ThumbnailDecodeGate {
    private let started: XCTestExpectation
    private let cancelled: XCTestExpectation?
    private let finished: XCTestExpectation?
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false
    private(set) var runs = 0

    init(started: XCTestExpectation, cancelled: XCTestExpectation? = nil, finished: XCTestExpectation? = nil) {
        self.started = started
        self.cancelled = cancelled
        self.finished = finished
    }

    func decode() async -> ImageSourceThumbnail.Decoded? {
        runs += 1
        if !released, continuation == nil {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    self.continuation = continuation
                    started.fulfill()
                }
            } onCancel: { [cancelled] in
                cancelled?.fulfill()
            }
        }
        let size = CGSize(width: 80, height: 80)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            context.fill(CGRect(origin: .zero, size: size))
        }
        finished?.fulfill()
        return image.cgImage.map { ImageSourceThumbnail.Decoded(image: $0, sourceSize: size) }
    }

    func finish() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}
