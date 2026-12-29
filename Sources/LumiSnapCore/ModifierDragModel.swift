import Foundation
import CoreGraphics

/// Preset modifier combinations for arbitrary-position window Move and Resize (Module 6).
public enum ModifierChordPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case controlOption = "controlOption"           // ⌃⌥
    case controlOptionShift = "controlOptionShift" // ⌃⌥⇧
    case controlCommand = "controlCommand"         // ⌃⌘
    case optionCommand = "optionCommand"           // ⌥⌘
    case controlShift = "controlShift"             // ⌃⇧
    case optionShiftCommand = "optionShiftCommand" // ⌥⇧⌘
    case controlShiftCommand = "controlShiftCommand" // ⌃⇧⌘

    public var id: String { rawValue }

    public var displayString: String {
        switch self {
        case .controlOption:       return "⌃⌥ (Control + Option)"
        case .controlOptionShift:  return "⌃⌥⇧ (Control + Option + Shift)"
        case .controlCommand:      return "⌃⌘ (Control + Command)"
        case .optionCommand:       return "⌥⌘ (Option + Command)"
        case .controlShift:        return "⌃⇧ (Control + Shift)"
        case .optionShiftCommand:  return "⌥⇧⌘ (Option + Shift + Command)"
        case .controlShiftCommand: return "⌃⇧⌘ (Control + Shift + Command)"
        }
    }

    public var shortSymbols: String {
        switch self {
        case .controlOption:       return "⌃⌥"
        case .controlOptionShift:  return "⌃⌥⇧"
        case .controlCommand:      return "⌃⌘"
        case .optionCommand:       return "⌥⌘"
        case .controlShift:        return "⌃⇧"
        case .optionShiftCommand:  return "⌥⇧⌘"
        case .controlShiftCommand: return "⌃⇧⌘"
        }
    }

    public var requiredFlags: CGEventFlags {
        switch self {
        case .controlOption:       return [.maskControl, .maskAlternate]
        case .controlOptionShift:  return [.maskControl, .maskAlternate, .maskShift]
        case .controlCommand:      return [.maskControl, .maskCommand]
        case .optionCommand:       return [.maskAlternate, .maskCommand]
        case .controlShift:        return [.maskControl, .maskShift]
        case .optionShiftCommand:  return [.maskAlternate, .maskShift, .maskCommand]
        case .controlShiftCommand: return [.maskControl, .maskShift, .maskCommand]
        }
    }

    /// Exact match against the 4 standard modifier keys (ignoring CapsLock / Fn / NonCoalesced bits).
    public func matchesExactly(_ flags: CGEventFlags) -> Bool {
        let relevant: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
        return flags.intersection(relevant) == requiredFlags
    }
}

/// 9-zone resize anchor determining which window edges/corners stretch during modifier-resize.
public enum ResizeAnchor: Equatable, Hashable, Sendable {
    case topLeft
    case top
    case topRight
    case left
    case right
    case bottomLeft
    case bottom
    case bottomRight
}

/// Pure, deterministic geometry engine for modifier-key Move and 9-zone Resize in Quartz coordinates.
public enum ModifierDragGeometry {
    /// Determines which edge or corner to resize based on where the cursor started inside the window.
    /// The window is partitioned into a 3×3 grid; the center cell defaults to `.bottomRight` for
    /// intuitive bottom-right corner resizing.
    public static func resizeAnchor(forQuartzPoint point: CGPoint, in windowQuartzFrame: CGRect) -> ResizeAnchor {
        guard windowQuartzFrame.width > 1, windowQuartzFrame.height > 1 else {
            return .bottomRight
        }
        let relX = (point.x - windowQuartzFrame.minX) / windowQuartzFrame.width
        let relY = (point.y - windowQuartzFrame.minY) / windowQuartzFrame.height

        let col: Int
        if relX < 1.0 / 3.0 { col = 0 }
        else if relX > 2.0 / 3.0 { col = 2 }
        else { col = 1 }

        let row: Int
        if relY < 1.0 / 3.0 { row = 0 }
        else if relY > 2.0 / 3.0 { row = 2 }
        else { row = 1 }

        switch (row, col) {
        case (0, 0): return .topLeft
        case (0, 1): return .top
        case (0, 2): return .topRight
        case (1, 0): return .left
        case (1, 2): return .right
        case (2, 0): return .bottomLeft
        case (2, 1): return .bottom
        default:     return .bottomRight
        }
    }

    /// Computes a translated Quartz frame by adding `delta`.
    public static func movedFrame(initial: CGRect, delta: CGPoint) -> CGRect {
        CGRect(
            x: (initial.origin.x + delta.x).rounded(),
            y: (initial.origin.y + delta.y).rounded(),
            width: initial.size.width.rounded(),
            height: initial.size.height.rounded()
        )
    }

    /// Computes a resized Quartz frame anchored by `anchor`, clamping width and height to `minSize`
    /// so dragging across opposite edges never inverts or teleports the window.
    public static func resizedFrame(
        initial: CGRect,
        delta: CGPoint,
        anchor: ResizeAnchor,
        minSize: CGSize = CGSize(width: 200, height: 140)
    ) -> CGRect {
        var minX = initial.minX
        var maxX = initial.maxX
        var minY = initial.minY
        var maxY = initial.maxY

        let effectiveMinW = min(minSize.width, initial.width)
        let effectiveMinH = min(minSize.height, initial.height)

        // Horizontal adjustment
        switch anchor {
        case .topLeft, .left, .bottomLeft:
            minX = min(initial.minX + delta.x, maxX - effectiveMinW)
        case .topRight, .right, .bottomRight:
            maxX = max(initial.maxX + delta.x, minX + effectiveMinW)
        case .top, .bottom:
            break
        }

        // Vertical adjustment (Quartz Y increases downward)
        switch anchor {
        case .topLeft, .top, .topRight:
            minY = min(initial.minY + delta.y, maxY - effectiveMinH)
        case .bottomLeft, .bottom, .bottomRight:
            maxY = max(initial.maxY + delta.y, minY + effectiveMinH)
        case .left, .right:
            break
        }

        let rx = minX.rounded()
        let ry = minY.rounded()
        let rMaxX = maxX.rounded()
        let rMaxY = maxY.rounded()
        return CGRect(
            x: rx,
            y: ry,
            width: max(effectiveMinW, rMaxX - rx),
            height: max(effectiveMinH, rMaxY - ry)
        )
    }
}
