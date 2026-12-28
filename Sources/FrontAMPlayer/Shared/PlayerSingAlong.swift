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
    public private(set) var availabilityRevision: UInt64 = 0
    private(set) var activationDate: Date?
    var isAdjusting = false

    public init() {}

    public var state: State { State(isEnabled: isEnabled, vocalLevel: vocalLevel) }

    public func notifyAvailabilityChanged() {
        availabilityRevision &+= 1
    }

    public func canPresent(for track: PlayerTrack) -> Bool {
        _ = availabilityRevision
        return isAvailable(track)
    }

    public func isActive(for track: PlayerTrack) -> Bool {
        isEnabled && canPresent(for: track)
    }

    /// 供宿主在切歌无伴奏或加载伴奏失败时主动同步开关状态，不反向触发 onChange。
    public func syncState(isEnabled: Bool, vocalLevel: Double? = nil) {
        if let vocalLevel {
            self.vocalLevel = min(max(vocalLevel, 0), 1)
        }
        if self.isEnabled != isEnabled {
            self.isEnabled = isEnabled
        }
        if !isEnabled { activationDate = nil }
        if !isEnabled && isAdjusting {
            isAdjusting = false
        }
    }

    func setEnabled(_ enabled: Bool, for track: PlayerTrack) {
        guard isEnabled != enabled else { return }
        activationDate = enabled ? Date() : nil
        isEnabled = enabled
        if !enabled { isAdjusting = false }
        onChange?(track, state)
    }

    func setVocalLevel(_ level: Double) {
        vocalLevel = min(max(level, 0), 1)
    }

    func setVocalLevel(_ level: Double, for track: PlayerTrack) {
        let clamped = min(max(level, 0), 1)
        let reachedBoundary = clamped != vocalLevel && (clamped == 0 || clamped == 1)
        guard abs(clamped - vocalLevel) >= 0.005 || reachedBoundary else { return }
        vocalLevel = clamped
        onChange?(track, state)
    }

    func commitVocalLevel(for track: PlayerTrack) {
        onChange?(track, state)
    }
}
