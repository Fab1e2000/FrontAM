import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

public struct ArtistDetailBackdrop: View {
    public let artwork: Artwork?
    public let theme: ArtistBackdropColor?
    private var menuCenter: CGPoint?
    private var pageFill: () -> Color = { .black }
    private var pinnedScrollOffset: (() -> CGFloat)?
    public let onBackgroundReady: (ArtistBackdropColor?) -> Void
    @State private var shown: (artwork: Artwork?, backdrop: PreparedArtistBackdrop)?
    @State private var fadeMask: (size: CGSize, image: UIImage)? = ArtistDetailBackdrop.lastFadeMask
    /// The last rendered fade mask, reused synchronously so a new page never draws a frame with the fallback mask.
    @MainActor private static var lastFadeMask: (size: CGSize, image: UIImage)?
    /// Theme colors outlive the large backdrop images, so revisits paint the right page color immediately.
    @MainActor private static var themes: [URL: ArtistBackdropColor] = [:]
    private static let cache: NSCache<NSURL, PreparedArtistBackdrop> = {
        let cache = NSCache<NSURL, PreparedArtistBackdrop>()
        cache.totalCostLimit = 24 * 1_024 * 1_024
        return cache
    }()

    public static func cachedTheme(for artwork: Artwork?) -> ArtistBackdropColor? {
        guard case .file(let url) = artwork else { return nil }
        return cache.object(forKey: url as NSURL)?.color ?? themes[url]
    }

    private static let preparer = ArtistBackdropPreparer()
    @Environment(\.displayScale) private var displayScale
    @Environment(\.artworkLoadAction) private var loadArtwork
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var artworkURL: URL? { if case .file(let url) = artwork { url } else { nil } }

    package static func coverHeight(isRegular: Bool) -> CGFloat {
        isRegular ? 480 : 400
    }

    package static func extent(isRegular: Bool) -> CGFloat {
        coverHeight(isRegular: isRegular) + 120
    }

