import Foundation
import CoreGraphics

/// Normalized rectangle in top-left screen space where x, y, width, height ∈ [0, 1].
public struct NormalizedRect: Codable, Equatable, Hashable, Sendable {
    public var x: CGFloat
    public var y: CGFloat
    public var width: CGFloat
    public var height: CGFloat

    public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var isFullScreen: Bool {
        abs(x) < 0.0001 && abs(y) < 0.0001 && abs(width - 1.0) < 0.0001 && abs(height - 1.0) < 0.0001
    }

    public static let full = NormalizedRect(x: 0, y: 0, width: 1, height: 1)
    public static let almostMaximize = NormalizedRect(x: 0.05, y: 0.05, width: 0.90, height: 0.90)
}

public enum SnapActionCategory: String, CaseIterable, Sendable {
    case halves
    case quarters
    case thirds
    case common
    case multiDisplay

    public var title: String {
        switch self {
        case .halves:       return L10n.tr("二分屏", "Halves")
        case .quarters:     return L10n.tr("四分屏", "Quarters")
        case .thirds:       return L10n.tr("三分屏", "Thirds")
        case .common:       return L10n.tr("常用尺寸与还原", "Common & Restore")
        case .multiDisplay: return L10n.tr("多显示器", "Multi-Display")
        }
    }
}

/// All built-in window snapping actions in LumiSnap.
public enum SnapAction: String, CaseIterable, Codable, Identifiable, Sendable {
    // Halves
    case leftHalf = "leftHalf"
    case rightHalf = "rightHalf"
    case topHalf = "topHalf"
    case bottomHalf = "bottomHalf"

    // Quarters
    case topLeft = "topLeft"
    case topRight = "topRight"
    case bottomLeft = "bottomLeft"
    case bottomRight = "bottomRight"

    // Thirds
    case firstThird = "firstThird"
    case centerThird = "centerThird"
    case lastThird = "lastThird"
    case firstTwoThirds = "firstTwoThirds"
    case lastTwoThirds = "lastTwoThirds"

    // Common
    case maximize = "maximize"
    case almostMaximize = "almostMaximize"
    case center = "center"
    case restore = "restore"

    // Multi-display
    case nextDisplay = "nextDisplay"
    case previousDisplay = "previousDisplay"

    public var id: String { rawValue }

    public var category: SnapActionCategory {
        switch self {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf:
            return .halves
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            return .quarters
        case .firstThird, .centerThird, .lastThird, .firstTwoThirds, .lastTwoThirds:
            return .thirds
        case .maximize, .almostMaximize, .center, .restore:
            return .common
        case .nextDisplay, .previousDisplay:
            return .multiDisplay
        }
    }

    public static func actions(in category: SnapActionCategory) -> [SnapAction] {
        allCases.filter { $0.category == category }
    }

    public var title: String {
        switch self {
        case .leftHalf:        return L10n.tr("左半屏", "Left Half")
        case .rightHalf:       return L10n.tr("右半屏", "Right Half")
        case .topHalf:         return L10n.tr("上半屏", "Top Half")
        case .bottomHalf:      return L10n.tr("下半屏", "Bottom Half")
        case .topLeft:         return L10n.tr("左上 1/4", "Top Left")
        case .topRight:        return L10n.tr("右上 1/4", "Top Right")
        case .bottomLeft:      return L10n.tr("左下 1/4", "Bottom Left")
        case .bottomRight:     return L10n.tr("右下 1/4", "Bottom Right")
        case .firstThird:      return L10n.tr("左侧 1/3", "First Third")
        case .centerThird:     return L10n.tr("中间 1/3", "Center Third")
        case .lastThird:       return L10n.tr("右侧 1/3", "Last Third")
        case .firstTwoThirds:  return L10n.tr("左侧 2/3", "First Two Thirds")
        case .lastTwoThirds:   return L10n.tr("右侧 2/3", "Last Two Thirds")
        case .maximize:        return L10n.tr("最大化", "Maximize")
        case .almostMaximize:  return L10n.tr("近似最大化", "Almost Maximize")
        case .center:          return L10n.tr("居中窗口", "Center")
        case .restore:         return L10n.tr("还原尺寸与位置", "Restore Original Size")
        case .nextDisplay:     return L10n.tr("移至下一显示器", "Next Display")
        case .previousDisplay: return L10n.tr("移至上一显示器", "Previous Display")
        }
    }

