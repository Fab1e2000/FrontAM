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
            if locale == .japanese, isProlongedSoundMarkOnly(original) {
                reading = original
            } else if LyricLanguage.detect(original) != nil,
                      let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer,
                           kCFStringTokenizerAttributeLatinTranscription) as? String,
                      LyricLanguage.detect(latin) == nil {
                reading = latin
            }
            spans.append((range, reading))
            cursor = NSMaxRange(range)
        }
        if cursor < source.length { spans.append((NSRange(location: cursor, length: source.length - cursor), "")) }

        if locale == .japanese {
            spans = normalizeJapaneseSpans(spans, in: source)
        } else if locale == .chinese {
            spans = spans.map { span in
                guard !span.reading.isEmpty else { return span }
                return (span.range, stripChineseTones(span.reading))
            }
        }
        guard spans.contains(where: { !$0.reading.isEmpty }) else { return [] }

        // A timed syllable may straddle a dictionary boundary. Split its duration, never restart it.
        var offset = 0
        let timed = line.words.map { word in
            let range = NSRange(location: offset, length: word.text.utf16.count)
            offset = NSMaxRange(range)
            return (range, word)
        }
        guard timed.isEmpty || line.words.map(\.text).joined() == text else { return [] }
        let parts = spans.map { span -> Self in
            let original = source.substring(with: span.range)
            let reading = span.reading
            let words = timed.compactMap { range, word -> PlayerLyricWord? in
                let overlap = NSIntersectionRange(range, span.range)
                guard overlap.length > 0 else { return nil }
                let step = (word.end - word.start) / Double(range.length)
                let start = word.start + Double(overlap.location - range.location) * step
                return PlayerLyricWord(text: source.substring(with: overlap), start: start,
                                       end: start + Double(overlap.length) * step)
            }
            let readingWords: [PlayerLyricWord]
            if let first = words.first, let last = words.last, !reading.isEmpty {
                readingWords = [PlayerLyricWord(text: reading, start: first.start, end: last.end)]
            } else {
                readingWords = []
            }
            return Self(original: original, reading: reading, words: words, readingWords: readingWords)
        }
        guard locale == .japanese else { return parts }
        return groupJapaneseEndings(parts)
    }

    /// Remove Mandarin tone diacritics while rendering `lü` / `nü` in standard pinyin.
    private static func stripChineseTones(_ reading: String) -> String {
        let stripped = String(reading.decomposedStringWithCanonicalMapping.unicodeScalars.filter { scalar in
            !(0x0300...0x036F).contains(scalar.value)
        })
        return stripped
            .replacingOccurrences(of: "lv", with: "lü")
            .replacingOccurrences(of: "nv", with: "nü")
    }

    private static func isProlongedSoundMarkOnly(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { $0.value == 0x30FC }
    }

    private static let smallKanaCharacters: Set<Character> = Set("ぁぃぅぇぉゃゅょゎっァィゥェォャュョヮッ")

    private static func isSmallKanaOnly(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { smallKanaCharacters.contains($0) }
    }

    private static func lengthenTrailingVowel(_ reading: String) -> String {
        let nfd = reading.decomposedStringWithCanonicalMapping
        guard let last = nfd.unicodeScalars.last else { return reading }
        if last.value == 0x0304 { return nfd }
        switch last {
        case "a", "i", "u", "e", "o":
            return nfd + "\u{0304}"
        default:
            return nfd
        }
    }

    private static func normalizeJapaneseSpans(
        _ rawSpans: [(range: NSRange, reading: String)],
        in source: NSString
    ) -> [(range: NSRange, reading: String)] {
        // 1. Re-attach dangling small kana, prolonged sound marks, and leading sokuon tokens.
        var merged: [(range: NSRange, original: String, reading: String)] = []
        merged.reserveCapacity(rawSpans.count)
        for span in rawSpans {
            let original = source.substring(with: span.range)
            if let last = merged.last,
               NSMaxRange(last.range) == span.range.location,
               !last.reading.isEmpty {
                if isProlongedSoundMarkOnly(original) {
                    merged[merged.count - 1] = (
                        NSUnionRange(last.range, span.range),
                        last.original + original,
                        lengthenTrailingVowel(last.reading)
                    )
                    continue
                }
                if isSmallKanaOnly(original), !span.reading.isEmpty {
                    merged[merged.count - 1] = (
                        NSUnionRange(last.range, span.range),
                        last.original + original,
                        last.reading + span.reading
                    )
                    continue
                }
                if last.original.hasSuffix("ー"),
                   let firstChar = original.first, (firstChar == "っ" || firstChar == "ッ"),
                   !span.reading.isEmpty {
                    merged[merged.count - 1] = (
                        NSUnionRange(last.range, span.range),
                        last.original + original,
                        last.reading + span.reading
                    )
                    continue
                }
            }
            let reading = isProlongedSoundMarkOnly(original) ? "" : span.reading
            merged.append((span.range, original, reading))
        }

        // 2. Apply contextual Japanese reading corrections (particles & high-frequency misreadings).
        let naniFollowingTokens: Set<String> = [
            "も", "が", "を", "に", "へ", "より", "から", "まで", "しか", "さえ", "こそ", "か", "一", "ひとつ"
        ]
        var normalized: [(range: NSRange, original: String, reading: String)] = merged.enumerated().map { index, item in
            guard !item.reading.isEmpty else { return item }
            var reading = item.reading
            switch item.original {
            case "を":
                reading = "o"
            case "は":
                if isParticleContext(at: index, in: merged) { reading = "wa" }
            case "へ":
                if isParticleContext(at: index, in: merged) { reading = "e" }
            case "こんにちは":
                reading = "konnichiwa"
            case "こんばんは":
                reading = "konbanwa"
            case "あるいは":
                reading = "aruiwa"
            case "もしくは":
                reading = "moshikuwa"
            case "私":
                if reading == "watakushi" { reading = "watashi" }
            case "今日":
                if reading == "kon'nichi" { reading = "kyou" }
            case "明日":
                if reading == "asu" { reading = "ashita" }
            case "君":
                if reading == "kun", isPronounKimiContext(at: index, in: merged) {
                    reading = "kimi"
                }
            case "何":
                if reading == "nan" {
                    let next = index + 1 < merged.count ? merged[index + 1] : nil
                    if next == nil || next?.reading.isEmpty == true
                        || (next.map { naniFollowingTokens.contains($0.original) } == true) {
                        reading = "nani"
                    }
                }
            default:
                break
            }
            reading = normalizeJapaneseRomajiBody(reading)
            return (item.range, item.original, reading)
        }

        // 3. Resolve trailing sokuon placeholders against the normalized following token, then compose NFC.
        for index in normalized.indices {
            var reading = normalized[index].reading
            guard !reading.isEmpty else { continue }
            if reading.hasSuffix("~tsu") {
                reading.removeLast(4)
                if index + 1 < normalized.count,
                   NSMaxRange(normalized[index].range) == normalized[index + 1].range.location {
                    let next = normalized[index + 1].reading
                    if next.hasPrefix("ch") {
                        reading.append("t")
                    } else if let consonant = next.first, "bcdfghjkpstz".contains(consonant) {
                        reading.append(consonant)
                    }
                }
            }
            reading = reading
                .replacingOccurrences(of: "~", with: "")
                .replacingOccurrences(of: "n'n", with: "nn")
                .precomposedStringWithCanonicalMapping
            normalized[index].reading = reading
        }

        return normalized.map { ($0.range, $0.reading) }
    }

    private static let clauseBreakingScalars: Set<UnicodeScalar> = Set(
        "、。，．！？…!?,.:;「『（([【〈《—–―-\n\r".unicodeScalars
    )

    private static func isParticleContext(
        at index: Int,
        in spans: [(range: NSRange, original: String, reading: String)]
    ) -> Bool {
        var cursor = index - 1
        while cursor >= 0 {
            let previous = spans[cursor].original
            let trimmed = previous.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                cursor -= 1
                continue
            }
            if let lastChar = trimmed.last, lastChar == "っ" || lastChar == "ッ" {
                return false
            }
            if let lastScalar = trimmed.unicodeScalars.last, clauseBreakingScalars.contains(lastScalar) {
                return false
            }
            return true
        }
        return false
    }

    private static func isPronounKimiContext(
        at index: Int,
        in spans: [(range: NSRange, original: String, reading: String)]
    ) -> Bool {
        guard index > 0 else { return true }
        let previous = spans[index - 1].original
        guard let lastScalar = previous.unicodeScalars.last else { return true }
        if CharacterSet.whitespacesAndNewlines.contains(lastScalar)
            || CharacterSet.punctuationCharacters.contains(lastScalar) {
            return true
        }
        // Hiragana immediately before 君 is normally a particle or conjunction, never a family name suffix.
        return (0x3041...0x3096).contains(lastScalar.value)
    }

    private static let japaneseDigraphReplacements: [(String, String)] = [
        ("vu~yu", "vyu"), ("vu~a", "va"), ("vu~i", "vi"), ("vu~e", "ve"), ("vu~o", "vo"),
        ("fu~yu", "fyu"), ("fu~a", "fa"), ("fu~i", "fi"), ("fu~e", "fe"), ("fu~o", "fo"),
        ("tsu~a", "tsa"), ("tsu~i", "tsi"), ("tsu~e", "tse"), ("tsu~o", "tso"),
        ("shi~e", "she"), ("chi~e", "che"), ("ji~e", "je"),
        ("shi~ya", "sha"), ("shi~yu", "shu"), ("shi~yo", "sho"),
        ("chi~ya", "cha"), ("chi~yu", "chu"), ("chi~yo", "cho"),
        ("ji~ya", "ja"), ("ji~yu", "ju"), ("ji~yo", "jo"),
        ("te~yu", "tyu"), ("de~yu", "dyu"), ("te~i", "ti"), ("de~i", "di"),
        ("to~u", "tu"), ("do~u", "du"),
        ("ku~a", "kwa"), ("ku~i", "kwi"), ("ku~e", "kwe"), ("ku~o", "kwo"), ("gu~a", "gwa"),
        ("u~a", "wa"), ("u~i", "wi"), ("u~e", "we"), ("u~o", "wo"),
        ("i~e", "ye"),
        ("ki~ya", "kya"), ("ki~yu", "kyu"), ("ki~yo", "kyo"),
        ("gi~ya", "gya"), ("gi~yu", "gyu"), ("gi~yo", "gyo"),
        ("ni~ya", "nya"), ("ni~yu", "nyu"), ("ni~yo", "nyo"),
        ("hi~ya", "hya"), ("hi~yu", "hyu"), ("hi~yo", "hyo"),
        ("bi~ya", "bya"), ("bi~yu", "byu"), ("bi~yo", "byo"),
        ("pi~ya", "pya"), ("pi~yu", "pyu"), ("pi~yo", "pyo"),
        ("mi~ya", "mya"), ("mi~yu", "myu"), ("mi~yo", "myo"),
        ("ri~ya", "rya"), ("ri~yu", "ryu"), ("ri~yo", "ryo"),
    ]

    private static func normalizeJapaneseRomajiBody(_ raw: String) -> String {
        var result = raw.decomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "dz", with: "z", options: .literal)
            .replacingOccurrences(of: "dj", with: "j", options: .literal)
        for (pattern, replacement) in japaneseDigraphReplacements {
            result = result.replacingOccurrences(of: pattern, with: replacement, options: .literal)
        }
        // Resolve internal ~tsu occurrences before any following consonant within the same token.
        while let range = result.range(of: "~tsu"), range.upperBound < result.endIndex {
            let tail = result[range.upperBound...]
            let doubled: String
            if tail.hasPrefix("ch") {
                doubled = "t"
            } else if let consonant = tail.first, "bcdfghjkpstz".contains(consonant) {
                doubled = String(consonant)
            } else {
                doubled = ""
            }
            result.replaceSubrange(range, with: doubled)
        }
        return result
    }

    /// Join only adjacent inflections, retaining both timing streams across the boundary.
    private static func groupJapaneseEndings(_ parts: [Self]) -> [Self] {
        var result: [Self] = []
        for part in parts {
            guard let stem = result.last, !stem.reading.isEmpty, !part.reading.isEmpty,
                  joins(stem: stem.original, ending: part.original, endingReading: part.reading) else {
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

    private static func joins(stem: String, ending: String, endingReading: String) -> Bool {
        guard let last = stem.last else { return false }
        let startsWithKanji = stem.unicodeScalars.first?.properties.isIdeographic == true
        switch ending {
        case "と":
            return last == "っ" || last == "ッ"
        case "は":
            return (last == "っ" || last == "ッ") && endingReading == "ha"
        case "て", "た", "てる", "てた", "たり", "たら":
            if last == "っ" || last == "ッ" { return true }
            if ["見", "来", "い", "し", "き", "み", "くれ", "あげ", "でき", "たべ", "まし"].contains(stem) {
                return true
            }
            if (ending == "た" || ending == "て"), stem.count > 1, stem.hasSuffix("て") || stem.hasSuffix("で") {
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
