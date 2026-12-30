import Foundation
import CoreGraphics

/// Controls what happens when dragging a window to the bottom edge of a display.
public enum BottomEdgeSnapMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case bottomHalf = "bottomHalf"
    case thirds = "thirds"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bottomHalf: return L10n.tr("下半屏", "Bottom Half")
        case .thirds:     return L10n.tr("三等分（左 / 中 / 右 1/3）", "Thirds (Left / Center / Right)")
        }
    }
}

public struct SnapZoneMatch: Equatable, Hashable, Sendable {
    public let action: SnapAction
    public let displayID: UInt32
    public let normalizedRect: NormalizedRect

    public init(action: SnapAction, displayID: UInt32, normalizedRect: NormalizedRect) {
        self.action = action
        self.displayID = displayID
        self.normalizedRect = normalizedRect
    }
}

/// Pure, hysteresis-aware edge & corner snap zone detector operating in Quartz global coordinates.
public struct SnapZoneDetector: Sendable {
    /// Distance from edge to trigger a new snap zone (pt).
    public var enterEdgeThreshold: CGFloat
    /// Larger distance kept while already inside a snap zone to prevent boundary jitter (pt).
    public var exitEdgeThreshold: CGFloat
    /// Corner hit size along edges (pt) for quarter-screen snapping.
    public var cornerSize: CGFloat
    /// Behavior along the bottom edge (bottom half vs thirds).
    public var bottomEdgeMode: BottomEdgeSnapMode

    public init(
        enterEdgeThreshold: CGFloat = 14,
        exitEdgeThreshold: CGFloat = 28,
        cornerSize: CGFloat = 130,
        bottomEdgeMode: BottomEdgeSnapMode = .thirds
    ) {
        self.enterEdgeThreshold = enterEdgeThreshold
        self.exitEdgeThreshold = max(enterEdgeThreshold, exitEdgeThreshold)
        self.cornerSize = cornerSize
        self.bottomEdgeMode = bottomEdgeMode
    }

    /// Detects whether `cursorQuartz` hits a snap hot zone on any display.
    /// Pass `currentMatch` to enable hysteresis anti-flicker when dragging near thresholds.
    public func detect(
        cursorQuartz: CGPoint,
        displays: [DisplayDescriptor],
        currentMatch: SnapZoneMatch? = nil
    ) -> SnapZoneMatch? {
        guard let display = LayoutGeometry.display(containingQuartzPoint: cursorQuartz, in: displays) else {
            return nil
        }

        let primaryH = LayoutGeometry.primaryDisplayHeight(from: displays)
        let full = LayoutGeometry.fullQuartzFrame(for: display, primaryHeight: primaryH)
        let visible = LayoutGeometry.visibleQuartzFrame(for: display, primaryHeight: primaryH)

        // Compute distances from display's active edges.
        // For top edge we use the outer display edge (including menu bar), so pushing cursor into the
        // menu bar smoothly triggers maximize/top corners. For left/right/bottom we use visibleFrame
        // (or full frame if Dock is on that edge, taking the inner edge so users don't fight the Dock).
        let distLeft = cursorQuartz.x - visible.minX
        let distRight = visible.maxX - cursorQuartz.x
        let distTop = cursorQuartz.y - full.minY
        let distBottom = visible.maxY - cursorQuartz.y

        // First try strict enter threshold
        if let entered = evaluate(
            cursorQuartz: cursorQuartz,
            displayID: display.id,
            visible: visible,
            distLeft: distLeft,
            distRight: distRight,
            distTop: distTop,
            distBottom: distBottom,
            edgeThreshold: enterEdgeThreshold,
            topThreshold: max(enterEdgeThreshold, visible.minY - full.minY + 4)
        ) {
            return entered
        }

        // If already snapped on this display, keep active while within the wider exit threshold (hysteresis)
        if let current = currentMatch, current.displayID == display.id {
            if let sustained = evaluate(
                cursorQuartz: cursorQuartz,
                displayID: display.id,
                visible: visible,
                distLeft: distLeft,
                distRight: distRight,
                distTop: distTop,
                distBottom: distBottom,
                edgeThreshold: exitEdgeThreshold,
                topThreshold: max(exitEdgeThreshold, visible.minY - full.minY + 14)
            ), sustained.action == current.action {
                return sustained
            }
        }

        return nil
    }