    public var body: some View {
        GeometryReader { geometry in
            let isRegular = sizeClass == .regular
            let coverHeight = Self.coverHeight(isRegular: isRegular)
            let extent = Self.extent(isRegular: isRegular)
            let request = ArtistBackdropRequest(url: artworkURL, width: geometry.size.width,
                                                coverHeight: coverHeight, extent: extent,
                                                isRegular: isRegular, scale: displayScale)
            let cached = request.url.flatMap { Self.cache.object(forKey: $0 as NSURL) }
            let ready = cached?.request == request ? cached : nil
            let y = pinnedScrollOffset?() ?? geometry.frame(in: .scrollView).minY
            let metrics = ImmersiveHeaderScrollMetrics(scrollDistance: -y, reduceMotion: reducesMotion)
            let maskSize = CGSize(width: geometry.size.width * displayScale, height: extent * displayScale)
            let pull = max(0, y)
            let magnification = 1 + pull / 500
            let verticalOffset = pinnedScrollOffset != nil
                ? min(0, y) + metrics.parallaxOffset
                : metrics.parallaxOffset - (reducesMotion ? 0 : pull)

            let displayed = ready ?? (shown?.backdrop.request == request && shown?.artwork == artwork ? shown?.backdrop : nil)
            let currentMask = fadeMask?.size == maskSize ? fadeMask?.image : nil
            let blurOpacity = Self.blurCrossfadeOpacity(for: metrics, reduceMotion: reducesMotion)
            ZStack(alignment: .top) {
                // Once the header has fully faded, drop the backdrop layers instead of
                // compositing an invisible header on every scroll frame.
                if metrics.opacity <= 0.001 {
                    Color.clear
                } else {
                    // The theme gradient stays underneath so the photo fades in over it without a dark dip.
                    if let theme, displayed == nil || currentMask == nil {
                        LinearGradient(colors: [theme.dimmed(by: 1.4), theme.dimmed(by: 1)],
                                       startPoint: .top, endPoint: .bottom)
                            .transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.3)))
                    }
                    // Wait for the real fade mask so the photo's lower edge never jumps between two fade curves.
                    // Crossfading a pre-blurred texture avoids recalculating a variable-radius Gaussian blur at 120Hz.
                    if let displayed, currentMask != nil {
                        ZStack(alignment: .top) {
                            Image(uiImage: displayed.image).resizable()
                            if blurOpacity > 0.001 {
                                Image(uiImage: displayed.blurredImage).resizable()
                                    .opacity(blurOpacity)
                            }
                        }
                        .transition(.opacity)
                    }
                }
            }
            .frame(width: geometry.size.width, height: extent, alignment: .top)
            .compositingGroup()
            .mask {
                if let currentMask {
                    Image(uiImage: currentMask).resizable()
                } else {
                    LinearGradient(colors: [.black, .clear],
                                   startPoint: .init(x: 0.5, y: ArtworkBackdropFade.start),
                                   endPoint: .init(x: 0.5, y: ArtworkBackdropFade.end))
                }
            }
            .overlay {
                if let menuCenter, let samples = displayed?.menuSamples {
                    GeometryReader { header in
                        let frame = header.frame(in: .global)
                        if frame.contains(menuCenter) {
                            let point = CGPoint(x: (menuCenter.x - frame.minX) / frame.width,
                                                y: (menuCenter.y - frame.minY) / frame.height)
                            let fade = min(max((point.y - ArtworkBackdropFade.start) / (ArtworkBackdropFade.end - ArtworkBackdropFade.start), 0), 1)
                            let mask = 1 - fade * fade * (3 - 2 * fade)
                            Color.clear.preference(key: ArtistToolbarScheme.self,
                                value: samples.scheme(at: point, opacity: mask * CGFloat(metrics.opacity), over: pageFill()))
                        }
                    }
                }
            }
            .scaleEffect(reducesMotion ? 1 : magnification, anchor: .top)
            .offset(y: verticalOffset)
            .opacity(metrics.opacity)
            .task(id: maskSize) {
                guard fadeMask?.size != maskSize else { return }
                if let last = Self.lastFadeMask, last.size == maskSize { fadeMask = last; return }
                guard let mask = await Self.preparer.fadeMask(pixelSize: maskSize), !Task.isCancelled else { return }
                Self.lastFadeMask = (maskSize, mask)
                fadeMask = (maskSize, mask)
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
                    let known = Self.themes[url]
                    let color: ArtistBackdropColor?
                    if let known {
                        color = known
                    } else {
                        color = await Self.preparer.theme(at: url)
                        if let color { Self.themes[url] = color }
                    }
                    guard !Task.isCancelled else { return }
                    // Fade the page color in rather than cutting from black to the theme.
                    withAnimation(known == nil ? .easeOut(duration: 0.25) : nil) { onBackgroundReady(color) }
                    let pixels = FrontAMArtworkSize.pixelSize(max(request.width, extent) * displayScale)
                    let image = await loadArtwork.provider.loadThumbnail(url, pixels: pixels)
                    await display(image, color: color, request: request)
                } else if case .image(let image) = artwork {
                    let source = ImageRenderer(content: image).uiImage
                    let color = await Self.preparer.theme(in: source)
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.25)) { onBackgroundReady(color) }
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
                let blurredBytes = prepared.blurredImage.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
                Self.cache.setObject(prepared, forKey: url as NSURL, cost: cgImage.bytesPerRow * cgImage.height + blurredBytes)
            }
            // Cross-fade the photo over the theme gradient instead of popping it in.
            withAnimation(reducesMotion ? nil : .easeOut(duration: 0.3)) { shown = (artwork, prepared) }
        } else if !Task.isCancelled {
            onBackgroundReady(nil)
        }
    }

    /// `fill` is read lazily so scroll-driven page dimming only re-evaluates the toolbar sampling.
    package func menuBackground(at center: CGPoint?, over fill: @escaping () -> Color) -> Self {
        var view = self
        view.menuCenter = center
        view.pageFill = fill
        return view
    }

    /// Reads the scroll offset (positive when pulling down, negative when scrolling up) when the
    /// backdrop is pinned outside the `ScrollView`, keeping the top edge locked to `y = 0` on pull.
    package func pinnedToScrollTop(offset: @escaping () -> CGFloat) -> Self {
        var view = self
        view.pinnedScrollOffset = offset
        return view
    }

    nonisolated package static func blurCrossfadeOpacity(for metrics: ImmersiveHeaderScrollMetrics, reduceMotion: Bool) -> Double {
        guard !reduceMotion else { return 0 }
        let progress = min(1, max(0, Double(metrics.fadeProgress)))
        let remaining = 1 - progress
        return 1 - remaining * remaining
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
    let coverHeight: CGFloat
    let extent: CGFloat
    let isRegular: Bool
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

package struct ArtistToolbarScheme: PreferenceKey {
    package static let defaultValue: ColorScheme? = nil
    package static func reduce(value: inout ColorScheme?, nextValue: () -> ColorScheme?) {
        if let next = nextValue() { value = next }
    }
}

/// Each tile averages a button-sized region of the already cropped and blurred header.
private struct ArtistMenuSamples: Sendable {
    private static let columns = 10, rows = 13
    private let pixels: [UInt8]

    init?(image: CGImage) {
        let columns = Self.columns, rows = Self.rows
        var bytes = [UInt8](repeating: 0, count: columns * rows * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let rendered = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: columns, height: rows,
                bitsPerComponent: 8, bytesPerRow: 4 * columns, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        guard rendered else { return nil }
        pixels = bytes
    }

    func scheme(at point: CGPoint, opacity: CGFloat, over fill: Color) -> ColorScheme {
        let columns = Self.columns, rows = Self.rows
        let x = min(columns - 1, max(0, Int(point.x * CGFloat(columns))))
        let y = min(rows - 1, max(0, Int(point.y * CGFloat(rows))))
        let i = 4 * (y * columns + x)
        let color = Color(.sRGB, red: Double(pixels[i]) / 255, green: Double(pixels[i + 1]) / 255,
                          blue: Double(pixels[i + 2]) / 255)
        let mixed = fill.mix(with: color, by: opacity).resolve(in: EnvironmentValues())
        return AlbumArtworkBackdrop.colorScheme(linearRed: Double(mixed.linearRed),
                                                green: Double(mixed.linearGreen), blue: Double(mixed.linearBlue))
    }
}

private final class PreparedArtistBackdrop: Sendable {
    let menuSamples: ArtistMenuSamples?
    let image: UIImage
    let blurredImage: UIImage
    let color: ArtistBackdropColor?

    let request: ArtistBackdropRequest

    init(image: UIImage, blurredImage: UIImage, color: ArtistBackdropColor?, request: ArtistBackdropRequest) {
        self.request = request
        self.image = image
        self.blurredImage = blurredImage
        self.menuSamples = image.cgImage.flatMap(ArtistMenuSamples.init)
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
        let source = request.isRegular
            ? composeWideBackdrop(image, width: width, coverHeight: request.coverHeight, scale: displayScale)
            : image
        guard let rendered = ArtworkGradientBlur.render(source, width: width, coverHeight: request.coverHeight,
                                                        height: request.extent, scale: displayScale,
                                                        context: artworkContext) else { return nil }
        let blurred = renderScrollBlur(from: rendered,
                                       pointSize: CGSize(width: width, height: request.extent),
                                       scale: displayScale) ?? rendered
        return PreparedArtistBackdrop(image: rendered, blurredImage: blurred, color: color, request: request)
    }

    /// Frames a portrait or square artist photo for wide iPad headers without slicing off the face
    /// at `y = 0` or over-stretching a 1:1 image across a 13" viewport: keeps at least ~74% of the
    /// vertical subject visible with upper-centered framing, and blends wide margins into a soft
    /// ambient blur of the same portrait.
    private func composeWideBackdrop(_ image: UIImage, width: CGFloat, coverHeight: CGFloat, scale: CGFloat) -> UIImage {
        guard width > 0, coverHeight > 0, scale > 0,
              image.size.width > 0, image.size.height > 0, !Task.isCancelled else { return image }
        let srcAspect = image.size.width / image.size.height
        let targetAspect = width / coverHeight
        guard targetAspect > srcAspect * 1.05 else { return image }

        let maxHeroAspect = srcAspect * 1.35
        let heroWidth = min(width, coverHeight * maxHeroAspect)
        let needsSideExtension = width - heroWidth > 2

        func portraitRect(in containerWidth: CGFloat) -> CGRect {
            let fit = max(containerWidth / image.size.width, coverHeight / image.size.height)
            let drawSize = CGSize(width: image.size.width * fit, height: image.size.height * fit)
            let excessHeight = max(0, drawSize.height - coverHeight)
            let x = (width - drawSize.width) / 2
            let y = -excessHeight * 0.22
            return CGRect(x: x, y: y, width: drawSize.width, height: drawSize.height)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let canvasSize = CGSize(width: width, height: coverHeight)

        if !needsSideExtension {
            let rect = portraitRect(in: width)
            return UIGraphicsImageRenderer(size: canvasSize, format: format).image { _ in
                image.draw(in: rect)
            }
        }

        let heroRect = portraitRect(in: heroWidth)
        let heroLayer = UIGraphicsImageRenderer(size: canvasSize, format: format).image { _ in
            image.draw(in: heroRect)
        }
        // A 28pt ambient Gaussian blur carries no high-frequency detail above 1x point scale.
        let ambientFormat = UIGraphicsImageRendererFormat()
        ambientFormat.scale = 1
        ambientFormat.opaque = true
        let ambientRect = portraitRect(in: width)
        let ambientBase = UIGraphicsImageRenderer(size: canvasSize, format: ambientFormat).image { _ in
            image.draw(in: ambientRect)
        }
        guard !Task.isCancelled, let ambientCG = ambientBase.cgImage, let heroCG = heroLayer.cgImage else {
            return heroLayer
        }

        let heroCI = CIImage(cgImage: heroCG)
        let extent = heroCI.extent
        let ambientCI = CIImage(cgImage: ambientCG)
        let scaleX = extent.width / max(ambientCI.extent.width, 1)
        let scaleY = extent.height / max(ambientCI.extent.height, 1)
        let blurredAmbient = ambientCI
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 28])
            .cropped(to: ambientCI.extent)
            .clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .cropped(to: extent)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.78, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 0.78, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0.78, w: 0)
            ])

        let heroMinX = (width - heroWidth) / 2 * scale
        let heroMaxX = (width + heroWidth) / 2 * scale
        let feather = min(heroWidth * 0.18, (width - heroWidth) * 0.5 + 24) * scale

        let leftRamp = CIFilter.smoothLinearGradient()
        leftRamp.point0 = CGPoint(x: heroMinX, y: 0)
        leftRamp.point1 = CGPoint(x: heroMinX + feather, y: 0)
        leftRamp.color0 = .black
        leftRamp.color1 = .white

        let rightRamp = CIFilter.smoothLinearGradient()
        rightRamp.point0 = CGPoint(x: heroMaxX, y: 0)
        rightRamp.point1 = CGPoint(x: heroMaxX - feather, y: 0)
        rightRamp.color0 = .black
        rightRamp.color1 = .white

        guard let leftImage = leftRamp.outputImage, let rightImage = rightRamp.outputImage else {
            return heroLayer
        }
        let mask = leftImage
            .applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: rightImage])
            .cropped(to: extent)
        let composed = heroCI.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: blurredAmbient,
            kCIInputMaskImageKey: mask
        ]).cropped(to: extent)
        guard !Task.isCancelled, let rendered = artworkContext.createCGImage(composed, from: extent) else {
            return heroLayer
        }
        return UIImage(cgImage: rendered, scale: scale, orientation: .up)
    }

    private func renderScrollBlur(from image: UIImage, pointSize: CGSize, scale: CGFloat) -> UIImage? {
        guard !Task.isCancelled, let cgImage = image.cgImage,
              pointSize.width > 0, pointSize.height > 0, scale > 0 else { return nil }
        // A 60pt Gaussian blur contains no frequencies near 1px/pt Nyquist, so pre-rendering
        // at 1x point resolution keeps identical visual softness at ~11% of @3x texture cost.
        let downsample = 1 / max(scale, 1)
        let targetExtent = CGRect(x: 0, y: 0, width: ceil(pointSize.width), height: ceil(pointSize.height))
        let base = CIImage(cgImage: cgImage)
            .transformed(by: CGAffineTransform(scaleX: downsample, y: downsample))
            .cropped(to: targetExtent)
        let output = base
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: ImmersiveHeaderScrollMetrics.maxBlurRadius])
            .cropped(to: targetExtent)
        guard let rendered = artworkContext.createCGImage(output, from: targetExtent), !Task.isCancelled else { return nil }
        return UIImage(cgImage: rendered, scale: 1, orientation: .up)
    }
}
