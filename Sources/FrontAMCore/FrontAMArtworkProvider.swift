import UIKit

@MainActor public protocol FrontAMArtworkProvider: AnyObject {
    func cached(_ url: URL, pixels: Int) -> UIImage?
    func load(_ url: URL, pixels: Int) async -> UIImage?
    func resolvedURL(for id: String) -> URL?
    func registerResolvedArtwork(_ id: String, url: URL)
    func cachedBackdrop(for artwork: Artwork) -> AlbumArtworkBackdrop?
    func loadBackdrop(for url: URL) async -> AlbumArtworkBackdrop?
}

public extension FrontAMArtworkProvider {
    func cachedResolved(_ id: String, pixels: Int) -> UIImage? {
        resolvedURL(for: id).flatMap { cached($0, pixels: pixels) }
    }
    func loadThumbnail(_ url: URL, pixels: Int) async -> UIImage? { await load(url, pixels: pixels) }
}

public enum FrontAMArtworkSize {
    public static func pixelSize(_ size: CGFloat) -> Int { max(64, Int(ceil(size / 64)) * 64) }
}

@MainActor public final class FrontAMLocalArtworkProvider: FrontAMArtworkProvider {
    public static let shared = FrontAMLocalArtworkProvider()
    private let decode: @Sendable (URL, ImageSourceThumbnail.Size) async -> ImageSourceThumbnail.Decoded?

    public convenience init() { self.init(decode: ArtworkDecoder.load) }

    convenience init(resolvedGenerationSize: Int) {
        self.init(resolvedGenerationSize: resolvedGenerationSize, decode: ArtworkDecoder.load)
    }

    init(resolvedGenerationSize: Int = 1024,
         backdropGenerationSize: Int = 2048,
         imageCacheCostLimit: Int = 192 * 1_024 * 1_024,
         decode: @escaping @Sendable (URL, ImageSourceThumbnail.Size) async -> ImageSourceThumbnail.Decoded? = ArtworkDecoder.load) {
        self.resolvedGenerationSize = max(1, resolvedGenerationSize)
        self.backdropGenerationSize = max(1, backdropGenerationSize)
        self.decode = decode
        images.totalCostLimit = max(1, imageCacheCostLimit)
    }

    private final class Variants {
        var images: [Int: UIImage] = [:]
        var sourceSize: CGSize?
        var cost: Int { images.values.reduce(0) { $0 + ($1.cgImage?.bytesPerRow ?? 0) * ($1.cgImage?.height ?? 0) } }

        func requiredPixels(for size: ImageSourceThumbnail.Size) -> Int {
            let pixels = size.maximumDimension(for: sourceSize)
            guard let sourceSize else { return pixels }
            return min(pixels, Int(max(sourceSize.width, sourceSize.height)))
        }

        func image(for size: ImageSourceThumbnail.Size, allowingSmaller: Bool) -> UIImage? {
            let required = requiredPixels(for: size)
            if case .target = size, !allowingSmaller { return images[required] }
            if let size = images.keys.lazy.filter({ $0 >= required }).min() { return images[size] }
            return allowingSmaller ? images.keys.max().flatMap { images[$0] } : nil
        }
    }
    private let images = NSCache<NSURL, Variants>()
    private struct Request: Hashable {
        let url: URL
        let size: ImageSourceThumbnail.Size
    }
    private final class Load {
        let id: UUID
        let task: Task<Void, Never>
        var consumers: [UUID: CheckedContinuation<UIImage?, Never>]

        init(id: UUID, task: Task<Void, Never>, consumer: UUID, continuation: CheckedContinuation<UIImage?, Never>) {
            self.id = id
            self.task = task
            consumers = [consumer: continuation]
        }
    }
    private var loading: [Request: Load] = [:]

    public func cached(_ url: URL, pixels: Int) -> UIImage? {
        cached(url, size: .maximumDimension(pixels), allowingSmaller: true)
    }

    public func cached(_ url: URL, size: ImageSourceThumbnail.Size, allowingSmaller: Bool = false) -> UIImage? {
        images.object(forKey: url as NSURL)?.image(for: size, allowingSmaller: allowingSmaller)
    }

    // Both generations are bounded. A lookup promotes an older URL without walking the index.
    private let resolvedGenerationSize: Int
    private var recentResolved: [String: URL] = [:]
    private var olderResolved: [String: URL] = [:]

    public func registerResolvedArtwork(_ id: String, url: URL) {
        if recentResolved[id] == nil, recentResolved.count >= resolvedGenerationSize {
            olderResolved = recentResolved
            recentResolved = [:]
        }
        olderResolved.removeValue(forKey: id)
        recentResolved[id] = url
    }

    public func removeResolvedArtwork(where shouldRemove: (String) -> Bool) {
        recentResolved = recentResolved.filter { !shouldRemove($0.key) }
        olderResolved = olderResolved.filter { !shouldRemove($0.key) }
    }

