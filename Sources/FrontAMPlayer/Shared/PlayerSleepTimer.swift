import Foundation
import Observation

public enum PlayerSleepTimerPreset: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case minutes15
    case minutes30
    case minutes45
    case minutes60
    case endOfTrack

    public var id: String { rawValue }

    public var durationSeconds: TimeInterval? {
        switch self {
        case .minutes15: 15 * 60
        case .minutes30: 30 * 60
        case .minutes45: 45 * 60
        case .minutes60: 60 * 60
        case .endOfTrack: nil
        }
    }

    public var menuTitle: String {
        switch self {
        case .minutes15: playerText("15 分钟")
        case .minutes30: playerText("30 分钟")
        case .minutes45: playerText("45 分钟")
        case .minutes60: playerText("1 小时")
        case .endOfTrack: playerText("播完当前歌曲")
        }
    }

    public static let timedPresets: [Self] = [.minutes15, .minutes30, .minutes45, .minutes60]
}

@MainActor @Observable public final class PlayerSleepTimer {
    public enum Mode: Equatable, Sendable {
        case off
        case countdown(preset: PlayerSleepTimerPreset, endsAt: Date)
        case endOfTrack
    }

    public private(set) var mode: Mode = .off
    public var onSelect: ((PlayerSleepTimerPreset?) -> Void)?

    public init() {}

    public var isActive: Bool { mode != .off }

    public var activePreset: PlayerSleepTimerPreset? {
        switch mode {
        case .off: nil
        case .countdown(let preset, _): preset
        case .endOfTrack: .endOfTrack
        }
    }

    public func statusSubtitle(at now: Date = .now) -> String? {
        switch mode {
        case .off:
            return nil
        case .endOfTrack:
            return playerText("播完当前歌曲")
        case .countdown(_, let endsAt):
            let remaining = max(0, Int(ceil(endsAt.timeIntervalSince(now))))
            return playerText("剩余 \(Self.formatCountdown(remaining))")
        }
    }

    public var compactMenuTitle: String {
        switch mode {
        case .off:
            playerText("睡眠定时")
        case .endOfTrack:
            playerText("睡眠定时（播完当前歌曲）")
        case .countdown(let preset, _):
            playerText("睡眠定时（\(preset.menuTitle)）")
        }
    }

    public static func formatCountdown(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let seconds = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public func syncMode(_ mode: Mode) {
        if self.mode != mode {
            self.mode = mode
        }
    }

    public func select(_ preset: PlayerSleepTimerPreset?) {
        onSelect?(preset)
    }
}
