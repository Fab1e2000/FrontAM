import FrontAMCore
import SwiftUI
import UIKit

struct NowPlayingBackdropPalette: Hashable, Sendable {
    struct Swatch: Hashable, Sendable {
        let red: Float
        let green: Float
        let blue: Float

        init(red: Float, green: Float, blue: Float) {
            self.red = min(max(red, 0), 1)
            self.green = min(max(green, 0), 1)
            self.blue = min(max(blue, 0), 1)
        }

        var color: Color {
            Color(.sRGB, red: Double(red), green: Double(green), blue: Double(blue), opacity: 1)
        }
    }

    static let columns = 3
    static let rows = 3

    private(set) var swatches: [Swatch]
    let seed: UInt64

    private struct Source: Hashable, Sendable {
        let rgb: SIMD3<Float>
        let weight: Float
    }
    private var sources: [Source] = []

    init(swatches: [Swatch], seed: UInt64) {
        self.swatches = swatches
        self.seed = seed
    }

    /// Use the shaded mesh colors at rest so the slow mesh drift does not change an open menu.
    func menuScheme(at point: CGPoint) -> ColorScheme {
        let x = min(max(point.x, 0), 1) * CGFloat(Self.columns - 1)
        let y = min(max(point.y, 0), 1) * CGFloat(Self.rows - 1)
        let column = min(Int(x), Self.columns - 2)
        let row = min(Int(y), Self.rows - 2)
        func rgb(_ column: Int, _ row: Int) -> SIMD3<Double> {
            let swatch = swatches[row * Self.columns + column]
            return SIMD3(Double(swatch.red), Double(swatch.green), Double(swatch.blue))
        }
        let dx = Double(x) - Double(column)
        let dy = Double(y) - Double(row)
        let top = rgb(column, row) * (1 - dx) + rgb(column + 1, row) * dx
        let bottom = rgb(column, row + 1) * (1 - dx) + rgb(column + 1, row + 1) * dx
        let color = top * (1 - dy) + bottom * dy
        return AlbumArtworkBackdrop(red: color.x, green: color.y, blue: color.z).colorScheme
    }

    static let fallback = NowPlayingBackdropPalette(
        swatches: [0.20, 0.16, 0.11].flatMap { level in
            Array(repeating: Swatch(red: level, green: level, blue: level * 1.04), count: columns)
        },
        seed: 0
    )

    static func make(fromRGBA8 bytes: UnsafePointer<UInt8>, width: Int, height: Int) -> Self {
        guard width >= columns, height >= rows else { return .fallback }

        var colorSamples: [ColorSample] = []
        var seed: UInt64 = 0xcbf2_9ce4_8422_2325
        let lut = sRGBToLinearLUT
        for y in stride(from: 0, to: height, by: 4) {
            for x in stride(from: 0, to: width, by: 4) {
                let px = bytes + (y * width + x) * 4
                let lab = ArtworkColorSpace.linearToOKLab(
                    r: lut[Int(px[0])], g: lut[Int(px[1])], b: lut[Int(px[2])]
                ) { cbrt(max($0, 0)) }
                colorSamples.append(ColorSample(l: lab.l, a: lab.a, b: lab.b))
                if x % 8 == 0, y % 8 == 0 {
                    for channel in 0..<3 {
                        seed = (seed ^ UInt64(px[channel])) &* 0x0000_0100_0000_01b3
                    }
                }
            }
        }

        let dominant = dominantColors(in: colorSamples)
        guard !dominant.isEmpty else { return .fallback }
        var palette = Self(swatches: [], seed: seed)
        // Keep the original clusters separate. Averaging them into fixed cells
        // loses contrast when two colors share the same artwork centroid.
        palette.sources = dominant.map { cluster in
            let linear = ArtworkColorSpace.oklabToLinearSRGB(l: cluster.l, a: cluster.a, b: cluster.b)
            let rgb = SIMD3(ArtworkColorSpace.linearToSRGB(linear.x),
                            ArtworkColorSpace.linearToSRGB(linear.y),
                            ArtworkColorSpace.linearToSRGB(linear.z))
            let peak = max(rgb.max(), 0.01)
            // Compress bright neutrals more than saturated colors for white controls.
            let chroma = peak - rgb.min()
            let gain = min(0.48 + 0.11 * chroma, (0.35 + 0.23 * chroma) / peak)
            let floor = 0.085 - 0.05 * chroma
            let color = rgb * gain + SIMD3(repeating: floor)
            return Source(rgb: color, weight: pow(cluster.weight, 1.35))
        }
        let frame = palette.frame(at: 0, lyrics: false)
        palette.swatches = [0, 4, 8].flatMap { row in
            [0, 2, 4].map { frame[row * meshWidth + $0] }
        }
        return palette
    }

