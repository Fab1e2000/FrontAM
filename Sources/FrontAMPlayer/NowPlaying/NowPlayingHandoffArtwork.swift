import SwiftUI

extension PlayerVisualHandoff {
    static let visualDuration: TimeInterval = 1

    func weight(at uptime: TimeInterval) -> Double {
        let t = min(1, max(0, (uptime - startedAt) / Self.visualDuration))
        return t * t * (3 - 2 * t)
    }

    func progressFraction(toward liveFraction: Double, at uptime: TimeInterval) -> Double {
        let weight = weight(at: uptime)
        return outgoingFraction * (1 - weight) + liveFraction * weight
    }

    func frameDates(now: Date = .now, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> [Date] {
        let start = now.addingTimeInterval(startedAt - uptime)
        let intervals = Int((Self.visualDuration * 60).rounded(.up))
        return (0...intervals).map { start.addingTimeInterval(Double($0) * Self.visualDuration / Double(intervals)) }
    }
}
