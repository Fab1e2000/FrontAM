import SwiftUI

/// 跟唱（人声比例调节）状态：开关与人声音量由界面持有，宿主只回答“这首歌能不能跟唱”并接收变化。
@MainActor @Observable public final class PlayerSingAlong {
    public struct State: Equatable, Sendable {
        public let isEnabled: Bool
        /// 0 为完全去除人声，1 为原唱音量。
        public let vocalLevel: Double
    }

    public static let defaultVocalLevel = 0.4

    public var isAvailable: (PlayerTrack) -> Bool = { _ in false }
    public var onChange: ((PlayerTrack, State) -> Void)?

    public internal(set) var isEnabled = false
    public internal(set) var vocalLevel = PlayerSingAlong.defaultVocalLevel
    var isAdjusting = false

    public init() {}

    public var state: State { State(isEnabled: isEnabled, vocalLevel: vocalLevel) }

    public func isActive(for track: PlayerTrack) -> Bool {
        isEnabled && isAvailable(track)
    }

    func setEnabled(_ enabled: Bool, for track: PlayerTrack) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        if !enabled { isAdjusting = false }
        onChange?(track, state)
    }

    func setVocalLevel(_ level: Double) {
        vocalLevel = min(max(level, 0), 1)
    }

    func commitVocalLevel(for track: PlayerTrack) {
        onChange?(track, state)
    }
}
