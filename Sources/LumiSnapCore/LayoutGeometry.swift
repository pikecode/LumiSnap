import Foundation
import CoreGraphics

/// Platform-neutral display snapshot in AppKit global coordinates (origin at primary bottom-left, Y upward).
public struct DisplayDescriptor: Equatable, Hashable, Sendable {
    public let id: UInt32
    /// Full display bounds in AppKit global coordinates.
    public let frame: CGRect
    /// Usable area excluding menu bar and Dock, in AppKit global coordinates.
    public let visibleFrame: CGRect

    public init(id: UInt32, frame: CGRect, visibleFrame: CGRect) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
    }

    /// The primary macOS display always has AppKit frame origin at (0, 0).
    public var isPrimary: Bool {
        abs(frame.origin.x) < 0.5 && abs(frame.origin.y) < 0.5
    }
}

/// Configurable outer screen margins and inner inter-window spacing.
public struct GapConfiguration: Codable, Equatable, Hashable, Sendable {
    public var outerPadding: CGFloat
    public var innerGap: CGFloat
    public var ignoreOuterPaddingWhenMaximized: Bool

    public init(
        outerPadding: CGFloat = 0,
        innerGap: CGFloat = 0,
        ignoreOuterPaddingWhenMaximized: Bool = false
    ) {
        self.outerPadding = max(0, min(24, outerPadding))
        self.innerGap = max(0, min(24, innerGap))
        self.ignoreOuterPaddingWhenMaximized = ignoreOuterPaddingWhenMaximized
    }

    public static let zero = GapConfiguration(outerPadding: 0, innerGap: 0, ignoreOuterPaddingWhenMaximized: false)
}

/// Pure, deterministic coordinate conversion & window geometry engine.
/// Strictly handles multi-display setups including negative-X / negative-Y secondary monitors.
public enum LayoutGeometry {
    /// Returns the height of the primary display (the display whose AppKit frame origin is (0, 0)).
    /// Never assumes `displays.first` is the primary display.
    public static func primaryDisplayHeight(from displays: [DisplayDescriptor]) -> CGFloat {
        if let primary = displays.first(where: { $0.isPrimary }) {
            return primary.frame.height
        }
        return displays.first?.frame.height ?? 0
    }

    // MARK: - Coordinate Conversion (AppKit <-> Quartz / AX / CGEvent)

    public static func appKitPointToQuartz(_ point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    public static func quartzPointToAppKit(_ point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    public static func appKitRectToQuartz(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryHeight - rect.origin.y - rect.size.height,
            width: rect.size.width,
            height: rect.size.height
        )
    }

    public static func quartzRectToAppKit(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryHeight - rect.origin.y - rect.size.height,
            width: rect.size.width,
            height: rect.size.height
        )
    }

    public static func visibleQuartzFrame(for display: DisplayDescriptor, primaryHeight: CGFloat) -> CGRect {
        appKitRectToQuartz(display.visibleFrame, primaryHeight: primaryHeight)
    }

    public static func fullQuartzFrame(for display: DisplayDescriptor, primaryHeight: CGFloat) -> CGRect {
        appKitRectToQuartz(display.frame, primaryHeight: primaryHeight)
    }

    // MARK: - Display Lookup & Ordering

    /// Finds the display containing a Quartz point, or falls back to the nearest display by distance.
    public static func display(containingQuartzPoint point: CGPoint, in displays: [DisplayDescriptor]) -> DisplayDescriptor? {
        guard !displays.isEmpty else { return nil }
        let primaryH = primaryDisplayHeight(from: displays)
        if let exact = displays.first(where: { fullQuartzFrame(for: $0, primaryHeight: primaryH).contains(point) }) {
            return exact
        }
        // Fallback: closest display center/clamped distance
        return displays.min { lhs, rhs in
            let lRect = fullQuartzFrame(for: lhs, primaryHeight: primaryH)
            let rRect = fullQuartzFrame(for: rhs, primaryHeight: primaryH)
            return squaredDistance(from: point, to: lRect) < squaredDistance(from: point, to: rRect)
        }
    }

    /// Finds the display containing the largest overlapping area of a Quartz window rect.
    public static func display(forQuartzWindowRect rect: CGRect, in displays: [DisplayDescriptor]) -> DisplayDescriptor? {
        guard !displays.isEmpty else { return nil }
        let primaryH = primaryDisplayHeight(from: displays)
        var best: DisplayDescriptor?
        var bestArea: CGFloat = -1
        for d in displays {
            let qFrame = fullQuartzFrame(for: d, primaryHeight: primaryH)
            let inter = qFrame.intersection(rect)
            let area = inter.isNull ? 0 : (inter.width * inter.height)
            if area > bestArea {
                bestArea = area
                best = d
            }
        }
        if bestArea > 0, let best {
            return best
        }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return display(containingQuartzPoint: center, in: displays)
    }

