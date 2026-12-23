import FrontAMCore
import SwiftUI
import UIKit

public enum PlaylistCoverSource: Sendable, Hashable {
    case camera
    case photoLibrary
    case files
}

public enum PlaylistCoverCropGeometry {
    public static let defaultOutputPixels = 1024

    public static func aspectFillSize(imageSize: CGSize, cropSide: CGFloat) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0, cropSide > 0 else {
            return CGSize(width: max(cropSide, 1), height: max(cropSide, 1))
        }
        let scale = max(cropSide / imageSize.width, cropSide / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    public static func centeredOffset(baseSize: CGSize, cropSide: CGFloat, zoomScale: CGFloat = 1) -> CGPoint {
        CGPoint(
            x: max(0, (baseSize.width * zoomScale - cropSide) / 2),
            y: max(0, (baseSize.height * zoomScale - cropSide) / 2)
        )
    }

    public static func normalizedCropRect(
        cropSide: CGFloat,
        baseSize: CGSize,
        zoomScale: CGFloat,
        contentOffset: CGPoint
    ) -> CGRect {
        let safeZoom = max(zoomScale, 1)
        let scaledWidth = max(baseSize.width * safeZoom, cropSide, 1)
        let scaledHeight = max(baseSize.height * safeZoom, cropSide, 1)
        let width = min(1, max(0.001, cropSide / scaledWidth))
        let height = min(1, max(0.001, cropSide / scaledHeight))
        let maxX = max(0, 1 - width)
        let maxY = max(0, 1 - height)
        let x = min(maxX, max(0, contentOffset.x / scaledWidth))
        let y = min(maxY, max(0, contentOffset.y / scaledHeight))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    public static func viewport(
        for normalizedRect: CGRect,
        cropSide: CGFloat,
        baseSize: CGSize,
        maxZoomScale: CGFloat = 5
    ) -> (zoomScale: CGFloat, contentOffset: CGPoint) {
        guard baseSize.width > 0, baseSize.height > 0, cropSide > 0,
              normalizedRect.width > 0, normalizedRect.height > 0 else {
            return (1, centeredOffset(baseSize: baseSize, cropSide: cropSide))
        }
        let zoomX = cropSide / (baseSize.width * normalizedRect.width)
        let zoomY = cropSide / (baseSize.height * normalizedRect.height)
        let zoom = min(maxZoomScale, max(1, (zoomX + zoomY) / 2))
        let scaledWidth = baseSize.width * zoom
        let scaledHeight = baseSize.height * zoom
        let x = min(max(0, scaledWidth - cropSide), max(0, normalizedRect.origin.x * scaledWidth))
        let y = min(max(0, scaledHeight - cropSide), max(0, normalizedRect.origin.y * scaledHeight))
        return (zoom, CGPoint(x: x, y: y))
    }

    public static func crop(
        _ image: UIImage,
        normalizedRect: CGRect,
        maxPixels: Int = defaultOutputPixels
    ) -> UIImage {
        guard image.size.width > 0, image.size.height > 0 else { return image }
        let width = min(1, max(0.001, normalizedRect.width))
        let height = min(1, max(0.001, normalizedRect.height))
        let x = min(max(0, 1 - width), max(0, normalizedRect.origin.x))
        let y = min(max(0, 1 - height), max(0, normalizedRect.origin.y))

        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let croppedSourceSide = min(pixelWidth * width, pixelHeight * height)
        let targetSide = min(CGFloat(max(1, maxPixels)), max(1, croppedSourceSide.rounded()))

        let drawWidth = targetSide / width
        let drawHeight = targetSide / height
        let drawRect = CGRect(
            x: -x * drawWidth,
            y: -y * drawHeight,
            width: drawWidth,
            height: drawHeight
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetSide, height: targetSide), format: format)
        return renderer.image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: CGSize(width: targetSide, height: targetSide)))
            image.draw(in: drawRect)
        }
    }
}

public struct PlaylistCoverCropperView: View {
    public let image: UIImage
    public let onCancel: () -> Void
    public let onConfirm: (UIImage) -> Void

