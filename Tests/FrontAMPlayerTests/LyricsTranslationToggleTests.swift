import Foundation
import SwiftUI
import Testing
import UIKit
@testable import FrontAMPlayer

@Observable @MainActor
private final class LiveToggleState {
    var showsTranslation = false
    var activeID: Int? = 7
}

@MainActor
struct LyricsTranslationToggleTests {
    @Test("hasTranslation ignores empty and whitespace-only translations")
    func hasTranslationTrimsWhitespace() {
        let empty = PlayerLyrics(lines: [
            PlayerLyricLine(id: 0, time: 0, text: "Hello", translation: ""),
            PlayerLyricLine(id: 1, time: 2, text: "World", translation: "   \n\t ")
        ])
        #expect(empty.hasTranslation == false)

        let translated = PlayerLyrics(lines: [
            PlayerLyricLine(id: 0, time: 0, text: "Hello", translation: "你好")
        ])
        #expect(translated.hasTranslation == true)
    }

    @Test("Unsupported lyrics keep pronunciation disabled above translation toggle")
    func menuStructureMatchesReference() throws {
        var toggleCount = 0

        let hiddenMenu = LyricsOptionsMenuFactory.makeMenu(showsTranslation: false) {
            toggleCount += 1
        }
        #expect(hiddenMenu.children.count == 2)
        let hiddenPronunciation = try #require(hiddenMenu.children[0] as? UIAction)
        let hiddenTranslation = try #require(hiddenMenu.children[1] as? UIAction)
        #expect(hiddenPronunciation.title == playerText("显示发音"))
        #expect(hiddenPronunciation.attributes.contains(.disabled))
        #expect(hiddenTranslation.title == playerText("显示翻译"))
        #expect(!hiddenTranslation.attributes.contains(.disabled))

        let shownMenu = LyricsOptionsMenuFactory.makeMenu(showsTranslation: true) {
            toggleCount += 1
        }
        #expect(shownMenu.children.count == 2)
        let shownPronunciation = try #require(shownMenu.children[0] as? UIAction)
        let shownTranslation = try #require(shownMenu.children[1] as? UIAction)
        #expect(shownPronunciation.title == playerText("显示发音"))
        #expect(shownPronunciation.attributes.contains(.disabled))
        #expect(shownTranslation.title == playerText("隐藏翻译"))
        #expect(!shownTranslation.attributes.contains(.disabled))
        #expect(shownTranslation.image != nil)
        #expect(toggleCount == 0)
    }

    @Test("Pronunciation is independent from translation and works without a translation")
    func pronunciationMenu() throws {
        for enabled in [false, true] {
            let options = LyricOptions(language: .japanese, showsPronunciation: enabled, hasTranslation: false)
            let menu = LyricsOptionsMenuFactory.makeMenu(showsTranslation: false, options: options) {}
            let action = try #require(menu.children.first as? UIAction)
            #expect(action.title == (enabled ? playerText("隐藏发音") : playerText("显示发音")))
            #expect(!action.attributes.contains(.disabled))
            let translation = try #require(menu.children.last as? UIAction)
            #expect(translation.attributes.contains(.disabled))
        }
    }

    @Test("Readings preserve mixed text, punctuation and timing across dictionary boundaries")
    func pronunciationTokens() throws {
        for text in ["青い空が好きです", "안녕하세요 세상!", "今天一起听音乐，OK？", "臺灣的天空"] {
            let word = PlayerLyricWord(text: text, start: 1, end: 4)
            let line = PlayerLyricLine(id: 0, time: 1, text: text, words: [word])
            let language = try #require(PlayerLyrics(lines: [line]).pronunciationLanguage)
            let tokens = LyricPronunciation.tokens(for: line, language: language)
            #expect(tokens.contains { !$0.reading.isEmpty })
            #expect(tokens.map(\.original).joined() == text)
            #expect(tokens.flatMap(\.words).map(\.text).joined() == text)
            let end = try #require(tokens.last?.words.last?.end)
            #expect(abs(end - 4) < 0.0001)
        }
        #expect(LyricLanguage.detect("Hello!") == nil)
    }

    @Test("Japanese readings join verb endings without absorbing particles or punctuation")
    func japaneseInflections() {
        let cases: [(String, [String])] = [
            ("教えてくれた", ["oshiete", "kureta"]),
            ("見て、聞いて", ["mite", "kiite"]),
            ("読んだ", ["yonda"]), ("歩いて", ["aruite"]), ("見つけた", ["mitsuketa"]),
            ("写真を撮った", ["shashin", "o", "totta"]), ("駅で待って", ["eki", "de", "matte"]),
            ("きっと", ["kitto"]), ("ここで", ["koko", "de"]), ("かばんだ", ["kaban", "da"])
        ]
        for (text, expected) in cases {
            let line = PlayerLyricLine(id: 0, time: 0, text: text)
            let tokens = LyricPronunciation.tokens(for: line, language: .japanese)
            #expect(tokens.map(\.original).joined() == text)
            #expect(tokens.map(\.reading).filter { !$0.isEmpty } == expected)
        }
    }

    @Test("Chinese pronunciation omits tone marks while preserving ü in standard pinyin")
    func chinesePronunciationStripsTones() {
        let toneVowels = CharacterSet(charactersIn: "āáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜ")
        let cases: [(String, [String])] = [
            ("今天一起听音乐，OK？", ["jintian", "yiqi", "ting", "yinyue"]),
            ("绿色的女孩去旅行", ["lüse", "de", "nühai", "qu", "lüxing"]),
            ("略微有些虐心", ["lüewei", "you", "xie", "nüe", "xin"]),
            ("臺灣的天空", ["tai", "wan", "de", "tiankong"])
        ]
        for (text, expected) in cases {
            let line = PlayerLyricLine(id: 0, time: 0, text: text)
            let tokens = LyricPronunciation.tokens(for: line, language: .chinese)
            #expect(tokens.map(\.original).joined() == text)
            let readings = tokens.map(\.reading).filter { !$0.isEmpty }
            #expect(readings == expected)
            for reading in readings {
                #expect(reading.unicodeScalars.allSatisfy { !toneVowels.contains($0) && !(0x0300...0x036F).contains($0.value) })
            }
        }
    }

    @Test("Japanese katakana sokuon strips raw ICU ~tsu placeholder and joins adverbial と")
    func japaneseKatakanaSokuonRemovesRawTsuPlaceholder() {
        let cases: [(String, [String])] = [
            ("グッと", ["gutto"]),
            ("パッと", ["patto"]),
            ("ピタッと", ["pitatto"]),
            ("アッ！", ["a"]),
            ("ふっ…と", ["fu", "to"])
        ]
        for (text, expected) in cases {
            let line = PlayerLyricLine(id: 0, time: 0, text: text)
            let tokens = LyricPronunciation.tokens(for: line, language: .japanese)
            #expect(tokens.map(\.original).joined() == text)
            let readings = tokens.map(\.reading).filter { !$0.isEmpty }
            #expect(!readings.contains(where: { $0.contains("~") }))
            #expect(readings == expected)
        }
    }

    @Test("Japanese pronunciation cleans ICU artifacts, modern Hepburn spelling, and common lyric readings")
    func japanesePronunciationNormalization() {
        let cases: [(String, [String])] = [
            ("ねぇ、あぁ、まぁ", ["nee", "aa", "maa"]),
            ("ほらぁ、えぇぇ", ["horaa", "eee"]),
            ("ヴァイオリンとヴィーナス", ["vaiorin", "to", "vīnasu"]),
            ("ウィンクとウェーブとウォーター", ["winku", "to", "wēbu", "to", "wōtā"]),
            ("トゥナイトとドゥーとデュエット", ["tunaito", "to", "dū", "to", "dyuetto"]),
            ("ふぇありー、もーっと", ["fe", "arī", "mōtto"]),
            ("気づいたつづき、ちぢまるはなぢ", ["kizuita", "tsuzuki", "chijimaru", "hanaji"]),
            ("みんな、そんな、どんな、案内、残念", ["minna", "sonna", "donna", "annai", "zannen"]),
            ("恋愛、今夜", ["ren'ai", "kon'ya"]),
            ("こんにちは、こんばんは", ["konnichiwa", "konbanwa"]),
            ("あるいは、もしくは", ["aruiwa", "moshikuwa"]),
            ("は？", ["ha"]),
            ("あっは", ["ahha"]),
            ("「さよなら」は", ["sayonara", "wa"]),
            ("私とあなた", ["watashi", "to", "anata"]),
            ("グッバイ 君の運命", ["gubbai", "kimi", "no", "unmei"]),
            ("田中君", ["tanaka", "kun"]),
            ("何もない、何が、何で、何人", ["nani", "mo", "nai", "nani", "ga", "nan", "de", "nan", "nin"]),
            ("また明日ね", ["mata", "ashita", "ne"]),
            ("待ってて", ["mattete"]),
            ("ストーリー", ["sutōrī"])
        ]
        for (text, expected) in cases {
            let line = PlayerLyricLine(id: 0, time: 0, text: text)
            let tokens = LyricPronunciation.tokens(for: line, language: .japanese)
            #expect(tokens.map(\.original).joined() == text)
            let readings = tokens.map(\.reading).filter { !$0.isEmpty }
            #expect(!readings.contains(where: { $0.contains("~") }), "Unexpected ~ artifact in \(text): \(readings)")
            #expect(readings == expected, "Mismatch for \(text)")
            for reading in readings {
                #expect(reading == reading.precomposedStringWithCanonicalMapping, "Expected NFC reading for \(text)")
            }
        }
    }

