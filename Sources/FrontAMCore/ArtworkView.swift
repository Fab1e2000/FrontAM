import SwiftUI
import Observation

public enum Artwork: Equatable {
    public static let favoritesRed = DesignTokens.Colors.favoritesRed
    public static let favoritesBackground = DesignTokens.Colors.favoritesBackground

    case image(Image)
    case file(URL)
    case deferred(id: String, placeholder: ArtworkPlaceholder)
    case favorites
    case playlist
    indirect case folder([Artwork])
    case missing

    public var loadID: String? { if case .deferred(let id, _) = self { id } else { nil } }

    @MainActor public var resolvedFileURL: URL? { resolvedFileURL(using: FrontAMLocalArtworkProvider.shared) }

    @MainActor public func resolvedFileURL(using provider: any FrontAMArtworkProvider) -> URL? {
        switch self {
        case .file(let url): url
        case .deferred(let id, _): provider.resolvedURL(for: id)
        default: nil
        }
    }
}

public enum ArtworkPlaceholder: Equatable { case missing, playlist }

public struct ArtworkLoadAction {
    public var handler: (@MainActor (String) -> Void)?
    public var resolve: (@MainActor (String) async -> URL?)? = nil
    public var queueHandler: (@MainActor (String, Bool) -> Task<Void, Never>?)? = nil
    public var artistPortraits: LibraryArtistPortraitAccess? = nil
    public var artworkProvider: (any FrontAMArtworkProvider)? = nil
    @MainActor public var provider: any FrontAMArtworkProvider { artworkProvider ?? FrontAMLocalArtworkProvider.shared }
    @MainActor public func callAsFunction(_ id: String?) {
        guard let id else { return }
        handler?(id)
    }

    @MainActor public func resolveDeferred(_ id: String?, reuseRegisteredURL: Bool = true,
                                    publish: (URL?) -> Void) async {
        guard !Task.isCancelled else { return }
        let registered = reuseRegisteredURL ? id.flatMap(provider.resolvedURL(for:)) : nil
        publish(registered)
        guard let id else { return }
        callAsFunction(id)
        guard registered == nil, let file = await resolve?(id), !Task.isCancelled else { return }
        provider.registerResolvedArtwork(id, url: file)
        publish(file)
    }

    public init(handler: (@MainActor (String) -> Void)? = nil,
                resolve: (@MainActor (String) async -> URL?)? = nil,
                queueHandler: (@MainActor (String, Bool) -> Task<Void, Never>?)? = nil,
                artistPortraits: LibraryArtistPortraitAccess? = nil,
                artworkProvider: (any FrontAMArtworkProvider)? = nil) {
        self.handler = handler
        self.resolve = resolve
        self.queueHandler = queueHandler
        self.artistPortraits = artistPortraits
        self.artworkProvider = artworkProvider
    }
}

extension EnvironmentValues {
    @Entry public var artworkLoadAction = ArtworkLoadAction()
}

public struct ArtworkView: View {
    public let artwork: Artwork
    public var contentID: String?
    public var previewArtwork: Artwork? = nil
    public var cornerRadius: CGFloat = DesignTokens.Radius.card
    public var hidesLoadingPlaceholder = false
    public var showsBorder = true
    public var isZoomAlignmentTarget = false
    /// On for photos that should crop to the square slot, such as artist portraits.
    public var fillsSlot = false
    /// Reports the size of the drawn cover, which is smaller than the slot on one axis when it isn't square.
    public var onCoverSize: ((CGSize) -> Void)? = nil
    public var loadImage: (@MainActor (URL, Int) async -> UIImage?)? = nil
    @Environment(\.artworkLoadAction) private var loadArtwork
    @Environment(\.displayScale) private var displayScale
    @Environment(\.nativeArtworkSurfaceEnabled) private var nativeSurface

    public var body: some View {
        if nativeSurface {
            LibraryArtworkSurface(content: drawing, cornerRadius: cornerRadius,
                                  isZoomAlignmentTarget: isZoomAlignmentTarget)
                .aspectRatio(1, contentMode: .fit)
        }
        else { drawing }
    }

