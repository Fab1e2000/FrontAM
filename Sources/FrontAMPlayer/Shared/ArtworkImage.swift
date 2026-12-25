// Source: NeoDizzy / MeloX (GPL-3.0). Image I/O is supplied by the host.
import FrontAMCore
import SwiftUI

struct ArtworkImage: View {
    let url: URL?
    var contentID: String? = nil
    var artworkLoadID: String? = nil
    var cornerRadius: CGFloat = 10
    var aspectRatio: CGFloat = 1
    var decodeSize: CGSize? = nil
    var contentMode: ContentMode = .fill
    var fillsFrame = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.playerVisualsActive) private var visualsActive
    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?
    @Environment(PlayerServices.self) private var services: PlayerServices?
    @State private var displayedImage: UIImage?
    @State private var displayedContentID: String?
    @State private var displayedURL: URL?
    @State private var failed = false
    @State private var retryToken = 0

    private struct LoadID: Equatable {
        let content: String?
        let artwork: String?
        let request: PlayerArtworkRequest?
        let retryToken: Int
    }

    var body: some View {
        Group {
            if let fixedSize = decodeSize {
                let request = imageRequest(for: fixedSize)
                Color.clear
                    .overlay {
                        content(image: displayImage(for: request))
                    }
                    .task(id: LoadID(content: contentID, artwork: artworkLoadID, request: request, retryToken: retryToken)) {
                        await loadArtwork(request: request)
                    }
            } else {
                GeometryReader { proxy in
                    let request = imageRequest(for: proxy.size)
                    content(image: displayImage(for: request))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .task(id: LoadID(content: contentID, artwork: artworkLoadID, request: request, retryToken: retryToken)) {
                            await loadArtwork(request: request)
                        }
                }
            }
        }
        .modifier(ArtworkAspectRatioModifier(aspectRatio: aspectRatio, enabled: !fillsFrame))
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, failed, url != nil { retryToken &+= 1 }
        }
        .onChange(of: visualsActive) { _, active in
            if active, failed, url != nil { retryToken &+= 1 }
        }
    }

    private func loadArtwork(request: PlayerArtworkRequest?) async {
        guard !Task.isCancelled else { return }
        failed = false
        guard let request, let provider = services?.artwork else {
            if url == nil && artworkLoadID == nil { remember(nil) }
            return
        }
        if let cached = provider.cached(request) {
            remember(cached)
            return
        }
        if retainedImage == nil, let fallback = provider.displayFallback(request) {
            remember(fallback)
        }
        for attempt in 0..<2 {
            do {
                let image = try await provider.load(request)
                try Task.checkCancellation()
                remember(image)
                return
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                if attempt == 0 {
                    do {
                        try await Task.sleep(for: .milliseconds(350))
                    } catch {
                        return
                    }
                    if let cached = provider.cached(request) {
                        remember(cached)
                        return
                    }
                    continue
                }
                failed = true
            }
        }
    }

    private func displayImage(for request: PlayerArtworkRequest?) -> UIImage? {
        guard let request, let provider = services?.artwork else { return retainedImage }
        return provider.cached(request) ?? retainedImage ?? provider.displayFallback(request)
    }

    private func remember(_ image: UIImage?) {
        displayedImage = image
        displayedContentID = image == nil ? nil : contentID
        displayedURL = image == nil ? nil : url
    }

    private var retainedImage: UIImage? {
        guard displayedContentID == contentID, url != nil || artworkLoadID != nil else { return nil }
        if contentID == nil, url == nil || url != displayedURL { return nil }
        return displayedImage
    }

    private func imageRequest(for size: CGSize) -> PlayerArtworkRequest? {
        let target = decodeSize ?? size
        guard let url, target.width.isFinite, target.height.isFinite,
              target.width > 0, target.height > 0, displayScale.isFinite, displayScale > 0 else { return nil }
        let pixels = CGSize(width: target.width * displayScale, height: target.height * displayScale)
        guard pixels.width.isFinite, pixels.height.isFinite else { return nil }
        func dimension(_ value: CGFloat) -> Int { Int(decodeSize == nil ? (value / 64).rounded(.up) * 64 : value) }
        return PlayerArtworkRequest(url: url, pixelWidth: dimension(pixels.width),
                                    pixelHeight: dimension(pixels.height), fits: contentMode == .fit)
    }

    private var placeholderAppearance: ArtworkPlaceholderAppearance {
        (geometry?.presentationColorScheme ?? colorScheme) == .dark ? .dark : .light
    }

    @ViewBuilder private func content(image: UIImage?) -> some View {
        if let image {
            if fillsFrame {
                Image(uiImage: image).resizable().scaledToFill()
            } else if contentMode == .fill && aspectRatio == 1 {
                // A square slot shows the whole cover at its own ratio, with the corners on the cover.
                Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: cornerRadius))
            } else {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            }
        } else if failed || url == nil {
            MusicArtworkPlaceholder(appearance: placeholderAppearance)
        } else {
            placeholderAppearance == .dark ? MusicArtworkPlaceholder.darkCardColor : MusicArtworkPlaceholder.lightCardColor
        }
    }
}

private struct ArtworkAspectRatioModifier: ViewModifier {
    let aspectRatio: CGFloat
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.aspectRatio(aspectRatio, contentMode: .fit)
        } else {
            content
        }
    }
}