    public var symbolName: String {
        switch self {
        case .leftHalf:        return "rectangle.lefthalf.filled"
        case .rightHalf:       return "rectangle.righthalf.filled"
        case .topHalf:         return "rectangle.tophalf.filled"
        case .bottomHalf:      return "rectangle.bottomhalf.filled"
        case .topLeft:         return "rectangle.inset.topleft.filled"
        case .topRight:        return "rectangle.inset.topright.filled"
        case .bottomLeft:      return "rectangle.inset.bottomleft.filled"
        case .bottomRight:     return "rectangle.inset.bottomright.filled"
        case .firstThird:      return "rectangle.leadingthird.inset.filled"
        case .centerThird:     return "rectangle.center.inset.filled"
        case .lastThird:       return "rectangle.trailingthird.inset.filled"
        case .firstTwoThirds:  return "rectangle.split.2x1"
        case .lastTwoThirds:   return "rectangle.split.2x1.fill"
        case .maximize:        return "arrow.up.left.and.arrow.down.right"
        case .almostMaximize:  return "rectangle.inset.filled"
        case .center:          return "dot.squareshape"
        case .restore:         return "arrow.uturn.backward"
        case .nextDisplay:     return "display.2"
        case .previousDisplay: return "display"
        }
    }

    /// Stable Carbon hotkey ID per action.
    public var hotKeyID: UInt32 {
        switch self {
        case .leftHalf:        return 101
        case .rightHalf:       return 102
        case .topHalf:         return 103
        case .bottomHalf:      return 104
        case .topLeft:         return 105
        case .topRight:        return 106
        case .bottomLeft:      return 107
        case .bottomRight:     return 108
        case .firstThird:      return 109
        case .centerThird:     return 110
        case .lastThird:       return 111
        case .firstTwoThirds:  return 112
        case .lastTwoThirds:   return 113
        case .maximize:        return 114
        case .almostMaximize:  return 115
        case .center:          return 116
        case .restore:         return 117
        case .nextDisplay:     return 118
        case .previousDisplay: return 119
        }
    }

    /// Primary normalized target rectangle (nil for special actions like center/restore/display moves).
    public var normalizedRect: NormalizedRect? {
        switch self {
        case .leftHalf:        return NormalizedRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf:       return NormalizedRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf:         return NormalizedRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf:      return NormalizedRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeft:         return NormalizedRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight:        return NormalizedRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft:      return NormalizedRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight:     return NormalizedRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .firstThird:      return NormalizedRect(x: 0, y: 0, width: 1.0 / 3.0, height: 1)
        case .centerThird:     return NormalizedRect(x: 1.0 / 3.0, y: 0, width: 1.0 / 3.0, height: 1)
        case .lastThird:       return NormalizedRect(x: 2.0 / 3.0, y: 0, width: 1.0 / 3.0, height: 1)
        case .firstTwoThirds:  return NormalizedRect(x: 0, y: 0, width: 2.0 / 3.0, height: 1)
        case .lastTwoThirds:   return NormalizedRect(x: 1.0 / 3.0, y: 0, width: 2.0 / 3.0, height: 1)
        case .maximize:        return .full
        case .almostMaximize:  return .almostMaximize
        case .center, .restore, .nextDisplay, .previousDisplay:
            return nil
        }
    }