    private var drawing: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { content }
            .accessibilityHidden(true)
    }

    private var edge: ArtworkEdge { ArtworkEdge(cornerRadius: cornerRadius, showsBorder: showsBorder) }

    @ViewBuilder private var content: some View {
        switch artwork {
        case .image(let image):
            ArtworkCover(image: image, fillsSlot: fillsSlot, edge: edge, onSize: onCoverSize)
        case .file, .deferred:
            LoadedArtworkView(artwork: artwork, previewArtwork: previewArtwork, retainsImageAcrossSources: contentID != nil, hidesLoadingPlaceholder: hidesLoadingPlaceholder, edge: edge, fillsSlot: fillsSlot, onCoverSize: onCoverSize, provider: loadArtwork.provider,
                                  loadImage: loadImage ?? loadArtwork.provider.load(_:pixels:))
                .id(contentID)
        case .favorites, .playlist, .folder, .missing:
            squareDrawing.modifier(edge)
        }
    }

    @ViewBuilder private var squareDrawing: some View {
        switch artwork {
        case .favorites:
            GeometryReader { proxy in
                DesignTokens.Colors.favoritesBackground
                    .overlay {
                        Image(systemName: "star.fill")
                            .font(.system(size: proxy.size.width * 0.50))
                            .foregroundStyle(DesignTokens.Colors.favoritesRed)
                    }
            }
        case .playlist:
            placeholder(systemImage: "music.note.list", symbolScale: 0.38)
        case .folder(let artworks) where artworks.isEmpty:
            placeholder(systemImage: "folder", symbolScale: 0.44)
        case .folder(let artworks):
            GeometryReader { proxy in
                Color(.tertiarySystemFill)
                    .overlay(alignment: .topLeading) {
                        Grid(horizontalSpacing: proxy.size.width * 0.06, verticalSpacing: proxy.size.width * 0.06) {
                            GridRow {
                                folderThumbnail(artworks, at: 0, width: proxy.size.width)
                                folderThumbnail(artworks, at: 1, width: proxy.size.width)
                            }
                            GridRow {
                                folderThumbnail(artworks, at: 2, width: proxy.size.width)
                                folderThumbnail(artworks, at: 3, width: proxy.size.width)
                            }
                        }
                        .padding(proxy.size.width * 0.10)
                    }
            }
        case .missing:
            MusicArtworkPlaceholder()
        case .image, .file, .deferred:
            EmptyView()
        }
    }

    private func placeholder(systemImage: String, symbolScale: CGFloat = 0.3) -> some View {
        GeometryReader { proxy in
            Color(.secondarySystemFill)
                .overlay {
                    Image(systemName: systemImage)
                        .font(.system(size: proxy.size.width * symbolScale))
                        .foregroundStyle(.tertiary)
                }
        }
    }

    private func folderThumbnail(_ artworks: [Artwork], at index: Int, width: CGFloat) -> some View {
        Group {
            if artworks.indices.contains(index) {
                ArtworkView(artwork: artworks[index], cornerRadius: width * 0.025)
            } else {
                Color.clear.aspectRatio(1, contentMode: .fit)
            }
        }
        .frame(width: width * 0.36)
    }

    public init(artwork: Artwork,
                contentID: String? = nil,
                previewArtwork: Artwork? = nil,
                cornerRadius: CGFloat = DesignTokens.Radius.card,
                hidesLoadingPlaceholder: Bool = false, showsBorder: Bool = true,
                isZoomAlignmentTarget: Bool = false, fillsSlot: Bool = false,
                onCoverSize: ((CGSize) -> Void)? = nil,
                loadImage: (@MainActor (URL, Int) async -> UIImage?)? = nil) {
        self.artwork = artwork
        self.contentID = contentID
        self.previewArtwork = previewArtwork
        self.cornerRadius = cornerRadius
        self.hidesLoadingPlaceholder = hidesLoadingPlaceholder
        self.showsBorder = showsBorder
        self.isZoomAlignmentTarget = isZoomAlignmentTarget
        self.fillsSlot = fillsSlot
        self.onCoverSize = onCoverSize
        self.loadImage = loadImage
    }
}

private struct ArtworkPlaceholderView: View {
    let kind: ArtworkPlaceholder