    /// Deterministically orders displays left-to-right, then top-to-bottom (in Quartz coordinates).
    public static func orderedDisplays(_ displays: [DisplayDescriptor]) -> [DisplayDescriptor] {
        let primaryH = primaryDisplayHeight(from: displays)
        return displays.sorted { lhs, rhs in
            let l = fullQuartzFrame(for: lhs, primaryHeight: primaryH)
            let r = fullQuartzFrame(for: rhs, primaryHeight: primaryH)
            if abs(l.minX - r.minX) > 1 {
                return l.minX < r.minX
            }
            if abs(l.minY - r.minY) > 1 {
                return l.minY < r.minY
            }
            return lhs.id < rhs.id
        }
    }

    /// Returns the next or previous display wrapping around in spatial left-to-right order.
    public static func adjacentDisplay(
        from current: DisplayDescriptor,
        in displays: [DisplayDescriptor],
        step: Int
    ) -> DisplayDescriptor? {
        let sorted = orderedDisplays(displays)
        guard sorted.count > 1, let idx = sorted.firstIndex(where: { $0.id == current.id }) else {
            return nil
        }
        let nextIdx = ((idx + step) % sorted.count + sorted.count) % sorted.count
        return sorted[nextIdx]
    }

    // MARK: - Target Frame Computation

    /// Computes a crisp integer Quartz frame for a normalized rect inside `display`'s visible area,
    /// applying outer padding along screen edges and exact `innerGap` between adjacent tiles so
    /// equal fractions (halves, thirds, quarters) always share identical widths and gaps.
    public static func targetQuartzRect(
        for normalized: NormalizedRect,
        in display: DisplayDescriptor,
        primaryHeight: CGFloat,
        gaps: GapConfiguration,
        isMaximizeAction: Bool = false
    ) -> CGRect {
        let visible = visibleQuartzFrame(for: display, primaryHeight: primaryHeight)
        let effectiveOuter: CGFloat
        if isMaximizeAction && gaps.ignoreOuterPaddingWhenMaximized {
            effectiveOuter = 0
        } else {
            effectiveOuter = max(0, min(gaps.outerPadding, min(visible.width, visible.height) * 0.25))
        }
        let effectiveInner = max(0, min(gaps.innerGap, min(visible.width, visible.height) * 0.25))

        let usable = visible.insetBy(dx: effectiveOuter, dy: effectiveOuter)
        let spanW = usable.width + effectiveInner
        let spanH = usable.height + effectiveInner

        let rawMinX = usable.minX + normalized.x * spanW
        let rawMaxX = usable.minX + (normalized.x + normalized.width) * spanW - effectiveInner
        let rawMinY = usable.minY + normalized.y * spanH
        let rawMaxY = usable.minY + (normalized.y + normalized.height) * spanH - effectiveInner

        let x = rawMinX.rounded()
        let y = rawMinY.rounded()
        let maxX = rawMaxX.rounded()
        let maxY = rawMaxY.rounded()

        return CGRect(
            x: x,
            y: y,
            width: max(1, maxX - x),
            height: max(1, maxY - y)
        )
    }

    /// Computes the target Quartz frame for a built-in `SnapAction`, supporting `.center` size preservation
    /// and repeated-press cycle index.
    public static func targetQuartzRect(
        for action: SnapAction,
        cycleIndex: Int = 0,
        currentWindowQuartzFrame: CGRect,
        in display: DisplayDescriptor,
        primaryHeight: CGFloat,
        gaps: GapConfiguration
    ) -> CGRect? {
        if action == .center {
            let visible = visibleQuartzFrame(for: display, primaryHeight: primaryHeight)
            let outer = max(0, gaps.outerPadding)
            let usable = visible.insetBy(dx: outer, dy: outer)

            // On cycleIndex 0, keep current window size (clamped to usable area) and center it.
            // On cycleIndex 1 / 2, offer comfortable 70%×78% and 85%×88% centered presets.
            let mod = ((cycleIndex % 3) + 3) % 3
            let w: CGFloat
            let h: CGFloat
            switch mod {
            case 1:
                w = (usable.width * 0.70).rounded()
                h = (usable.height * 0.78).rounded()
            case 2:
                w = (usable.width * 0.85).rounded()
                h = (usable.height * 0.88).rounded()
            default:
                w = min(max(1, currentWindowQuartzFrame.width), usable.width).rounded()
                h = min(max(1, currentWindowQuartzFrame.height), usable.height).rounded()
            }
            let x = (usable.minX + (usable.width - w) / 2).rounded()
            let y = (usable.minY + (usable.height - h) / 2).rounded()
            return CGRect(x: x, y: y, width: max(1, w), height: max(1, h))
        }

        let rects = action.cycleRects
        guard !rects.isEmpty else { return nil }
        let chosen = rects[((cycleIndex % rects.count) + rects.count) % rects.count]
        return targetQuartzRect(
            for: chosen,
            in: display,
            primaryHeight: primaryHeight,
            gaps: gaps,
            isMaximizeAction: action == .maximize
        )
    }