    @State private var controller = CropControllerProxy()

    public init(image: UIImage, onCancel: @escaping () -> Void, onConfirm: @escaping (UIImage) -> Void) {
        self.image = image
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CoverCropCanvas(image: image, proxy: controller)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Text(pageText("移动和缩放"))
                    .font(.headline.weight(.medium))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 1)
                    .padding(.top, 18)
                    .allowsHitTesting(false)

                Spacer(minLength: 0)

                HStack {
                    Button(pageText("取消"), action: onCancel)
                        .font(.body)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .contentShape(.rect)

                    Spacer(minLength: 0)

                    Button(pageText("完成")) {
                        let cropped = controller.makeCroppedImage(fallback: image)
                        onConfirm(cropped)
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .contentShape(.rect)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
        }
        .preferredColorScheme(.dark)
    }
}

@MainActor
private final class CropControllerProxy {
    weak var canvas: CoverCropCanvasView?

    func makeCroppedImage(fallback: UIImage) -> UIImage {
        canvas?.croppedImage() ?? fallback
    }
}

private struct CoverCropCanvas: UIViewRepresentable {
    let image: UIImage
    let proxy: CropControllerProxy

    func makeUIView(context: Context) -> CoverCropCanvasView {
        let view = CoverCropCanvasView(image: image)
        proxy.canvas = view
        return view
    }

    func updateUIView(_ view: CoverCropCanvasView, context: Context) {
        proxy.canvas = view
        view.updateImage(image)
    }
}

private final class CoverCropCanvasView: UIView, UIScrollViewDelegate {
    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let maskLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()
    private let gridLayer = CAShapeLayer()
    private let overlayView = UIView()

    private var image: UIImage
    private var baseSize: CGSize = .zero
    private var currentCropSide: CGFloat = 0
    private var hasConfiguredInitialViewport = false

    init(image: UIImage) {
        self.image = image
        super.init(frame: .zero)
        backgroundColor = .black
        clipsToBounds = true

        scrollView.delegate = self
        scrollView.clipsToBounds = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.alwaysBounceHorizontal = true
        scrollView.alwaysBounceVertical = true
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 5
        scrollView.contentInsetAdjustmentBehavior = .never
        addSubview(scrollView)

        imageView.image = image
        imageView.contentMode = .scaleAspectFill
        scrollView.addSubview(imageView)

        overlayView.isUserInteractionEnabled = false
        overlayView.backgroundColor = .clear
        addSubview(overlayView)

        maskLayer.fillRule = .evenOdd
        maskLayer.fillColor = UIColor.black.withAlphaComponent(0.62).cgColor
        overlayView.layer.addSublayer(maskLayer)

        gridLayer.strokeColor = UIColor.white.withAlphaComponent(0.35).cgColor
        gridLayer.fillColor = UIColor.clear.cgColor
        gridLayer.lineWidth = 0.5
        gridLayer.opacity = 0
        overlayView.layer.addSublayer(gridLayer)

        borderLayer.strokeColor = UIColor.white.withAlphaComponent(0.85).cgColor
        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.lineWidth = 1
        overlayView.layer.addSublayer(borderLayer)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func updateImage(_ next: UIImage) {
        guard next !== image else { return }
        image = next
        imageView.image = next
        hasConfiguredInitialViewport = false
        setNeedsLayout()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard bounds.contains(point) else { return nil }
        return scrollView
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }

        let topSafe = max(safeAreaInsets.top, 20) + 56
        let bottomSafe = max(safeAreaInsets.bottom, 20) + 72
        let availableHeight = max(120, bounds.height - topSafe - bottomSafe)
        let horizontalPadding: CGFloat = bounds.width > 500 ? 48 : 0
        let availableWidth = max(120, bounds.width - horizontalPadding * 2)
        let cropSide = floor(min(availableWidth, availableHeight))
        guard cropSide > 0 else { return }

        let cropOriginY = topSafe + floor((availableHeight - cropSide) / 2)
        let cropRect = CGRect(
            x: floor((bounds.width - cropSide) / 2),
            y: cropOriginY,
            width: cropSide,
            height: cropSide
        )

        overlayView.frame = bounds
        updateOverlayPaths(cropRect: cropRect)

        let previousNormalized: CGRect? = if hasConfiguredInitialViewport, currentCropSide > 0, baseSize.width > 0 {
            PlaylistCoverCropGeometry.normalizedCropRect(
                cropSide: currentCropSide,
                baseSize: baseSize,
                zoomScale: scrollView.zoomScale,
                contentOffset: scrollView.contentOffset
            )
        } else {
            nil
        }

        let sizeChanged = abs(cropSide - currentCropSide) > 0.5 || !hasConfiguredInitialViewport
        scrollView.frame = cropRect
        guard sizeChanged else { return }

        currentCropSide = cropSide
        baseSize = PlaylistCoverCropGeometry.aspectFillSize(imageSize: image.size, cropSide: cropSide)

        scrollView.setZoomScale(1, animated: false)
        imageView.transform = .identity
        imageView.frame = CGRect(origin: .zero, size: baseSize)
        scrollView.contentSize = baseSize

        if let previousNormalized {
            let restored = PlaylistCoverCropGeometry.viewport(
                for: previousNormalized,
                cropSide: cropSide,
                baseSize: baseSize,
                maxZoomScale: scrollView.maximumZoomScale
            )
            scrollView.setZoomScale(restored.zoomScale, animated: false)
            scrollView.contentOffset = restored.contentOffset
        } else {
            scrollView.contentOffset = PlaylistCoverCropGeometry.centeredOffset(baseSize: baseSize, cropSide: cropSide)
            hasConfiguredInitialViewport = true
        }
    }

