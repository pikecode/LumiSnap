import Foundation
import CoreGraphics

/// A single drop/snap zone inside a custom layout template, defined in top-left normalized coordinates [0, 1].
public struct CustomZone: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var normalizedRect: NormalizedRect
    public var shortcut: KeyCombo?

    public init(
        id: UUID = UUID(),
        name: String,
        normalizedRect: NormalizedRect,
        shortcut: KeyCombo? = nil
    ) {
        self.id = id
        self.name = name
        self.normalizedRect = normalizedRect
        self.shortcut = shortcut
    }

    public var percentageSummary: String {
        let w = Int((normalizedRect.width * 100).rounded())
        let h = Int((normalizedRect.height * 100).rounded())
        return "\(w)% × \(h)%"
    }
}

/// Named collection of custom snap zones (e.g. 30/70, 1:2:1 ultrawide thirds, 2x2 focus grid).
public struct CustomLayoutTemplate: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var zones: [CustomZone]
    public var isBuiltIn: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        zones: [CustomZone],
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.zones = zones
        self.isBuiltIn = isBuiltIn
    }

    /// Stable UUIDs for built-in templates so UserDefaults persistence stays deterministic.
    public static func builtInPresets() -> [CustomLayoutTemplate] {
        [
            CustomLayoutTemplate(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000001")!,
                name: L10n.tr("侧栏 30% / 主区 70%", "Sidebar 30% / Main 70%"),
                zones: [
                    CustomZone(
                        id: UUID(uuidString: "B1000001-0000-4000-8000-000000000001")!,
                        name: L10n.tr("左侧 30%", "Left 30%"),
                        normalizedRect: NormalizedRect(x: 0, y: 0, width: 0.30, height: 1.0)
                    ),
                    CustomZone(
                        id: UUID(uuidString: "B1000001-0000-4000-8000-000000000002")!,
                        name: L10n.tr("右侧 70%", "Right 70%"),
                        normalizedRect: NormalizedRect(x: 0.30, y: 0, width: 0.70, height: 1.0)
                    )
                ],
                isBuiltIn: true
            ),
            CustomLayoutTemplate(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000002")!,
                name: L10n.tr("主区 65% / 辅助 35%", "Main 65% / Aux 35%"),
                zones: [
                    CustomZone(
                        id: UUID(uuidString: "B1000002-0000-4000-8000-000000000001")!,
                        name: L10n.tr("左侧 65%", "Left 65%"),
                        normalizedRect: NormalizedRect(x: 0, y: 0, width: 0.65, height: 1.0)
                    ),
                    CustomZone(
                        id: UUID(uuidString: "B1000002-0000-4000-8000-000000000002")!,
                        name: L10n.tr("右侧 35%", "Right 35%"),
                        normalizedRect: NormalizedRect(x: 0.65, y: 0, width: 0.35, height: 1.0)
                    )
                ],
                isBuiltIn: true
            ),
            CustomLayoutTemplate(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000003")!,
                name: L10n.tr("三栏 1:2:1（25 / 50 / 25）", "3-Column 1:2:1 (25/50/25)"),
                zones: [
                    CustomZone(
                        id: UUID(uuidString: "B1000003-0000-4000-8000-000000000001")!,
                        name: L10n.tr("左栏 25%", "Left 25%"),
                        normalizedRect: NormalizedRect(x: 0, y: 0, width: 0.25, height: 1.0)
                    ),
                    CustomZone(
                        id: UUID(uuidString: "B1000003-0000-4000-8000-000000000002")!,
                        name: L10n.tr("居中主栏 50%", "Center 50%"),
                        normalizedRect: NormalizedRect(x: 0.25, y: 0, width: 0.50, height: 1.0)
                    ),
                    CustomZone(
                        id: UUID(uuidString: "B1000003-0000-4000-8000-000000000003")!,
                        name: L10n.tr("右栏 25%", "Right 25%"),
                        normalizedRect: NormalizedRect(x: 0.75, y: 0, width: 0.25, height: 1.0)
                    )
                ],
                isBuiltIn: true
            ),
            CustomLayoutTemplate(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000004")!,
                name: L10n.tr("主辅 60 / 40（右上下分栏）", "Focus 60 / 40 Stacked"),
                zones: [
                    CustomZone(
                        id: UUID(uuidString: "B1000004-0000-4000-8000-000000000001")!,
                        name: L10n.tr("主区 60%", "Primary 60%"),
                        normalizedRect: NormalizedRect(x: 0, y: 0, width: 0.60, height: 1.0)
                    ),
                    CustomZone(
                        id: UUID(uuidString: "B1000004-0000-4000-8000-000000000002")!,
                        name: L10n.tr("右上 40%", "Top Right 40%"),
                        normalizedRect: NormalizedRect(x: 0.60, y: 0, width: 0.40, height: 0.50)
                    ),
                    CustomZone(
                        id: UUID(uuidString: "B1000004-0000-4000-8000-000000000003")!,
                        name: L10n.tr("右下 40%", "Bottom Right 40%"),
                        normalizedRect: NormalizedRect(x: 0.60, y: 0.50, width: 0.40, height: 0.50)
                    )
                ],
                isBuiltIn: true
            )
        ]
    }
}