    var body: some View {
        if kind == .playlist {
            GeometryReader { proxy in
                Color(.secondarySystemFill)
                    .overlay {
                        Image(systemName: "music.note.list")
                            .font(.system(size: proxy.size.width * 0.38))
                            .foregroundStyle(.tertiary)
                    }
            }
        } else {
            MusicArtworkPlaceholder()
        }
    }
}

public enum ArtworkPlaceholderAppearance: Sendable {
    case automatic, light, dark
}

public struct MusicNotePlaceholderShape: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        Path(Self.cgPath(in: rect))
    }

    public static func cgPath(in rect: CGRect) -> CGPath {
        let side = min(rect.width, rect.height)
        guard side > 0 else { return CGMutablePath() }
        let ox = rect.midX - side / 2
        let oy = rect.midY - side / 2
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * side, y: oy + y * side)
        }

        let rOuter = 0.020 * side
        let rInner = 0.014 * side
        let path = CGMutablePath()

        path.move(to: p(0.4005, 0.390))
        path.addArc(tangent1End: p(0.4005, 0.339), tangent2End: p(0.6470, 0.257), radius: rOuter)
        path.addArc(tangent1End: p(0.6470, 0.257), tangent2End: p(0.6470, 0.595), radius: rOuter)
        path.addLine(to: p(0.6470, 0.588))

        // Right notehead & concave fillet into right stem
        path.addCurve(to: p(0.562, 0.664), control1: p(0.6470, 0.635), control2: p(0.606, 0.664))
        path.addCurve(to: p(0.509, 0.616), control1: p(0.526, 0.664), control2: p(0.509, 0.644))
        path.addCurve(to: p(0.585, 0.542), control1: p(0.509, 0.574), control2: p(0.544, 0.546))
        path.addCurve(to: p(0.6190, 0.502), control1: p(0.609, 0.539), control2: p(0.6190, 0.527))

        // Inner beam & left stem
        path.addArc(tangent1End: p(0.6190, 0.388), tangent2End: p(0.4275, 0.453), radius: rInner)
        path.addArc(tangent1End: p(0.4275, 0.453), tangent2End: p(0.4275, 0.662), radius: rInner)
        path.addLine(to: p(0.4275, 0.662))

        // Left notehead & concave fillet into left stem
        path.addCurve(to: p(0.3425, 0.738), control1: p(0.4275, 0.709), control2: p(0.3865, 0.738))
        path.addCurve(to: p(0.2895, 0.690), control1: p(0.3065, 0.738), control2: p(0.2895, 0.718))
        path.addCurve(to: p(0.3655, 0.616), control1: p(0.2895, 0.648), control2: p(0.3245, 0.620))
        path.addCurve(to: p(0.4005, 0.576), control1: p(0.390, 0.613), control2: p(0.4005, 0.601))

        path.closeSubpath()
        return path
    }
}

public struct MusicArtworkPlaceholder: View {
    public static let lightCardColor = Color(red: 235 / 255, green: 235 / 255, blue: 240 / 255)
    public static let lightNoteColor = Color(red: 198 / 255, green: 198 / 255, blue: 204 / 255)
    public static let darkCardColor = Color(red: 50 / 255, green: 50 / 255, blue: 54 / 255)
    public static let darkNoteColor = Color(red: 88 / 255, green: 88 / 255, blue: 94 / 255)

    public var appearance: ArtworkPlaceholderAppearance = .automatic
    @Environment(\.colorScheme) private var colorScheme

    public init(appearance: ArtworkPlaceholderAppearance = .automatic) {
        self.appearance = appearance
    }

    private var isDark: Bool {
        switch appearance {
        case .automatic: colorScheme == .dark
        case .light: false
        case .dark: true
        }
    }

    public var body: some View {
        ZStack {
            isDark ? Self.darkCardColor : Self.lightCardColor
            MusicNotePlaceholderShape()
                .fill(isDark ? Self.darkNoteColor : Self.lightNoteColor)
        }
    }
}

