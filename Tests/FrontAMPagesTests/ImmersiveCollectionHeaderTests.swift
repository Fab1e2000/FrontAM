import FrontAMCore
@testable import FrontAMPages
import SwiftUI
import Testing
import UIKit

@Suite("Immersive collection header")
struct ImmersiveCollectionHeaderTests {
    @Test("Environment key defaults to false")
    func environmentDefaultIsFalse() {
        let environment = EnvironmentValues()
        #expect(environment.immersiveCollectionDetailEnabled == false)
    }

    @Test("Scroll metrics at rest have no blur, full opacity, and neutral parallax")
    func restMetrics() {
        let metrics = ImmersiveHeaderScrollMetrics(scrollDistance: 0, reduceMotion: false)
        #expect(metrics.blurRadius == 0)
        #expect(metrics.opacity == 1)
        #expect(metrics.parallaxOffset == 0)
    }

    @Test("Scroll metrics hold crisp before threshold, then blur, fade, and parallax identically across immersive headers")
    func midAndFullScrollMetrics() {
        let beforeFade = ImmersiveHeaderScrollMetrics(scrollDistance: 120, reduceMotion: false)
        #expect(beforeFade.blurRadius == 0)
        #expect(beforeFade.opacity == 1)
        #expect(abs(beforeFade.parallaxOffset - 72) < 0.001)

        let mid = ImmersiveHeaderScrollMetrics(scrollDistance: 315, reduceMotion: false)
        #expect(abs(mid.blurRadius - 30) < 0.001)
        #expect(abs(mid.opacity - 0.5) < 0.001)
        #expect(abs(mid.parallaxOffset - 189) < 0.001)

        let far = ImmersiveHeaderScrollMetrics(scrollDistance: 480, reduceMotion: false)
        #expect(far.blurRadius == 60)
        #expect(far.opacity == 0)
        #expect(abs(far.parallaxOffset - 288) < 0.001)
    }

    @Test("Negative scroll distance clamps to rest without overscroll artifacts")
    func negativeDistanceClampsToRest() {
        let negative = ImmersiveHeaderScrollMetrics(scrollDistance: -84, reduceMotion: false)
        #expect(negative.blurRadius == 0)
        #expect(negative.opacity == 1)
        #expect(negative.parallaxOffset == 0)
    }

    @Test("Reduce motion disables blur and parallax while keeping opacity fade")
    func reduceMotionMetrics() {
        let mid = ImmersiveHeaderScrollMetrics(scrollDistance: 315, reduceMotion: true)
        #expect(mid.blurRadius == 0)
        #expect(mid.parallaxOffset == 0)
        #expect(abs(mid.opacity - 0.5) < 0.001)

        let negative = ImmersiveHeaderScrollMetrics(scrollDistance: -100, reduceMotion: true)
        #expect(negative.parallaxOffset == 0)
    }

