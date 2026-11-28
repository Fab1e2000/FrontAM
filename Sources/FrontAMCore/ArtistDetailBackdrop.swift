import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

public struct ArtistDetailBackdrop: View {
    public let artwork: Artwork?
    public let theme: ArtistBackdropColor?
    public let onBackgroundReady: (ArtistBackdropColor?) -> Void
    @State private var shown: (artwork: Artwork?, backdrop: PreparedArtistBackdrop)?
    @State private var fadeMask: UIImage?
    private static let cache: NSCache<NSURL, PreparedArtistBackdrop> = {
        let cache = NSCache<NSURL, PreparedArtistBackdrop>()
        cache.totalCostLimit = 24 * 1_024 * 1_024
        return cache
    }()

    public static func cachedTheme(for artwork: Artwork?) -> ArtistBackdropColor? {
        guard case .file(let url) = artwork else { return nil }
        return cache.object(forKey: url as NSURL)?.color
    }

    private static let preparer = ArtistBackdropPreparer()
    @Environment(\.displayScale) private var displayScale
    @Environment(\.artworkLoadAction) private var loadArtwork
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    private var artworkURL: URL? { if case .file(let url) = artwork { url } else { nil } }

    public var body: some View {
        GeometryReader { geometry in
            let request = ArtistBackdropRequest(url: artworkURL, width: geometry.size.width, scale: displayScale)
            let cached = request.url.flatMap { Self.cache.object(forKey: $0 as NSURL) }
            let ready = cached?.request == request ? cached : nil
            let y = geometry.frame(in: .scrollView).minY
            let upward = max(0, -y)
            let imageProgress = min(1, max(0, (upward - 150) / 330))
            let extent: CGFloat = 520
            let maskSize = CGSize(width: geometry.size.width * displayScale, height: extent * displayScale)
            let pull = max(0, y)
            let magnification = 1 + pull / 500

            ZStack(alignment: .top) {
                if let ready {
                    Image(uiImage: ready.image).resizable()
                } else if let shown, shown.backdrop.request == request, shown.artwork == artwork {
                    Image(uiImage: shown.backdrop.image).resizable()
                } else if let theme {
                    LinearGradient(colors: [theme.dimmed(by: 1.4), theme.dimmed(by: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: geometry.size.width, height: extent, alignment: .top)
            .compositingGroup()
            .blur(radius: reducesMotion ? 0 : 60 * imageProgress)
            .mask {
                if let fadeMask {
                    Image(uiImage: fadeMask).resizable()
                } else {
                    LinearGradient(colors: [.black, .clear],
                                   startPoint: .init(x: 0.5, y: ArtworkBackdropFade.start),
                                   endPoint: .init(x: 0.5, y: ArtworkBackdropFade.end))
                }
            }
            .scaleEffect(reducesMotion ? 1 : magnification, anchor: .top)
            .offset(y: reducesMotion ? 0 : upward * 0.6 - pull)
            .opacity(1 - imageProgress)
            .task(id: maskSize) {
                let mask = await Self.preparer.fadeMask(pixelSize: maskSize)
                guard !Task.isCancelled else { return }
                fadeMask = mask
            }
            .task(id: ArtistBackdropInput(artwork: artwork, request: request)) {
                guard request.width > 0 else { return }
                if let url = request.url {
                    if let cached = ready {
                        guard !Task.isCancelled else { return }
                        shown = (artwork, cached)
                        onBackgroundReady(cached.color)
                        return
                    }
                    let color = await Self.preparer.theme(at: url)
                    guard !Task.isCancelled else { return }
                    onBackgroundReady(color)
                    let pixels = FrontAMArtworkSize.pixelSize(max(request.width, extent) * displayScale)
                    let image = await loadArtwork.provider.loadThumbnail(url, pixels: pixels)
                    await display(image, color: color, request: request)
                } else if case .image(let image) = artwork {
                    let source = ImageRenderer(content: image).uiImage
                    let color = await Self.preparer.theme(in: source)
                    guard !Task.isCancelled else { return }
                    onBackgroundReady(color)
                    await display(source, color: color, request: request)
                }
            }
        }
        .allowsHitTesting(false)
        .task(id: artwork?.loadID) { loadArtwork(artwork?.loadID) }
    }

    @MainActor private func display(_ image: UIImage?, color: ArtistBackdropColor?, request: ArtistBackdropRequest) async {
        guard !Task.isCancelled else { return }
        if let image, let prepared = await Self.preparer.prepare(image, request: request, color: color) {
            guard !Task.isCancelled else { return }
            if let url = request.url, let cgImage = prepared.image.cgImage {
                Self.cache.setObject(prepared, forKey: url as NSURL, cost: cgImage.bytesPerRow * cgImage.height)
            }
            shown = (artwork, prepared)
        } else if !Task.isCancelled {
            onBackgroundReady(nil)
        }
    }

    public init(artwork: Artwork?,
                theme: ArtistBackdropColor?,
                onBackgroundReady: @escaping (ArtistBackdropColor?) -> Void) {
        self.artwork = artwork
        self.theme = theme
        self.onBackgroundReady = onBackgroundReady
    }

}

private struct ArtistBackdropInput: Equatable {
    let artwork: Artwork?
    let request: ArtistBackdropRequest
}

private struct ArtistBackdropRequest: Hashable, Sendable {
    let url: URL?
    let width: CGFloat
    let scale: CGFloat
}

public struct ArtistBackdropColor: Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    package static func theme(in image: CIImage) -> Self? {
        theme(from: AlbumArtworkBackdrop.candidates(from: image))
    }

    public static func theme(from candidates: [AlbumArtworkBackdrop.Candidate]) -> Self? {
        // Ignore nearly neutral clusters and accents covering less than 4% of the image.
        let accents = candidates.filter { $0.weight >= 0.04 && $0.chroma >= 0.10 }
        let selected = accents.max { $0.weight * $0.chroma < $1.weight * $1.chroma }
            ?? candidates.max { $0.weight < $1.weight }
        guard let color = selected?.color else { return nil }
        let (r, g, b) = color.linearRGB
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let scale = luminance > 0.14 ? 0.14 / luminance : 1
        return Self(red: r * scale, green: g * scale, blue: b * scale)
    }

    public func dimmed(by factor: Double) -> Color {
        let linearFactor = pow(factor, 2.2)
        return Color(.sRGBLinear, red: red * linearFactor, green: green * linearFactor, blue: blue * linearFactor)
    }

    public init(red: Double,
                green: Double,
                blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

private final class PreparedArtistBackdrop: Sendable {
    let image: UIImage
    let color: ArtistBackdropColor?

    let request: ArtistBackdropRequest

    init(image: UIImage, color: ArtistBackdropColor?, request: ArtistBackdropRequest) {
        self.request = request
        self.image = image
        self.color = color
    }
}

private actor ArtistBackdropPreparer {
    private let context = CIContext()
    private let artworkContext = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
    private var cachedFadeMask: (size: CGSize, image: UIImage)?

    func fadeMask(pixelSize: CGSize) -> UIImage? {
        guard pixelSize.width > 0, pixelSize.height > 0, !Task.isCancelled else { return nil }
        if let cachedFadeMask, cachedFadeMask.size == pixelSize { return cachedFadeMask.image }

        let alpha = CIFilter.maskToAlpha()
        alpha.inputImage = ArtworkBackdropFade.mask(height: pixelSize.height)
        guard let output = alpha.outputImage,
              let rendered = context.createCGImage(output, from: CGRect(origin: .zero, size: pixelSize)) else { return nil }
        let image = UIImage(cgImage: rendered)
        cachedFadeMask = (pixelSize, image)
        return image
    }

    func theme(at url: URL) -> ArtistBackdropColor? {
        CIImage(contentsOf: url).flatMap(ArtistBackdropColor.theme(in:))
    }

    func theme(in image: UIImage?) -> ArtistBackdropColor? {
        image?.cgImage.flatMap { ArtistBackdropColor.theme(in: CIImage(cgImage: $0)) }
    }

    func prepare(_ image: UIImage, request: ArtistBackdropRequest, color: ArtistBackdropColor?) -> PreparedArtistBackdrop? {
        let width = request.width, displayScale = request.scale
        guard width > 0, !Task.isCancelled else { return nil }
        guard let rendered = ArtworkGradientBlur.render(image, width: width, coverHeight: 400, height: 520,
                                                        scale: displayScale, context: artworkContext) else { return nil }
        return PreparedArtistBackdrop(image: rendered, color: color, request: request)
    }
}