public enum MusicArtworkPlaceholderAssets {
    public static let cardUIColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 50 / 255, green: 50 / 255, blue: 54 / 255, alpha: 1)
            : UIColor(red: 235 / 255, green: 235 / 255, blue: 240 / 255, alpha: 1)
    }

    public static let noteUIColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 88 / 255, green: 88 / 255, blue: 94 / 255, alpha: 1)
            : UIColor(red: 198 / 255, green: 198 / 255, blue: 204 / 255, alpha: 1)
    }

    @MainActor private static var cachedNoteTemplates: [Int: UIImage] = [:]

    @MainActor public static func noteTemplateImage(side: CGFloat = 48) -> UIImage {
        let key = max(1, Int(side.rounded()))
        if let cached = cachedNoteTemplates[key] { return cached }
        let size = CGSize(width: CGFloat(key), height: CGFloat(key))
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.addPath(MusicNotePlaceholderShape.cgPath(in: CGRect(origin: .zero, size: size)))
            cg.setFillColor(UIColor.black.cgColor)
            cg.fillPath()
        }.withRenderingMode(.alwaysTemplate)
        cachedNoteTemplates[key] = image
        return image
    }
}

private struct ArtworkEdge: ViewModifier {
    let cornerRadius: CGFloat
    let showsBorder: Bool
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        content
            .clipShape(.rect(cornerRadius: cornerRadius))
            .overlay {
                if showsBorder {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(.black.opacity(DesignTokens.Artwork.hairlineStrokeOpacity), lineWidth: 1 / displayScale)
                }
            }
    }
}

/// Fitting sizes the view to the image's own ratio, so the corners and border follow the cover.
private struct ArtworkCover: View {
    let image: Image
    let fillsSlot: Bool
    let edge: ArtworkEdge
    let onSize: ((CGSize) -> Void)?

    var body: some View {
        if fillsSlot {
            Color.clear.overlay { image.resizable().scaledToFill() }.modifier(edge)
        } else {
            image.resizable().scaledToFit().modifier(edge)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { onSize?($0) }
        }
    }
}

private struct LoadedArtworkView: View {
    let artwork: Artwork
    let hidesLoadingPlaceholder: Bool
    let edge: ArtworkEdge
    let fillsSlot: Bool
    let onCoverSize: ((CGSize) -> Void)?
    @State private var failedURL: URL?
    let retainsImageAcrossSources: Bool
    let provider: any FrontAMArtworkProvider
    let loadImage: @MainActor (URL, Int) async -> UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.artworkLoadAction) private var loadArtwork
    @State private var image: UIImage?
    @State private var imageURL: URL?
    @State private var resolvedURL: URL?
    @State private var placeholderKind: ArtworkPlaceholder
    @State private var initialArtwork: Artwork?

    init(artwork: Artwork, previewArtwork: Artwork?, retainsImageAcrossSources: Bool, hidesLoadingPlaceholder: Bool,
         edge: ArtworkEdge, fillsSlot: Bool, onCoverSize: ((CGSize) -> Void)?, provider: any FrontAMArtworkProvider, loadImage: @escaping @MainActor (URL, Int) async -> UIImage?) {
        self.artwork = artwork
        self.hidesLoadingPlaceholder = hidesLoadingPlaceholder
        self.edge = edge
        self.fillsSlot = fillsSlot
        self.onCoverSize = onCoverSize
        self.retainsImageAcrossSources = retainsImageAcrossSources
        self.provider = provider
        self.loadImage = loadImage
        let kind: ArtworkPlaceholder
        if case .deferred(_, let value) = artwork { kind = value } else { kind = .missing }
        _placeholderKind = State(initialValue: kind)
        _initialArtwork = State(initialValue: previewArtwork)
        switch artwork {
        case .file(let url):
            _image = State(initialValue: provider.cached(url, pixels: 0))
            _imageURL = State(initialValue: url)
        case .deferred(let id, _):
            if let resolved = provider.resolvedURL(for: id) {
                _resolvedURL = State(initialValue: resolved)
                _image = State(initialValue: provider.cached(resolved, pixels: 0))
                _imageURL = State(initialValue: resolved)
            }
        default:
            break
        }
    }

    private var url: URL? { if case .file(let url) = artwork { url } else { resolvedURL } }
    private var currentPlaceholder: ArtworkPlaceholder {
        if case .deferred(_, let kind) = artwork { kind } else { placeholderKind }
    }

    private func displayedImage(pixels: Int) -> UIImage? {
        if let url, let ready = (imageURL == url ? image : nil) ?? provider.cached(url, pixels: pixels) {
            return ready
        }
        return retainsImageAcrossSources ? image : nil
    }

    private var hasPreviewImage: Bool {
        switch initialArtwork {
        case .image, .file: true
        default: false
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let pixels = geometry.size.width > 0 ? FrontAMArtworkSize.pixelSize(geometry.size.width * displayScale) : 0
            let displayed = displayedImage(pixels: pixels)
            let hasVisibleImage = displayed != nil || hasPreviewImage
            ZStack {
                if let displayed {
                    ArtworkCover(image: Image(uiImage: displayed), fillsSlot: fillsSlot, edge: edge, onSize: onCoverSize)
                        .transition(.opacity)
                } else if let initialArtwork {
                    ArtworkView(artwork: initialArtwork, cornerRadius: edge.cornerRadius, showsBorder: edge.showsBorder,
                                fillsSlot: fillsSlot, onCoverSize: onCoverSize, loadImage: loadImage)
                        .environment(\.nativeArtworkSurfaceEnabled, false)
                } else if !hidesLoadingPlaceholder || (url != nil && failedURL == url) {
                    ArtworkPlaceholderView(kind: currentPlaceholder).modifier(edge)
                }
            }
            // Centers covers inside the square slot; GeometryReader alone pins them to the top leading corner.
            .frame(width: geometry.size.width, height: geometry.size.height)
            .animation(!reduceMotion && hasVisibleImage ? .easeInOut(duration: 0.2) : nil, value: hasVisibleImage)
            .task(id: (url?.absoluteString ?? "") + ":" + String(pixels)) {
                guard let url, pixels > 0 else { return }
                failedURL = nil
                let loaded = await loadImage(url, pixels)
                guard !Task.isCancelled else { return }
                guard let loaded else { failedURL = url; return }
                image = loaded
                imageURL = url
            }
        }
        .task(id: artwork.loadID) {
            await loadArtwork.resolveDeferred(artwork.loadID) {
                if resolvedURL != $0 { resolvedURL = $0 }
            }
        }
        .onChange(of: artwork) {
            if case .deferred(_, let kind) = artwork { placeholderKind = kind }
        }
    }
}

