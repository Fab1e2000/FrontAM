import Foundation

enum LyricLanguage: String, Sendable {
    case japanese = "ja_JP", korean = "ko_KR", chinese = "zh_CN"

    static func detect(_ text: String) -> Self? {
        var han = false
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3041...0x3096, 0x30A1...0x30FA, 0xFF66...0xFF9D: return .japanese
            case 0xAC00...0xD7A3, 0x1100...0x11FF, 0x3131...0x318E: return .korean
            case 0x3400...0x4DBF, 0x4E00...0x9FFF: han = true
            default: break
            }
        }
        return han ? .chinese : nil
    }

    static func detect(in lines: [PlayerLyricLine]) -> Self? {
        var counts: [Self: Int] = [:]
        let credits = LyricsCreditFilter.creditLineIndices(in: lines)
        for (index, line) in lines.enumerated() where !credits.contains(index) {
            if let language = detect(line.text) { counts[language, default: 0] += 1 }
        }
        // Japanese lyrics can include entire phrases written only in kanji.
        if counts[.japanese, default: 0] > counts[.chinese, default: 0] / 3 { return .japanese }
        if counts[.korean] != nil { return .korean }
        return counts[.chinese] == nil ? nil : .chinese
    }
}

struct LyricPronunciation: Equatable, Sendable {
    let original: String
    let reading: String
    let words: [PlayerLyricWord]
    let readingWords: [PlayerLyricWord]

    static func tokens(for line: PlayerLyricLine, language: LyricLanguage) -> [Self] {
        let text = line.text
        guard let script = LyricLanguage.detect(text) else { return [] }
        let locale = script == .chinese && language == .japanese ? language : script
        let source = text as NSString
        guard let tokenizer = CFStringTokenizerCreate(nil, text as CFString, CFRangeMake(0, source.length),
            kCFStringTokenizerUnitWord | kCFStringTokenizerAttributeLatinTranscription,
            Locale(identifier: locale.rawValue) as CFLocale) else { return [] }

        var spans: [(range: NSRange, reading: String)] = []
        var cursor = 0
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let range = source.rangeOfComposedCharacterSequences(for: NSRange(location: token.location, length: token.length))
            guard range.location >= cursor else { continue }
            if range.location > cursor {
                spans.append((NSRange(location: cursor, length: range.location - cursor), ""))
            }
            let original = source.substring(with: range)
            var reading = ""
            if LyricLanguage.detect(original) != nil,
               let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer,
                    kCFStringTokenizerAttributeLatinTranscription) as? String,
               LyricLanguage.detect(latin) == nil {
                reading = latin
                if locale == .japanese {
                    if original == "は" { reading = "wa" }
                    if original == "へ" { reading = "e" }
                    if original == "を" { reading = "o" }
                }
            }
            spans.append((range, reading))
            cursor = NSMaxRange(range)
        }
        guard spans.contains(where: { !$0.reading.isEmpty }) else { return [] }
        if cursor < source.length { spans.append((NSRange(location: cursor, length: source.length - cursor), "")) }

        // A timed syllable may straddle a dictionary boundary. Split its duration, never restart it.
        var offset = 0
        let timed = line.words.map { word in
            let range = NSRange(location: offset, length: word.text.utf16.count)
            offset = NSMaxRange(range)
            return (range, word)
        }
        guard timed.isEmpty || line.words.map(\.text).joined() == text else { return [] }
        let parts = spans.enumerated().map { index, span in
            let original = source.substring(with: span.range)
            var reading = span.reading
            if locale == .japanese, original.hasSuffix("っ") || original.hasSuffix("ッ"), reading.hasSuffix("~tsu") {
                // The tokenizer may put the small tsu on the stem, before the consonant it doubles.
                reading.removeLast(4)
                if index + 1 < spans.count {
                    let next = spans[index + 1].reading
                    if let consonant = next.first, "kstp".contains(consonant) {
                        reading.append(consonant)
                    } else if next.hasPrefix("ch") {
                        reading.append("t")
                    }
                }
            }
            let words = timed.compactMap { range, word -> PlayerLyricWord? in
                let overlap = NSIntersectionRange(range, span.range)
                guard overlap.length > 0 else { return nil }
                let step = (word.end - word.start) / Double(range.length)
                let start = word.start + Double(overlap.location - range.location) * step
                return PlayerLyricWord(text: source.substring(with: overlap), start: start,
                                       end: start + Double(overlap.length) * step)
            }
            let readingWords: [PlayerLyricWord]
            if let first = words.first, let last = words.last {
                readingWords = [PlayerLyricWord(text: reading, start: first.start, end: last.end)]
            } else {
                readingWords = []
            }
            return Self(original: original, reading: reading, words: words, readingWords: readingWords)
        }
        guard locale == .japanese else { return parts }
        return groupJapaneseEndings(parts)
    }

    /// Join only adjacent inflections, retaining both timing streams across the boundary.
    private static func groupJapaneseEndings(_ parts: [Self]) -> [Self] {
        var result: [Self] = []
        for part in parts {
            guard let stem = result.last, !stem.reading.isEmpty, !part.reading.isEmpty,
                  joins(stem: stem.original, ending: part.original) else {
                result.append(part)
                continue
            }
            result[result.count - 1] = Self(
                original: stem.original + part.original, reading: stem.reading + part.reading,
                words: stem.words + part.words, readingWords: stem.readingWords + part.readingWords
            )
        }
        return result
    }

    private static func joins(stem: String, ending: String) -> Bool {
        guard let last = stem.last else { return false }
        let startsWithKanji = stem.unicodeScalars.first?.properties.isIdeographic == true
        switch ending {
        case "て", "た", "てる", "てた", "たり", "たら":
            if last == "っ" { return true }
            if ["見", "来", "い", "し", "き", "み", "くれ", "あげ", "でき", "たべ", "まし"].contains(stem) {
                return true
            }
            if ending == "た", stem.count > 1, stem.hasSuffix("て") || stem.hasSuffix("で") {
                return startsWithKanji || stem == "して"
            }
            return startsWithKanji && "いきぎしじちにびみりえけげせぜねべめれ".contains(last)
        case "で", "だ", "でる", "でた", "だり", "だら":
            // Keep independent particles after nouns, e.g. 駅で and かばんだ.
            return (last == "ん" && startsWithKanji) || ["泳い", "繋い", "つない"].contains(stem)
        default:
            return false
        }
    }
}
