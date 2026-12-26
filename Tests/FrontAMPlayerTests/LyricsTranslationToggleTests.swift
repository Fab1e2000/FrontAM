import Foundation
import Testing
import UIKit
@testable import FrontAMPlayer

@MainActor
struct LyricsTranslationToggleTests {
    @Test("Translation preference defaults to enabled and persists updates")
    func preferenceDefaultsToOnAndPersists() throws {
        let suiteName = "frontam.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(LyricsTranslationPreference.value(in: defaults) == true)
        LyricsTranslationPreference.set(false, in: defaults)
        #expect(LyricsTranslationPreference.value(in: defaults) == false)
        LyricsTranslationPreference.set(true, in: defaults)
        #expect(LyricsTranslationPreference.value(in: defaults) == true)
    }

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

    @Test("Options menu keeps pronunciation disabled above translation toggle")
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
    }
}