    static let meshWidth = 5
    static let meshHeight = 9
    static let points: [SIMD2<Float>] = (0..<(meshWidth * meshHeight)).map {
        SIMD2(Float($0 % meshWidth) / Float(meshWidth - 1), Float($0 / meshWidth) / Float(meshHeight - 1))
    }

    func frame(at elapsed: TimeInterval, lyrics: Bool) -> [Swatch] {
        guard let first = sources.first else {
            return Self.points.map { p in swatches[Int((p.y * 2).rounded()) * 3 + Int((p.x * 2).rounded())] }
        }
        let phase = Float(seed & 0xffff) * (2 * .pi / 65536)
        let t = Float(elapsed)
        // Two independent orbits let a highlight cross the edges without
        // reversing the whole field in lockstep. Work only at mesh vertices.
        let a = phase - t * 0.145
        let b = phase * 3.7 + t * 0.083
        let axis = SIMD2(cos(a), sin(a))
        let bend = SIMD2(cos(b), sin(b))
        let bias = 0.48 * sin(t * 0.107 + phase)
        let contrast: Float = lyrics ? 1.6 : 0.85
        return Self.points.map { point in
            let p = (point - SIMD2(repeating: 0.5)) * SIMD2<Float>(1.5, 2.7)
            let u = (p * axis).sum()
            let v = (p * bend).sum()
            let wave = sin(1.65 * u + 0.85 * sin(2.1 * v + b) + bias)
            let second = cos(2.2 * v + 0.7 * u + a)
            let field = contrast * (wave + 0.42 * second + bias)
            let factor = exp(field)
            var weight = first.weight * factor
            var rgb = first.rgb * weight
            if sources.count > 1 {
                let w = sources[1].weight / factor
                rgb += sources[1].rgb * w
                weight += w
            }
            if sources.count > 2 {
                let w = sources[2].weight * exp(contrast * (second - wave))
                rgb += sources[2].rgb * w
                weight += w
            }
            let shade = 1 - 0.34 * Self.smoothstep(edge0: 0.38, edge1: 1, x: point.y)
            let color = rgb * ((shade + 0.055 * second) / weight)
            return Swatch(red: color.x, green: color.y, blue: color.z)
        }
    }

    private struct ColorSample {
        let l: Float
        let a: Float
        let b: Float
    }

    private struct ColorCluster {
        var l: Float
        var a: Float
        var b: Float
        var weight: Float
    }

    private static func dominantColors(in samples: [ColorSample]) -> [ColorCluster] {
        guard !samples.isEmpty else { return [] }

        func vector(_ sample: ColorSample) -> SIMD3<Float> {
            SIMD3(sample.l, sample.a, sample.b)
        }
        func squaredDistance(_ lhs: SIMD3<Float>, _ rhs: SIMD3<Float>) -> Float {
            let delta = lhs - rhs
            return delta.x * delta.x + delta.y * delta.y + delta.z * delta.z
        }

        let mean = samples.reduce(SIMD3<Float>.zero) { $0 + vector($1) } / Float(samples.count)
        var centers: [SIMD3<Float>] = [mean]

        if let farthest = samples.max(by: { squaredDistance(vector($0), mean) < squaredDistance(vector($1), mean) }) {
            centers.append(vector(farthest))
            if let third = samples.max(by: { lhs, rhs in
                let lhsDistance = min(squaredDistance(vector(lhs), centers[0]), squaredDistance(vector(lhs), centers[1]))
                let rhsDistance = min(squaredDistance(vector(rhs), centers[0]), squaredDistance(vector(rhs), centers[1]))
                return lhsDistance < rhsDistance
            }), squaredDistance(vector(third), mean) > 0.0004 {
                centers.append(vector(third))
            }
        }

        var clusters = centers.map { ColorCluster(l: $0.x, a: $0.y, b: $0.z, weight: 0) }

        for _ in 0..<8 {
            var labSums = [SIMD3<Float>](repeating: .zero, count: centers.count)
            var counts = [Float](repeating: 0, count: centers.count)

            for sample in samples {
                let value = vector(sample)
                var bestIndex = 0
                var bestDistance = Float.greatestFiniteMagnitude
                for (index, center) in centers.enumerated() {
                    let distance = squaredDistance(value, center)
                    if distance < bestDistance {
                        bestDistance = distance
                        bestIndex = index
                    }
                }
                labSums[bestIndex] += value
                counts[bestIndex] += 1
            }

            for index in centers.indices where counts[index] > 0 {
                let count = counts[index]
                centers[index] = labSums[index] / count
                clusters[index].l = centers[index].x
                clusters[index].a = centers[index].y
                clusters[index].b = centers[index].z
                clusters[index].weight = count / Float(samples.count)
            }
        }

        var result: [ColorCluster] = []
        for cluster in clusters.filter({ $0.weight > 0.03 }).sorted(by: { $0.weight > $1.weight }) {
            let duplicate = result.contains { existing in
                squaredDistance(
                    SIMD3(existing.l, existing.a, existing.b),
                    SIMD3(cluster.l, cluster.a, cluster.b)
                ) < 0.0009
            }
            if !duplicate { result.append(cluster) }
        }
        return result
    }