@propertyWrapper public struct ArtworkResource<Value: Equatable>: Equatable {
    private var state: ArtworkResourceState<Value>
    public init(wrappedValue: Value) { state = ArtworkResourceState(wrappedValue) }
    public var wrappedValue: Value {
        get { state.value }
        set { state = ArtworkResourceState(newValue) }
    }
    public var projectedValue: ArtworkResourceState<Value> { state }
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.state === rhs.state || lhs.state.snapshot == rhs.state.snapshot
    }
}

@Observable public final class ArtworkResourceState<Value: Equatable> {
    @ObservationIgnored private(set) var snapshot: Value
    public init(_ value: Value) { snapshot = value }
    public var value: Value {
        access(keyPath: \.value)
        return snapshot
    }
    public func update(_ value: Value) {
        guard snapshot != value else { return }
        withMutation(keyPath: \.value) { snapshot = value }
    }
}

public struct ResourceArtworkView: View {
    public let resource: ArtworkResourceState<Artwork>
    public var contentID: String?
    public var cornerRadius: CGFloat = DesignTokens.Radius.card
    public var fillsSlot = false
    public var onCoverSize: ((CGSize) -> Void)? = nil
    public var body: some View {
        ArtworkView(artwork: resource.value, contentID: contentID, cornerRadius: cornerRadius,
                    fillsSlot: fillsSlot, onCoverSize: onCoverSize)
    }

    public init(resource: ArtworkResourceState<Artwork>,
                contentID: String? = nil,
                cornerRadius: CGFloat = DesignTokens.Radius.card,
                fillsSlot: Bool = false, onCoverSize: ((CGSize) -> Void)? = nil) {
        self.resource = resource
        self.contentID = contentID
        self.cornerRadius = cornerRadius
        self.fillsSlot = fillsSlot
        self.onCoverSize = onCoverSize
    }
}
