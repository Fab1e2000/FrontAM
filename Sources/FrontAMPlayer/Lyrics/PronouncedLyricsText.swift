import SwiftUI

/// Compact layout packs original words naturally with zero extra spacing;
/// expanded layout widens words for readings and interpolates both X and Y smoothly.
struct ReadingRows {
    struct Word {
        let original: CGSize
        let reading: CGSize
    }

    struct Position {
        let compactX: CGFloat
        let expandedX: CGFloat
        let originalHeight: CGFloat
        let compactY: CGFloat
        let expandedY: CGFloat

        func x(at progress: CGFloat) -> CGFloat {
            compactX + (expandedX - compactX) * progress
        }

        func y(at progress: CGFloat) -> CGFloat {
            compactY + (expandedY - compactY) * progress
        }
    }

    let positions: [Position]
    let compactWidth: CGFloat
    let expandedWidth: CGFloat
    let compactHeight: CGFloat
    let expandedHeight: CGFloat

    init(words: [Word], width: CGFloat, gap: CGFloat, spacing: CGFloat) {
        var compactPositions: [(x: CGFloat, y: CGFloat)] = []
        compactPositions.reserveCapacity(words.count)
        var cx: CGFloat = 0, cy: CGFloat = 0, cLineHeight: CGFloat = 0, cUsed: CGFloat = 0
        for word in words {
            let advance = word.original.width
            if cx > 0 && cx + advance > width + 0.5 {
                cy += cLineHeight
                cx = 0
                cLineHeight = 0
            }
            compactPositions.append((cx, cy))
            cx += advance
            cUsed = max(cUsed, cx)
            cLineHeight = max(cLineHeight, word.original.height)
        }

        var expandedPositions: [(x: CGFloat, y: CGFloat)] = []
        expandedPositions.reserveCapacity(words.count)
        var ex: CGFloat = 0, ey: CGFloat = 0, eLineHeight: CGFloat = 0, extra: CGFloat = 0, eUsed: CGFloat = 0
        for word in words {
            let advance = max(word.original.width, word.reading.width)
            if ex > 0 && ex + advance > width + 0.5 {
                ey += eLineHeight + extra + spacing
                ex = 0
                eLineHeight = 0
                extra = 0
            }
            expandedPositions.append((ex, ey))
            ex += advance
            eUsed = max(eUsed, ex)
            eLineHeight = max(eLineHeight, word.original.height)
            if word.reading.height > 0 { extra = max(extra, gap + word.reading.height) }
        }

        positions = words.indices.map { i in
            Position(
                compactX: compactPositions[i].x,
                expandedX: expandedPositions[i].x,
                originalHeight: words[i].original.height,
                compactY: compactPositions[i].y,
                expandedY: expandedPositions[i].y
            )
        }
        compactWidth = width.isFinite ? width : cUsed
        expandedWidth = width.isFinite ? width : eUsed
        compactHeight = cy + cLineHeight
        expandedHeight = ey + eLineHeight + extra
    }

    static func opacity(at progress: CGFloat) -> Double {
        let t = min(1, max(0, (progress - 0.72) / 0.26))
        return Double(t * t * (3 - 2 * t))
    }
}

private struct ReadingFlow: Layout {
    let tokens: [LyricPronunciation]
    let legibility: LegibilityWeight?
    let fontSize: CGFloat
    let expanded: Bool
    let progress: CGFloat

    struct Cache {
        var tokens: [LyricPronunciation] = []
        var fontSize: CGFloat = 0
        var legibility: LegibilityWeight?
        var width: CGFloat = 0
        var rows: ReadingRows?
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    // Playback ticks change text renderers, not the glyph metrics or wrap points.
    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        if cache.tokens != tokens || cache.fontSize != fontSize || cache.legibility != legibility {
            cache = Cache()
        }
    }

    private func rows(width: CGFloat, subviews: Subviews, cache: inout Cache) -> ReadingRows {
        if let rows = cache.rows, cache.width == width, cache.fontSize == fontSize,
           cache.legibility == legibility, cache.tokens == tokens { return rows }
        let proposal = ProposedViewSize(width: width.isFinite ? width : nil, height: nil)
        let words = stride(from: 0, to: subviews.count, by: 2).map { index in
            ReadingRows.Word(original: subviews[index].sizeThatFits(proposal),
                             reading: subviews[index + 1].sizeThatFits(proposal))
        }
        let result = ReadingRows(words: words, width: width, gap: fontSize * 0.04, spacing: fontSize * 0.12)
        cache = Cache(tokens: tokens, fontSize: fontSize, legibility: legibility, width: width, rows: result)
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let layout = rows(width: proposal.width ?? .infinity, subviews: subviews, cache: &cache)
        return CGSize(
            width: expanded ? layout.expandedWidth : layout.compactWidth,
            height: expanded ? layout.expandedHeight : layout.compactHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let layout = rows(width: bounds.width, subviews: subviews, cache: &cache)
        let proposal = ProposedViewSize(width: bounds.width, height: nil)
        for (index, position) in layout.positions.enumerated() {
            let original = subviews[2 * index]
            var point = CGPoint(x: bounds.minX + position.x(at: progress), y: bounds.minY + position.y(at: progress))
            original.place(at: point, anchor: .topLeading, proposal: proposal)
            point.y += position.originalHeight + fontSize * 0.04
            subviews[2 * index + 1].place(at: point, anchor: .topLeading, proposal: proposal)
        }
    }
}

struct PronouncedLyricsText<Content: View>: View {
    let tokens: [LyricPronunciation]
    let fontSize: CGFloat
    let expanded: Bool
    let progress: CGFloat
    @Environment(\.legibilityWeight) private var legibility
    let render: (Int, Text, [PlayerLyricWord], CGFloat, Bool) -> Content

    var body: some View {
        ReadingFlow(tokens: tokens, legibility: legibility, fontSize: fontSize, expanded: expanded, progress: progress) {
            ForEach(0..<(tokens.count * 2), id: \.self) { index in
                let token = tokens[index / 2]
                if index.isMultiple(of: 2) {
                    render(index, Text(verbatim: token.original).font(.system(size: fontSize, weight: .bold)),
                           token.words, fontSize, false)
                } else if token.reading.isEmpty {
                    Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                } else {
                    let size = fontSize * 0.62
                    let reading = Text(verbatim: token.reading).font(.system(size: size, weight: .semibold))
                    render(index, reading, token.readingWords, size, progress == 0)
                        .padding(.trailing, fontSize * 0.13)
                        .clipShape(ReadingClip(progress: progress))
                        .opacity(ReadingRows.opacity(at: progress))
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

private struct ReadingClip: Shape {
    let progress: CGFloat

    func path(in rect: CGRect) -> Path {
        if progress >= 0.999 {
            return Path(rect.insetBy(dx: -rect.height * 2, dy: -rect.height * 2))
        }
        return Path(CGRect(origin: rect.origin, size: CGSize(width: rect.width, height: rect.height * progress)))
    }
}