    private static let sRGBToLinearLUT: [Float] = (0..<256).map { index in
        ArtworkColorSpace.sRGBToLinear(Float(index) / 255.0, power: pow)
    }

    private static func smoothstep(edge0: Float, edge1: Float, x: Float) -> Float {
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

@MainActor final class NowPlayingBackdropCache {
    static let shared = NowPlayingBackdropCache()

    private final class Entry: NSObject {
        let palette: NowPlayingBackdropPalette
        init(_ palette: NowPlayingBackdropPalette) { self.palette = palette }
    }

    private final class Flight {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<NowPlayingBackdropPalette?, Never>] = [:]

        init(id: UUID, task: Task<Void, Never>) {
            self.id = id
            self.task = task
        }
    }
    private let cache = NSCache<NSURL, Entry>()
    private var flights: [URL: Flight] = [:]

    init() {
        cache.countLimit = 64
    }

    func cached(for url: URL) -> NowPlayingBackdropPalette? {
        cache.object(forKey: url as NSURL)?.palette
    }

    func removeCached(for url: URL) {
        cache.removeObject(forKey: url as NSURL)
        guard let flight = flights.removeValue(forKey: url) else { return }
        flight.task.cancel()
        for waiter in flight.waiters.values { waiter.resume(returning: nil) }
    }

    func prepare(_ image: UIImage, for url: URL) async -> NowPlayingBackdropPalette? {
        await prepare(for: url) { image }
    }

    func prepare(for url: URL, load: @escaping @MainActor () async -> UIImage?) async -> NowPlayingBackdropPalette? {
        guard !Task.isCancelled else { return nil }
        if let existing = cached(for: url) { return existing }

        let waiter = UUID()
        let palette: NowPlayingBackdropPalette? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { continuation.resume(returning: nil); return }
                if let flight = flights[url] {
                    flight.waiters[waiter] = continuation
                } else {
                    let id = UUID()
                    let task = Task { [weak self] in
                        let palette = await Self.loadPalette(using: load)
                        self?.finish(palette, for: url, flightID: id)
                    }
                    let flight = Flight(id: id, task: task)
                    flight.waiters[waiter] = continuation
                    flights[url] = flight
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel(waiter, for: url) }
        }
        return Task.isCancelled ? nil : palette
    }

    private func cancel(_ waiter: UUID, for url: URL) {
        guard let flight = flights[url], let continuation = flight.waiters.removeValue(forKey: waiter) else { return }
        if flight.waiters.isEmpty {
            flights[url] = nil
            flight.task.cancel()
        }
        continuation.resume(returning: nil)
    }

    private func finish(_ palette: NowPlayingBackdropPalette?, for url: URL, flightID: UUID) {
        guard let flight = flights[url], flight.id == flightID else { return }
        flights[url] = nil
        if let palette { cache.setObject(Entry(palette), forKey: url as NSURL) }
        for waiter in flight.waiters.values { waiter.resume(returning: palette) }
    }

    private static func loadPalette(using load: @MainActor () async -> UIImage?) async -> NowPlayingBackdropPalette? {
        guard !Task.isCancelled, let image = await load(), !Task.isCancelled else { return nil }
        let analysis = Task.detached(priority: .userInitiated) {
            Task.isCancelled ? nil : Self.analyze(image)
        }
        return await withTaskCancellationHandler {
            await analysis.value
        } onCancel: {
            analysis.cancel()
        }
    }

    private nonisolated static func analyze(_ image: UIImage) -> NowPlayingBackdropPalette? {
        guard let cgImage = image.cgImage else { return nil }
        let size = 128
        let bytesPerRow = size * 4
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

        var data = Data(count: bytesPerRow * size)
        let palette = data.withUnsafeMutableBytes { rawBuffer -> NowPlayingBackdropPalette? in
            guard let baseAddress = rawBuffer.baseAddress,
                  let context = CGContext(
                    data: baseAddress,
                    width: size,
                    height: size,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }

            context.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 0, 0, 1])!)
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

            return NowPlayingBackdropPalette.make(
                fromRGBA8: baseAddress.assumingMemoryBound(to: UInt8.self),
                width: size,
                height: size
            )
        }
        return palette
    }
}
