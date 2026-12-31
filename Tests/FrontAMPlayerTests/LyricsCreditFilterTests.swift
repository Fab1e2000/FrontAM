// SPDX-License-Identifier: GPL-3.0-only
// Adapted 2026-12-31 from cwuom/NeriPlayer's LyricCreditFilterTest.kt
// at 8b6764d71682d5d51554f07d2380915e7720ffc9. Swift fixtures use synthetic sung lines.
import XCTest
@testable import FrontAMPlayer

final class LyricsCreditFilterTests: XCTestCase {
    private typealias Filter = LyricsCreditFilter

    func testCreditBlocksAndContext() {
        let cases: [([String], Set<Int>)] = [
            ([], []), (["正文一", "正文二"], []),
            (["作词：甲", "作曲：乙", "编曲 Arranger：丙", "制作人 Producer：丁",
              "混音/母带工程师 Mixing&Mastering Engineer：某某", "出品公司：某某文化", "OP/SP：某某音乐",
              "【未经著作权人许可，不得翻唱、翻录或使用】", "正文一", "正文二", "", "特别鸣谢：某某", "Produced by A"],
             Set(0...7).union([11, 12])),
            (["标题 - 歌手", "作词：甲", "声音顾问：乙", "混音工程：丙", "正文", "酷狗星曜计划", "尾句"], [0,1,2,3,5]),
            (["标题", "作词：甲", "声音顾问：乙", "混音工程：丙", "正文"], []),
            (["标题", "词：甲", "曲：乙", "正文"], [0,1,2]),
            (["作词：甲", "电吉他：乙", "和声设计：丙", "正文", "人声监修：甲", "編曲：乙"], [0,1,2,4,5]),
            (["音乐响起：甲", "正文", "吉他轻弹：乙"], []),
            (["作词：甲", "他说：你好", "正文"], [0]),
            (["作词：甲", "男：甲", "女：乙", "合：丙"], [0]),
            (["正文一", "音乐：一句话", "正文二"], []),
            (["正文一", "正文二", "音乐：一句话", "作曲：一句话", "正文三"], []),
            (["短标题", "音乐：甲", "作曲：乙", "正文"], [0,1,2]),
            (["正文一", "TME享有本翻译作品的著作权", "正文二"], [1]),
            (["作曲：甲", "编曲：乙", ""], []), (["纯音乐，请欣赏"], []),
            (["甲 - 乙", "正文"], []),
            (["甲 - 乙", "酷狗音乐 就是歌多", "酷狗星曜计划", "正文"], [1,2]),
            (["甲 - 乙", "酷狗音乐 就是歌多", "词：某某", "正文"], [0,1,2]),
            (["正文", "酷狗音乐 就是歌多", "酷狗星曜计划", "尾句"], [1,2]),
            (["作词：甲", "正文一", "正文二", "版权所有"], [0,3]),
            ([#"{"t":0}"#, "正文"], [0])
        ]
        for (lines, expected) in cases {
            XCTAssertEqual(Filter.creditLineIndices(inTexts: lines), expected, "\(lines)")
        }
    }

    @MainActor func testVocalSynthCreditsWithWordSpacingAndRepeatedIllustrator() {
        let texts = ["词曲编 调 ：JUSF周存", "曲绘：零 届0rz", "曲绘：零 届0rz", "正文", "尾句"]
        let lines = texts.enumerated().map { PlayerLyricLine(id: $0.offset, time: Double($0.offset), text: $0.element) }
        XCTAssertEqual(Filter.creditLineIndices(in: lines), [0, 1, 2])
        XCTAssertEqual(NativeLyricsScrollView.displayLayout(from: lines).lines.map(\.text), ["正文", "尾句"])
        for role in ["词曲编调", "詞／曲／編／調", "词 曲 编 调", "曲 繪", "曲绘"] {
            XCTAssertEqual(Filter.classifyLine("\(role)：甲"), .credit)
        }
        for role in ["编", "调", "编故事", "曲绘里的我"] {
            XCTAssertFalse(Filter.isCreditRolePrefix(role))
        }
        XCTAssertEqual(Filter.creditLineIndices(inTexts: ["开头", "正文", "曲绘：对白", "结尾"]), [])
    }

    func testRolesAndTitles() {
        for role in ["配唱制作人 Vocal Producer", "词 Lyricist", "OP/SP", "B站", "录音棚 Recording Studio",
                     "Lyrics by", "작사", "總監製", "QQ群"] {
            XCTAssertTrue(Filter.isCreditRolePrefix(role), role)
        }
        for role in ["男", "爱情", "Love", "by", "12", "曲终人散", "Rap", "制作人🎵"] {
            XCTAssertFalse(Filter.isCreditRolePrefix(role), role)
        }
        XCTAssertEqual(Filter.classify(["标题 - 歌手", "正文"]), [.weak, .lyric])
        XCTAssertEqual(Filter.classify(["正文", "词：甲", "正文"]), [.lyric, .credit, .lyric])
        XCTAssertEqual(Filter.classify([String(repeating: "标题 - 歌手", count: 10), "词：甲", "曲：乙"]),
                       [.lyric, .credit, .credit])
        XCTAssertEqual(Filter.classifyLine(String(repeating: "作词", count: 21) + "：甲"), .lyric)
    }

    func testPlainTextPreservesSourceAndStanzaBreaks() {
        let original = "词：甲\r\n曲：乙\r\n正文一\r\n\r\n正文二\r\n版权所有"
        var lyrics = PlayerLyrics(plainText: original)
        XCTAssertEqual(lyrics.plainText, original)
        XCTAssertEqual(lyrics.displayPlainText, "正文一\n\n正文二")
        lyrics.plainText = "纯音乐，请欣赏"
        XCTAssertEqual(lyrics.displayPlainText, lyrics.plainText)
    }

    @MainActor func testTimedDisplayKeepsIdentityWordsAndTranslation() {
        let sung = PlayerLyricLine(id: 3, time: 2, text: "正文", translation: "translation")
            .addingWordTimings([("正文", 2, 3)])
        let lines = [PlayerLyricLine(id: 0, time: 0, text: "标题 - 歌手"),
                     PlayerLyricLine(id: 1, time: 0, text: "词：甲"),
                     PlayerLyricLine(id: 2, time: 0, text: "曲：乙"), sung]
        XCTAssertEqual(NativeLyricsScrollView.displayLayout(from: lines).lines, [sung])
        XCTAssertTrue(PlayerLyrics(lines: [.init(id: 1, time: 0, text: "纯音乐，请欣赏")]).hasDisplayableText)
    }

    func testClassification() {
        XCTAssertEqual(Filter.classifyLine("   "), .blank)
        XCTAssertEqual(Filter.classifyLine("© 2024 Some Records"), .notice)
        XCTAssertEqual(Filter.classifyLine("All Rights Reserved"), .notice)
        XCTAssertEqual(Filter.classifyLine("（作词：某某）"), .credit)
        XCTAssertEqual(Filter.classifyLine("Mixed by Someone"), .credit)
        XCTAssertEqual(Filter.classifyLine("Written by the stars"), .weak)
        XCTAssertEqual(Filter.classifyLine("人声监修：某某"), .likely)
        XCTAssertEqual(Filter.classifyLine("Stand by me"), .lyric)
        XCTAssertEqual(Filter.classifyLine("男：我爱你"), .lyric)
        XCTAssertEqual(Filter.classifyLine("作词："), .lyric)
        XCTAssertEqual(Filter.classifyLine("12:30 的钟声"), .lyric)
        XCTAssertEqual(Filter.classifyLine("【副歌】"), .lyric)
        XCTAssertEqual(Filter.classifyLine("【"), .lyric)
        XCTAssertEqual(Filter.classifyLine("[作词：某某"), .lyric)
        XCTAssertEqual(Filter.classifyLine("：作词某某"), .lyric)
        XCTAssertEqual(Filter.classifyLine("Lyricist: Someone"), .credit)
        XCTAssertEqual(Filter.classifyLine("酷狗星曜计划"), .promotion)
    }

    func testPromotionAndLicensingPatterns() {
        for text in [
            "未经著作权人书面许可，不得以任何方式使用",
            "未经许可，禁止翻唱",
            "本作品声明：著作权权利保留，不得擅自使用",
            "本字幕由TME AI技术生成",
            "部分素材源自网络",
            "酷我音乐 特别出品",
            "酷狗星曜计划",
            "星曜计划 原创企划",
            "听国潮，上酷狗",
            "【黑胶复刻】",
            "已获得独家授权",
            "酷狗黑胶复刻版",
            "此歌曲为没有填词的纯音乐，请您欣赏",
            "纯音乐，请欣赏",
            "此歌曲由Vemus未音APP.制作 音乐创作如此简单！",
            "『听DJ, 到中国酷狗』",
            "本歌曲来自〖飓风计划〗",
            "10亿现金激励，千亿流量扶持！",
            "版权所有 未经 许可 请勿 使用",
        ] {
            let kind = Filter.classifyLine(text)
            XCTAssertTrue(kind.strong || kind == .promotion, text)
        }
        for text in [
            "未经风雨 不得不长大",
            "我们已获得了自由 在没有授权的世界",
            "酷狗在叫",
            "纯音乐里的你",
            "我们已获得自由；不需要谁的授权",
            "我们已获得自由却不需要谁的授权",
            "黑胶复刻着我们的回忆",
        ] {
            let kind = Filter.classifyLine(text)
            XCTAssertFalse(kind.strong || kind == .promotion, text)
        }
    }
}