    @Test("A grouped Japanese reading keeps the sung suffix timing, including a rest")
    func japaneseReadingTiming() throws {
        let words = [
            PlayerLyricWord(text: "待っ", start: 1, end: 1.6),
            PlayerLyricWord(text: "て", start: 2, end: 2.4)
        ]
        let line = PlayerLyricLine(id: 0, time: 1, text: "待って", words: words)
        let tokens = LyricPronunciation.tokens(for: line, language: .japanese)
        #expect(tokens.count == 1)
        let token = try #require(tokens.first)
        #expect(token.words == words)
        #expect(token.reading == "matte")
        #expect(token.readingWords == [
            PlayerLyricWord(text: "mat", start: 1, end: 1.6),
            PlayerLyricWord(text: "te", start: 2, end: 2.4)
        ])
    }

    @Test("Reading layout packs tightly when closed and interpolates X and Y when expanded")
    func readingRows() {
        let word = ReadingRows.Word(original: CGSize(width: 30, height: 40), reading: CGSize(width: 38, height: 20))
        let rows = ReadingRows(words: Array(repeating: word, count: 5), width: 100, gap: 2, spacing: 4)
        // Compact: 3 words (90 <= 100) on row 0, 2 words on row 1 — zero extra horizontal gaps.
        #expect(rows.positions.map(\.compactX) == [0, 30, 60, 0, 30])
        #expect(rows.positions.map(\.compactY) == [0, 0, 0, 40, 40])
        #expect(rows.compactHeight == 80)
        // Expanded: 2 words (76 <= 100) per row with reading widths.
        #expect(rows.positions.map(\.expandedX) == [0, 38, 0, 38, 0])
        #expect(rows.positions.map(\.expandedY) == [0, 0, 66, 66, 132])
        #expect(rows.expandedHeight == 194)
        #expect(rows.positions[1].x(at: 0) == 30)
        #expect(rows.positions[1].x(at: 0.5) == 34)
        #expect(rows.positions[1].x(at: 1) == 38)
        #expect(rows.positions[2].x(at: 0.5) == 30)
        #expect(rows.positions[2].y(at: 0.5) == 33)
        #expect(ReadingRows.opacity(at: 0.7) == 0)
        #expect(ReadingRows.opacity(at: 1) == 1)
    }

    @Test("Pronounced row composites into a single blurred edge-fade layer instead of per-token masks")
    func pronouncedRowCompositesIntoSingleEdgeFadeLayer() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 860))
        let line = PlayerLyricLine(id: 1, time: 0, text: "あの日の悲しみさえ")
            .addingWordTimings([("あの", 0, 0.5), ("日", 0.5, 0.8), ("の", 0.8, 1.0), ("悲しみ", 1.0, 2.0), ("さえ", 2.0, 2.5)])
        let tokens = LyricPronunciation.tokens(for: line, language: .japanese)
        let table = NativeLyricsScrollView(frame: window.bounds, style: .plain)
        window.addSubview(table)
        window.makeKeyAndVisible()
        let cell = NativeLyricCell(style: .default, reuseIdentifier: nil)
        cell.frame = CGRect(x: 0, y: 100, width: 400, height: 120)
        table.addSubview(cell)
        cell.configure(line: line, fontSize: 32, translationFontSize: 20,
                       showsTranslation: false, foreground: .white, spacing: 12,
                       focused: false, browsing: false, reducesMotion: false, increasedContrast: false,
                       initialBlurRadius: 2.0,
                       preservesMotion: false, tokens: tokens, showsReadings: true, initialReadingProgress: 1)
        cell.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let fade = LyricsViewportFade(height: 860, referenceHeight: 600, topOverlayHeight: 120, isInterfaceHidden: false)
        cell.applyEdgeFade(fade, viewportTop: 100, in: table, presentation: false)

        var edgeMasks = 0
        var blurredLayers = 0
        func walk(_ layer: CALayer) {
            if layer.mask is LyricsEdgeMaskLayer { edgeMasks += 1 }
            if (layer.filters?.count ?? 0) > 0 { blurredLayers += 1 }
            for sub in layer.sublayers ?? [] { walk(sub) }
        }
        walk(cell.layer)
        #expect(edgeMasks == 1)
        #expect(blurredLayers <= 1)
    }

    @Test("Reading changes preserve the host, words and interrupted progress with translation enabled")
    func readingTogglePreservesHost() throws {
        let line = PlayerLyricLine(id: 1, time: 0, text: "青い空", translation: "蓝天")
        let tokens = LyricPronunciation.tokens(for: line, language: .japanese)
        let cell = NativeLyricCell(style: .default, reuseIdentifier: nil)
        func configure(_ expanded: Bool, from progress: CGFloat? = nil) {
            cell.configure(line: line, fontSize: 32, translationFontSize: 20,
                           showsTranslation: true, foreground: .white, spacing: 12,
                           focused: true, browsing: false, reducesMotion: false, increasedContrast: false,
                           preservesMotion: true, tokens: tokens, showsReadings: expanded, initialReadingProgress: progress)
        }
        configure(false)
        let host = try #require(cell.contentHost)
        configure(true, from: 0)
        #expect(cell.appearance.rawReadingProgress == 0)
        #expect(cell.contentHost === host)
        configure(false, from: 1)
        #expect(cell.appearance.rawReadingProgress == 1)
        configure(true, from: 0.85)
        #expect(cell.appearance.rawReadingProgress == 0.85)
        configure(false, from: 0.8)
        #expect(cell.appearance.rawReadingProgress == 0.8)
        cell.beginReadingTransition(from: 0.8, offset: 20)
        #expect(cell.appearance.readings == tokens)
        #expect(cell.appearance.rawReadingProgress == 0.8)
        #expect(cell.appearance.rawShowsTranslation)
        cell.finishTranslationFade()
        #expect(cell.appearance.rawReadingOffset == 0)
        #expect(cell.appearance.rawReadingProgress == 0)
        #expect(cell.contentHost === host)
    }

    @Test("Auto-hide pauses while lyrics options menu counts as active touch")
    func autoHidePausesWhileTouching() {
        #expect(LyricsControlsIdle.shouldScheduleHide(
            onLyricsPage: true,
            controlsVisible: true,
            voiceOver: false,
            playerActive: true,
            touching: true,
            transitioning: false,
            isPlaying: true
        ) == false)

        #expect(LyricsControlsIdle.shouldScheduleHide(
            onLyricsPage: true,
            controlsVisible: true,
            voiceOver: false,
            playerActive: true,
            touching: false,
            transitioning: false,
            isPlaying: true
        ) == true)

        #expect(LyricsControlsIdle.shouldScheduleHide(
            onLyricsPage: true,
            controlsVisible: true,
            voiceOver: false,
            playerActive: true,
            touching: false,
            transitioning: false,
            isPlaying: true,
            autoHideEnabled: false
        ) == false)
    }

    @Test("Auto-hide policy clamps duration and preserves default")
    func autoHidePolicyDefaultsAndClamping() {
        #expect(LyricsControlsAutoHidePolicy.default == LyricsControlsAutoHidePolicy(isEnabled: true, duration: 4))
        #expect(LyricsControlsAutoHidePolicy(isEnabled: true, duration: 0).duration == 2)
        #expect(LyricsControlsAutoHidePolicy(isEnabled: true, duration: 99).duration == 15)
        #expect(LyricsControlsAutoHidePolicy(isEnabled: true, duration: 6.4).duration == 6)
        #expect(LyricsControlsAutoHidePolicy(isEnabled: true, duration: .nan).duration == 4)
        #expect(LyricsControlsIdle.duration(for: LyricsControlsAutoHidePolicy(isEnabled: true, duration: 9)) == .seconds(9))
    }

    @Test("Button matches 38pt visual diameter with 44pt minimum hit target and renders cutout image")
    func buttonGeometryAndCutoutImage() {
        #expect(NowPlayingLyricsOptionsButton.visualDiameter == 38)
        #expect(NowPlayingLyricsOptionsButton.hitDiameter == 44)

        let button = LyricsOptionsMenuButton(frame: CGRect(x: 0, y: 0, width: 38, height: 38))
        button.applyState(showsTranslation: true, visualDiameter: 38, hitDiameter: 44, controlScale: 1, animated: false)
        // Expanded hit target should accept taps just outside the 38pt visual circle.
        #expect(button.point(inside: CGPoint(x: -2, y: 19), with: nil) == true)
        #expect(button.point(inside: CGPoint(x: 40, y: 19), with: nil) == true)
        #expect(button.point(inside: CGPoint(x: -6, y: 19), with: nil) == false)

        let cutout = LyricsOptionsMenuFactory.activeCutoutCircleImage(
            diameter: 38,
            symbolName: "translate",
            symbolPointSize: 16.5,
            displayScale: 3
        )
        #expect(cutout.size == CGSize(width: 38, height: 38))

        let glassEffectView = button.subviews.compactMap { $0 as? UIVisualEffectView }.first
        #expect(glassEffectView?.overrideUserInterfaceStyle == .dark)
        button.overrideUserInterfaceStyle = .light
        #expect(glassEffectView?.overrideUserInterfaceStyle == .dark)
    }

    @Test("Toggling translation synchronously updates row heights, pins active row, and avoids newly exposed row overlap")
    func translationToggleResizesRowsAndPinsAnchorWithoutOverlap() throws {
        let lines = (0..<24).map { index in
            PlayerLyricLine(
                id: index,
                time: Double(index) * 3.0,
                text: "Original lyric line number \(index)",
                translation: "第 \(index) 行歌词中文翻译内容测试"
            )
        }
        let lyrics = PlayerLyrics(lines: lines)

        @MainActor
        final class Driver {
            var showsTranslation = true
            var activeID: Int? = 10
        }
        let driver = Driver()

        struct Harness: View {
            var lyrics: PlayerLyrics
            var showsTranslation: Bool
            var activeID: Int?
            @State private var hidden = false

            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: activeID,
                    bottomOverlayHeight: 280,
                    isActive: true,
                    isPageVisible: true,
                    isInterfaceHidden: $hidden,
                    onSeek: { _ in },
                    topOverlayHeight: 92,
                    showsTranslation: showsTranslation,
                    isPlaying: true
                )
            }
        }

        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
        let host = UIHostingController(
            rootView: Harness(lyrics: lyrics, showsTranslation: driver.showsTranslation, activeID: driver.activeID)
        )
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func pump(_ seconds: TimeInterval = 0.05) {
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            host.view.layoutIfNeeded()
        }

        func findScrollView(in root: UIView) -> NativeLyricsScrollView? {
            if let scroll = root as? NativeLyricsScrollView { return scroll }
            for sub in root.subviews {
                if let found = findScrollView(in: sub) { return found }
            }
            return nil
        }

        pump(0.06)
        let table = try #require(findScrollView(in: host.view))
        let anchorRow = 10
        let anchorBeforeHide = try #require(table.displayedCell(forRow: anchorRow))
        let heightWithTranslation = anchorBeforeHide.bounds.height
        let anchorVisualYBeforeHide = table.modelTop(of: anchorBeforeHide) + anchorBeforeHide.transform.ty - table.contentOffset.y

        var preHideVisualY: [Int: CGFloat] = [:]
        for cell in table.visibleRows {
            if let row = table.indexPath(for: cell)?.row {
                preHideVisualY[row] = table.modelTop(of: cell) + cell.transform.ty - table.contentOffset.y
            }
        }
        let maxPreHideRow = try #require(preHideVisualY.keys.max())

        // 1. Hide translations (animated).
        driver.showsTranslation = false
        host.rootView = Harness(lyrics: lyrics, showsTranslation: false, activeID: driver.activeID)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let anchorAfterHide = try #require(table.displayedCell(forRow: anchorRow))
        let heightWithoutTranslation = anchorAfterHide.bounds.height
        // Row height must shrink synchronously on frame 0 so rows don't retain stale gaps.
        #expect(heightWithTranslation > heightWithoutTranslation + 16)

        // Anchor line stays pinned at the exact same screen Y.
        let anchorVisualYAfterHide = table.modelTop(of: anchorAfterHide) + anchorAfterHide.transform.ty - table.contentOffset.y
        #expect(abs(anchorVisualYAfterHide - anchorVisualYBeforeHide) <= 1.0)

        // Previously visible rows start at their pre-hide visual Y via pendingStartTransforms, and newly exposed rows
        // below maxPreHideRow must start strictly below it instead of teleporting on top of existing rows.
        func startingVisualY(for cell: NativeLyricCell) -> CGFloat {
            let ty = table.pendingStartTransforms[ObjectIdentifier(cell)]?.ty ?? cell.transform.ty
            return table.modelTop(of: cell) + ty - table.contentOffset.y
        }

        let sortedAfterHide: [(row: Int, visualY: CGFloat, height: CGFloat, cell: NativeLyricCell)] = table.visibleRows
            .compactMap { cell in
                guard let row = table.indexPath(for: cell)?.row else { return nil }
                return (row, startingVisualY(for: cell), cell.bounds.height, cell)
            }
            .sorted { $0.row < $1.row }

        for entry in sortedAfterHide {
            if let oldY = preHideVisualY[entry.row] {
                #expect(abs(entry.visualY - oldY) <= 1.5)
                if !entry.cell.isContentHidden {
                    #expect(entry.cell.appearance.isFadingOutTranslation == true)
                    #expect(entry.cell.appearance.translationOpacityMultiplier == 1.0)
                }
            }
        }
        for pair in zip(sortedAfterHide, sortedAfterHide.dropFirst()) {
            #expect(pair.1.visualY >= pair.0.visualY + pair.0.height - 2.0,
                    "Row \(pair.1.row) (\(pair.1.visualY)) must not overlap row \(pair.0.row) (\(pair.0.visualY))")
        }
        if let maxVisibleAfterHide = sortedAfterHide.last?.row, maxVisibleAfterHide > maxPreHideRow {
            #expect(table.isRowTransitionAnimating == true)
        }

        // Let the hide spring and fade-out settle.
        pump(0.55)
        for cell in table.visibleRows {
            #expect(cell.appearance.isFadingOutTranslation == false)
            #expect(cell.transform == .identity)
        }

        // 2. Show translations again (animated).
        let anchorBeforeShow = try #require(table.displayedCell(forRow: anchorRow))
        let anchorVisualYBeforeShow = table.modelTop(of: anchorBeforeShow) - table.contentOffset.y

        host.rootView = Harness(lyrics: lyrics, showsTranslation: true, activeID: driver.activeID)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let anchorAfterShow = try #require(table.displayedCell(forRow: anchorRow))
        // Row height must expand synchronously on frame 0, while translation opacity starts at 0 (no instant pop).
        #expect(abs(anchorAfterShow.bounds.height - heightWithTranslation) <= 1.5)
        #expect(anchorAfterShow.appearance.translationOpacityMultiplier == 0)
        let anchorVisualYAfterShow = table.modelTop(of: anchorAfterShow) + anchorAfterShow.transform.ty - table.contentOffset.y
        #expect(abs(anchorVisualYAfterShow - anchorVisualYBeforeShow) <= 1.0)

        // Advance active line mid-spring to verify smooth handoff without crashing or orphaned state.
        pump(0.08)
        host.rootView = Harness(lyrics: lyrics, showsTranslation: true, activeID: 11)
        pump(0.05)
        #expect(!table.isRunningTranslationSpring)
        #expect(table.translationOpacityMotion == nil)
        pump(0.5)

        let settledRow11 = try #require(table.displayedCell(forRow: 11))
        #expect(settledRow11.appearance.focused == true)
        #expect(settledRow11.appearance.translationOpacityMultiplier == 1.0)
        #expect(settledRow11.transform == .identity)

        // Every subsequent row scrolled/advanced into view after showing translations must also have full translation opacity (never stuck at 0).
        for nextID in 12..<20 {
            host.rootView = Harness(lyrics: lyrics, showsTranslation: true, activeID: nextID)
            pump(0.12)
            for cell in table.subviews.compactMap({ $0 as? NativeLyricCell }) where table.indexPath(for: cell) != nil {
                #expect(cell.appearance.translationOpacityMultiplier == 1.0,
                        "Row \(table.indexPath(for: cell)?.row ?? -1) must not retain stuck 0 translation opacity")
                #expect(cell.appearance.isFadingOutTranslation == false)
            }
        }
    }

    @Test("Toggling translation mid-line-change still drives the incoming active line to focusTop")
    func midLineChangeTranslationToggleReachesFocusTop() async throws {
        let lines = (0..<16).map { index in
            PlayerLyricLine(
                id: index,
                time: Double(index) * 3.0,
                text: "Lyric line \(index) with enough words",
                translation: "第 \(index) 句歌词的中文翻译文本"
            )
        }
        let lyrics = PlayerLyrics(lines: lines)

        struct Harness: View {
            var lyrics: PlayerLyrics
            var showsTranslation: Bool
            var activeID: Int?
            var hasSeparateControls = false
            @State private var hidden = false

            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: activeID,
                    bottomOverlayHeight: hasSeparateControls ? 40 : 240,
                    isActive: true,
                    isPageVisible: true,
                    isInterfaceHidden: $hidden,
                    onSeek: { _ in },
                    topOverlayHeight: hasSeparateControls ? 0 : 92,
                    showsTranslation: showsTranslation,
                    isPlaying: true
                )
                .environment(
                    \.nowPlayingLayout,
                    hasSeparateControls
                        ? ReferenceNowPlayingLayout(columnWidth: 500, height: 778)
                        : ReferenceNowPlayingLayout(contentSize: CGSize(width: 402, height: 778))
                )
            }
        }

        func findScrollView(in root: UIView) -> NativeLyricsScrollView? {
            if let scroll = root as? NativeLyricsScrollView { return scroll }
            for sub in root.subviews {
                if let found = findScrollView(in: sub) { return found }
            }
            return nil
        }

        for separateControls in [false, true] {
            let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
            let host = UIHostingController(
                rootView: Harness(
                    lyrics: lyrics,
                    showsTranslation: true,
                    activeID: 6,
                    hasSeparateControls: separateControls
                )
            )
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .seconds(0.06))
            host.view.layoutIfNeeded()

            let table = try #require(findScrollView(in: host.view))

            // Start advancing from line 6 -> line 7.
            host.rootView = Harness(
                lyrics: lyrics,
                showsTranslation: true,
                activeID: 7,
                hasSeparateControls: separateControls
            )
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            // Step ~120ms into the line-change spring so rows 6, 7, 8 are moving upward at high velocity.
            try await Task.sleep(for: .seconds(0.120))

            let incoming = try #require(table.displayedCell(forRow: 7))
            let destinationY = table.modelTop(of: incoming) - table.contentOffset.y
            #expect(table.isRowTransitionAnimating)
            #expect(!table.isRunningTranslationSpring)

            // Toggle translation OFF right in the middle of the line-change animation.
            host.rootView = Harness(
                lyrics: lyrics,
                showsTranslation: false,
                activeID: 7,
                hasSeparateControls: separateControls
            )
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            let anchor = try #require(table.displayedCell(forRow: 7))
            let offset = table.pendingStartTransforms[ObjectIdentifier(anchor)]?.ty ?? 0
            #expect(abs(table.modelTop(of: anchor) + offset - table.contentOffset.y - destinationY) <= 1.5)
            #expect(table.isRowFocused(forRow: 7) == true)
            #expect(table.isRunningTranslationSpring)
            #expect(table.animators.values.allSatisfy { $0.initialVelocity == 0 && $0.delay == 0 })

            // Let animations settle without advancing to line 8.
            try await Task.sleep(for: .seconds(0.55))
            host.view.layoutIfNeeded()

            let row7Cell = try #require(table.displayedCell(forRow: 7))
            let expectedFocusScreenY = table.focusTop(
                forActiveID: 7,
                rowHeight: table.textHeight(of: row7Cell)
            ) + NativeLyricsScrollView.viewportOverscan
            let actualScreenY = table.modelTop(of: row7Cell) + row7Cell.transform.ty - table.contentOffset.y

            #expect(
                abs(actualScreenY - expectedFocusScreenY) <= 1.5,
                "Incoming active line 7 must reach focusTop (\(expectedFocusScreenY)) instead of stalling at \(actualScreenY) (separateControls=\(separateControls))"
            )

            // Now reproduce the exact second-half video scenario using natural @Observable SwiftUI invalidation
            // (no manual host.view.layoutIfNeeded(), matching tapping a UIMenu action during live playback).
            let live = LiveToggleState()
            struct LiveHarness: View {
                var lyrics: PlayerLyrics
                var live: LiveToggleState
                var hasSeparateControls: Bool
                @State private var hidden = false
                var body: some View {
                    AppleMusicLocalLyricsView(
                        lyrics: lyrics,
                        activeID: live.activeID,
                        bottomOverlayHeight: hasSeparateControls ? 40 : 240,
                        isActive: true,
                        isPageVisible: true,
                        isInterfaceHidden: $hidden,
                        onSeek: { _ in },
                        topOverlayHeight: hasSeparateControls ? 0 : 92,
                        showsTranslation: live.showsTranslation,
                        isPlaying: true
                    )
                    .environment(
                        \.nowPlayingLayout,
                        hasSeparateControls
                            ? ReferenceNowPlayingLayout(columnWidth: 500, height: 778)
                            : ReferenceNowPlayingLayout(contentSize: CGSize(width: 402, height: 778))
                    )
                }
            }
            let liveWindow = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
            let liveHost = UIHostingController(
                rootView: LiveHarness(lyrics: lyrics, live: live, hasSeparateControls: separateControls)
            )
            liveWindow.rootViewController = liveHost
            liveWindow.makeKeyAndVisible()
            try await Task.sleep(for: .seconds(0.08))
            let liveTable = try #require(findScrollView(in: liveHost.view))

            func sampleLiveY(_ row: Int) -> CGFloat {
                guard let cell = liveTable.displayedCell(forRow: row) else { return -999 }
                let minY = (cell.isMoving ? cell.layer.presentation()?.frame.minY : nil) ?? cell.frame.minY
                return minY - liveTable.contentOffset.y
            }

            // Advance 7 -> 8 via @Observable (natural RunLoop cycle, no manual layoutIfNeeded)
            live.activeID = 8
            var r6Trajectory: [CGFloat] = []
            var r7Trajectory: [CGFloat] = []
            for _ in 0..<13 {
                try await Task.sleep(for: .seconds(0.0085))
                r6Trajectory.append(sampleLiveY(6))
                r7Trajectory.append(sampleLiveY(7))
            }

            // Toggle translation ON mid-flight via @Observable (natural RunLoop cycle, no manual layoutIfNeeded!)
            live.showsTranslation = true
            for _ in 0..<16 {
                try await Task.sleep(for: .seconds(0.0085))
                r6Trajectory.append(sampleLiveY(6))
                r7Trajectory.append(sampleLiveY(7))
            }

            for pair in zip(r6Trajectory, r6Trajectory.dropFirst()) where pair.0 > -500 && pair.1 > -500 {
                #expect(
                    pair.1 <= pair.0 + 0.5,
                    "Outgoing row 6 must move monotonically upward across false->true toggle without snapping back (\(pair.0) -> \(pair.1))"
                )
            }
            for pair in zip(r7Trajectory, r7Trajectory.dropFirst()) where pair.0 > -500 && pair.1 > -500 {
                #expect(
                    pair.1 <= pair.0 + 0.5,
                    "Outgoing row 7 must move monotonically upward across false->true toggle without snapping back (\(pair.0) -> \(pair.1))"
                )
            }

            try await Task.sleep(for: .seconds(0.55))
            liveHost.view.layoutIfNeeded()
            let settledRow8 = try #require(liveTable.displayedCell(forRow: 8))
            let expectedRow8Y = liveTable.focusTop(
                forActiveID: 8,
                rowHeight: liveTable.textHeight(of: settledRow8)
            ) + NativeLyricsScrollView.viewportOverscan
            let actualRow8Y = liveTable.modelTop(of: settledRow8) + settledRow8.transform.ty - liveTable.contentOffset.y
            #expect(abs(actualRow8Y - expectedRow8Y) <= 1.5)

            live.activeID = 9
            live.showsTranslation = false
            try await Task.sleep(for: .seconds(0.07))
            #expect(liveTable.isRowFocused(forRow: 9) == true)
            #expect(liveTable.isRunningTranslationSpring)
            #expect(liveTable.animators.values.allSatisfy { $0.delay == 0 && $0.initialVelocity == 0 })

            live.showsTranslation = true
            try await Task.sleep(for: .seconds(0.6))
            let restored = try #require(liveTable.displayedCell(forRow: 9))
            #expect(restored.appearance.rawShowsTranslation)
            #expect(restored.appearance.translationOpacityMultiplier == 1)
            #expect(!restored.appearance.isFadingOutTranslation)
            for _ in 0..<50 where liveTable.isRowTransitionAnimating {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(!liveTable.isRowTransitionAnimating)
            #expect(restored.transform == .identity)

            liveTable.scrollViewWillBeginDragging(liveTable)
            liveTable.contentOffset.y += 50
            let browsingY = try #require(liveTable.presentationViewportTop(forRow: 9))
            live.showsTranslation = false
            try await Task.sleep(for: .seconds(0.6))
            let afterToggleY = try #require(liveTable.presentationViewportTop(forRow: 9))
            #expect(liveTable.browsing)
            #expect(abs(afterToggleY - browsingY) <= 1.5)

            liveWindow.isHidden = true
            window.isHidden = true
        }
    }

    private func makeLyricsPlayer(lineCount: Int = 12) -> (PlayerState, PlayerServices) {
        final class StubSource: PlayerPlaybackSource {
            let track = PlayerTrack(
                id: "t1",
                title: "Song",
                artists: "Artist",
                albumTitle: "Album",
                coverURL: nil,
                duration: 200
            )
            var tracks: [PlayerTrack] { [track] }
            var currentTrack: PlayerTrack? { track }
            var currentQueueIndex: Int { 0 }
            var isPlaying = true
            var isLoading: Bool { false }
            var issue: String? { nil }
            var duration: Double { 200 }
            var progress: Double { 30 }
            var isCrossfadeEnabled: Bool { false }
            var crossfadeAccessibilityLabel: String { "AutoMix 智能衔接" }
            var isShuffled: Bool { false }
            var repeatMode: PlayerRepeatMode { .off }
            var canPlayNext: Bool { false }
            var canPlayPrevious: Bool { false }
            var canAutomaticallyContinue: Bool { false }
            var isAutomaticContinuationEnabled: Bool { false }
            var automaticContinuationDescription: String { "" }
            var automaticContinuationStartID: UUID? { nil }
            var autoplaySubtitle: String { "将继续播放类似音乐" }
            var previousInOrder: PlayerAdjacentTrack? { nil }
            var nextInOrder: PlayerAdjacentTrack? { nil }
            var upcoming: [PlayerAdjacentTrack] { [] }
            var upcomingQueueVersion: PlayerQueueVersion { PlayerQueueVersion(revision: 1, index: 0, repeatMode: .off) }
            var upcomingQueueEntries: [PlayerQueueEntry] { [] }
            func togglePlayback() {}
            func seek(to value: Double) {}
            func next() {}
            func previous() {}
            func skip(toQueueIndex index: Int) {}
            func playFromQueue(at index: Int) {}
            func enqueue(_ track: PlayerTrack, next: Bool) {}
            func toggleShuffle() {}
            func cycleRepeatMode() {}
            func toggleCrossfade() {}
            func toggleAutomaticContinuation() {}
            func moveUpcomingQueueItems(fromOffsets source: IndexSet, toOffset destination: Int) {}
            func removeFromQueue(at index: Int) {}
        }

        let state = PlayerState(source: StubSource())
        let actions = PlayerActions(
            isFavorite: { _ in false },
            toggleFavorite: { _ in },
            addToPlaylist: { _ in },
            openAlbum: { _ in },
            openArtist: { _ in }
        )
        let services = PlayerServices(
            actions: actions,
            lyrics: PlayerLyricsSource(load: { _ in
                PlayerLyrics(lines: (0..<lineCount).map {
                    PlayerLyricLine(id: $0, time: Double($0) * 4, text: "Line \($0)", translation: "翻译 \($0)")
                })
            }),
            artwork: PlayerArtworkProvider(cached: { _ in nil }, load: { _ in UIImage() })
        )

        return (state, services)
    }

    @Test("Lyrics controls slide into view without clipping the options button")
    func controlsSlideBackIntoView() throws {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let (state, services) = makeLyricsPlayer(lineCount: 80)
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 874)) as! UIWindow
        let host = UIHostingController(rootView:
            FullScreenPlayerView(player: state, services: services, initialPage: .lyrics)
                .environment(\.scenePhase, .active)
                .frame(width: 402, height: 874)
        )
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        host.view.layoutIfNeeded()
        func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
            if let match = view as? T { return match }
            for child in view.subviews {
                if let match = find(type, in: child) { return match }
            }
            return nil
        }
        func waitUntil(_ condition: () -> Bool) -> Bool {
            let deadline = CACurrentMediaTime() + 2
            repeat {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                if condition() { return true }
            } while CACurrentMediaTime() < deadline
            return false
        }
        let table = try #require(find(NativeLyricsScrollView.self, in: host.view))
        let slider = try #require(find(NowPlayingScrubbingSlider.self, in: host.view))
        func screenY() -> CGFloat? {
            guard let layer = slider.layer.presentation(), let root = window.layer.presentation() else { return nil }
            return layer.convert(CGPoint.zero, to: root).y
        }
        let options = try #require(find(LyricsOptionsMenuButton.self, in: host.view))
        let shown = try #require(screenY())
        table.input?.isInterfaceHidden = true
        try #require(waitUntil { (screenY() ?? 0) > shown + 100 })
        try #require(waitUntil {
            guard let y = screenY() else { return false }
            return abs(y - slider.convert(CGPoint.zero, to: window).y) < 2
        })
        let hidden = try #require(screenY())
        table.input?.onInterfaceInteraction?()
        var positions = Set<Int>()
        var buttonPositions = Set<Int>()
        var clippedBy: CGFloat = 0
        try #require(waitUntil {
            guard let y = screenY() else { return false }
            if y > shown + 5 && y < hidden - 5 {
                positions.insert(Int(y))
                if let button = options.layer.presentation(), let root = window.layer.presentation() {
                    buttonPositions.insert(Int(button.convert(CGPoint.zero, to: root).y))
                    var ancestor = button.superlayer
                    while let layer = ancestor {
                        if layer.masksToBounds {
                            let frame = button.convert(button.bounds, to: layer)
                            clippedBy = max(clippedBy, frame.maxY - layer.bounds.maxY)
                        }
                        ancestor = layer.superlayer
                    }
                }
            }
            return abs(y - shown) < 2
        })
        #expect(positions.count >= 3)
        #expect(buttonPositions.count >= 3)
        #expect(clippedBy <= 0.5)
    }

    @Test("Portrait translation button remains hit-testable across standard and tall Pro Max screens")
    func portraitButtonHitTestableOnStandardAndTallScreens() throws {
        let (state, services) = makeLyricsPlayer()
        func findOptionsButton(in root: UIView) -> LyricsOptionsMenuButton? {
            if let button = root as? LyricsOptionsMenuButton { return button }
            for sub in root.subviews {
                if let found = findOptionsButton(in: sub) { return found }
            }
            return nil
        }

        for size in [CGSize(width: 402, height: 874), CGSize(width: 440, height: 956)] {
            let window = (UIWindow.self as UIView.Type).init(frame: CGRect(origin: .zero, size: size)) as! UIWindow
            let host = UIHostingController(
                rootView: FullScreenPlayerView(player: state, services: services, initialPage: .lyrics)
            )
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            host.view.layoutIfNeeded()

            let button = try #require(findOptionsButton(in: host.view), "Expected options button for size \(size)")
            let centerInHost = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: host.view)
            let topEdgeInHost = button.convert(CGPoint(x: button.bounds.midX, y: -2), to: host.view)

            #expect(host.view.hitTest(centerInHost, with: nil) === button,
                    "Center tap must hit LyricsOptionsMenuButton on \(size)")
            #expect(host.view.hitTest(topEdgeInHost, with: nil) === button,
                    "Expanded upper hit target must hit LyricsOptionsMenuButton on \(size)")
            window.isHidden = true
        }
    }

    @Test("Previous row translation stays locked in phase with cell displacement during pronunciation toggle")
    func previousRowTranslationStaysLockedDuringPronunciationToggle() throws {
        struct Harness: View {
            let lyrics: PlayerLyrics
            let pronunciation: LyricLanguage?
            let activeID: Int
            @State private var isHidden = false

            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: activeID,
                    bottomOverlayHeight: 160,
                    isActive: true,
                    isPageVisible: true,
                    isInterfaceHidden: $isHidden,
                    onSeek: { _ in },
                    topOverlayHeight: 80,
                    showsTranslation: true
                )
                .environment(\.lyricOptions, LyricOptions(
                    language: .japanese,
                    showsPronunciation: pronunciation != nil,
                    hasTranslation: true
                ))
            }
        }

        let lyrics = PlayerLyrics(lines: (0..<12).map {
            PlayerLyricLine(id: $0, time: Double($0) * 4, text: "忘れた物を取りに帰るように", translation: "就像取回遗忘的东西一样")
        })
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 874)) as! UIWindow
        let host = UIHostingController(rootView: Harness(lyrics: lyrics, pronunciation: nil, activeID: 5))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func pump(_ seconds: TimeInterval = 0.05) {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            host.view.layoutIfNeeded()
        }
        func findTable(in root: UIView) -> NativeLyricsScrollView? {
            if let table = root as? NativeLyricsScrollView { return table }
            for sub in root.subviews {
                if let found = findTable(in: sub) { return found }
            }
            return nil
        }

        pump(0.1)
        let table = try #require(findTable(in: host.view))
        let prevBefore = try #require(table.displayedCell(forRow: 4))
        let prevBottomBefore = table.modelTop(of: prevBefore) + prevBefore.bounds.height - table.contentOffset.y

        host.rootView = Harness(lyrics: lyrics, pronunciation: .japanese, activeID: 5)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        #expect(table.animators.isEmpty)
        let motion = try #require(table.translationOpacityMotion)
        let prev = try #require(table.displayedCell(forRow: 4))
        let expectedOffset = motion.readingOffsets[ObjectIdentifier(prev)] ?? 0
        let expectedTy = motion.readingDisplacements[ObjectIdentifier(prev)] ?? 0
        #expect(expectedOffset < -10)
        #expect(expectedTy > 10)
        #expect(abs(expectedTy + expectedOffset) <= 1.5)

        for dt in [0.02, 0.06, 0.14, 0.28] {
            table.stepTranslationOpacityMotion(now: motion.startTime + dt)
            let translationBottom = table.modelTop(of: prev) + prev.bounds.height + prev.transform.ty
                + prev.appearance.rawReadingOffset - table.contentOffset.y
            #expect(abs(translationBottom - prevBottomBefore) <= 1.5)
        }
    }

    @Test("Hiding pronunciation extrapolates newly exposed top and bottom rows without overlap")
    func hidingPronunciationExtrapolatesNewlyExposedRowsWithoutOverlap() throws {
        struct Harness: View {
            let lyrics: PlayerLyrics
            let pronunciation: LyricLanguage?
            let activeID: Int
            @State private var isHidden = false

            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: activeID,
                    bottomOverlayHeight: 180,
                    isActive: true,
                    isPageVisible: true,
                    isInterfaceHidden: $isHidden,
                    onSeek: { _ in },
                    topOverlayHeight: 80,
                    showsTranslation: true
                )
                .environment(\.lyricOptions, LyricOptions(
                    language: .japanese,
                    showsPronunciation: pronunciation != nil,
                    hasTranslation: true
                ))
            }
        }

        let lyrics = PlayerLyrics(lines: (0..<22).map { index in
            PlayerLyricLine(
                id: index,
                time: Double(index) * 4,
                text: "忘れた物を取りに帰るように青い空を見上げて",
                translation: "第 \(index) 行：就像取回遗忘的东西一样仰望蓝天"
            )
        })
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 874)) as! UIWindow
        let host = UIHostingController(rootView: Harness(lyrics: lyrics, pronunciation: .japanese, activeID: 10))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func pump(_ seconds: TimeInterval = 0.06) {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            host.view.layoutIfNeeded()
        }
        func findTable(in root: UIView) -> NativeLyricsScrollView? {
            if let table = root as? NativeLyricsScrollView { return table }
            for sub in root.subviews {
                if let found = findTable(in: sub) { return found }
            }
            return nil
        }

        pump(0.1)
        let table = try #require(findTable(in: host.view))
        let anchorBefore = try #require(table.displayedCell(forRow: 10))
        let anchorScreenYBefore = table.modelTop(of: anchorBefore) + anchorBefore.transform.ty - table.contentOffset.y

        var preHideScreenY: [Int: CGFloat] = [:]
        for cell in table.visibleRows {
            if let row = table.indexPath(for: cell)?.row {
                preHideScreenY[row] = table.modelTop(of: cell) + cell.transform.ty - table.contentOffset.y
            }
        }

        // Toggle pronunciation OFF (.japanese -> nil).
        host.rootView = Harness(lyrics: lyrics, pronunciation: nil, activeID: 10)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let anchorAfter = try #require(table.displayedCell(forRow: 10))
        let anchorScreenYAfter = table.modelTop(of: anchorAfter) + anchorAfter.transform.ty - table.contentOffset.y
        #expect(abs(anchorScreenYAfter - anchorScreenYBefore) <= 1.5)

        let sortedAfterHide: [(row: Int, visualY: CGFloat, height: CGFloat)] = table.visibleRows
            .compactMap { cell in
                guard let row = table.indexPath(for: cell)?.row else { return nil }
                let visualY = table.modelTop(of: cell) + cell.transform.ty - table.contentOffset.y
                return (row, visualY, cell.bounds.height)
            }
            .sorted { $0.row < $1.row }

        for entry in sortedAfterHide {
            if let oldY = preHideScreenY[entry.row] {
                #expect(abs(entry.visualY - oldY) <= 2.0)
            }
        }
        for pair in zip(sortedAfterHide, sortedAfterHide.dropFirst()) {
            #expect(
                pair.1.visualY >= pair.0.visualY + pair.0.height - 2.0,
                "Row \(pair.1.row) (\(pair.1.visualY)) must not overlap row \(pair.0.row) (\(pair.0.visualY) + \(pair.0.height))"
            )
        }

        if let motion = table.translationOpacityMotion {
            table.stepTranslationOpacityMotion(now: motion.startTime + 1.25)
            #expect(table.translationOpacityMotion == nil, "Overdamped reading spring should settle cleanly without lingering")
        }
        for cell in table.visibleRows {
            #expect(cell.transform == .identity)
        }
    }

    @Test("Advancing active line mid-pronunciation-spring preserves row screen-Y continuity")
    func lineAdvanceMidPronunciationSpringPreservesScreenContinuity() throws {
        struct Harness: View {
            let lyrics: PlayerLyrics
            let pronunciation: LyricLanguage?
            let activeID: Int
            @State private var isHidden = false

            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: activeID,
                    bottomOverlayHeight: 160,
                    isActive: true,
                    isPageVisible: true,
                    isInterfaceHidden: $isHidden,
                    onSeek: { _ in },
                    topOverlayHeight: 80,
                    showsTranslation: true
                )
                .environment(\.lyricOptions, LyricOptions(
                    language: .japanese,
                    showsPronunciation: pronunciation != nil,
                    hasTranslation: true
                ))
            }
        }

        let lyrics = PlayerLyrics(lines: (0..<14).map {
            PlayerLyricLine(id: $0, time: Double($0) * 4, text: "忘れた物を取りに帰るように", translation: "就像取回遗忘的东西一样")
        })
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 874)) as! UIWindow
        let host = UIHostingController(rootView: Harness(lyrics: lyrics, pronunciation: nil, activeID: 5))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func pump(_ seconds: TimeInterval = 0.06) {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            host.view.layoutIfNeeded()
        }
        func findTable(in root: UIView) -> NativeLyricsScrollView? {
            if let table = root as? NativeLyricsScrollView { return table }
            for sub in root.subviews {
                if let found = findTable(in: sub) { return found }
            }
            return nil
        }

        pump(0.1)
        let table = try #require(findTable(in: host.view))

        // Start pronunciation show spring at activeID = 5.
        host.rootView = Harness(lyrics: lyrics, pronunciation: .japanese, activeID: 5)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let motion = try #require(table.translationOpacityMotion)
        table.stepTranslationOpacityMotion(now: motion.startTime + 0.08)

        let row4Mid = try #require(table.displayedCell(forRow: 4))
        let row6Mid = try #require(table.displayedCell(forRow: 6))
        #expect(abs(row4Mid.transform.ty) > 5)
        #expect(abs(row6Mid.transform.ty) > 5)

        var midSpringScreenY: [Int: CGFloat] = [:]
        for row in [4, 5, 6] {
            let cell = try #require(table.displayedCell(forRow: row))
            midSpringScreenY[row] = table.modelTop(of: cell) + cell.transform.ty - table.contentOffset.y
        }

        // Automatically advance activeID 5 -> 6 mid-pronunciation-spring.
        host.rootView = Harness(lyrics: lyrics, pronunciation: .japanese, activeID: 6)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        #expect(table.translationOpacityMotion == nil)
        for (row, expectedScreenY) in midSpringScreenY {
            let cell = try #require(table.displayedCell(forRow: row))
            let startTy = table.pendingStartTransforms[ObjectIdentifier(cell)]?.ty ?? cell.transform.ty
            let handoffScreenY = table.modelTop(of: cell) + startTy - table.contentOffset.y
            #expect(
                abs(handoffScreenY - expectedScreenY) <= 1.5,
                "Row \(row) must start line-change handoff at \(expectedScreenY) instead of snapping to \(handoffScreenY)"
            )
        }

        pump(0.55)
        let settledRow6 = try #require(table.displayedCell(forRow: 6))
        let expectedFocusY = table.focusTop(forActiveID: 6, rowHeight: table.textHeight(of: settledRow6))
            + NativeLyricsScrollView.viewportOverscan
        let actualRow6Y = table.modelTop(of: settledRow6) + settledRow6.transform.ty - table.contentOffset.y
        #expect(settledRow6.appearance.focused == true)
        #expect(settledRow6.transform == .identity)
        #expect(abs(actualRow6Y - expectedFocusY) <= 1.5)
    }

    @Test("Seeking an upper already-sung row synchronously commits target progress before onSeek")
    func seekingUpperSungRowCommitsTargetProgressBeforeOnSeek() throws {
        let progressInteraction = NowPlayingProgressInteraction()
        let anchor = PlayerTimelineAnchor(
            baseElapsed: 18.6,
            hostTimestamp: ProcessInfo.processInfo.systemUptime,
            rate: 1,
            duration: 90
        )
        let lines = (0..<10).map { index -> PlayerLyricLine in
            let start = Double(index) * 3.0
            let text = "Timed lyric line \(index)"
            return PlayerLyricLine(
                id: index,
                time: start,
                text: text,
                words: [PlayerLyricWord(text: text, start: start, end: start + 2.0)]
            )
        }
        let lyrics = PlayerLyrics(lines: lines)

        var soughtTargets: [Double] = []
        var committedAtOnSeek: TimeInterval?
        var displayedAtOnSeek: TimeInterval?
        var awaitingAtOnSeek = false

        struct Harness: View {
            let lyrics: PlayerLyrics
            let activeID: Int
            let anchor: PlayerTimelineAnchor
            let progressInteraction: NowPlayingProgressInteraction
            let onSeek: (Double) -> Void
            @State private var isHidden = false

            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: activeID,
                    bottomOverlayHeight: 200,
                    isActive: true,
                    isPageVisible: true,
                    isInterfaceHidden: $isHidden,
                    onSeek: onSeek,
                    topOverlayHeight: 80,
                    timelineAnchor: anchor,
                    progressInteraction: progressInteraction
                )
            }
        }

        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 778)) as! UIWindow
        let host = UIHostingController(
            rootView: Harness(
                lyrics: lyrics,
                activeID: 6,
                anchor: anchor,
                progressInteraction: progressInteraction,
                onSeek: { target in
                    soughtTargets.append(target)
                    committedAtOnSeek = progressInteraction.committedSeekProgress
                    displayedAtOnSeek = progressInteraction.displayProgress(live: 18.6)
                    awaitingAtOnSeek = progressInteraction.isAwaitingCommittedSeek(live: 18.6)
                }
            )
        )
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        host.view.layoutIfNeeded()

        func findTable(in root: UIView) -> NativeLyricsScrollView? {
            if let table = root as? NativeLyricsScrollView { return table }
            for sub in root.subviews {
                if let found = findTable(in: sub) { return found }
            }
            return nil
        }

        let table = try #require(findTable(in: host.view))
        table.performSeek(row: 2)

        #expect(soughtTargets == [6.0])
        #expect(committedAtOnSeek == 6.0)
        #expect(displayedAtOnSeek == 6.0)
        #expect(awaitingAtOnSeek == true)

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let row2 = try #require(table.displayedCell(forRow: 2))
        #expect(row2.appearance.focused == true)
        #expect(row2.appearance.progressInteraction === progressInteraction)
        #expect(row2.appearance.timelineAnchor == anchor)

        // Sub-1.0s micro-seek must also stay pinned to committed target instead of flashing stale preSeekLive.
        progressInteraction.commitSeek(to: 18.0, preSeekLive: 18.6)
        #expect(progressInteraction.isAwaitingCommittedSeek(live: 18.6) == true)
        #expect(progressInteraction.displayProgress(live: 18.6) == 18.0)
        #expect(progressInteraction.isAwaitingCommittedSeek(live: 18.05) == false)
        #expect(progressInteraction.displayProgress(live: 18.05) == 18.05)
        // Once latched as caught up, advancing back past 18.6 must follow live rather than snapping back to 18.0.
        #expect(progressInteraction.displayProgress(live: 18.65) == 18.65)
    }

    @Test("UIKit-prepared cells with stale expanded or mid-transition reading state collapse cleanly on display")
    func stalePreparedCellsCollapsePronunciationOnDisplay() throws {
        struct Harness: View {
            let lyrics: PlayerLyrics
            let pronunciation: LyricLanguage?
            let activeID: Int
            @State private var isHidden = false

            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: activeID,
                    bottomOverlayHeight: 160,
                    isActive: true,
                    isPageVisible: true,
                    isInterfaceHidden: $isHidden,
                    onSeek: { _ in },
                    topOverlayHeight: 80,
                    showsTranslation: false
                )
                .environment(\.lyricOptions, LyricOptions(
                    language: .japanese,
                    showsPronunciation: pronunciation != nil,
                    hasTranslation: false
                ))
            }
        }

        let lyrics = PlayerLyrics(lines: (0..<28).map { index in
            PlayerLyricLine(
                id: index,
                time: Double(index) * 3,
                text: "忘れた物を取りに帰るように青い空を見上げて \(index)"
            )
        })
        let window = (UIWindow.self as UIView.Type).init(frame: CGRect(x: 0, y: 0, width: 402, height: 874)) as! UIWindow
        let host = UIHostingController(rootView: Harness(lyrics: lyrics, pronunciation: .japanese, activeID: 12))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func pump(_ seconds: TimeInterval = 0.06) {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            host.view.layoutIfNeeded()
        }
        func findTable(in root: UIView) -> NativeLyricsScrollView? {
            if let table = root as? NativeLyricsScrollView { return table }
            for sub in root.subviews {
                if let found = findTable(in: sub) { return found }
            }
            return nil
        }

        pump(0.1)
        let table = try #require(findTable(in: host.view))

        // Simulate a cell UIKit prepared before pronunciation was hidden (still expanded at progress 1).
        let staleExpandedCell = NativeLyricCell(style: .default, reuseIdentifier: NativeLyricCell.reuseIdentifier)
        table.configure(staleExpandedCell, at: 20)
        #expect(staleExpandedCell.appearance.rawShowsReadings == true)
        #expect(staleExpandedCell.appearance.rawReadingProgress == 1)

        // Toggle pronunciation OFF and settle the collapse motion.
        host.rootView = Harness(lyrics: lyrics, pronunciation: nil, activeID: 12)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        if let motion = table.translationOpacityMotion {
            table.stepTranslationOpacityMotion(now: motion.startTime + 1.25)
        }
        pump(0.06)
        #expect(table.translationOpacityMotion == nil)

        // Case 1: UIKit surfaces the pre-toggle prepared cell via willDisplay without calling cellForRowAt.
        table.tableView(table, willDisplay: staleExpandedCell, forRowAt: IndexPath(row: 20, section: 0))
        #expect(staleExpandedCell.appearance.rawShowsReadings == false)
        #expect(staleExpandedCell.appearance.rawReadingProgress == 0)
        #expect(staleExpandedCell.appearance.rawReadingOffset == 0)

        // Case 2: UIKit surfaces a cell prepared mid-collapse (showsReadings=false, stuck readingProgress=0.88).
        let staleMidCollapseCell = NativeLyricCell(style: .default, reuseIdentifier: NativeLyricCell.reuseIdentifier)
        table.configure(staleMidCollapseCell, at: 21)
        staleMidCollapseCell.beginReadingTransition(from: 0.88, offset: 22)
        #expect(staleMidCollapseCell.appearance.rawShowsReadings == false)
        #expect(staleMidCollapseCell.appearance.rawReadingProgress == 0.88)
        table.tableView(table, willDisplay: staleMidCollapseCell, forRowAt: IndexPath(row: 21, section: 0))
        #expect(staleMidCollapseCell.appearance.rawShowsReadings == false)
        #expect(staleMidCollapseCell.appearance.rawReadingProgress == 0)
        #expect(staleMidCollapseCell.appearance.rawReadingOffset == 0)

        // Case 3: Advancing across the rest of the track must leave zero rows with stuck readings.
        for nextID in stride(from: 13, through: 25, by: 2) {
            host.rootView = Harness(lyrics: lyrics, pronunciation: nil, activeID: nextID)
            pump(0.05)
            for cell in table.visibleRows {
                #expect(cell.appearance.rawShowsReadings == false)
                #expect(cell.appearance.rawReadingProgress == 0)
                #expect(cell.appearance.rawReadingOffset == 0)
            }
        }
    }

    @Test("ReferenceAudioOutputRoute deinits safely without initializing bluetoothReader")
    func audioOutputRouteDeinitWithoutActivationDoesNotCrash() {
        weak var weakRoute: ReferenceAudioOutputRoute?
        do {
            let route = ReferenceAudioOutputRoute()
            weakRoute = route
            #expect(route.symbol == nil)
        }
        #expect(weakRoute == nil)
    }

    @Test("Pronunciation-only menu tap updates active state synchronously before menu dismissal")
    func pronunciationOnlyMenuTapActivatesButtonBeforeDismissal() throws {
        var pronunciationEnabled = false
        let button = LyricsOptionsMenuButton(frame: CGRect(x: 0, y: 0, width: 38, height: 38))
        button.options = LyricOptions(
            language: .japanese,
            showsPronunciation: false,
            hasTranslation: false,
            toggle: { pronunciationEnabled.toggle() }
        )
        button.applyState(
            showsTranslation: false,
            visualDiameter: 38,
            hitDiameter: 44,
            controlScale: 1,
            animated: false
        )
        #expect(button.currentIsActive == false)

        let interaction = try #require(button.contextMenuInteraction)
        let config = UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: nil)
        button.contextMenuInteraction(interaction, willDisplayMenuFor: config, animator: nil)

        button.preparePendingPronunciationToggle()
        pronunciationEnabled = true
        button.contextMenuInteraction(interaction, willEndFor: config, animator: nil)

        #expect(pronunciationEnabled == true)
        #expect(button.currentIsActive == true)
    }

    @Test("iPad landscape multi-line Chinese lyrics self-size without clipping or cramped spacing")
    func iPadLandscapeMultiLineChineseLyricsSelfSizeWithoutClipping() throws {
        let stage = try #require(NowPlayingPadStage(size: CGSize(width: 1133, height: 744)))
        let sideWidth = stage.sidePanelWidth()
        let scale = stage.controlsScale
        let lyricsTrailingClearance: CGFloat = (52 * scale).rounded()
        let viewportWidth = sideWidth - lyricsTrailingClearance
        let viewportHeight: CGFloat = 744 - 48
        let fontScale = stage.lyricsFontScale

        let baseTexts = [
            "谁在说回忆时刻总要用那歌声镌刻",
            "此时或喜或愁 感受如何",
            "绿灯亮里放这一首歌 就鼓起勇气往前走",
            "请相信你前路会有 更触动感受",
            "未来终究会到来这首歌 别再为此忧愁",
            "我会在这里停留 在歌声里等你回头",
            "此时此刻",
            "短句一"
        ]
        let sampleTexts = (0..<48).map { baseTexts[$0 % baseTexts.count] }
        let untimedLines = sampleTexts.enumerated().map { index, text in
            PlayerLyricLine(id: index, time: Double(index) * 4, text: text)
        }
        let timedLines = sampleTexts.enumerated().map { index, text in
            let base = Double(index) * 4
            let words = text.enumerated().map { offset, ch in
                PlayerLyricWord(text: String(ch), start: base + Double(offset) * 0.15, end: base + Double(offset + 1) * 0.15)
            }
            return PlayerLyricLine(id: index, time: base, text: text, words: words)
        }

        struct Harness: View {
            let lyrics: PlayerLyrics
            let activeID: Int?
            let isActive: Bool
            let fontScale: CGFloat
            let width: CGFloat
            let height: CGFloat
            let pronunciation: LyricLanguage?
            var body: some View {
                AppleMusicLocalLyricsView(
                    lyrics: lyrics,
                    activeID: activeID,
                    bottomOverlayHeight: 72,
                    isActive: isActive,
                    isInterfaceHidden: .constant(false),
                    onSeek: { _ in },
                    topOverlayHeight: 0,
                    fontScale: fontScale,
                    isPlaying: true
                )
                .frame(width: width, height: height)
                .environment(\.nowPlayingLayout, ReferenceNowPlayingLayout(columnWidth: width, height: height))
                .environment(\.lyricOptions, LyricOptions(
                    language: .chinese,
                    showsPronunciation: pronunciation != nil,
                    hasTranslation: false,
                    toggle: {}
                ))
            }
        }

        func pump(_ duration: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(duration))
        }

        func findTable(in view: UIView) -> NativeLyricsScrollView? {
            if let table = view as? NativeLyricsScrollView { return table }
            for sub in view.subviews {
                if let found = findTable(in: sub) { return found }
            }
            return nil
        }

        var mismatches: [String] = []

        for (label, lines) in [("untimed", untimedLines), ("timed", timedLines)] {
            let lyrics = PlayerLyrics(lines: lines)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: viewportWidth + 100, height: viewportHeight + 100))
            let host = UIHostingController(rootView: Harness(
                lyrics: lyrics,
                activeID: 0,
                isActive: false,
                fontScale: fontScale,
                width: viewportWidth,
                height: viewportHeight,
                pronunciation: nil
            ))
            host.view.frame = CGRect(x: 0, y: 0, width: viewportWidth, height: viewportHeight)
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            pump(0.05)

            host.rootView = Harness(
                lyrics: lyrics,
                activeID: 0,
                isActive: true,
                fontScale: fontScale,
                width: viewportWidth,
                height: viewportHeight,
                pronunciation: nil
            )
            host.view.layoutIfNeeded()
            pump(0.1)

            let table = try #require(findTable(in: host.view))
            for active in stride(from: 1, through: 35, by: 1) {
                host.rootView = Harness(
                    lyrics: lyrics,
                    activeID: active,
                    isActive: true,
                    fontScale: fontScale,
                    width: viewportWidth,
                    height: viewportHeight,
                    pronunciation: nil
                )
                pump(0.03)
            }
            pump(0.35)

            for y in stride(from: CGFloat(2500), through: 0, by: -180) {
                table.setContentOffset(CGPoint(x: 0, y: y), animated: false)
                table.layoutIfNeeded()
                pump(0.02)
            }
            for y in stride(from: CGFloat(0), through: 2500, by: 180) {
                table.setContentOffset(CGPoint(x: 0, y: y), animated: false)
                table.layoutIfNeeded()
                pump(0.02)
                for cell in table.visibleRows {
                    guard let row = table.indexPath(for: cell)?.row, let contentHost = cell.contentHost else { continue }
                    let hostFit = contentHost.systemLayoutSizeFitting(
                        CGSize(width: table.bounds.width, height: UIView.layoutFittingCompressedSize.height),
                        withHorizontalFittingPriority: .required,
                        verticalFittingPriority: .fittingSizeLevel
                    )
                    if abs(cell.bounds.height - hostFit.height) > 2.0 {
                        mismatches.append("[\(label) y=\(y)] row \(row) [\(sampleTexts[row])]: cellH=\(cell.bounds.height) hostH=\(contentHost.bounds.height) hostFitH=\(hostFit.height)")
                    }
                }
            }

            // Toggle pronunciation on and off, then scroll again to verify repeated lines resize cleanly.
            for pron: LyricLanguage? in [.chinese, nil] {
                host.rootView = Harness(
                    lyrics: lyrics,
                    activeID: 12,
                    isActive: true,
                    fontScale: fontScale,
                    width: viewportWidth,
                    height: viewportHeight,
                    pronunciation: pron
                )
                pump(0.15)
                if let motion = table.translationOpacityMotion {
                    table.stepTranslationOpacityMotion(now: motion.startTime + 1.25)
                }
                pump(0.05)
                for y in stride(from: CGFloat(0), through: 1800, by: 220) {
                    table.setContentOffset(CGPoint(x: 0, y: y), animated: false)
                    table.layoutIfNeeded()
                    pump(0.02)
                    for cell in table.visibleRows {
                        guard let row = table.indexPath(for: cell)?.row, let contentHost = cell.contentHost else { continue }
                        let hostFit = contentHost.systemLayoutSizeFitting(
                            CGSize(width: table.bounds.width, height: UIView.layoutFittingCompressedSize.height),
                            withHorizontalFittingPriority: .required,
                            verticalFittingPriority: .fittingSizeLevel
                        )
                        if abs(cell.bounds.height - hostFit.height) > 2.0 {
                            mismatches.append("[\(label) pron=\(pron != nil) y=\(y)] row \(row): cellH=\(cell.bounds.height) hostFitH=\(hostFit.height)")
                        }
                    }
                }
            }
        }
        #expect(mismatches.isEmpty, "Found \(mismatches.count) mismatches:\n\(mismatches.prefix(15).joined(separator: "\n"))")
    }

    @Test("Lyric cells remain unclipped vertically so press highlight outset and glow are never cut at top")
    func lyricCellsKeepOverflowUnclippedForPressHighlightAndFadeOut() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 540, height: 700))
        let container = UIView(frame: window.bounds)
        window.addSubview(container)
        window.makeKeyAndVisible()

        let table = NativeLyricsScrollView(frame: CGRect(x: 0, y: 0, width: 540, height: 700), style: .plain)
        container.addSubview(table)
        let lines = [
            PlayerLyricLine(id: 0, time: 0, text: "第一行歌词测试"),
            PlayerLyricLine(id: 1, time: 4, text: "请相信你前路会有 更触动感受"),
            PlayerLyricLine(id: 2, time: 8, text: "未来终究会到来这首歌 别再为此忧愁")
        ]
        table.update(NativeLyricsScrollContent(
            lyrics: PlayerLyrics(lines: lines),
            activeID: 0,
            bottomOverlayHeight: 72,
            topOverlayHeight: 0,
            hasSeparateControls: false,
            isActive: true,
            isPageVisible: true,
            isPlaying: true,
            isInterfaceHidden: .constant(false),
            onSeek: { _ in },
            fontSize: 46,
            translationFontSize: 27,
            showsTranslation: false,
            onInterfaceInteraction: nil,
            onUserInteractionChange: nil,
            foreground: .white,
            reducesMotion: false,
            increasedContrast: false,
            rowGeometry: LyricsRowGeometry()
        ))
        table.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))

        let visible = table.visibleRows
        #expect(!visible.isEmpty)
        for cell in visible {
            #expect(cell.clipsToBounds == false)
            #expect(cell.layer.masksToBounds == false)
            #expect(cell.contentView.clipsToBounds == false)
            #expect(cell.contentHost?.clipsToBounds == false)
        }

        // Trigger a tap seek animation and verify cells still remain unclipped.
        table.performSeek(row: 1)
        table.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        for cell in table.visibleRows {
            #expect(cell.clipsToBounds == false)
            #expect(cell.layer.masksToBounds == false)
            #expect(cell.contentView.clipsToBounds == false)
            #expect(cell.contentHost?.clipsToBounds == false)
        }
    }
}