/// Modifier key used while dragging a window to reveal the custom layout grid overlay.
public enum CustomGridTriggerModifier: String, CaseIterable, Codable, Identifiable, Sendable {
    case option = "option"
    case shift = "shift"
    case control = "control"
    case command = "command"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .option:   return "⌥ Option"
        case .shift:    return "⇧ Shift"
        case .control:  return "⌃ Control"
        case .command:  return "⌘ Command"
        case .disabled: return L10n.tr("关闭", "Disabled")
        }
    }

    public func matches(cgFlags: CGEventFlags) -> Bool {
        switch self {
        case .option:   return cgFlags.contains(.maskAlternate)
        case .shift:    return cgFlags.contains(.maskShift)
        case .control:  return cgFlags.contains(.maskControl)
        case .command:  return cgFlags.contains(.maskCommand)
        case .disabled: return false
        }
    }
}

/// Pure hit-testing for custom layout zones in Quartz display coordinates.
public enum CustomLayoutHitTester {
    public struct HitResult: Equatable, Hashable, Sendable {
        public let zone: CustomZone
        public let displayID: UInt32
        public let targetQuartzRect: CGRect

        public init(zone: CustomZone, displayID: UInt32, targetQuartzRect: CGRect) {
            self.zone = zone
            self.displayID = displayID
            self.targetQuartzRect = targetQuartzRect
        }
    }

    /// Returns the zone under `cursorQuartz` inside `template` on the display containing the cursor.
    /// If zones overlap, picks the smallest area zone so nested zones remain reachable.
    public static func hitTest(
        cursorQuartz: CGPoint,
        displays: [DisplayDescriptor],
        template: CustomLayoutTemplate,
        gaps: GapConfiguration
    ) -> HitResult? {
        guard !template.zones.isEmpty,
              let display = LayoutGeometry.display(containingQuartzPoint: cursorQuartz, in: displays) else {
            return nil
        }

        let primaryH = LayoutGeometry.primaryDisplayHeight(from: displays)
        let visible = LayoutGeometry.visibleQuartzFrame(for: display, primaryHeight: primaryH)
        guard visible.width > 1, visible.height > 1 else { return nil }

        let relX = (cursorQuartz.x - visible.minX) / visible.width
        let relY = (cursorQuartz.y - visible.minY) / visible.height

        var bestZone: CustomZone?
        var bestArea = CGFloat.greatestFiniteMagnitude

        for zone in template.zones {
            let r = zone.normalizedRect
            if relX >= r.x && relX <= (r.x + r.width) &&
               relY >= r.y && relY <= (r.y + r.height) {
                let area = r.width * r.height
                if area < bestArea {
                    bestArea = area
                    bestZone = zone
                }
            }
        }

        guard let matched = bestZone else { return nil }
        let targetRect = LayoutGeometry.targetQuartzRect(
            for: matched.normalizedRect,
            in: display,
            primaryHeight: primaryH,
            gaps: gaps,
            isMaximizeAction: matched.normalizedRect.isFullScreen
        )
        return HitResult(zone: matched, displayID: display.id, targetQuartzRect: targetRect)
    }

    /// Clamps user-edited normalized coordinates safely inside [0, 1] with a minimum 10% width/height.
    public static func sanitizedRect(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> NormalizedRect {
        let clampedX = max(0, min(0.9, x))
        let clampedY = max(0, min(0.9, y))
        let clampedW = max(0.1, min(1.0 - clampedX, width))
        let clampedH = max(0.1, min(1.0 - clampedY, height))
        return NormalizedRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
    }
}