    @Test("Immersive album header stays full width when detail caption arrives after initial layout")
    @MainActor
    func immersiveAlbumHeaderStaysFullWidthAfterAsyncCaption() async throws {
        let route = LibraryRoute.album("catalog:album:ninelie")
        let initial = CollectionDetail(
            kind: .album,
            title: "ninelie EP",
            subtitle: "Aimer",
            caption: nil,
            artwork: .missing,
            tint: .clear,
            songs: [],
            route: route
        )
        let songs = (1...5).map { index in
            LibrarySongItem(
                id: "track-\(index)",
                title: "Track \(index)",
                artist: "Aimer",
                album: "ninelie EP",
                albumArtist: "Aimer",
                trackNumber: index,
                artwork: .missing,
                duration: 240,
                displaySource: .init()
            )
        }
        let loaded = CollectionDetail(
            kind: .album,
            title: "ninelie EP",
            subtitle: "Aimer",
            caption: "2016年",
            artwork: .missing,
            tint: .clear,
            songs: songs,
            route: route,
            albumReleaseDateText: "2016年5月11日"
        )

        func makeRoot(detail: CollectionDetail, awaiting: Bool) -> AnyView {
            AnyView(
                CollectionDetailView(detail: detail, awaitingDetail: awaiting)
                    .environment(\.immersiveCollectionDetailEnabled, true)
            )
        }

        let host = UIHostingController(rootView: makeRoot(detail: initial, awaiting: true))
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 874)) as! UIWindow
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func findSurface(in view: UIView) -> LibraryArtworkSurfaceView? {
            if let surface = view as? LibraryArtworkSurfaceView { return surface }
            for subview in view.subviews {
                if let found = findSurface(in: subview) { return found }
            }
            return nil
        }

        func findCollection(in view: UIView) -> UICollectionView? {
            if let collection = view as? UICollectionView { return collection }
            for subview in view.subviews {
                if let found = findCollection(in: subview) { return found }
            }
            return nil
        }

        func pumpLayout(ticks: Int = 5) async throws {
            for _ in 0..<ticks {
                window.layoutIfNeeded()
                host.view.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        try await pumpLayout()
        let collection = try #require(findCollection(in: host.view))
        let initialHeaderHeight = try #require(collection.cellForItem(at: IndexPath(item: 0, section: 0))).bounds.height
        let initialSurface = try #require(findSurface(in: host.view))
        let initialFrame = initialSurface.convert(initialSurface.bounds, to: window)
        #expect(abs(initialFrame.minX) < 0.5)
        #expect(abs(initialFrame.width - 402) < 0.5)

        host.rootView = makeRoot(detail: loaded, awaiting: false)
        try await pumpLayout(ticks: 10)

        let loadedHeaderHeight = try #require(collection.cellForItem(at: IndexPath(item: 0, section: 0))).bounds.height
        let loadedSurface = try #require(findSurface(in: host.view))
        let loadedFrame = loadedSurface.convert(loadedSurface.bounds, to: window)
        #expect(loadedHeaderHeight > initialHeaderHeight + 10)
        #expect(abs(loadedFrame.minX) < 0.5)
        #expect(abs(loadedFrame.width - 402) < 0.5)
        #expect(abs(loadedFrame.minY - initialFrame.minY) < 0.5)
    }

    @Test("Immersive album header resizes and stays full width when only caption appears and disappears")
    @MainActor
    func immersiveAlbumHeaderResizesWhenOnlyCaptionChanges() async throws {
        let route = LibraryRoute.album("catalog:album:ninelie")
        let songs = [
            LibrarySongItem(
                id: "track-1",
                title: "ninelie",
                artist: "Aimer",
                album: "ninelie EP",
                albumArtist: "Aimer",
                trackNumber: 1,
                artwork: .missing,
                duration: 240,
                displaySource: .init()
            )
        ]
        let withoutCaption = CollectionDetail(
            kind: .album,
            title: "ninelie EP",
            subtitle: "Aimer",
            caption: nil,
            artwork: .missing,
            tint: .clear,
            songs: songs,
            route: route
        )
        var withCaption = withoutCaption
        withCaption.caption = "2016年"

        func makeRoot(detail: CollectionDetail) -> AnyView {
            AnyView(
                CollectionDetailView(detail: detail, awaitingDetail: false)
                    .environment(\.immersiveCollectionDetailEnabled, true)
            )
        }

        let host = UIHostingController(rootView: makeRoot(detail: withoutCaption))
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 874)) as! UIWindow
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func findSurface(in view: UIView) -> LibraryArtworkSurfaceView? {
            if let surface = view as? LibraryArtworkSurfaceView { return surface }
            for subview in view.subviews {
                if let found = findSurface(in: subview) { return found }
            }
            return nil
        }

        func findCollection(in view: UIView) -> UICollectionView? {
            if let collection = view as? UICollectionView { return collection }
            for subview in view.subviews {
                if let found = findCollection(in: subview) { return found }
            }
            return nil
        }

        func pumpLayout(ticks: Int = 8) async throws {
            for _ in 0..<ticks {
                window.layoutIfNeeded()
                host.view.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        try await pumpLayout()
        let collection = try #require(findCollection(in: host.view))
        let initialHeaderHeight = try #require(collection.cellForItem(at: IndexPath(item: 0, section: 0))).bounds.height

        host.rootView = makeRoot(detail: withCaption)
        try await pumpLayout()

        let grownHeaderHeight = try #require(collection.cellForItem(at: IndexPath(item: 0, section: 0))).bounds.height
        let grownSurface = try #require(findSurface(in: host.view))
        let grownFrame = grownSurface.convert(grownSurface.bounds, to: window)
        #expect(grownHeaderHeight > initialHeaderHeight + 10)
        #expect(abs(grownFrame.minX) < 0.5)
        #expect(abs(grownFrame.width - 402) < 0.5)

        host.rootView = makeRoot(detail: withoutCaption)
        try await pumpLayout()

        let shrunkHeaderHeight = try #require(collection.cellForItem(at: IndexPath(item: 0, section: 0))).bounds.height
        let shrunkSurface = try #require(findSurface(in: host.view))
        let shrunkFrame = shrunkSurface.convert(shrunkSurface.bounds, to: window)
        #expect(abs(shrunkHeaderHeight - initialHeaderHeight) < 0.5)
        #expect(abs(shrunkFrame.minX) < 0.5)
        #expect(abs(shrunkFrame.width - 402) < 0.5)
    }
}