    public func resolvedURL(for id: String) -> URL? {
        if let url = recentResolved[id] { return url }
        guard let url = olderResolved[id] else { return nil }
        registerResolvedArtwork(id, url: url)
        return url
    }

    // Lightweight palette colors live in their own bounded two-generation table so
    // eviction of large decoded UIImages from NSCache never discards computed backdrops.
    private let backdropGenerationSize: Int
    private var recentBackdrops: [URL: AlbumArtworkBackdrop] = [:]
    private var olderBackdrops: [URL: AlbumArtworkBackdrop] = [:]

    private func cachedBackdrop(for url: URL) -> AlbumArtworkBackdrop? {
        if let backdrop = recentBackdrops[url] { return backdrop }
        guard let backdrop = olderBackdrops[url] else { return nil }
        storeBackdrop(backdrop, for: url)
        return backdrop
    }

    private func storeBackdrop(_ backdrop: AlbumArtworkBackdrop, for url: URL) {
        if recentBackdrops[url] == nil, recentBackdrops.count >= backdropGenerationSize {
            olderBackdrops = recentBackdrops
            recentBackdrops = [:]
        }
        olderBackdrops.removeValue(forKey: url)
        recentBackdrops[url] = backdrop
    }

    func evictCachedImages() {
        images.removeAllObjects()
    }

    public func cachedBackdrop(for artwork: Artwork) -> AlbumArtworkBackdrop? {
        guard let url = artwork.resolvedFileURL(using: self) else { return nil }
        return cachedBackdrop(for: url)
    }

    public func loadBackdrop(for url: URL) async -> AlbumArtworkBackdrop? {
        await loadBackdrop(for: url, prepare: ArtworkDecoder.loadBackdrop)
    }

    public func loadBackdrop(for url: URL,
                             prepare: @MainActor (URL) async -> AlbumArtworkBackdrop?) async -> AlbumArtworkBackdrop? {
        guard !Task.isCancelled else { return nil }
        if let cached = cachedBackdrop(for: url) { return cached }
        guard let backdrop = await prepare(url), !Task.isCancelled else { return nil }
        storeBackdrop(backdrop, for: url)
        return backdrop
    }

    public func load(_ url: URL, pixels: Int) async -> UIImage? {
        await load(url, size: .maximumDimension(pixels))
    }

    public func loadThumbnail(_ url: URL, pixels: Int) async -> UIImage? {
        await load(url, pixels: pixels)
    }

    public func load(_ url: URL, size: ImageSourceThumbnail.Size) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        if let image = cached(url, size: size) { return image }
        let requestedSize = images.object(forKey: url as NSURL).flatMap { variants in
            variants.sourceSize.map { _ in ImageSourceThumbnail.Size.maximumDimension(variants.requiredPixels(for: size)) }
        } ?? size
        let request = Request(url: url, size: requestedSize)
        let consumer = UUID()
        let image: UIImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { continuation.resume(returning: nil); return }
                if let pending = loading[request] {
                    pending.consumers[consumer] = continuation
                } else {
                    let id = UUID()
                    let task = Task {
                        let thumbnail = await decode(url, requestedSize)
                        finish(request, id: id, thumbnail: thumbnail)
                    }
                    loading[request] = Load(id: id, task: task, consumer: consumer, continuation: continuation)
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor in self?.cancel(request, consumer: consumer) }
        }
        return Task.isCancelled ? nil : image
    }

    private func cancel(_ request: Request, consumer: UUID) {
        guard let pending = loading[request], let continuation = pending.consumers.removeValue(forKey: consumer) else { return }
        if pending.consumers.isEmpty {
            loading[request] = nil
            pending.task.cancel()
        }
        continuation.resume(returning: nil)
    }

    private func finish(_ request: Request, id: UUID, thumbnail: ImageSourceThumbnail.Decoded?) {
        guard let pending = loading[request], pending.id == id else { return }
        loading[request] = nil
        let image = thumbnail.map { thumbnail in
            let result = UIImage(cgImage: thumbnail.image)
            let pixels = max(thumbnail.image.width, thumbnail.image.height)
            let key = request.url as NSURL
            let variants = images.object(forKey: key) ?? Variants()
            variants.images[pixels] = result
            if let sourceSize = thumbnail.sourceSize { variants.sourceSize = sourceSize }
            images.setObject(variants, forKey: key, cost: variants.cost)
            return result
        }
        for continuation in pending.consumers.values { continuation.resume(returning: image) }
    }
}

private actor ArtworkDecoder {
    @concurrent static func loadBackdrop(_ url: URL) async -> AlbumArtworkBackdrop? {
        guard url.isFileURL, !Task.isCancelled, let data = try? Data(contentsOf: url) else { return nil }
        return AlbumArtworkBackdrop.extract(from: data)
    }

    @concurrent static func load(_ url: URL, size: ImageSourceThumbnail.Size) async -> ImageSourceThumbnail.Decoded? {
        guard url.isFileURL, !Task.isCancelled else { return nil }
        return autoreleasepool { ImageSourceThumbnail.decode(at: url, size: size) }
    }
}
