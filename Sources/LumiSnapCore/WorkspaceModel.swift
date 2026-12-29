import Foundation
import CoreGraphics

/// Identifies which display a workspace window rule targets, resilient across monitor reconnects.
public enum WorkspaceDisplayTarget: Codable, Equatable, Hashable, Sendable {
    case primary
    case secondary
    case spatialIndex(Int)
    case displayID(UInt32)

    public var displayLabel: String {
        switch self {
        case .primary:
            return L10n.tr("主显示器", "Primary Display")
        case .secondary:
            return L10n.tr("副显示器", "Secondary Display")
        case .spatialIndex(let idx):
            return L10n.tr("显示器 \(idx + 1)（按从左到右）", "Display \(idx + 1) (Left-to-Right)")
        case .displayID(let id):
            return L10n.tr("指定显示器 #\(id)", "Display #\(id)")
        }
    }
}

/// One app placement rule inside a saved Workspace layout.
public struct WorkspaceWindowRule: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var bundleIdentifier: String
    public var appName: String
    public var displayTarget: WorkspaceDisplayTarget
    public var normalizedRect: NormalizedRect
    public var launchIfNotRunning: Bool

    public init(
        id: UUID = UUID(),
        bundleIdentifier: String,
        appName: String,
        displayTarget: WorkspaceDisplayTarget = .primary,
        normalizedRect: NormalizedRect,
        launchIfNotRunning: Bool = true
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.displayTarget = displayTarget
        self.normalizedRect = normalizedRect
        self.launchIfNotRunning = launchIfNotRunning
    }

    public var rectDescription: String {
        // Match friendly built-in names when close
        for action in SnapAction.allCases {
            if let nr = action.normalizedRect,
               abs(nr.x - normalizedRect.x) < 0.03,
               abs(nr.y - normalizedRect.y) < 0.03,
               abs(nr.width - normalizedRect.width) < 0.03,
               abs(nr.height - normalizedRect.height) < 0.03 {
                return action.title
            }
        }
        let x = Int((normalizedRect.x * 100).rounded())
        let y = Int((normalizedRect.y * 100).rounded())
        let w = Int((normalizedRect.width * 100).rounded())
        let h = Int((normalizedRect.height * 100).rounded())
        return "\(w)%×\(h)% @(\(x)%,\(y)%)"
    }
}

/// Named one-click workspace scene containing multiple window placement rules.
public struct WorkspacePreset: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var symbolName: String
    public var rules: [WorkspaceWindowRule]
    public var shortcut: KeyCombo?

    public init(
        id: UUID = UUID(),
        name: String,
        symbolName: String = "macwindow.on.rectangle",
        rules: [WorkspaceWindowRule] = [],
        shortcut: KeyCombo? = nil
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.rules = rules
        self.shortcut = shortcut
    }
}

/// Pure helpers for capturing live windows into workspace rules and resolving target displays.
public enum WorkspaceMatcher {
    /// Resolves a `WorkspaceDisplayTarget` against the currently connected displays with safe fallbacks.
    public static func resolveDisplay(
        for target: WorkspaceDisplayTarget,
        in displays: [DisplayDescriptor]
    ) -> DisplayDescriptor? {
        guard !displays.isEmpty else { return nil }
        let ordered = LayoutGeometry.orderedDisplays(displays)
        let primary = displays.first(where: { $0.isPrimary }) ?? ordered.first!

        switch target {
        case .primary:
            return primary
        case .secondary:
            return ordered.first(where: { !$0.isPrimary }) ?? primary
        case .spatialIndex(let idx):
            if idx >= 0 && idx < ordered.count {
                return ordered[idx]
            }
            return primary
        case .displayID(let id):
            return displays.first(where: { $0.id == id }) ?? primary
        }
    }

    /// Converts a window's Quartz frame into a display target + clamped normalized rect [0, 1].
    public static func capturePlacement(
        windowQuartzFrame: CGRect,
        in displays: [DisplayDescriptor]
    ) -> (displayTarget: WorkspaceDisplayTarget, normalizedRect: NormalizedRect)? {
        guard let display = LayoutGeometry.display(forQuartzWindowRect: windowQuartzFrame, in: displays) else {
            return nil
        }
        let primaryH = LayoutGeometry.primaryDisplayHeight(from: displays)
        let visible = LayoutGeometry.visibleQuartzFrame(for: display, primaryHeight: primaryH)
        guard visible.width > 1, visible.height > 1 else { return nil }

        let target: WorkspaceDisplayTarget
        if display.isPrimary {
            target = .primary
        } else {
            let ordered = LayoutGeometry.orderedDisplays(displays)
            if displays.count == 2 {
                target = .secondary
            } else if let idx = ordered.firstIndex(where: { $0.id == display.id }) {
                target = .spatialIndex(idx)
            } else {
                target = .displayID(display.id)
            }
        }

        let rawX = (windowQuartzFrame.minX - visible.minX) / visible.width
        let rawY = (windowQuartzFrame.minY - visible.minY) / visible.height
        let rawW = windowQuartzFrame.width / visible.width
        let rawH = windowQuartzFrame.height / visible.height

        let x = max(0, min(0.95, rawX))
        let y = max(0, min(0.95, rawY))
        let w = max(0.05, min(1.0 - x, rawW))
        let h = max(0.05, min(1.0 - y, rawH))

        // Round to 0.01 precision (1%) so saved rules are clean and human-readable
        let rx = (x * 100).rounded() / 100
        let ry = (y * 100).rounded() / 100
        let rw = max(0.05, min(1.0 - rx, (w * 100).rounded() / 100))
        let rh = max(0.05, min(1.0 - ry, (h * 100).rounded() / 100))

        return (target, NormalizedRect(x: rx, y: ry, width: rw, height: rh))
    }
}
