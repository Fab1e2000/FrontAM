import CoreImage.CIFilterBuiltins
import UIKit

enum ArtworkBackdropFade {
    static let start: CGFloat = 155.0 / 520
    static let end: CGFloat = 518.0 / 520

    static func mask(height: CGFloat) -> CIImage? {
        let gradient = CIFilter.smoothLinearGradient()
        gradient.point0 = CGPoint(x: 0, y: height * (1 - end))
        gradient.point1 = CGPoint(x: 0, y: height * (1 - start))
        gradient.color0 = .black
        gradient.color1 = .white

        let dither = CIFilter.dither()
        dither.inputImage = gradient.outputImage
        dither.intensity = 0.01
        return dither.outputImage
    }
}

package enum ArtworkGradientBlur {
    /// Continues the cover below its lower edge, then progressively softens it behind the caption.
    package static func render(_ image: UIImage, width: CGFloat, coverHeight: CGFloat, height: CGFloat,
                               scale: CGFloat, context: CIContext, fadingTo theme: ArtistBackdropColor? = nil) -> UIImage? {
        guard width > 0, coverHeight > 0, height >= coverHeight, scale > 0,
              image.size.width > 0, image.size.height > 0, !Task.isCancelled else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let fit = max(width / image.size.width, coverHeight / image.size.height)
        let rect = CGRect(x: (width - image.size.width * fit) / 2, y: 0,
                          width: image.size.width * fit, height: image.size.height * fit)
        let canvas = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let extended = canvas.image { renderer in
            let graphics = renderer.cgContext
            graphics.saveGState()
            graphics.clip(to: CGRect(x: 0, y: 0, width: width, height: coverHeight))
            image.draw(in: rect)
            graphics.restoreGState()

            graphics.clip(to: CGRect(x: 0, y: coverHeight, width: width, height: height - coverHeight))
            graphics.translateBy(x: 0, y: 2 * coverHeight)
            graphics.scaleBy(x: 1, y: -1)
            image.draw(in: rect)
        }
        guard !Task.isCancelled, let cgImage = extended.cgImage else { return nil }
        let input = CIImage(cgImage: cgImage)
        guard var output = layeredBlur(input, coverHeight: coverHeight, scale: scale) else { return nil }
        if let theme {
            guard let mask = ArtworkBackdropFade.mask(height: input.extent.height),
                  let space = CGColorSpace(name: CGColorSpace.linearSRGB),
                  let color = CIColor(red: theme.red, green: theme.green, blue: theme.blue, colorSpace: space) else { return nil }
            let blend = CIFilter.blendWithMask()
            blend.inputImage = output
            blend.backgroundImage = CIImage(color: color)
            blend.maskImage = mask
            guard let blended = blend.outputImage else { return nil }
            output = blended
        }
        guard let rendered = context.createCGImage(output, from: input.extent), !Task.isCancelled else { return nil }
        return UIImage(cgImage: rendered, scale: scale, orientation: .up)
    }

    private static func layeredBlur(_ image: CIImage, coverHeight: CGFloat, scale: CGFloat) -> CIImage? {
        func ramp(from start: CGFloat, to end: CGFloat) -> CIImage? {
            let gradient = CIFilter.smoothLinearGradient()
            gradient.point0 = CGPoint(x: 0, y: image.extent.maxY - start * coverHeight * scale)
            gradient.point1 = CGPoint(x: 0, y: image.extent.maxY - end * coverHeight * scale)
            gradient.color0 = .black
            gradient.color1 = .white
            return gradient.outputImage
        }
        func blend(_ background: CIImage, toward foreground: CIImage, mask: CIImage) -> CIImage {
            foreground.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: background, kCIInputMaskImageKey: mask
            ])
        }
        let extended = image.clampedToExtent()
        func blurred(radius: CGFloat) -> CIImage {
            extended.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius * scale])
                .cropped(to: image.extent)
        }

        guard let depth = ramp(from: 337.0 / 400, to: 390.0 / 400),
              let transition = ramp(from: 304.0 / 400, to: 348.0 / 400) else { return nil }
        let blurredLayer = blend(blurred(radius: 3), toward: blurred(radius: 10), mask: depth)
        let dimmedLayer = blurredLayer.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.94, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0.94, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0.94, w: 0)
        ])
        let background = blend(blurredLayer, toward: dimmedLayer, mask: depth)
        return blend(image, toward: background, mask: transition).cropped(to: image.extent)
    }
}
