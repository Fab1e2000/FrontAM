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
        let lab: SIMD3<Float>
        let weight: Float
        let isAccent: Bool
    }
    private var sources: [Source] = []
    private var maxAllowedL: Float = 0.56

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

        let lut = sRGBToLinearLUT
        var seed: UInt64 = 0xcbf2_9ce4_8422_2325
        for y in stride(from: 0, to: height, by: 8) {
            for x in stride(from: 0, to: width, by: 8) {
                let px = bytes + (y * width + x) * 4
                for channel in 0..<3 {
                    seed = (seed ^ UInt64(px[channel])) &* 0x0000_0100_0000_01b3
                }
            }
        }

        // Downsample into a 32x32 linear-light grid and apply one optical diffusion pass
        // so thin neon strokes and tiny details naturally blend with their spatial neighbors.
        let gridW = min(32, width)
        let gridH = min(32, height)
        var rawLinear = [SIMD3<Float>](repeating: .zero, count: gridW * gridH)
        for gy in 0..<gridH {
            let y0 = gy * height / gridH
            let y1 = max(y0 + 1, (gy + 1) * height / gridH)
            for gx in 0..<gridW {
                let x0 = gx * width / gridW
                let x1 = max(x0 + 1, (gx + 1) * width / gridW)
                var sum = SIMD3<Float>.zero
                var count: Float = 0
                for y in y0..<y1 {
                    for x in x0..<x1 {
                        let px = bytes + (y * width + x) * 4
                        sum += SIMD3(lut[Int(px[0])], lut[Int(px[1])], lut[Int(px[2])])
                        count += 1
                    }
                }
                rawLinear[gy * gridW + gx] = sum / max(count, 1)
            }
        }

        var diffusedLinear = rawLinear
        if width >= 48, height >= 48 {
            var horizontal = diffusedLinear
            for y in 0..<gridH {
                for x in 0..<gridW {
                    let xm = max(0, x - 1)
                    let xp = min(gridW - 1, x + 1)
                    horizontal[y * gridW + x] = (diffusedLinear[y * gridW + xm]
                        + diffusedLinear[y * gridW + x] * 2
                        + diffusedLinear[y * gridW + xp]) * 0.25
                }
            }
            for y in 0..<gridH {
                let ym = max(0, y - 1)
                let yp = min(gridH - 1, y + 1)
                for x in 0..<gridW {
                    diffusedLinear[y * gridW + x] = (horizontal[ym * gridW + x]
                        + horizontal[y * gridW + x] * 2
                        + horizontal[yp * gridW + x]) * 0.25
                }
            }
        }

        let colorSamples: [ColorSample] = diffusedLinear.map { rgb in
            let lab = ArtworkColorSpace.linearToOKLab(r: rgb.x, g: rgb.y, b: rgb.z) { cbrt(max($0, 0)) }
            return ColorSample(l: lab.l, a: lab.a, b: lab.b)
        }
        let rawSamples: [ColorSample] = rawLinear.map { rgb in
            let lab = ArtworkColorSpace.linearToOKLab(r: rgb.x, g: rgb.y, b: rgb.z) { cbrt(max($0, 0)) }
            return ColorSample(l: lab.l, a: lab.a, b: lab.b)
        }

        var dominant = dominantColors(in: colorSamples)
        guard !dominant.isEmpty else { return .fallback }

        let sampleCount = colorSamples.count
        var sortedL = colorSamples.map(\.l)
        sortedL.sort()
        let p10L = sortedL[min(sampleCount - 1, Int(Float(sampleCount - 1) * 0.10))]
        let p90L = sortedL[min(sampleCount - 1, Int(Float(sampleCount - 1) * 0.90))]
        let rangeL = max(p90L - p10L, 0.14)

        var sumL: Float = 0
        var sumAB = SIMD2<Float>.zero
        var sumPointChroma: Float = 0
        for sample in colorSamples {
            sumL += sample.l
            sumAB += SIMD2(sample.a, sample.b)
            sumPointChroma += hypot(sample.a, sample.b)
        }
        let invCount = 1.0 / Float(max(sampleCount, 1))
        let meanL = sumL * invCount
        let meanAB = sumAB * invCount
        let meanChroma = hypot(meanAB.x, meanAB.y)
        let chromaGate = smoothstep(edge0: 0.012, edge1: 0.055, x: max(meanChroma, sumPointChroma * invCount))

        // Give single-tone chromatic covers subtle highlight and shadow companions so the canvas still breathes.
        if dominant.count == 1, chromaGate > 0.25 {
            let base = dominant[0]
            dominant = [
                ColorCluster(l: base.l, a: base.a, b: base.b, weight: 0.52),
                ColorCluster(l: min(base.l + 0.14, 0.92), a: base.a * 0.95, b: base.b * 0.95, weight: 0.28),
                ColorCluster(l: max(base.l - 0.16, 0.08), a: base.a * 0.85, b: base.b * 0.85, weight: 0.20),
            ]
        }

        if let accent = salientAccent(rawSamples: rawSamples, diffusedSamples: colorSamples, excluding: dominant) {
            dominant.append(accent)
        }

        // Adapt tonal key to the artwork: dark covers stay moody, bright pastel covers stay airy and translucent,
        // and pure neutral white stays below 0.50 sRGB for white text and control contrast.
        let highKey = max(meanL - 0.50, 0) / 0.50
        let maxCenter: Float = 0.465 + 0.120 * chromaGate
        let rawCenter = 0.170 + meanL * (0.43 + 0.095 * chromaGate) + pow(highKey, 1.2) * 0.075 * chromaGate
        let centerL = min(rawCenter, maxCenter)
        let spreadScale = min(max(0.27 / rangeL, 0.62), 0.92)
        let maxClusterL: Float = 0.480 + 0.122 * chromaGate

        var palette = Self(swatches: [], seed: seed)
        palette.maxAllowedL = maxClusterL
        palette.sources = dominant.map { cluster in
            let deltaL = (cluster.l - meanL) * spreadScale
            let targetL = min(max(centerL + deltaL, 0.16), maxClusterL)

            let rawC = hypot(cluster.a, cluster.b)
            var a = cluster.a
            var b = cluster.b
            if rawC > 1e-5 {
                let boost: Float = cluster.isAccent ? 0.88 : 1.15
                let cap: Float = cluster.isAccent ? 0.082 : 0.122
                let targetC = cap * tanh((rawC * boost) / cap)
                a *= targetC / rawC
                b *= targetC / rawC
            }
            if !cluster.isAccent, meanChroma > 0.015 {
                let shadowWash: Float = 0.30 * (1 - smoothstep(edge0: 0.14, edge1: 0.44, x: cluster.l))
                a += (meanAB.x * 1.10 - a) * shadowWash
                b += (meanAB.y * 1.10 - b) * shadowWash
            }
            let weight = cluster.isAccent ? cluster.weight : pow(cluster.weight, 0.54)
            return Source(lab: SIMD3(targetL, a, b), weight: weight, isAccent: cluster.isAccent)
        }
        let frame = palette.frame(at: 0, lyricsMix: 0)
        palette.swatches = [0, meshHeight / 2, meshHeight - 1].flatMap { row in
            [0, meshWidth / 2, meshWidth - 1].map { frame[row * meshWidth + $0] }
        }
        return palette
    }

    static let meshWidth = 7
    static let meshHeight = 11
    static let points: [SIMD2<Float>] = (0..<(meshWidth * meshHeight)).map {
        SIMD2(Float($0 % meshWidth) / Float(meshWidth - 1), Float($0 / meshWidth) / Float(meshHeight - 1))
    }

    func frame(at elapsed: TimeInterval, lyrics: Bool) -> [Swatch] {
        frame(at: elapsed, lyricsMix: lyrics ? 1 : 0)
    }

    func frame(at elapsed: TimeInterval, lyricsMix: Float) -> [Swatch] {
        guard let first = sources.first else {
            return Self.points.map { p in swatches[Int((p.y * 2).rounded()) * 3 + Int((p.x * 2).rounded())] }
        }
        let mix = min(max(lyricsMix, 0), 1)
        let phase = Float(seed & 0xffff) * (2 * .pi / 65536)
        let phase2 = Float((seed >> 16) & 0xffff) * (2 * .pi / 65536)
        let dirSign: Float = ((seed >> 32) & 1) == 0 ? 1 : -1
        let t = Float(elapsed)

        // A slowly rotating near-orthogonal 2D frame paired with continuous traveling phase
        // keeps highlights and deep shadows coexisting on screen without turnaround stalls.
        let a = phase + dirSign * t * 0.050
        let b = a + .pi * 0.5 + 0.24 * sin(t * 0.064 + phase2)
        let axis = SIMD2(cos(a), sin(a))
        let bend = SIMD2(cos(b), sin(b))
        let travelA = t * 0.102
        let travelB = t * 0.079
        let contrast: Float = 1.25 + (2.40 - 1.25) * mix

        let mainDirs = [
            SIMD2<Float>(1.0, 0.0),
            SIMD2<Float>(-0.5, 0.8660254),
            SIMD2<Float>(-0.5, -0.8660254),
        ]
        let nonAccentCount = sources.reduce(0) { $0 + ($1.isAccent ? 0 : 1) }

        return Self.points.map { point in
            let p = (point - SIMD2(repeating: 0.5)) * SIMD2<Float>(1.85, 2.90)
            let u = (p * axis).sum() + travelA
            let v = (p * bend).sum() - travelB
            let wave = sin(1.55 * u + 0.52 * sin(1.42 * v))
            let second = cos(1.48 * v - 0.50 * sin(1.35 * u))
            let state = SIMD2(wave, second)

            var totalW: Float = 0
            var lab = SIMD3<Float>.zero
            var mainIndex = 0
            var accentSource: Source?

            for source in sources {
                if source.isAccent {
                    accentSource = source
                    continue
                }
                let dir = mainDirs[min(mainIndex, 2)]
                mainIndex += 1
                let projection = (nonAccentCount == 2 && mainIndex == 2) ? -wave : (state * dir).sum()
                let w = source.weight * exp(contrast * projection)
                lab += source.lab * w
                totalW += w
            }

            if totalW > 1e-6 {
                lab /= totalW
            } else {
                lab = first.lab
            }

            if let accent = accentSource {
                let lobe = 0.58 * sin(1.05 * u - 0.85 * v + phase2) + 0.42 * cos(1.15 * v + 0.65 * u - phase)
                let pocket = Self.smoothstep(edge0: 0.46, edge1: 0.93, x: lobe)
                    * min(accent.weight * 8.5, 0.38) * (0.72 + 0.28 * mix)
                if pocket > 0.001 {
                    lab = lab * (1 - pocket) + accent.lab * pocket
                }
            }

            let bottomRamp = Self.smoothstep(edge0: 0.44, edge1: 1, x: point.y)
            let topSoften = 1 - 0.03 * (1 - Self.smoothstep(edge0: 0, edge1: 0.22, x: point.y))
            let lShade = topSoften * (1 - 0.26 * bottomRamp) + 0.012 * second
            let cShade = 1 - 0.24 * bottomRamp
            let finalL = min(max(lab.x * lShade, 0.14), maxAllowedL)
            let rgb = Self.oklabToGamutSRGB(l: finalL, a: lab.y * cShade, b: lab.z * cShade)
            return Swatch(red: rgb.x, green: rgb.y, blue: rgb.z)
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
        var isAccent = false
    }

    private static func salientAccent(
        rawSamples: [ColorSample],
        diffusedSamples: [ColorSample],
        excluding clusters: [ColorCluster]
    ) -> ColorCluster? {
        guard rawSamples.count == diffusedSamples.count, !rawSamples.isEmpty, !clusters.isEmpty else { return nil }
        var sum = SIMD3<Float>.zero
        var weightSum: Float = 0
        var count = 0
        for index in rawSamples.indices {
            let raw = rawSamples[index]
            let diffused = diffusedSamples[index]
            let chroma = hypot(raw.a, raw.b)
            guard chroma > 0.085, raw.l > 0.16 else { continue }
            var minRawDistSq = Float.greatestFiniteMagnitude
            for cluster in clusters {
                let da = raw.a - cluster.a
                let db = raw.b - cluster.b
                minRawDistSq = min(minRawDistSq, da * da + db * db)
            }
            guard minRawDistSq > 0.0055 else { continue }

            // Blend the small accent with its local diffused neighborhood so its brightness
            // and saturation match how an optical blur embeds it into surrounding colors.
            let blended = SIMD3(diffused.l, diffused.a, diffused.b) * 0.62
                + SIMD3(raw.l, raw.a, raw.b) * 0.38
            var minBlendedDistSq = Float.greatestFiniteMagnitude
            for cluster in clusters {
                let da = blended.y - cluster.a
                let db = blended.z - cluster.b
                minBlendedDistSq = min(minBlendedDistSq, da * da + db * db)
            }
            if minBlendedDistSq > 0.0012 {
                let w = chroma * chroma
                sum += blended * w
                weightSum += w
                count += 1
            }
        }
        let fraction = Float(count) / Float(rawSamples.count)
        guard count >= 2, fraction >= 0.002, fraction <= 0.08, weightSum > 0 else { return nil }
        let avg = sum / weightSum
        let effectiveWeight = min(max(fraction * 5.0, 0.035), 0.12)
        return ColorCluster(l: avg.x, a: avg.y, b: avg.z, weight: effectiveWeight, isAccent: true)
    }

    private static func oklabToGamutSRGB(l: Float, a: Float, b: Float) -> SIMD3<Float> {
        var linear = ArtworkColorSpace.oklabToLinearSRGB(l: l, a: a, b: b)
        if linear.min() < 0 || linear.max() > 1 {
            var low: Float = 0
            var high: Float = 1
            for _ in 0..<8 {
                let mid = 0.5 * (low + high)
                let candidate = ArtworkColorSpace.oklabToLinearSRGB(l: l, a: a * mid, b: b * mid)
                if candidate.min() >= -0.001, candidate.max() <= 1.001 {
                    low = mid
                } else {
                    high = mid
                }
            }
            linear = ArtworkColorSpace.oklabToLinearSRGB(l: l, a: a * low, b: b * low)
        }
        return SIMD3(
            ArtworkColorSpace.linearToSRGB(linear.x),
            ArtworkColorSpace.linearToSRGB(linear.y),
            ArtworkColorSpace.linearToSRGB(linear.z)
        )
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