    /// Maps a window frame from `source` display to `destination` display while preserving its
    /// relative position and size ratio across different resolutions / aspect ratios / negative origins.
    public static func crossDisplayTargetQuartzRect(
        windowQuartzFrame: CGRect,
        from source: DisplayDescriptor,
        to destination: DisplayDescriptor,
        primaryHeight: CGFloat,
        gaps: GapConfiguration
    ) -> CGRect {
        let srcVisible = visibleQuartzFrame(for: source, primaryHeight: primaryHeight)
        let dstVisible = visibleQuartzFrame(for: destination, primaryHeight: primaryHeight)
        guard srcVisible.width > 0, srcVisible.height > 0 else { return dstVisible }

        let relX = (windowQuartzFrame.minX - srcVisible.minX) / srcVisible.width
        let relY = (windowQuartzFrame.minY - srcVisible.minY) / srcVisible.height
        let relW = windowQuartzFrame.width / srcVisible.width
        let relH = windowQuartzFrame.height / srcVisible.height

        let clampedW = min(max(relW * dstVisible.width, 100), dstVisible.width).rounded()
        let clampedH = min(max(relH * dstVisible.height, 80), dstVisible.height).rounded()

        var targetX = (dstVisible.minX + relX * dstVisible.width).rounded()
        var targetY = (dstVisible.minY + relY * dstVisible.height).rounded()

        let minX = dstVisible.minX
        let maxX = max(minX, dstVisible.maxX - clampedW)
        let minY = dstVisible.minY
        let maxY = max(minY, dstVisible.maxY - clampedH)

        targetX = min(max(targetX, minX), maxX)
        targetY = min(max(targetY, minY), maxY)

        return CGRect(x: targetX, y: targetY, width: clampedW, height: clampedH)
    }

    /// Preserve the requested outer edge when an app limits the width or resizes in steps.
    /// Use the target edge so that padding and repeated-shortcut ratios are respected.
    public static func calibratedQuartzOrigin(
        for action: SnapAction?,
        target: CGRect,
        actual: CGRect,
        visibleQuartzFrame: CGRect
    ) -> CGPoint {
        var origin = actual.origin
        switch action {
        case .rightHalf, .topRight, .bottomRight, .lastThird, .lastTwoThirds:
            origin.x = target.maxX - actual.width
        case .leftHalf, .topLeft, .bottomLeft, .firstThird, .firstTwoThirds:
            origin.x = target.minX
        default:
            break
        }
        return clampQuartzOrigin(origin: origin, actualSize: actual.size, visibleQuartzFrame: visibleQuartzFrame)
    }

    /// Post-resize minimum window size correction: if an app enforces a larger minimum width/height
    /// than requested and overflows past the visible screen's right or bottom edge, pull origin inward.
    public static func clampQuartzOrigin(
        origin: CGPoint,
        actualSize: CGSize,
        visibleQuartzFrame: CGRect
    ) -> CGPoint {
        var x = origin.x
        var y = origin.y

        if x + actualSize.width > visibleQuartzFrame.maxX {
            x = max(visibleQuartzFrame.minX, visibleQuartzFrame.maxX - actualSize.width)
        }
        if x < visibleQuartzFrame.minX {
            x = visibleQuartzFrame.minX
        }

        if y + actualSize.height > visibleQuartzFrame.maxY {
            y = max(visibleQuartzFrame.minY, visibleQuartzFrame.maxY - actualSize.height)
        }
        if y < visibleQuartzFrame.minY {
            y = visibleQuartzFrame.minY
        }

        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    private static func squaredDistance(from p: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - p.x, 0, p.x - rect.maxX)
        let dy = max(rect.minY - p.y, 0, p.y - rect.maxY)
        return dx * dx + dy * dy
    }
}