    private func evaluate(
        cursorQuartz: CGPoint,
        displayID: UInt32,
        visible: CGRect,
        distLeft: CGFloat,
        distRight: CGFloat,
        distTop: CGFloat,
        distBottom: CGFloat,
        edgeThreshold: CGFloat,
        topThreshold: CGFloat
    ) -> SnapZoneMatch? {
        let nearLeft = distLeft <= edgeThreshold
        let nearRight = distRight <= edgeThreshold
        let nearTop = distTop <= topThreshold
        let nearBottom = distBottom <= edgeThreshold

        let effectiveCorner = min(cornerSize, min(visible.width, visible.height) * 0.25)
        let inTopBand = (cursorQuartz.y - visible.minY) <= effectiveCorner
        let inBottomBand = (visible.maxY - cursorQuartz.y) <= effectiveCorner
        let inLeftBand = (cursorQuartz.x - visible.minX) <= effectiveCorner
        let inRightBand = (visible.maxX - cursorQuartz.x) <= effectiveCorner

        let action: SnapAction?

        // Corners have highest priority when touching any adjacent edge
        if (nearLeft && inTopBand) || (nearTop && inLeftBand) {
            action = .topLeft
        } else if (nearRight && inTopBand) || (nearTop && inRightBand) {
            action = .topRight
        } else if (nearLeft && inBottomBand) || (nearBottom && inLeftBand) {
            action = .bottomLeft
        } else if (nearRight && inBottomBand) || (nearBottom && inRightBand) {
            action = .bottomRight
        } else if nearTop {
            action = .maximize
        } else if nearLeft {
            action = .leftHalf
        } else if nearRight {
            action = .rightHalf
        } else if nearBottom {
            switch bottomEdgeMode {
            case .bottomHalf:
                action = .bottomHalf
            case .thirds:
                let ratio = (cursorQuartz.x - visible.minX) / max(1, visible.width)
                if ratio < 1.0 / 3.0 {
                    action = .firstThird
                } else if ratio < 2.0 / 3.0 {
                    action = .centerThird
                } else {
                    action = .lastThird
                }
            }
        } else {
            action = nil
        }

        guard let matched = action, let rect = matched.normalizedRect else {
            return nil
        }
        return SnapZoneMatch(action: matched, displayID: displayID, normalizedRect: rect)
    }
}

/// Per-drag state. Keep geometric hit testing immediate for previews outside a shared edge.
public struct DragSnapState: Sendable {
    public private(set) var match: SnapZoneMatch?
    public private(set) var deadline: TimeInterval?
    private var pending: SnapZoneMatch?

    public init() {}

    public mutating func update(
        at point: CGPoint,
        displays: [DisplayDescriptor],
        detector: SnapZoneDetector,
        now: TimeInterval
    ) {
        guard let hit = detector.detect(cursorQuartz: point, displays: displays, currentMatch: match) else {
            self = Self()
            return
        }
        if hit != match, detector.isSharedEdge(at: point, displayID: hit.displayID, displays: displays) {
            if pending != hit {
                pending = hit
                deadline = now + 0.150
            }
            if let deadline, now < deadline {
                match = nil
                return
            }
        }
        match = hit
        pending = nil
        deadline = nil
    }
}

private extension SnapZoneDetector {
    func isSharedEdge(at point: CGPoint, displayID: UInt32, displays: [DisplayDescriptor]) -> Bool {
        guard displays.count > 1, let display = displays.first(where: { $0.id == displayID }) else {
            return false
        }
        let height = LayoutGeometry.primaryDisplayHeight(from: displays)
        let full = LayoutGeometry.fullQuartzFrame(for: display, primaryHeight: height)
        let visible = LayoutGeometry.visibleQuartzFrame(for: display, primaryHeight: height)
        // Adjacency uses physical screen bounds. Hit distances still account for the Dock and menu bar.
        for other in displays where other.id != displayID {
            let neighbor = LayoutGeometry.fullQuartzFrame(for: other, primaryHeight: height)
            if point.y >= max(full.minY, neighbor.minY), point.y < min(full.maxY, neighbor.maxY) {
                if full.minX == neighbor.maxX, point.x - visible.minX <= enterEdgeThreshold { return true }
                if full.maxX == neighbor.minX, visible.maxX - point.x <= enterEdgeThreshold { return true }
            }
            if point.x >= max(full.minX, neighbor.minX), point.x < min(full.maxX, neighbor.maxX) {
                let top = max(full.minY + enterEdgeThreshold, visible.minY + 4)
                if full.minY == neighbor.maxY, point.y <= top { return true }
                if full.maxY == neighbor.minY, visible.maxY - point.y <= enterEdgeThreshold { return true }
            }
        }
        return false
    }
}
