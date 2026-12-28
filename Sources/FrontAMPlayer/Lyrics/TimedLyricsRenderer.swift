import SwiftUI

// The sweep follows the media clock, including rests. The lift has its own
// envelope, so several fast syllables can still be rising at once.
// Long sustained syllables add a subtle scale bloom and soft outer glow that
// settle cleanly back to baseline before the next line takes over.
nonisolated struct TimedLyricsRenderer: TextRenderer, Equatable {
    let words: [PlayerLyricWord]
    let time: TimeInterval
    let fontSize: CGFloat
    let reducesMotion: Bool
    let increasedContrast: Bool
    var inactiveOpacity: Double? = nil
    /// Progress of the line-exit catch-up and settle transition (`0` active, `1` settled inactive).
    var exitProgress: Double = 0
    var isExiting = false
    var allowsEmphasis = true

    // Outside the sweep, lift and glow window, a token has the same pixels at every tick.
    // Keep the renderer identity stable, without quantizing media time during an animation.
    func forToken(hidden: Bool) -> Self {
        if hidden {
            return Self(words: words, time: 0, fontSize: fontSize, reducesMotion: reducesMotion,
                        increasedContrast: increasedContrast, inactiveOpacity: nil,
                        exitProgress: 0, isExiting: false, allowsEmphasis: allowsEmphasis)
        }
        var sample: TimeInterval = 0
        if inactiveOpacity == nil || isExiting, let first = words.first {
            var start = first.start
            var end = first.end
            for word in words.dropFirst() {
                start = min(start, word.start)
                end = max(end, word.end)
            }
            // The final staggered glyph can start just before the end of the word.
            let tail = reducesMotion ? 0.0 : Self.liftDelayLimit + Self.liftDuration
            sample = min(max(time, start), max(start + 0.001, end) + tail)
        }
        return Self(words: words, time: sample, fontSize: fontSize, reducesMotion: reducesMotion,
                    increasedContrast: increasedContrast, inactiveOpacity: inactiveOpacity,
                    exitProgress: exitProgress, isExiting: isExiting, allowsEmphasis: allowsEmphasis)
    }

    private static let liftDelayLimit = 0.23
    private static let liftDuration = 1.1

    static let emphasisMinimumDuration: TimeInterval = 0.85
    static let emphasisFullDuration: TimeInterval = 1.60
    static let emphasisMaximumScaleIncrease: CGFloat = 0.055

    static func smoothstep(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    static func emphasisStrength(for word: PlayerLyricWord) -> Double {
        let duration = word.end - word.start
        guard duration >= emphasisMinimumDuration,
              word.text.contains(where: { $0.isLetter || $0.isNumber }) else {
            return 0
        }
        return smoothstep((duration - emphasisMinimumDuration) / (emphasisFullDuration - emphasisMinimumDuration))
    }

    static func emphasisPulse(
        at time: TimeInterval,
        glyphStart: TimeInterval,
        wordEnd: TimeInterval,
        wordDuration: TimeInterval
    ) -> Double {
        let span = wordEnd - glyphStart
        guard span > 0.01 else { return 0 }
        let release = min(0.32, wordDuration * 0.25)
        let elapsed = time - glyphStart
        guard elapsed > 0, elapsed < span + release else { return 0 }
        let peak = span * 0.50
        if elapsed <= peak {
            return smoothstep(elapsed / max(0.001, peak))
        }
        let fallSpan = max(0.001, (span - peak) + release)
        return 1 - smoothstep((elapsed - peak) / fallSpan)
    }

    private func lift(start: TimeInterval, duration: TimeInterval) -> CGFloat {
        guard !reducesMotion else { return 0 }
        let delay = min(Self.liftDelayLimit, duration * 0.35)
        let t = min(1, max(0, (time - start - delay) / Self.liftDuration))
        return fontSize / 16 * (1 - (1 + 5 * t) * exp(-5 * t)) / (1 - 6 * exp(-5))
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let clampedExit = min(1, max(0, exitProgress))
        if let inactiveOpacity, (!isExiting && clampedExit <= 0) || clampedExit >= 1 {
            context.opacity *= inactiveOpacity
            for line in layout { context.draw(line) }
            return
        }
        guard let origin = layout.first?.first?.characterIndices.first, !words.isEmpty else {
            if let inactiveOpacity { context.opacity *= inactiveOpacity }
            for line in layout { context.draw(line) }
            return
        }
        var minStart = words[0].start
        var maxEnd = words[0].end
        for word in words.dropFirst() {
            if word.start < minStart { minStart = word.start }
            if word.end > maxEnd { maxEnd = word.end }
        }
        let settle = 1 - clampedExit
        let activeLitOpacity: Double
        let activeUnlitOpacity: Double
        let baseUnlit = increasedContrast ? 0.55 : 0.34
        if let inactiveOpacity, isExiting || clampedExit > 0 {
            activeLitOpacity = 1 + (inactiveOpacity - 1) * clampedExit
            activeUnlitOpacity = baseUnlit + (inactiveOpacity - baseUnlit) * clampedExit
        } else {
            activeLitOpacity = 1
            activeUnlitOpacity = baseUnlit
        }
        let tail = reducesMotion ? 0.0 : Self.liftDelayLimit + Self.liftDuration
        if time <= minStart {
            context.opacity *= activeUnlitOpacity
            for line in layout { context.draw(line, options: .disablesSubpixelQuantization) }
            return
        }
        if time >= max(minStart + 0.001, maxEnd) + tail {
            context.opacity *= activeLitOpacity
            if !reducesMotion {
                let liftY = (fontSize / 16) * CGFloat(settle)
                if liftY != 0 { context.translateBy(x: 0, y: -liftY) }
            }
            for line in layout { context.draw(line, options: .disablesSubpixelQuantization) }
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
                        if let inactiveOpacity {
                            context.opacity *= 1 + (inactiveOpacity - 1) * clampedExit
                        }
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
        let strengths = (reducesMotion || !allowsEmphasis)
            ? Array(repeating: 0.0, count: words.count)
            : words.map(Self.emphasisStrength(for:))
        let baseGlowRadius = CGFloat(AppleMusicLyricsMotionProfile.iOS26_6.glowRadius) * (fontSize / 34)

        for (line, glyphs) in zip(layout, rows) {
            let bounds = line.typographicBounds.rect
            let lineAdvance = glyphs.reduce(CGFloat.zero) { $0 + $1.slice.typographicBounds.width }
            let lineMaxX = max(bounds.maxX, bounds.minX + lineAdvance)
            let x = bounds.minX + edge
            var maxLineEmphasis = 0.0
            var transforms: [(glyph: Text.Layout.RunSlice, liftY: CGFloat, scale: CGFloat, emphasis: Double)] = []
            transforms.reserveCapacity(glyphs.count)

            for (glyph, index, advance) in glyphs {
                let word = words[index]
                let wordDuration = word.end - word.start
                var start = word.start
                var duration = wordDuration
                if stagger[index], widths[index] > 0 {
                    let secondsPerPoint = duration / widths[index]
                    start += advance * secondsPerPoint
                    duration = glyph.typographicBounds.width * secondsPerPoint
                }
                let rawEmphasis: Double
                if strengths[index] > 0 {
                    rawEmphasis = strengths[index] * Self.emphasisPulse(
                        at: time,
                        glyphStart: start,
                        wordEnd: word.end,
                        wordDuration: wordDuration
                    ) * settle
                } else {
                    rawEmphasis = 0
                }
                if rawEmphasis > maxLineEmphasis { maxLineEmphasis = rawEmphasis }
                let liftY = (lift(start: start, duration: duration) + fontSize * 0.032 * CGFloat(rawEmphasis)) * CGFloat(settle)
                let scale = 1 + Self.emphasisMaximumScaleIncrease * CGFloat(rawEmphasis)
                transforms.append((glyph, liftY, scale, rawEmphasis))
            }

            if maxLineEmphasis > 0.01 {
                let glowRadius = baseGlowRadius * (0.65 + 0.35 * CGFloat(maxLineEmphasis))
                context.drawLayer { glowLayer in
                    glowLayer.drawLayer { blurred in
                        blurred.addFilter(.blur(radius: glowRadius))
                        for item in transforms where item.emphasis > 0.01 {
                            var copy = blurred
                            copy.opacity *= 0.52 * item.emphasis
                            Self.drawTransformed(item.glyph, liftY: item.liftY, scale: item.scale, in: &copy)
                        }
                    }
                    glowLayer.blendMode = .destinationIn
                    glowLayer.fill(Path(bounds.insetBy(dx: -fontSize, dy: -fontSize)), with: .linearGradient(
                        Gradient(colors: [.white, .clear]),
                        startPoint: CGPoint(x: x - feather / 2, y: 0),
                        endPoint: CGPoint(x: x + feather / 2, y: 0)))
                }
            }

            if x - feather / 2 >= lineMaxX - 1e-4, maxLineEmphasis <= 0.01 {
                for item in transforms {
                    var copy = context
                    copy.opacity *= activeLitOpacity
                    Self.drawTransformed(item.glyph, liftY: item.liftY, scale: item.scale, in: &copy)
                }
            } else {
                context.drawLayer { layer in
                    for item in transforms {
                        var copy = layer
                        Self.drawTransformed(item.glyph, liftY: item.liftY, scale: item.scale, in: &copy)
                    }
                    layer.blendMode = .destinationIn
                    layer.fill(Path(bounds.insetBy(dx: -fontSize, dy: -fontSize)), with: .linearGradient(
                        Gradient(colors: [.white.opacity(activeLitOpacity), .white.opacity(activeUnlitOpacity)]),
                        startPoint: CGPoint(x: x - feather / 2, y: 0),
                        endPoint: CGPoint(x: x + feather / 2, y: 0)))
                }
            }
            edge -= lineAdvance
        }
    }

    private static func drawTransformed(
        _ glyph: Text.Layout.RunSlice,
        liftY: CGFloat,
        scale: CGFloat,
        in context: inout GraphicsContext
    ) {
        if scale > 1.0005 {
            let rect = glyph.typographicBounds.rect
            context.translateBy(x: rect.midX, y: rect.midY - liftY)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -rect.midX, y: -rect.midY)
        } else if liftY != 0 {
            context.translateBy(x: 0, y: -liftY)
        }
        context.draw(glyph, options: .disablesSubpixelQuantization)
    }
}