    /// Cycle sequence of normalized rects when the user repeatedly presses the same shortcut.
    /// Returns at least 1 rect for positional actions, or empty for non-cycling actions.
    public var cycleRects: [NormalizedRect] {
        switch self {
        case .leftHalf:
            return [
                NormalizedRect(x: 0, y: 0, width: 0.5, height: 1),
                NormalizedRect(x: 0, y: 0, width: 2.0 / 3.0, height: 1),
                NormalizedRect(x: 0, y: 0, width: 1.0 / 3.0, height: 1)
            ]
        case .rightHalf:
            return [
                NormalizedRect(x: 0.5, y: 0, width: 0.5, height: 1),
                NormalizedRect(x: 1.0 / 3.0, y: 0, width: 2.0 / 3.0, height: 1),
                NormalizedRect(x: 2.0 / 3.0, y: 0, width: 1.0 / 3.0, height: 1)
            ]
        case .topHalf:
            return [
                NormalizedRect(x: 0, y: 0, width: 1, height: 0.5),
                NormalizedRect(x: 0, y: 0, width: 1, height: 2.0 / 3.0),
                NormalizedRect(x: 0, y: 0, width: 1, height: 1.0 / 3.0)
            ]
        case .bottomHalf:
            return [
                NormalizedRect(x: 0, y: 0.5, width: 1, height: 0.5),
                NormalizedRect(x: 0, y: 1.0 / 3.0, width: 1, height: 2.0 / 3.0),
                NormalizedRect(x: 0, y: 2.0 / 3.0, width: 1, height: 1.0 / 3.0)
            ]
        case .topLeft:
            return [
                NormalizedRect(x: 0, y: 0, width: 0.5, height: 0.5),
                NormalizedRect(x: 0, y: 0, width: 2.0 / 3.0, height: 0.5),
                NormalizedRect(x: 0, y: 0, width: 1.0 / 3.0, height: 0.5)
            ]
        case .topRight:
            return [
                NormalizedRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                NormalizedRect(x: 1.0 / 3.0, y: 0, width: 2.0 / 3.0, height: 0.5),
                NormalizedRect(x: 2.0 / 3.0, y: 0, width: 1.0 / 3.0, height: 0.5)
            ]
        case .bottomLeft:
            return [
                NormalizedRect(x: 0, y: 0.5, width: 0.5, height: 0.5),
                NormalizedRect(x: 0, y: 0.5, width: 2.0 / 3.0, height: 0.5),
                NormalizedRect(x: 0, y: 0.5, width: 1.0 / 3.0, height: 0.5)
            ]
        case .bottomRight:
            return [
                NormalizedRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
                NormalizedRect(x: 1.0 / 3.0, y: 0.5, width: 2.0 / 3.0, height: 0.5),
                NormalizedRect(x: 2.0 / 3.0, y: 0.5, width: 1.0 / 3.0, height: 0.5)
            ]
        default:
            if let r = normalizedRect { return [r] }
            return []
        }
    }

    public var defaultCombo: KeyCombo {
        let ctrlOpt = CarbonModifierMask.control | CarbonModifierMask.option
        let ctrlOptCmd = ctrlOpt | CarbonModifierMask.command
        let ctrlOptShift = ctrlOpt | CarbonModifierMask.shift
        switch self {
        case .leftHalf:        return KeyCombo(keyCode: 0x7B, carbonModifiers: ctrlOpt)      // ⌃⌥←
        case .rightHalf:       return KeyCombo(keyCode: 0x7C, carbonModifiers: ctrlOpt)      // ⌃⌥→
        case .topHalf:         return KeyCombo(keyCode: 0x7E, carbonModifiers: ctrlOpt)      // ⌃⌥↑
        case .bottomHalf:      return KeyCombo(keyCode: 0x7D, carbonModifiers: ctrlOpt)      // ⌃⌥↓
        case .topLeft:         return KeyCombo(keyCode: 0x20, carbonModifiers: ctrlOpt)      // ⌃⌥U
        case .topRight:        return KeyCombo(keyCode: 0x22, carbonModifiers: ctrlOpt)      // ⌃⌥I
        case .bottomLeft:      return KeyCombo(keyCode: 0x26, carbonModifiers: ctrlOpt)      // ⌃⌥J
        case .bottomRight:     return KeyCombo(keyCode: 0x28, carbonModifiers: ctrlOpt)      // ⌃⌥K
        case .firstThird:      return KeyCombo(keyCode: 0x02, carbonModifiers: ctrlOpt)      // ⌃⌥D
        case .centerThird:     return KeyCombo(keyCode: 0x03, carbonModifiers: ctrlOpt)      // ⌃⌥F
        case .lastThird:       return KeyCombo(keyCode: 0x05, carbonModifiers: ctrlOpt)      // ⌃⌥G
        case .firstTwoThirds:  return KeyCombo(keyCode: 0x0E, carbonModifiers: ctrlOpt)      // ⌃⌥E
        case .lastTwoThirds:   return KeyCombo(keyCode: 0x11, carbonModifiers: ctrlOpt)      // ⌃⌥T
        case .maximize:        return KeyCombo(keyCode: 0x24, carbonModifiers: ctrlOpt)      // ⌃⌥↩
        case .almostMaximize:  return KeyCombo(keyCode: 0x24, carbonModifiers: ctrlOptShift) // ⌃⌥⇧↩
        case .center:          return KeyCombo(keyCode: 0x08, carbonModifiers: ctrlOpt)      // ⌃⌥C
        case .restore:         return KeyCombo(keyCode: 0x33, carbonModifiers: ctrlOpt)      // ⌃⌥⌫
        case .nextDisplay:     return KeyCombo(keyCode: 0x7C, carbonModifiers: ctrlOptCmd)   // ⌃⌥⌘→
        case .previousDisplay: return KeyCombo(keyCode: 0x7B, carbonModifiers: ctrlOptCmd)   // ⌃⌥⌘←
        }
    }
}
