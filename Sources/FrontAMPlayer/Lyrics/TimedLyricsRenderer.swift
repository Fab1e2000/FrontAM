import SwiftUI

// The sweep follows the media clock, including rests. The lift has its own
// envelope, so several fast syllables can still be rising at once.
nonisolated struct TimedLyricsRenderer: TextRenderer {
    let words: [PlayerLyricWord]
    let time: TimeInterval
    let fontSize: CGFloat
    let reducesMotion: Bool
    let increasedContrast: Bool
    var inactiveOpacity: Double? = nil

    private func lift(start: TimeInterval, duration: TimeInterval) -> CGFloat {
        guard !reducesMotion else { return 0 }
        let delay = min(0.23, duration * 0.35)
        let t = min(1, max(0, (time - start - delay) / 1.1))
        return fontSize / 16 * (1 - (1 + 5 * t) * exp(-5 * t)) / (1 - 6 * exp(-5))
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if let inactiveOpacity {
            context.opacity *= inactiveOpacity
            for line in layout { context.draw(line) }
            return
        }
        guard let origin = layout.first?.first?.characterIndices.first, !words.isEmpty else {
            for line in layout { context.draw(line) }
            return
        }
        let indices = words.enumerated().flatMap { index, word in
            Array(repeating: index, count: word.text.utf16.count)
        }
        var widths = Array(repeating: CGFloat.zero, count: words.count)
        typealias Glyph = (slice: Text.Layout.RunSlice, word: Int, advance: CGFloat)
        var rows: [[Glyph]] = []
        for line in layout {
            var glyphs: [Glyph] = []
            for run in line {
                for glyph in run {
                    guard let position = glyph.characterIndices.first else { continue }
                    let offset = origin.distance(to: position)
                    guard indices.indices.contains(offset) else {
                        for row in layout { context.draw(row) }
                        return
                    }
                    let index = indices[offset]
                    glyphs.append((glyph, index, widths[index]))
                    widths[index] += glyph.typographicBounds.width
                }
            }
            rows.append(glyphs)
        }
        // Additive compositing clips the bright end of the ramp. A wider
        // mask leaves about 0.56 em of visible transition on the artwork.
        let feather = fontSize * 0.82
        var edge: CGFloat = 0
        for (index, word) in words.enumerated() {
            let fraction = min(1, max(0, (time - word.start) / max(0.001, word.end - word.start)))
            edge += widths[index] * fraction
            if index == 0 { edge -= feather * 0.35 * (1 - fraction) }
            if index == words.count - 1 { edge += feather * 0.65 * fraction }
        }
        edge -= feather * 0.15
        // Use the same advances as the sweep, including across wrapped lines.
        // Native ligatures stay together. Non-Latin syllables retain their timing.
        let stagger = words.map { $0.text.contains { $0.isASCII && $0.isLetter } }
        for (line, glyphs) in zip(layout, rows) {
            let bounds = line.typographicBounds.rect
            let x = bounds.minX + edge
            context.drawLayer { layer in
                for (glyph, index, advance) in glyphs {
                    let word = words[index]
                    var start = word.start
                    var duration = word.end - word.start
                    if stagger[index], widths[index] > 0 {
                        let secondsPerPoint = duration / widths[index]
                        start += advance * secondsPerPoint
                        duration = glyph.typographicBounds.width * secondsPerPoint
                    }
                    var copy = layer
                    copy.translateBy(x: 0, y: -lift(start: start, duration: duration))
                    copy.draw(glyph, options: .disablesSubpixelQuantization)
                }
                layer.blendMode = .destinationIn
                layer.fill(Path(bounds.insetBy(dx: -fontSize, dy: -fontSize)), with: .linearGradient(
                    Gradient(colors: [.white, .white.opacity(increasedContrast ? 0.55 : 0.34)]),
                    startPoint: CGPoint(x: x - feather / 2, y: 0),
                    endPoint: CGPoint(x: x + feather / 2, y: 0)))
            }
            edge -= glyphs.reduce(0) { $0 + $1.slice.typographicBounds.width }
        }
    }
}
