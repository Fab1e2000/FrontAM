import SwiftUI

/// Both states share the same word boundaries. Only the vertical distance between rows changes.
struct ReadingRows {
    struct Word {
        let original: CGSize
        let reading: CGSize
    }

    struct Position {
        let x: CGFloat
        let compactY: CGFloat
        let expandedY: CGFloat

        func y(at progress: CGFloat) -> CGFloat {
            compactY + (expandedY - compactY) * progress
        }
    }

    let positions: [Position]
    let width: CGFloat
    let compactHeight: CGFloat
    let expandedHeight: CGFloat

    init(words: [Word], width: CGFloat, gap: CGFloat, spacing: CGFloat) {
        var positions: [Position] = []
        var x: CGFloat = 0, compact: CGFloat = 0, expanded: CGFloat = 0
        var lineHeight: CGFloat = 0, extra: CGFloat = 0, used: CGFloat = 0
        for word in words {
            let advance = max(word.original.width, word.reading.width)
            if x > 0 && x + advance > width + 0.5 {
                compact += lineHeight
                expanded += lineHeight + extra + spacing
                x = 0
                lineHeight = 0
                extra = 0
            }
            positions.append(Position(x: x, compactY: compact, expandedY: expanded))
            x += advance
            used = max(used, x)
            lineHeight = max(lineHeight, word.original.height)
            if word.reading.height > 0 { extra = max(extra, gap + word.reading.height) }
        }
        self.positions = positions
        self.width = width.isFinite ? width : used
        compactHeight = compact + lineHeight
        expandedHeight = expanded + lineHeight + extra
    }

    static func opacity(at progress: CGFloat) -> Double {
        let t = min(1, max(0, (progress - 0.72) / 0.26))
        return Double(t * t * (3 - 2 * t))
    }
}

private struct ReadingFlow: Layout {
    let fontSize: CGFloat
    let expanded: Bool
    let progress: CGFloat

    private func rows(width: CGFloat, subviews: Subviews) -> ReadingRows {
        let proposal = ProposedViewSize(width: width.isFinite ? width : nil, height: nil)
        let words = stride(from: 0, to: subviews.count, by: 2).map { index in
            ReadingRows.Word(original: subviews[index].sizeThatFits(proposal),
                             reading: subviews[index + 1].sizeThatFits(proposal))
        }
        return ReadingRows(words: words, width: width, gap: fontSize * 0.04, spacing: fontSize * 0.12)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let layout = rows(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: layout.width, height: expanded ? layout.expandedHeight : layout.compactHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = rows(width: bounds.width, subviews: subviews)
        let proposal = ProposedViewSize(width: bounds.width, height: nil)
        for (index, position) in layout.positions.enumerated() {
            let original = subviews[2 * index]
            var point = CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y(at: progress))
            original.place(at: point, anchor: .topLeading, proposal: proposal)
            point.y += original.sizeThatFits(proposal).height + fontSize * 0.04
            subviews[2 * index + 1].place(at: point, anchor: .topLeading, proposal: proposal)
        }
    }
}

struct PronouncedLyricsText<Content: View>: View {
    let tokens: [LyricPronunciation]
    let fontSize: CGFloat
    let expanded: Bool
    let progress: CGFloat
    let render: (Text, [PlayerLyricWord], CGFloat) -> Content

    var body: some View {
        ReadingFlow(fontSize: fontSize, expanded: expanded, progress: progress) {
            ForEach(0..<(tokens.count * 2), id: \.self) { index in
                let token = tokens[index / 2]
                if index.isMultiple(of: 2) {
                    render(Text(verbatim: token.original).font(.system(size: fontSize, weight: .bold)),
                           token.words, fontSize)
                } else if token.reading.isEmpty {
                    Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                } else {
                    let size = fontSize * 0.62
                    let reading = Text(verbatim: token.reading).font(.system(size: size, weight: .semibold))
                    render(reading, token.readingWords, size)
                        .padding(.trailing, fontSize * 0.13)
                        .mask(alignment: .top) { Rectangle().scaleEffect(x: 1, y: progress, anchor: .top) }
                        .opacity(ReadingRows.opacity(at: progress))
                        .accessibilityHidden(true)
                }
            }
        }
    }
}
