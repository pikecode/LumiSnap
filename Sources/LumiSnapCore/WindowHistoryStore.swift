import Foundation
import CoreGraphics

/// Identifies a window across consecutive snap operations (PID + CGWindowID when available, or title fallback).
public struct WindowKey: Equatable, Hashable, Sendable {
    public let pid: Int32
    public let windowNumber: Int32
    public let fallbackTitle: String

    public init(pid: Int32, windowNumber: Int32, fallbackTitle: String = "") {
        self.pid = pid
        self.windowNumber = windowNumber
        self.fallbackTitle = windowNumber > 0 ? "" : fallbackTitle
    }
}

/// Tracks original pre-snap window frames (for Undo Snap / Restore) and recent snap state
/// (for repeated-press ratio cycling). Thread-safe and bounded in size.
public final class WindowHistoryStore: @unchecked Sendable {
    public struct CycleState: Equatable, Sendable {
        public let action: SnapAction
        public let cycleIndex: Int
        public let timestamp: TimeInterval

        public init(action: SnapAction, cycleIndex: Int, timestamp: TimeInterval) {
            self.action = action
            self.cycleIndex = cycleIndex
            self.timestamp = timestamp
        }
    }

    private struct Entry {
        var originalQuartzFrame: CGRect
        var lastSnappedQuartzFrame: CGRect?
        var cycleState: CycleState?
        var lastTouched: TimeInterval
    }

    private let lock = NSLock()
    private var entries: [WindowKey: Entry] = [:]
    private let maxEntries: Int
    private let cycleWindowSeconds: TimeInterval

    public init(maxEntries: Int = 200, cycleWindowSeconds: TimeInterval = 4.0) {
        self.maxEntries = max(1, maxEntries)
        self.cycleWindowSeconds = cycleWindowSeconds
    }

    /// Records the window's original frame before snapping.
    /// If the window is already snapped and its current frame still matches `lastSnappedQuartzFrame`
    /// (within tolerance), preserves the true pre-snap original frame so Undo Snap restores all the way back!
    public func recordPreSnapIfNeeded(
        for key: WindowKey,
        currentQuartzFrame: CGRect,
        now: TimeInterval = Date().timeIntervalSince1970
    ) {
        lock.withLock {
            if var existing = entries[key] {
                if let lastSnapped = existing.lastSnappedQuartzFrame,
                   framesApproximatelyEqual(lastSnapped, currentQuartzFrame, tolerance: 24) {
                    existing.lastTouched = now
                    entries[key] = existing
                    return
                }
                existing.originalQuartzFrame = currentQuartzFrame
                existing.lastSnappedQuartzFrame = nil
                existing.cycleState = nil
                existing.lastTouched = now
                entries[key] = existing
            } else {
                entries[key] = Entry(
                    originalQuartzFrame: currentQuartzFrame,
                    lastSnappedQuartzFrame: nil,
                    cycleState: nil,
                    lastTouched: now
                )
                evictIfNeededLocked()
            }
        }
    }

    /// Computes the next cycle index for `action` on `key`.
    /// When cycling is disabled or the action changed or the window moved manually, returns `0`.
    public func nextCycleIndex(
        for key: WindowKey,
        action: SnapAction,
        currentQuartzFrame: CGRect,
        cyclingEnabled: Bool,
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> Int {
        guard cyclingEnabled else { return 0 }
        let count = action == .center ? 3 : action.cycleRects.count
        guard count > 1 else { return 0 }

        return lock.withLock {
            guard let existing = entries[key],
                  let state = existing.cycleState,
                  state.action == action,
                  (now - state.timestamp) <= cycleWindowSeconds,
                  let lastFrame = existing.lastSnappedQuartzFrame,
                  framesApproximatelyEqual(lastFrame, currentQuartzFrame, tolerance: 24) else {
                return 0
            }
            return (state.cycleIndex + 1) % count
        }
    }

    /// Updates the last snapped frame and cycle state after a snap succeeds.
    public func recordPostSnap(
        for key: WindowKey,
        action: SnapAction,
        cycleIndex: Int,
        snappedQuartzFrame: CGRect,
        now: TimeInterval = Date().timeIntervalSince1970
    ) {
        lock.withLock {
            if var existing = entries[key] {
                existing.lastSnappedQuartzFrame = snappedQuartzFrame
                existing.cycleState = CycleState(action: action, cycleIndex: cycleIndex, timestamp: now)
                existing.lastTouched = now
                entries[key] = existing
            } else {
                entries[key] = Entry(
                    originalQuartzFrame: snappedQuartzFrame,
                    lastSnappedQuartzFrame: snappedQuartzFrame,
                    cycleState: CycleState(action: action, cycleIndex: cycleIndex, timestamp: now),
                    lastTouched: now
                )
                evictIfNeededLocked()
            }
        }
    }

    /// Pops and returns the original pre-snap Quartz frame for Undo Snap / Restore.
    public func popOriginalFrame(for key: WindowKey) -> CGRect? {
        lock.withLock {
            entries.removeValue(forKey: key)?.originalQuartzFrame
        }
    }

    public func peekOriginalFrame(for key: WindowKey) -> CGRect? {
        lock.withLock {
            entries[key]?.originalQuartzFrame
        }
    }

    public var count: Int {
        lock.withLock { entries.count }
    }

    public func clear() {
        lock.withLock { entries.removeAll() }
    }

    private func evictIfNeededLocked() {
        while entries.count > maxEntries {
            if let oldest = entries.min(by: { $0.value.lastTouched < $1.value.lastTouched })?.key {
                entries.removeValue(forKey: oldest)
            } else {
                break
            }
        }
    }

    private func framesApproximatelyEqual(_ a: CGRect, _ b: CGRect, tolerance: CGFloat) -> Bool {
        abs(a.origin.x - b.origin.x) <= tolerance &&
        abs(a.origin.y - b.origin.y) <= tolerance &&
        abs(a.size.width - b.size.width) <= tolerance &&
        abs(a.size.height - b.size.height) <= tolerance
    }
}
