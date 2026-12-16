import Foundation
import UIKit

/// Shared foreground-only animation clock that freezes while the app is in the background
/// and resumes from the exact same phase on `willEnterForeground`, preventing jump cuts
/// while keeping card-to-detail transitions phase-locked.
@MainActor
public final class ForegroundAnimationClock {
    private var accumulated: TimeInterval = 0
    private var resumedAt: TimeInterval?
    private var backgroundObserver: (any NSObjectProtocol)?
    private var foregroundObserver: (any NSObjectProtocol)?

    public init() {
        let now = ProcessInfo.processInfo.systemUptime
        if UIApplication.shared.applicationState != .background {
            resumedAt = now
        }
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
        }
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        }
    }

    isolated deinit {
        if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
        if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
    }

    public func pause(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let start = resumedAt else { return }
        accumulated += max(0, now - start)
        resumedAt = nil
    }

    public func resume(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard resumedAt == nil else { return }
        resumedAt = now
    }

    public func elapsed(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        if let start = resumedAt {
            return accumulated + max(0, now - start)
        }
        return accumulated
    }
}

/// Per-view pausable animation clock that preserves phase whenever a view pauses
/// (offscreen, paused playback, or backgrounded) and continues seamlessly on resume.
@MainActor
public final class PausableAnimationClock {
    private var accumulated: TimeInterval = 0
    private var resumedAt: Date?

    public init(isActive: Bool = false, now: Date = .now) {
        if isActive {
            resumedAt = now
        }
    }

    public func setActive(_ active: Bool, at now: Date = .now) {
        if active {
            if resumedAt == nil {
                resumedAt = now
            }
        } else if let start = resumedAt {
            accumulated += max(0, now.timeIntervalSince(start))
            resumedAt = nil
        }
    }

    public func elapsed(at now: Date) -> TimeInterval {
        if let start = resumedAt {
            return accumulated + max(0, now.timeIntervalSince(start))
        }
        return accumulated
    }
}
