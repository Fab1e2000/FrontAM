import FrontAMCore
import SwiftUI
import UIKit
import CoreImage

public struct HomePlaylistArtwork: View {
    public let artwork: Artwork
    var usesGradientBlur = false
    public var onVisibleArtworkChange: (Bool) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.artworkLoadAction) private var artworkLoader
    @State private var rendered: HomePlaylistArtworkRenderer.Images?
    @State private var inlineBackdrop: (source: Image, image: UIImage)?
    @State private var resolved: (id: String, url: URL)?
    private var heroWidth: CGFloat { HomeMetrics.heroWidth(isRegular: sizeClass == .regular) }
    private var heroHeight: CGFloat { HomeMetrics.heroHeight(isRegular: sizeClass == .regular) }
    private var url: URL? {
        if case .file(let url) = artwork { return url }
        guard let resolved, resolved.id == artwork.loadID else { return nil }
        return resolved.url
    }
    private var hasVisibleArtwork: Bool {
        if rendered != nil { return true }
        if case .image = artwork { return true }
        return false
    }
    private static let fade = Gradient(stops: (0...64).map { index in
        let t = Double(index) / 64
        let value = pow(t, 2.8)
        return .init(color: .white.opacity(1 - value * value * (3 - 2 * value)), location: 0.5 + 0.5 * t)
    })

    private struct RenderRequest: Equatable {
        let url: URL?
        let width: Int
        let height: Int
    }

    public var body: some View {
        let width = heroWidth
        let height = heroHeight
        ZStack(alignment: .top) {
            if usesGradientBlur, case .image(let image) = artwork {
                if let inlineBackdrop, inlineBackdrop.source == image {
                    themedCover(inlineBackdrop.image, height: height)
                        .transition(.opacity)
                } else {
                    image.resizable().scaledToFill()
                        .frame(width: width, height: width)
                        .clipped()
                        .task(id: image) {
                            let renderer = ImageRenderer(content: image)
                            guard let source = renderer.uiImage,
                                  let prepared = await HomePlaylistArtworkRenderer.shared.quickActionBackdrop(
                                    source, width: width, height: height, scale: displayScale
                                  ),
                                  !Task.isCancelled else { return }
                            inlineBackdrop = (image, prepared)
                        }
                }
            } else if let rendered {
                ZStack(alignment: .top) {
                    if usesGradientBlur {
                        themedCover(rendered.background, height: height)
                    } else {
                        Image(uiImage: rendered.background).resizable()
                        Color.black.opacity(0.2)
                        Image(uiImage: rendered.cover).resizable()
                            .frame(width: width, height: width)
                            .mask(LinearGradient(gradient: Self.fade, startPoint: .top, endPoint: .bottom))
                    }
                }
                .transition(.opacity)
            } else {
                Color(.secondarySystemFill)
                if case .image = artwork {
                    ArtworkView(artwork: artwork, cornerRadius: 0)
                        .environment(\.nativeArtworkSurfaceEnabled, false)
                        .frame(width: width, height: width)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: hasVisibleArtwork)
        // The blurred continuation fades in over the plain cover instead of replacing it in one frame.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: inlineBackdrop?.image)
        .frame(width: width, height: usesGradientBlur ? nil : height)
        .frame(minHeight: height, alignment: .top)
        .background { if usesGradientBlur { Color.black } }
        .clipped()
        .onChange(of: hasVisibleArtwork, initial: true) { _, visible in
            onVisibleArtworkChange(visible)
        }
        .task(id: artwork.loadID) {
            guard let id = artwork.loadID else { return }
            await artworkLoader.resolveDeferred(id, reuseRegisteredURL: false) {
                resolved = $0.map { (id, $0) }
            }
        }
        .task(id: RenderRequest(url: url, width: Int(width), height: Int(height))) {
            guard let url else {
                rendered = nil
                return
            }
            let pixels = FrontAMArtworkSize.pixelSize(width * displayScale)
            guard let image = await artworkLoader.provider.load(url, pixels: pixels), !Task.isCancelled else { return }
            guard let result = await HomePlaylistArtworkRenderer.shared.render(
                image, key: url.absoluteString, width: width, height: height,
                scale: displayScale, usesGradientBlur: usesGradientBlur
            ),
                  !Task.isCancelled else { return }
            rendered = result
        }
    }

    private func themedCover(_ image: UIImage, height: CGFloat) -> some View {
        // A taller Dynamic Type caption extends the theme at the bottom while preserving the cover's proportions.
        Image(uiImage: image).resizable(capInsets: EdgeInsets(top: height - 1, leading: 0,
                                                               bottom: 0, trailing: 0))
    }
}

actor HomePlaylistArtworkRenderer {
    public struct Images: Sendable { public let cover: UIImage; public let background: UIImage }
    static let shared = HomePlaylistArtworkRenderer()
    private let context = CIContext()
    private let cache = NSCache<NSString, UIImage>()

    init() { cache.totalCostLimit = 24 * 1_024 * 1_024 }

    func quickActionBackdrop(_ image: UIImage, width: CGFloat = HomeMetrics.heroWidth,
                             height: CGFloat = HomeMetrics.heroHeight, scale: CGFloat) -> UIImage? {
        let theme = CIImage(image: image).flatMap(ArtistBackdropColor.theme(in:))
        return ArtworkGradientBlur.render(image, width: width, coverHeight: width,
                                          height: height, scale: scale, context: context,
                                          fadingTo: theme ?? .init(red: 0, green: 0, blue: 0))
    }

    func render(_ image: UIImage, key: String, width: CGFloat = HomeMetrics.heroWidth,
                height: CGFloat = HomeMetrics.heroHeight, scale: CGFloat, usesGradientBlur: Bool = false) -> Images? {
        let cacheKey = "\(key):\(Int(width))x\(Int(height)):\(scale):\(usesGradientBlur)" as NSString
        if let background = cache.object(forKey: cacheKey) { return Images(cover: image, background: background) }
        let background: UIImage?
        if usesGradientBlur {
            background = quickActionBackdrop(image, width: width, height: height, scale: scale)
        } else {
            background = playlistBackdrop(image, width: width, height: height, scale: scale)
        }
        guard let background, let pixels = background.cgImage else { return nil }
        cache.setObject(background, forKey: cacheKey, cost: pixels.bytesPerRow * pixels.height)
        return Images(cover: image, background: background)
    }

    private func playlistBackdrop(_ image: UIImage, width: CGFloat, height: CGFloat, scale: CGFloat) -> UIImage? {
        guard !Task.isCancelled, let source = image.cgImage,
              let band = source.cropping(to: CGRect(x: 0, y: CGFloat(source.height) * 0.91,
                                                    width: CGFloat(source.width), height: CGFloat(source.height) * 0.09)) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let extensionHeight = max(1, height - width)
        let extended = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { renderer in
            image.draw(in: CGRect(x: 0, y: 0, width: width, height: width))
            let graphics = renderer.cgContext
            graphics.saveGState()
            graphics.translateBy(x: 0, y: height)
            graphics.scaleBy(x: 1, y: -1)
            UIImage(cgImage: band).draw(in: CGRect(x: 0, y: 0, width: width, height: extensionHeight))
            graphics.restoreGState()
        }
        guard let cgImage = extended.cgImage else { return nil }
        let input = CIImage(cgImage: cgImage)
        let blurred = input.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 7 * scale])
            .cropped(to: input.extent)
        guard !Task.isCancelled, let output = context.createCGImage(blurred, from: input.extent) else { return nil }
        return UIImage(cgImage: output, scale: scale, orientation: .up)
    }
}