    private func updateOverlayPaths(cropRect: CGRect) {
        gridLayer.lineWidth = 1 / max(traitCollection.displayScale, 1)
        let maskPath = UIBezierPath(rect: bounds)
        maskPath.append(UIBezierPath(rect: cropRect))
        maskLayer.path = maskPath.cgPath

        borderLayer.path = UIBezierPath(rect: cropRect).cgPath

        let gridPath = UIBezierPath()
        let third = cropRect.width / 3
        for index in 1...2 {
            let offset = CGFloat(index) * third
            gridPath.move(to: CGPoint(x: cropRect.minX + offset, y: cropRect.minY))
            gridPath.addLine(to: CGPoint(x: cropRect.minX + offset, y: cropRect.maxY))
            gridPath.move(to: CGPoint(x: cropRect.minX, y: cropRect.minY + offset))
            gridPath.addLine(to: CGPoint(x: cropRect.maxX, y: cropRect.minY + offset))
        }
        gridLayer.path = gridPath.cgPath
    }

    func croppedImage() -> UIImage {
        let normalized = PlaylistCoverCropGeometry.normalizedCropRect(
            cropSide: currentCropSide,
            baseSize: baseSize,
            zoomScale: scrollView.zoomScale,
            contentOffset: scrollView.contentOffset
        )
        return PlaylistCoverCropGeometry.crop(image, normalizedRect: normalized)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        setGridVisible(true)
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        setGridVisible(true)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate && !scrollView.isZooming {
            setGridVisible(false)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if !scrollView.isZooming {
            setGridVisible(false)
        }
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if !scrollView.isDragging && !scrollView.isDecelerating {
            setGridVisible(false)
        }
    }

    private func setGridVisible(_ visible: Bool) {
        let target: Float = visible ? 1 : 0
        guard gridLayer.opacity != target else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.2)
        gridLayer.opacity = target
        CATransaction.commit()
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if scrollView.zoomScale > 1.01 {
            scrollView.setZoomScale(1, animated: true)
        } else {
            let point = gesture.location(in: imageView)
            let targetScale: CGFloat = 2.5
            let width = scrollView.bounds.width / targetScale
            let height = scrollView.bounds.height / targetScale
            let rect = CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
            scrollView.zoom(to: rect, animated: true)
        }
    }
}
